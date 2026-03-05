# NixOS Dev Workstation — Ops Guide

_Track: Advanced 2/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./00-workstation-setup.md) | [Next](./02-multi-host-flake-layout.md)_


## “What Most Advanced Devs Actually Do” (Day-to-Day Patterns)

This guide assumes:

* Flakes enabled
* System config in Git
* Home Manager integrated
* `direnv` + `devShells`
* Containers (Podman or Docker)
* Virtualization (optional but common)
* Cachix or remote builders (recommended)

The goal: **reproducible, low-friction, rollback-safe development.**

---

## 1️⃣ System Architecture Pattern (The Mental Model)

Advanced users treat their workstation like a **mini production node**.

```
Git Repo (flake)
 ├── hosts/workstation.nix
 ├── modules/
 ├── home/
 └── flake.nix
```

You version:

* System packages
* Kernel tweaks
* Services
* User dotfiles
* Editors
* Shell config
* Toolchains (via devShells)

No manual drift.

---

## 2️⃣ First Principles

Advanced NixOS users generally follow these rules:

1. **Never mutate the system ad-hoc**
2. Everything declarative lives in Git
3. Global installs are minimal
4. Language toolchains live in devShells
5. Project isolation > global convenience
6. Rollbacks are normal, not emergencies
7. Containers are disposable

---

## 3️⃣ Day-to-Day System Management

## Updating the System

```bash
nix flake update
sudo nixos-rebuild switch --flake .
```

If something breaks:

```bash
sudo nixos-rebuild --rollback
```

Or reboot → choose previous generation.

---

## Adding a Global Tool

1. Add to `environment.systemPackages`
2. Rebuild

Never:

```bash
nix profile install ...
```

(Unless intentionally ephemeral.)

---

## 4️⃣ Global vs Project Tooling Strategy

## What Lives Globally

* Git
* Shell tooling
* Networking tools
* Debug utilities
* Container runtime
* Kubernetes CLI
* Cloud CLIs
* Editors
* direnv

## What Does NOT Live Globally

* Specific Python versions
* Node versions
* Rust toolchains
* CUDA stacks
* ML frameworks
* Experimental compilers

Those go in devShells.

---

## 5️⃣ The devShell Pattern (Core Workflow)

Each project contains:

```nix
{
  devShells.default = pkgs.mkShell {
    buildInputs = [
      pkgs.python311
      pkgs.poetry
      pkgs.nodejs_20
      pkgs.rustc
    ];
  };
}
```

Then:

```bash
direnv allow
```

Environment loads automatically when you enter the directory.

No venv drift.
No nvm hacks.
No pyenv chaos.

---

## 6️⃣ Git as the Source of Truth

Everything lives in Git:

* `flake.lock`
* System modules
* Home config
* Editor config
* Shell config

Common pattern:

```bash
git add .
git commit -m "add bpftrace tooling"
```

Rebuild.

Your workstation is versioned infrastructure.

---

## 7️⃣ Editor Pattern (Neovim / VSCode)

Advanced users often:

* Install editor declaratively
* Install plugins declaratively
* Pin LSP versions via nixpkgs
* Avoid plugin managers that self-update outside nix

Result:
Editor state is reproducible.

---

## 8️⃣ Containers & Lab Workflow

Common patterns:

## Podman-first

* Rootless containers
* OCI builds via `buildah`
* `podman-compose` or pure CLI

## Ephemeral test clusters

* `kind`
* `k3s`
* microVMs
* libvirt VMs

Never treat containers as long-lived pets.

---

## 9️⃣ Virtualization Pattern

Enable KVM/libvirt declaratively:

```nix
virtualisation.libvirtd.enable = true;
```

Use:

* virt-manager
* bridged networking
* isolated test networks

Advanced users treat VMs as disposable lab nodes.

---

## 🔟 Performance & Debug Culture

When something is slow, they check:

* `htop`
* `btop`
* `iotop`
* `perf`
* `strace`
* `bpftrace`
* `tcpdump`

They don’t guess.

---

## 1️⃣1️⃣ Caching & Build Speed

Heavy users:

* Enable Cachix
* Use remote builders
* Or run local nix-serve cache

This keeps rebuild times manageable.

---

## 1️⃣2️⃣ Secrets Management

Common patterns:

* SSH keys via Home Manager
* GPG agent enabled
* age + sops-nix for encrypted secrets
* No plaintext secrets in repo

---

## 1️⃣3️⃣ Failure & Recovery Model

Advanced users assume:

* Breakage will happen
* Rollbacks are routine
* Kernel upgrades can regress drivers
* Pinning nixpkgs revisions is normal

They keep:

```bash
nix flake lock --update-input nixpkgs
```

Deliberate updates.

---

## 1️⃣4️⃣ Daily Workflow Example

Morning:

```bash
git pull
nix flake update
sudo nixos-rebuild switch --flake .
```

Enter project:

```bash
cd project-x
direnv allow
```

Run:

```bash
podman compose up
```

Test.

If experimenting:

* Create new branch
* Modify flake
* Rebuild
* Rollback if needed

---

## 1️⃣5️⃣ What They Avoid

* Mixing global toolchains with project ones
* Using nix profile installs long term
* Installing things outside declarative config
* Treating their workstation as mutable

---

## 1️⃣6️⃣ Advanced Optional Patterns

Serious lab builders often add:

* ZFS snapshots
* Impermanence module
* TPM2 integration
* Secure Boot
* Remote builders
* Cross-compilation toolchains
* Distributed Nix builds

---

## 1️⃣7️⃣ The Meta Pattern

The biggest shift vs Debian:

You don’t maintain a machine.

You maintain a **declarative spec for a machine**.

Your workstation becomes:

* Reproducible
* Replaceable
* Shareable
* Auditable

---


## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./02-multi-host-flake-layout.md)
