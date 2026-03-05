# Step 2 — Multi-host lab repo layout (roles/profiles, shared modules, per-host overrides)

_Track: Advanced 3/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./01-advanced-dev-ops.md) | [Next](./03-gpu-workstation.md)_


The goal of this step is to make it **trivial to add new machines** (VMs, NUCs, edge nodes) without copy/paste, while keeping:

* **host-specific** stuff in one place (hardware, disks, hostname, IPs)
* **role** defaults centralized (workstation vs server vs edge-core vs gpu-node)
* **profiles** composable feature slices (k8s tools, podman, tailscale/wg, nvidia, etc.)
* **home-manager** shared, but with per-host deltas when needed

---

## 1) The pattern: Hosts + Roles + Profiles

### Hosts

“Facts” about a machine:

* hardware-configuration.nix
* disks/filesystems
* hostName, hostId
* NICs, static IPs / bridges
* which role it is
* which profiles it enables

### Roles

Opinionated bundles:

* workstation (desktop + dev baseline)
* server (headless ops baseline)
* edge-core (network + control plane)
* gpu-node (nvidia/cuda + containers)
* vm (qemu guest tweaks)

### Profiles

Composable toggles:

* `profiles/k8s-tools`
* `profiles/containers-podman`
* `profiles/virt-libvirt`
* `profiles/gpu-nvidia`
* `profiles/wireguard`
* `profiles/observability`
* `profiles/security-hardening-lite`

This is what keeps the repo from turning into a monolith.

---

## 2) Repo layout (multi-host ready)

```text
nixos/
├── flake.nix
├── flake.lock
├── lib/
│   ├── mkHost.nix
│   └── suites.nix
├── hosts/
│   ├── workstation/
│   │   ├── default.nix
│   │   └── hardware-configuration.nix
│   ├── helios-core-vm/
│   │   ├── default.nix
│   │   └── hardware-configuration.nix
│   └── nuc-edge-a/
│       ├── default.nix
│       └── hardware-configuration.nix
├── modules/
│   ├── base/
│   │   └── default.nix
│   ├── roles/
│   │   ├── workstation.nix
│   │   ├── server.nix
│   │   ├── edge-core.nix
│   │   ├── gpu-node.nix
│   │   └── vm-guest.nix
│   └── profiles/
│       ├── devtools.nix
│       ├── k8s-tools.nix
│       ├── containers-podman.nix
│       ├── virt-libvirt.nix
│       ├── gpu-nvidia.nix
│       ├── wireguard.nix
│       └── observability.nix
└── home/
    ├── common/
    │   ├── default.nix
    │   ├── shell.nix
    │   └── git.nix
    ├── users/
    │   └── <user>/
    │       └── default.nix
    └── hosts/
        ├── workstation.nix
        └── helios-core-vm.nix
```

---

## 3) Make “suites” so hosts just pick sets

## `lib/suites.nix`

Define standard bundles you can reuse everywhere:

```nix
# lib/suites.nix
{ }:
{
  # Minimal baseline for all machines
  base = [
    ../modules/base
  ];

  # Common workstation “feel”
  workstation = [
    ../modules/roles/workstation.nix
    ../modules/profiles/devtools.nix
    ../modules/profiles/containers-podman.nix
    ../modules/profiles/virt-libvirt.nix
    ../modules/profiles/observability.nix
  ];

  # Headless server baseline
  server = [
    ../modules/roles/server.nix
    ../modules/profiles/devtools.nix
    ../modules/profiles/containers-podman.nix
    ../modules/profiles/observability.nix
  ];

  # Edge core controller node
  edgeCore = [
    ../modules/roles/edge-core.nix
    ../modules/profiles/containers-podman.nix
    ../modules/profiles/wireguard.nix
    ../modules/profiles/observability.nix
  ];

  # GPU worker node
  gpuNode = [
    ../modules/roles/gpu-node.nix
    ../modules/profiles/gpu-nvidia.nix
    ../modules/profiles/containers-podman.nix
    ../modules/profiles/observability.nix
  ];

  # QEMU/libvirt guest tweaks
  vmGuest = [
    ../modules/roles/vm-guest.nix
  ];
}
```

Now hosts can be tiny: pick a suite (or multiple suites) and add host specifics.

---

## 4) A single mkHost helper that composes everything

## `lib/mkHost.nix`

```nix
# lib/mkHost.nix
{ inputs, nixpkgs, nixpkgs-unstable, home-manager, sops-nix, nix-index-database }:

{ system, hostname, username, suites, extraModules ? [ ] }:

let
  pkgsUnstable = import nixpkgs-unstable {
    inherit system;
    config.allowUnfree = true;
  };
in
nixpkgs.lib.nixosSystem {
  inherit system;

  specialArgs = {
    inherit inputs hostname username pkgsUnstable;
  };

  modules =
    [
      # Host facts (hardware, hostName, role selection)
      ../hosts/${hostname}

      # Selected suites (roles + profiles)
    ] ++ suites ++ extraModules ++ [

      sops-nix.nixosModules.sops
      nix-index-database.nixosModules.nix-index

      home-manager.nixosModules.home-manager
      {
        home-manager.useGlobalPkgs = true;
        home-manager.useUserPackages = true;
        home-manager.extraSpecialArgs = { inherit inputs hostname username pkgsUnstable; };

        home-manager.users.${username} = {
          imports =
            [
              ../home/common
              ../home/users/${username}
              # optional per-host home tweaks (only if file exists; see host modules)
            ];
        };
      }
    ];
}
```

---

## 5) Update `flake.nix` to build many hosts cleanly

```nix
# flake.nix (outputs section excerpt)
outputs = inputs@{ self, nixpkgs, nixpkgs-unstable, home-manager, sops-nix, nix-index-database, ... }:
let
  suites = import ./lib/suites.nix { };
  mkHost = import ./lib/mkHost.nix {
    inherit inputs nixpkgs nixpkgs-unstable home-manager sops-nix nix-index-database;
  };
in
{
  nixosConfigurations = {
    workstation = mkHost {
      system = "x86_64-linux";
      hostname = "workstation";
      username = "<user>";
      suites = suites.base ++ suites.workstation;
    };

    helios-core-vm = mkHost {
      system = "x86_64-linux";
      hostname = "helios-core-vm";
      username = "<user>";
      suites = suites.base ++ suites.server ++ suites.vmGuest;
      extraModules = [
        ./modules/profiles/k8s-tools.nix
      ];
    };

    nuc-edge-a = mkHost {
      system = "x86_64-linux";
      hostname = "nuc-edge-a";
      username = "<user>";
      suites = suites.base ++ suites.edgeCore;
    };
  };
};
```

This is the “stamp out hosts” mechanism.

---

## 6) Host modules become short and readable

## `hosts/workstation/default.nix`

Host = facts + any special overrides.

```nix
{ config, pkgs, hostname, username, ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = hostname;
  time.timeZone = "America/Los_Angeles";

  users.users.${username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "libvirtd" "podman" ];
    shell = pkgs.zsh;
  };

  # If you want host-specific Home Manager imports:
  home-manager.users.${username}.imports = [ ../../home/hosts/workstation.nix ];

  system.stateVersion = "25.05";
}
```

## `hosts/nuc-edge-a/default.nix`

Edge nodes tend to have more explicit networking.

```nix
{ config, pkgs, hostname, username, ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = hostname;

  # Example: disable NetworkManager on fixed infra nodes
  networking.networkmanager.enable = false;
  networking.useNetworkd = true;

  users.users.${username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" "podman" ];
    shell = pkgs.zsh;
  };

  system.stateVersion = "25.05";
}
```

---

## 7) Roles vs Profiles: keep them “tight”

### Example role: `modules/roles/server.nix`

A role should define:

* service posture (ssh, firewall stance)
* base packages for that role
* defaults, not every tool under the sun

```nix
{ config, pkgs, ... }:
{
  services.openssh.enable = true;
  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
  };

  networking.firewall.enable = true;

  environment.systemPackages = with pkgs; [
    git curl jq
  ];
}
```

### Example profile: `modules/profiles/k8s-tools.nix`

Profiles add feature slices.

```nix
{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    kubectl
    k9s
    kubernetes-helm
    kind
  ];
}
```

---

## 8) Home Manager: “common + user + host”

This prevents the classic trap: “one HM config tries to be everything.”

## `home/common/default.nix`

```nix
{ ... }:
{
  imports = [
    ./shell.nix
    ./git.nix
  ];
}
```

## `home/users/<user>/default.nix`

User-specific defaults that apply everywhere.

## `home/hosts/workstation.nix`

Host-only bits (desktop-only aliases, GUI tools, etc.)

---

## 9) Day-to-day ops for multi-host

### Build and switch the local host

```bash
sudo nixos-rebuild switch --flake .#workstation
```

### Build another host config locally (no switch)

```bash
nix build .#nixosConfigurations.nuc-edge-a.config.system.build.toplevel
```

### Remote deploy (common advanced workflow)

```bash
sudo nixos-rebuild switch --flake .#nuc-edge-a \
  --target-host root@<target-host> \
  --build-host localhost
```

If you do a lot of remote nodes, many teams graduate to **colmena** or **deploy-rs** (optional), but the above is enough to start.

---

## 10) “Don’t regret later” conventions

* Keep `hardware-configuration.nix` **only** in `hosts/<name>/`
* Never put per-host hacks in shared modules unless it’s truly generic
* Roles should be **small** and stable
* Profiles can be many and narrow
* If something is “sometimes,” it’s a profile, not a role
* Pin `flake.lock`, update in a branch, roll forward deliberately

---


## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./03-gpu-workstation.md)
