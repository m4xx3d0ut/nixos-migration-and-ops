

# Step 06: Impermanence and ZFS

_Track: Advanced 7/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./05-security-offsec-lab.md) | [Next](./07-remote-install-and-fleet-deploy.md)_


---

## 6.0 Flake updates (inputs + mkHost wiring)

### `flake.nix` inputs (update to 25.11 + add disko + impermanence)

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager.url = "github:nix-community/home-manager/release-25.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    nix-index-database.url = "github:Mic92/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";

    # NEW
    impermanence.url = "github:nix-community/impermanence";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
  };
}
```

### `lib/mkHost.nix` (add disko module once, globally)

In your `modules = [...]` list add:

```nix
inputs.disko.nixosModules.disko
```

(If a host doesn’t define `disko.devices`, it’s basically a no-op.)

---

## 6.1 Add these profile modules to your repo

### `modules/profiles/storage/zfs.nix`

A reusable “ZFS day-2 ops” layer.

```nix
{ config, lib, pkgs, ... }:
{
  boot.supportedFilesystems = [ "zfs" ];

  # ZFS wants a stable hostId (8 hex chars). You can override per-host.
  networking.hostId = lib.mkDefault (builtins.substring 0 8 (builtins.hashString "sha256" config.networking.hostName));

  services.zfs = {
    autoScrub.enable = true;
    autoSnapshot.enable = true;
    trim.enable = true;
  };

  environment.systemPackages = with pkgs; [ zfs ];
}
```

> If you ever share a pool between machines, set unique `hostId`s manually per host (don’t rely on hashing hostName).

---

### `modules/profiles/impermanence/base.nix`

Defines a small option namespace and imports impermanence.

```nix
{ config, lib, inputs, ... }:

let
  cfg = config.lab.persistence;
in
{
  imports = [
    inputs.impermanence.nixosModules.impermanence
  ];

  options.lab.persistence = {
    enable = lib.mkEnableOption "opt-in persistence (impermanence)";
    mountPoint = lib.mkOption {
      type = lib.types.str;
      default = "/persist";
      description = "Where persistent state lives (must be a real persistent filesystem).";
    };
  };

  config = lib.mkIf cfg.enable {
    # Minimal “identity” persistence; other profiles add more.
    environment.persistence.${cfg.mountPoint} = {
      hideMounts = true;

      directories = [
        # Host SSH keys (avoid key churn)
        "/etc/ssh"

        # NixOS state DB (harmless + often useful)
        "/var/lib/nixos"
      ];
    };
  };
}
```

Impermanence’s core model (only keep what you whitelist) is exactly what we’re using here. ([GitHub][3])

---

### `modules/profiles/impermanence/tmpfs-root.nix`

Use this if you want **tmpfs `/`**.

```nix
{ ... }:
{
  fileSystems."/" = {
    device = "none";
    fsType = "tmpfs";
    options = [ "mode=755" "size=25%" ];
  };
}
```

---

### `modules/profiles/impermanence/zfs-rollback-root.nix`

Use this if you want **ZFS rollback on boot** (erase root each reboot).

```nix
{ config, lib, ... }:

let
  # Adjust these to match your dataset layout
  rootDataset = "rpool/root";
  blankSnap = "blank";
in
{
  boot.initrd.postDeviceCommands = lib.mkAfter ''
    zfs rollback -r ${rootDataset}@${blankSnap} || true
  '';
}
```

> You’ll create the `@blank` snapshot once (or let disko do it; see below).

---

### `modules/profiles/impermanence/persist-lab-workstation.nix`

This is the **practical workstation/lab persist list** (containers, libvirt, logs, networking).

```nix
{ config, lib, ... }:

let
  mp = config.lab.persistence.mountPoint;
in
{
  config = lib.mkIf config.lab.persistence.enable {
    services.journald.storage = lib.mkDefault "persistent";

    environment.persistence.${mp} = {
      directories = [
        # Logs (journald persistent storage)
        "/var/log/journal"

        # Networking (pick the one that matches your stack)
        "/etc/NetworkManager/system-connections"
        "/var/lib/NetworkManager"

        # Containers
        "/var/lib/containers"   # podman (rootful)
        "/var/lib/docker"       # docker (if used)

        # Virtualization
        "/var/lib/libvirt"

        # Nice-to-have caches/state (optional)
        "/var/lib/systemd/coredump"
      ];
    };
  };
}
```

The official NixOS Impermanence wiki lists the same “shape” of persisted paths (logs, NM connections, system state), plus the warning about persisted ownership overriding `users.*`. ([NixOS Wiki][4])

---

### `modules/profiles/impermanence/persist-k3s.nix`

Add this to any **k3s server/agent** host that uses impermanence.

```nix
{ config, lib, ... }:

let
  mp = config.lab.persistence.mountPoint;
in
{
  config = lib.mkIf config.lab.persistence.enable {
    environment.persistence.${mp} = {
      directories = [
        # k3s stores almost everything under rancher
        "/var/lib/rancher"
        "/etc/rancher"
      ];
    };
  };
}
```

---

### `modules/profiles/impermanence/secrets-sops.nix`

Put your **age key** on `/persist` and point sops-nix at it.

```nix
{ config, lib, ... }:

let
  mp = config.lab.persistence.mountPoint;
  ageKey = "${mp}/secrets/age/keys.txt";
in
{
  config = lib.mkIf config.lab.persistence.enable {
    # Ensure directory exists with strict perms
    systemd.tmpfiles.rules = [
      "d ${mp}/secrets 0700 root root -"
      "d ${mp}/secrets/age 0700 root root -"
    ];

    sops.age.keyFile = ageKey;
  };
}
```

---

## 6.2 Suites wiring

Add to `lib/suites.nix`:

```nix
{ }:
{
  storageZfs = [
    ../modules/profiles/storage/zfs.nix
  ];

  impermanenceBase = [
    ../modules/profiles/impermanence/base.nix
  ];

  impermanenceTmpfsRoot = [
    ../modules/profiles/impermanence/tmpfs-root.nix
  ];

  impermanenceZfsRollbackRoot = [
    ../modules/profiles/impermanence/zfs-rollback-root.nix
  ];

  persistLabWorkstation = [
    ../modules/profiles/impermanence/persist-lab-workstation.nix
    ../modules/profiles/impermanence/secrets-sops.nix
  ];

  persistK3sNode = [
    ../modules/profiles/impermanence/persist-k3s.nix
    ../modules/profiles/impermanence/secrets-sops.nix
  ];
}
```

---

## 6.3 Host usage examples

### Workstation (ZFS + rollback root + persist)

```nix
# hosts/workstation/default.nix
{ config, pkgs, hostname, username, ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = hostname;

  lab.persistence.enable = true; # <- turns on environment.persistence

  users.users.${username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "libvirtd" "podman" ];
    shell = pkgs.zsh;
  };

  system.stateVersion = "25.11";
}
```

Then in `flake.nix` host entry:

```nix
suites = suites.base
  ++ suites.workstation
  ++ suites.storageZfs
  ++ suites.impermanenceBase
  ++ suites.impermanenceZfsRollbackRoot
  ++ suites.persistLabWorkstation;
```

### k3s node (persist rancher)

```nix
suites = suites.base
  ++ suites.server
  ++ suites.storageZfs
  ++ suites.impermanenceBase
  ++ suites.impermanenceZfsRollbackRoot
  ++ suites.persistK3sNode
  ++ suites.k3sServer; # from Step 4
```

---

## 6.4 Disk provisioning with disko (ZFS layout + auto “blank” snapshot)

### A practical ZFS dataset layout (rollback-root compatible)

Create `hosts/workstation/disko.nix`:

```nix
{
  disko.devices = {
    disk.main = {
      type = "disk";
      device = "/dev/nvme0n1"; # CHANGE ME
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "512M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };

          zfs = {
            size = "100%";
            content = {
              type = "zfs";
              pool = "rpool";
            };
          };
        };
      };
    };

    zpool.rpool = {
      type = "zpool";

      rootFsOptions = {
        compression = "zstd";
        atime = "off";
        xattr = "sa";
        acltype = "posixacl";
        "com.sun:auto-snapshot" = "false";
      };

      # Create the “blank root” snapshot automatically (pattern taken from disko’s ZFS example).
      postCreateHook =
        "zfs list -t snapshot -H -o name | grep -E '^rpool/root@blank$' || zfs snapshot rpool/root@blank";

      datasets = {
        root = {
          type = "zfs_fs";
          mountpoint = "/";
          options."com.sun:auto-snapshot" = "false";
        };

        nix = {
          type = "zfs_fs";
          mountpoint = "/nix";
          options."com.sun:auto-snapshot" = "false";
        };

        persist = {
          type = "zfs_fs";
          mountpoint = "/persist";
          options."com.sun:auto-snapshot" = "true";
        };

        home = {
          type = "zfs_fs";
          mountpoint = "/home";
          options."com.sun:auto-snapshot" = "true";
        };
      };
    };
  };
}
```

That `postCreateHook` “create blank snapshot if missing” pattern is straight from the disko ZFS example. ([GitHub][5])

### Run disko during install (destructive!)

Disko’s README shows the canonical CLI form (destroy/format/mount). ([GitHub][6])
For example (from the installer environment):

```bash
sudo nix --experimental-features "nix-command flakes" \
  run github:nix-community/disko/latest -- \
  --mode destroy,format,mount /mnt/etc/nixos/hosts/workstation/disko.nix
```

Then:

```bash
sudo nixos-install --flake /mnt/etc/nixos#workstation
```

---

## 6.5 Machine-id caveat (systemd initrd nuance)

You’ll see examples persisting `/etc/machine-id`, but **with systemd initrd** it can regenerate each boot unless you link/copy it early. ([NixOS Discourse][7])

**Practical recommendation:** if you run into machine-id churn symptoms, don’t fight it blindly — add an initrd step that ensures the persisted machine-id is present before systemd decides it’s “first boot”.

---

## Bootstrapping checklist (the stuff you’ll actually do)

1. Install with disko (or migrate manually)
2. Ensure `/persist` is a *real persistent dataset*
3. Generate an age key once:

   ```bash
   sudo mkdir -p /persist/secrets/age
   sudo age-keygen -o /persist/secrets/age/keys.txt
   sudo chmod 600 /persist/secrets/age/keys.txt
   ```
4. `sudo nixos-rebuild switch --flake .#workstation`
5. Reboot once → confirm:

   * root resets (rollback works)
   * persisted dirs survive (`/var/lib/libvirt`, `/var/lib/containers`, NM connections, etc.)

---
## Day-2 Ops Playbook

### A) Add "new state needs persistence"

1. Notice something breaks after reboot (for example, `libvirtd` networks reset).
2. Add the relevant path to `environment.persistence."/persist".directories`.
3. Run `sudo nixos-rebuild switch --flake .#<host>`.
4. Reboot once to verify it survives.

### B) Snapshot discipline

If you use `services.zfs.autoSnapshot.enable`, you get automatic snapshots. ([NixOS Wiki][3]) If you need richer retention or replication policies, move to `services.sanoid` / `services.syncoid`. ([NixOS Wiki][3])

### C) Scrub discipline

Keep `services.zfs.autoScrub.enable = true` and let it run weekly. ([NixOS Wiki][3])

### D) "Oh no" rollback patterns

* Broken NixOS generation: boot a previous system generation.
* Bad config drift: reboot (root resets) and re-apply the flake.
* Data issue: use `zfs list -t snapshot`, then `zfs rollback` on the target dataset (usually `/home` or `/persist`).

---

[1]: https://nixos.org/blog/announcements/2025/nixos-2511/ "NixOS 25.11 released | Blog"
[2]: https://discourse.nixos.org/t/nixos-rebuild-is-compiling-a-non-existent-package/75784 "Nixos-rebuild is compiling a non-existent package"
[3]: https://github.com/nix-community/impermanence "nix-community/impermanence: Modules to help you handle ..."
[4]: https://wiki.nixos.org/wiki/Impermanence "Impermanence - Official NixOS Wiki"
[5]: https://github.com/nix-community/disko/blob/master/example/zfs.nix "disko/example/zfs.nix at master · nix-community/disko · GitHub"
[6]: https://github.com/nix-community/disko "GitHub - nix-community/disko: Declarative disk partitioning and formatting using nix [maintainers=@Lassulus @Enzime @iFreilicht @Mic92 @phaer] · GitHub"
[7]: https://discourse.nixos.org/t/what-does-impermanence-add-over-built-in-functionality/27939 "What does impermanence add over built-in functionality? - Help - NixOS Discourse"

## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./07-remote-install-and-fleet-deploy.md)
