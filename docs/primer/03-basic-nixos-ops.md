# Primer 03: Basic NixOS Ops

_Track: Primer 3/4 | [Repository Index](../../README.md) | [Advanced Track](../advanced/00-workstation-setup.md) | [Previous](./02-build-host-bootstrap.md) | [Next](./04-home-manager-basics.md)_


On NixOS you *can* “just install a package”, but the day-to-day best practice is: **make changes in your config repo, then rebuild**. That keeps the machine reproducible and rollback-able.

## Add packages (persistent)

### System-wide packages (everyone on the box)

1. Edit your host config (flake repo), usually in:

* `nixos/hosts/<host>/configuration.nix`

2. Add to `environment.systemPackages`:

```nix
environment.systemPackages = with pkgs; [
  ripgrep
  jq
  git
];
```

3. Apply:

```bash
sudo nixos-rebuild switch --flake .#<host>
```

Tip: use a safer activation first:

```bash
sudo nixos-rebuild test --flake .#<host>
```

(Activates now, but doesn’t make it your default boot entry.)

### User-only packages (preferred for “workstation apps”)

If you use **Home Manager** (recommended for dotfiles + per-user tools), you add:

```nix
home.packages = with pkgs; [
  neovim
  direnv
  fd
];
```

…and apply via either:

* `home-manager switch --flake .#<user>@<host>` (if you run HM standalone), or
* `sudo nixos-rebuild switch --flake .#<host>` (if HM is integrated as a NixOS module)

## Add packages (temporary / “try it once”)

This is the NixOS equivalent of “apt install, play, remove later” — but without polluting system state:

```bash
nix shell nixpkgs#ripgrep nixpkgs#jq
```

Or run a one-off:

```bash
nix run nixpkgs#htop
```

Great for testing tools during migration.

## Find package names

```bash
nix search nixpkgs ripgrep
nix search nixpkgs virt-manager
```

## Update packages day-to-day (flake workflow)

### Routine update (pinned world moves forward)

From your config repo:

```bash
nix flake update
sudo nixos-rebuild test --flake .#<host>
sudo nixos-rebuild switch --flake .#<host>
```

If you changed kernel/drivers/QEMU, reboot when convenient.

### Conservative update (only nixpkgs input)

```bash
nix flake lock --update-input nixpkgs
sudo nixos-rebuild test --flake .#<host>
```

### Rollback if you broke something

* Immediately:

```bash
sudo nixos-rebuild switch --rollback
```

* Or pick an older generation in the boot menu.

## Keep disk usage sane (generations build up)

After you’re confident in a few generations:

```bash
sudo nix-collect-garbage -d
```

(Do this less aggressively on a VFIO workstation until you’ve proven you don’t need to boot back several versions.)

## Power move for your setup: mostly stable, selectively newer

If you want “stable base, but a few packages newer”, add a second nixpkgs input (unstable) and pull *only* specific packages from it. This is cleaner than running the whole OS on unstable.


## Related Docs
- [Repository Index](../../README.md)
- [Primer Track Start](./01-debian-source-export.md)
- [Advanced Track Start](../advanced/00-workstation-setup.md)
- [Next Primer Doc](./04-home-manager-basics.md)
