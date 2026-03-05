# Step 5 — Security + offsec tooling (segmented, gated, ops-friendly)

_Track: Advanced 6/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./04-k8s-lab-host.md) | [Next](./06-impermanence-and-zfs.md)_


The “advanced dev” pattern is **two tiers**:

1. **SecOps baseline (always-on)**: hardening + audit + safe tooling
2. **Offsec lab (explicitly gated)**: heavier dual-use tools live in a **devShell** and/or a dedicated **VM/host role**, not in your daily PATH

This aligns with the NixOS security guidance that **VMs are one of the most robust isolation tools**, while containers “by default do not provide much security” unless you’re doing unprivileged/userns correctly. ([NixOS Wiki][1])

---

## 5.1 Suites (wire it like everything else)

Add to `lib/suites.nix`:

```nix
# lib/suites.nix
{ }:
{
  secopsWorkstation = [
    ../modules/profiles/secops-baseline.nix
    ../modules/profiles/secops-audit.nix
    ../modules/profiles/secops-sandboxing.nix
    ../modules/profiles/secops-wireshark.nix
    ../modules/profiles/secops-tools.nix
  ];

  # Don’t include this on the daily workstation by default.
  # Prefer: a dedicated offsec VM host OR a devShell (below).
  offsecLabHost = [
    ../modules/profiles/offsec-host.nix
  ];
}
```

---

## 5.2 Always-on: baseline hardening profile

### `modules/profiles/secops-baseline.nix`

```nix
{ config, pkgs, lib, ... }:

{
  # Firewall is generally enabled by default, but make it explicit and visible.
  networking.firewall.enable = lib.mkDefault true;

  # SSH hardening defaults (tune per your needs).
  services.openssh = {
    enable = lib.mkDefault true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # Keep sudo prompting (explicit).
  security.sudo.wheelNeedsPassword = lib.mkDefault true;

  # Optional: “harder kernel posture” toggles (these can break workflows if you forget
  # to pre-load required modules, so treat as deliberate opt-ins).
  # security.lockKernelModules = true;
  # security.protectKernelImage = true;

  environment.systemPackages = with pkgs; [
    openssl
    gnupg
    age
  ];
}
```

Notes on the optional kernel toggles:

* `security.lockKernelModules` disables module loading after init (great when stable, annoying when you discover you needed a module later). ([MyNixOS][2])
* `security.protectKernelImage` prevents replacing the running kernel image. ([MyNixOS][3])

---

## 5.3 Always-on: audit + vuln posture

### `modules/profiles/secops-audit.nix`

```nix
{ config, pkgs, lib, ... }:

{
  # Linux audit subsystem (true or "lock")
  security.audit.enable = true;

  environment.systemPackages = with pkgs; [
    lynis
    vulnix
    trivy
  ];
}
```

* `security.audit.enable` supports `true` or `"lock"` (lock prevents disabling until reboot—test before you lock). ([MyNixOS][4])
* `vulnix` scans your live Nix store paths for known advisories. ([GitHub][5])
* `trivy` is a practical scanner for containers/filesystems and deps. ([MyNixOS][6])

**Day-to-day cadence**

* Weekly: `lynis audit system`
* After upgrades: `vulnix --system`
* Before shipping images: `trivy image …` / `trivy fs …`

(Keep this to your own assets / authorized environments.)

---

## 5.4 Sandboxing layer: AppArmor + Firejail + systemd hardening

### `modules/profiles/secops-sandboxing.nix`

```nix
{ config, pkgs, lib, ... }:

{
  # AppArmor (requires reboot to actually activate in-kernel)
  security.apparmor.enable = true;

  # Firejail (SUID sandbox) — optional but useful for confining user apps.
  programs.firejail.enable = true;

  environment.systemPackages = with pkgs; [
    apparmor-utils
    apparmor-profiles
  ];

  # Example: make “risky GUI apps” always run confined (edit to taste)
  programs.firejail.wrappedBinaries = {
    firefox = {
      executable = "${pkgs.firefox}/bin/firefox";
      profile = "${pkgs.firejail}/etc/firejail/firefox.profile";
    };
  };
}
```

Key operational truths:

* Enabling AppArmor via `security.apparmor.enable` requires a reboot. ([MyNixOS][7])
* Firejail’s NixOS module supports `programs.firejail.enable` and `wrappedBinaries`. ([NixOS Wiki][8])
* For system services, NixOS notes you can add systemd hardening like `PrivateNetwork=yes` to remove host network access for that service (useful for “should never touch the network” daemons). ([NixOS Wiki][9])

---

## 5.5 Wireshark (capability-based capture, controlled)

### `modules/profiles/secops-wireshark.nix`

```nix
{ config, pkgs, lib, ... }:

{
  programs.wireshark = {
    enable = true;

    # Allows users in 'wireshark' group to capture network traffic via setcap dumpcap wrapper
    dumpcap.enable = true;

    # Keep off unless you explicitly need USB capture
    usbmon.enable = false;
  };
}
```

* This module creates a `wireshark` group and uses a setcap wrapper for `dumpcap` when enabled. ([GitHub][10])
* Add your user to the `wireshark` group in the host/user definition when you *intend* to allow capture.

---

## 5.6 Defensive “daily driver” toolbelt (safe-ish essentials)

### `modules/profiles/secops-tools.nix`

```nix
{ pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    # network + IR basics
    nmap
    tcpdump
    mtr
    iperf3
    bind # dig/nslookup
    socat
    openssl

    # web debugging / proxying
    mitmproxy

    # files + forensics-ish basics
    file
    binutils
    gdb
    strace
  ];
}
```

This is your “I’m debugging my own infra / investigating incidents” layer.

---

## 5.7 Offsec lab: keep it *gated* (devShell + optional dedicated VM)

## Option A (recommended): `devShells.offsec` — tools only when you enter the shell

Add to `flake.nix` outputs:

```nix
devShells.x86_64-linux.offsec = (mkPkgs "x86_64-linux").mkShell {
  packages = with (mkPkgs "x86_64-linux"); [
    # discovery/fuzzing
    ffuf
    gobuster

    # scanning (use responsibly; don’t point at networks you don’t own/operate)
    masscan
    nmap

    # controlled testing tools (authorized environments only)
    sqlmap
    metasploit
    thc-hydra
    john
    hashcat
  ];
};
```

Tool availability references (so you don’t get surprised by names):

* `ffuf`, `gobuster`, `masscan`, `sqlmap`, `metasploit-framework`, `thc-hydra`, `john-rolling`, `hashcat` all exist in nixpkgs. ([MyNixOS][11])

Usage:

```bash
nix develop .#offsec
```

## Option B: Dedicated offsec VM host (stronger isolation)

Make a host like `hosts/offsec-vm/` and assign `suites.server ++ suites.offsecLabHost`, then run it in libvirt. This follows the “VMs are robust isolation” guidance. ([NixOS Wiki][1])

### `modules/profiles/offsec-host.nix` (light example)

```nix
{ config, pkgs, lib, ... }:

{
  # Headless and disposable is the point.
  services.openssh.enable = true;
  networking.firewall.enable = true;

  # Don’t put offsec tooling in systemPackages here either unless you truly want it.
  # Prefer devShells even on the VM host.
}
```

---

## 5.8 Hardened profile: treat as a sharp tool, not a default

If you’re tempted to enable the built-in `hardened.nix` profile, it’s **an import**, not a toggle: ([NixOS Discourse][12])

```nix
{ modulesPath, ... }:
{
  imports = [ "${modulesPath}/profiles/hardened.nix" ];
}
```

…but it has real trade-offs and has even been proposed for deprecation because it can cause unpredictable breakage and can undermine practical security on desktops (notably around browser sandboxing/user namespaces). ([NixOS Discourse][13])

My practical recommendation:

* **Workstation**: targeted hardening + AppArmor/Firejail + audits
* **Servers**: consider harder kernel posture, but only with smoke-tests and rollback plans

---

[1]: https://nixos.wiki/wiki/Security "Security - NixOS Wiki"
[2]: https://mynixos.com/nixpkgs/option/security.lockKernelModules "security.lockKernelModules"
[3]: https://mynixos.com/nixpkgs/option/security.protectKernelImage "security.protectKernelImage"
[4]: https://mynixos.com/nixpkgs/option/security.audit.enable "security.audit.enable"
[5]: https://github.com/nix-community/vulnix "nix-community/vulnix - Vulnerability (CVE) scanner for Nix ..."
[6]: https://mynixos.com/nixpkgs/package/trivy "trivy"
[7]: https://mynixos.com/nixpkgs/option/security.apparmor.enable "security.apparmor.enable"
[8]: https://wiki.nixos.org/wiki/Firejail "Firejail - Official NixOS Wiki"
[9]: https://wiki.nixos.org/wiki/Security "Security - Official NixOS Wiki"
[10]: https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/programs/wireshark.nix "nixpkgs/nixos/modules/programs/wireshark.nix at master · NixOS/nixpkgs · GitHub"
[11]: https://mynixos.com/nixpkgs/package/ffuf "ffuf - MyNixOS"
[12]: https://discourse.nixos.org/t/enabling-hardened-profile/63107 "Enabling hardened profile - Help - NixOS Discourse"
[13]: https://discourse.nixos.org/t/proposal-to-deprecate-the-hardened-profile/63081 "Proposal to deprecate the hardened profile - Development - NixOS Discourse"

## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./06-impermanence-and-zfs.md)
