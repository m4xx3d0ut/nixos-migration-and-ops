# Step 00: Workstation Setup

_Track: Advanced 1/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Next](./01-advanced-dev-ops.md)_


Setting up a **NixOS personal lab / dev workstation** is less about “install everything” and more about:

* Defining **reproducible layers**
* Separating **system concerns vs user concerns**
* Keeping tooling **isolated but ergonomic**
* Making rollbacks cheap and safe

Below is a structured breakdown of common patterns that work well for a serious lab/dev box.

---

## 1️⃣ Architectural Pattern: Layered NixOS Workstation

A clean mental model looks like this:

```
┌─────────────────────────────┐
│ Hardware + Boot (flake)     │
├─────────────────────────────┤
│ Base OS + Services          │
│  - networking               │
│  - openssh                  │
│  - firewall                 │
│  - containers               │
├─────────────────────────────┤
│ System Tooling              │
│  - git, vim, curl           │
│  - tmux, htop, ripgrep      │
├─────────────────────────────┤
│ User Environment (HomeMgr)  │
│  - shell config             │
│  - dev toolchains           │
│  - language environments    │
├─────────────────────────────┤
│ Project Environments        │
│  - devShells                │
│  - direnv + flakes          │
└─────────────────────────────┘
```

This keeps your base system clean while allowing deep experimentation.

---

## 2️⃣ Use Flakes + Home Manager (Almost Always)

For a lab workstation, the most common pattern is:

* **Flakes enabled**
* System config in `flake.nix`
* User config via **Home Manager**
* `devShells` per project
* `direnv` for auto-loading shells

This gives you:

* Reproducible system
* Reproducible user environment
* Reproducible project toolchains
* Zero dependency drift

---

## 3️⃣ Core CLI Tooling (Baseline Lab Kit)

These are common “always installed” tools in a serious dev box:

## Shell & Navigation

* `zsh` or `fish`
* `starship`
* `direnv`
* `fzf`
* `ripgrep`
* `fd`
* `bat`
* `eza`
* `htop` or `btop`
* `tree`
* `jq`
* `yq`
* `tmux`

## Networking & Debug

* `curl`
* `wget`
* `httpie`
* `nmap`
* `tcpdump`
* `mtr`
* `bind`
* `openssl`
* `netcat`
* `socat`
* `iperf3`

## Git & SCM

* `git`
* `git-lfs`
* `gh`
* `delta`
* `pre-commit`

## Containers

* `podman` (very common in NixOS)
* or `docker`
* `buildah`
* `skopeo`
* `dive`
* `lazydocker`

If you’re building cloud / infra systems, this is table stakes.

---

## 4️⃣ Language Toolchains Strategy

There are two common approaches:

## Option A: Install Globally

You install:

* `python3`
* `nodejs`
* `go`
* `rust`
* `cargo`
* `gcc`
* `cmake`
* `llvm`

Good for:

* General tinkering
* System scripts
* Ad-hoc usage

---

## Option B (Cleaner): Keep Toolchains in devShells

Preferred for advanced users.

Example pattern:

* System only includes minimal runtime tools
* Each project defines its own:

  * Python version
  * Node version
  * Rust version
  * CUDA toolchain
  * etc.

You enter project → environment loads automatically.

This prevents version conflicts entirely.

---

## 5️⃣ Virtualization & Lab Infrastructure

A dev workstation often doubles as a lab host.

Common setup:

### Enable:

* `libvirtd`
* `virt-manager`
* `qemu`
* `OVMF`
* `bridge networking`

Or:

* `microvm.nix`
* `k3s`
* `kind`
* `podman machine`

For Kubernetes labs:

* `kubectl`
* `k9s`
* `helm`
* `flux`
* `terraform`
* `ansible`

---

## 6️⃣ GPU Workstation Pattern (If Applicable)

If using NVIDIA:

Enable:

```
hardware.nvidia.enable = true;
```

Then install:

* `cudaPackages.cudatoolkit`
* `nvtop`
* `nvidia-container-toolkit`

For ML lab:

* Python in devShell with

  * `torch`
  * `vllm`
  * etc.

Keep GPU libs out of global system when possible.

---

## 7️⃣ Secrets & SSH Patterns

Very common pattern:

* SSH keys managed via `home-manager`
* `gpg` agent enabled
* `age` or `sops-nix`
* Yubikey support

Enable:

```
programs.gnupg.agent.enable = true;
```

---

## 8️⃣ Editor Strategy

Three common patterns:

### 1. VSCode via nixpkgs

### 2. Neovim via home-manager

### 3. Both

Neovim pattern (popular):

* Managed via Home Manager
* Plugins declared in nix
* Reproducible editor

---

## 9️⃣ Observability & Performance Tools

Lab machines benefit from:

* `perf`
* `strace`
* `ltrace`
* `iotop`
* `sysstat`
* `powertop`
* `glances`

For kernel debugging:

* `bcc`
* `bpftrace`

---

## 🔟 Caching & Build Acceleration

For heavy dev work:

* Use `cachix`
* Enable distributed builds
* Consider remote builders
* Or local nix-serve cache

This massively improves iteration speed.

---

## 1️⃣1️⃣ Common Patterns for Structure

### Pattern A – Single flake repo

```
nixos/
 ├── flake.nix
 ├── hosts/
 │    ├── workstation.nix
 │    └── laptop.nix
 ├── modules/
 └── home/
```

### Pattern B – Split System & Home

Separate repos for:

* System
* Home Manager
* Dotfiles

Pattern A is more reproducible.

---

## 1️⃣2️⃣ Day-to-Day Workflow on NixOS

You don’t:

```
apt install ...
```

You:

1. Edit `flake.nix`
2. Run:

   ```
   sudo nixos-rebuild switch --flake .
   ```
3. Rollback instantly if needed

For projects:

```
direnv allow
```

Environment loads automatically.

---

## 1️⃣3️⃣ Optional Advanced Patterns

If you want a serious lab box:

* Impermanence module (stateless root)
* ZFS snapshots
* LUKS full disk encryption
* Secure Boot
* Trusted Boot
* TPM2 integration
* Reproducible bootloader config

---

## 1️⃣4️⃣ What Most Advanced Devs Actually Do

A practical mature setup often looks like:

* Flakes
* Home Manager
* direnv
* devShells per project
* Podman instead of Docker
* KVM enabled
* SSH + GPG agent
* Cachix
* Minimal global toolchains

And everything is versioned in Git.

---

## 🚀 If You Want a Clean “General Lab” Starter Kit

You’d likely want:

### System Layer

* Networking
* SSH
* Firewall
* Podman
* Libvirt
* GPU (if needed)

### Global CLI Layer

* Core shell tools
* Git
* Networking tools
* Observability tools

### User Layer

* Shell config
* Editor
* Language LSPs
* Cloud CLIs

### Project Layer

* devShells
* direnv
* flakes

---


## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./01-advanced-dev-ops.md)
