# Primer 04: Home Manager Basics

_Track: Primer 4/4 | [Repository Index](../../README.md) | [Advanced Track](../advanced/00-workstation-setup.md) | [Previous](./03-basic-nixos-ops.md)_


Here’s the Home Manager deep dive in the way “advanced NixOS workstation” folks actually use it: what it is, where it fits, how it works, and the day-to-day ops patterns that keep it boring.

* * *

## What Home Manager is

**Home Manager (HM)** is a Nix-based module system for **user-scoped** state: packages in your *user profile* and files under your *home directory* (dotfiles, config directories, user services). ([nixos.wiki](https://nixos.wiki/wiki/Home_Manager "Home Manager - NixOS Wiki"))

HM is explicitly designed to be used in three primary ways:

1.  standalone `home-manager` tool
2.  as a NixOS module (runs with `nixos-rebuild`)
3.  as a nix-darwin module ([GitHub](https://github.com/nix-community/home-manager "GitHub - nix-community/home-manager: Manage a user environment using Nix  [maintainer=@khaneliman, @rycee] · GitHub"))

* * *

## Where it fits vs NixOS modules

A reliable mental split:

- **NixOS modules**: system-wide packages/services/config (`/etc`, systemd system units, networking, filesystems, kernel, container runtime).
- **Home Manager**: per-user tools + config (`~/.config`, `~/.ssh`, shell config, editor config, user services).

This is the common recommendation because it improves portability and reduces “stuff running as root” on the workstation. ([nixos-and-flakes.thiscute.world](https://nixos-and-flakes.thiscute.world/nixos-with-flakes/start-using-home-manager "Getting Started with Home Manager | NixOS & Flakes Book"))

* * *

## Two operational styles (and when you pick which)

### 1) Home Manager as a NixOS module (most reproducible)

You import `home-manager.nixosModules.home-manager` and set `home-manager.users.<name> = …`. The HM config is then rebuilt automatically whenever you run `nixos-rebuild switch`. ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

Key options most people enable in this mode:

- `home-manager.useGlobalPkgs = true;`  
    Uses the *system’s* `pkgs` instead of a separate HM pkgs evaluation (faster + consistent). ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))
- `home-manager.useUserPackages = true;`  
    Installs HM packages in a way that plays nicer with system builds (notably `nixos-rebuild build-vm`), instead of relying purely on `$HOME/.nix-profile`. ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

**Pros**

- One command applies system + home
- Generational rollback lines up with system changes
- Great for “rebuild from scratch” reproducibility

**Cons**

- Frequent HM tweaking can create lots of system generations (some folks dislike the churn)

### 2) Home Manager standalone (fast iteration, no root)

You run `home-manager switch` after editing your HM config. ([nixos.wiki](https://nixos.wiki/wiki/Home_Manager "Home Manager - NixOS Wiki"))

**Pros**

- Iterate on shell/editor configs without touching system generations
- No root required
- Nice when you’re “tuning your dotfiles daily”

**Cons**

- Home + system rollbacks are separate concerns (you must manage both)

* * *

## How HM actually applies changes (activation + generations)

### Activation

- `home-manager switch` **builds** a generation and **activates** it. ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))
- `home-manager build` just builds and leaves a `result` directory with an activation script (good when you “aren’t feeling lucky”). ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

### Generations and rollback

HM keeps generations similarly to NixOS. The manual shows listing generations via:

- `home-manager generations` ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

Historically you could rollback by running the `activate` script inside the chosen generation path. ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))  
Newer HM also has an explicit `home-manager switch --rollback` option mentioned in release notes. ([Nix Community](https://nix-community.github.io/home-manager/release-notes.xhtml "Appendix D. Release Notes"))

**Big operational point:**

- If HM is a NixOS module, rollbacks are typically “system generation rollbacks.”
- If HM is standalone, you can rollback HM without touching system.

* * *

## Configuration model: the 4 primitives you’ll use constantly

### 1) `home.packages`

Declaratively installs packages into the user environment (HM’s “declarative nix-env”). ([nixos.wiki](https://nixos.wiki/wiki/Home_Manager "Home Manager - NixOS Wiki"))

### 2) `programs.<name>` modules

Most of the time you should prefer these when available:

- they install the package
- and generate config correctly

The manual explicitly calls out the convention: option names usually start with `programs.<package name>`. ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

### 3) `services.<name>` modules (user services)

HM can manage user-scoped services (e.g., `services.gpg-agent.enable = true;`). ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

### 4) Dotfiles (`home.file`, `xdg.configFile`)

For programs without a module (or for your own configs), HM can create symlinks like:

- `xdg.configFile."i3blocks/config".source = …`
- `home.file.".gdbinit".text = …` ([nixos.wiki](https://nixos.wiki/wiki/Home_Manager "Home Manager - NixOS Wiki"))

* * *

## The most common foot-guns (and the ops fixes)

### 1) Shell env vars not loading

HM needs your shell to source `~/.nix-profile/etc/profile.d/hm-session-vars.sh`. The easiest way is to let HM manage your shell (`programs.zsh.enable = true;` etc.). ([nixos.wiki](https://nixos.wiki/wiki/Home_Manager "Home Manager - NixOS Wiki"))

### 2) “Existing file is in the way” activation failures

HM protects you by **refusing** to overwrite unknown files, aborting activation on collisions. ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

Ops pattern:

- either move the file once and let HM own it
- or set a backup extension so HM moves it aside automatically (commonly `home-manager.backupFileExtension = "backup";`). ([NixOS Discourse](https://discourse.nixos.org/t/nixos-rebuild-fails-on-backup-up-config-file-by-home-manager/45992 "NixOS rebuild fails on backup up config file by home- ..."))

### 3) `home.stateVersion` confusion

`home.stateVersion` is a compatibility pin: you generally set it once and don’t bump it casually; it prevents unexpected behavior changes across HM releases. ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

### 4) Ephemeral home / tmpfs interactions

If your home is ephemeral (or parts of it are), you can hit issues where the `.nix-profile` symlink isn’t present after reboot; the wiki calls out workarounds for “home on tmpfs” scenarios. ([nixos.wiki](https://nixos.wiki/wiki/Home_Manager "Home Manager - NixOS Wiki"))

* * *

## “Advanced dev” Home Manager repo patterns

Given your flake layout, the cleanest HM structure is usually:

- `home/common/` — shell, git, core UX defaults
- `home/users/<user>/` — your personal defaults
- `home/hosts/<hostname>.nix` — host-specific deltas (GUI-only bits, special paths, GPU utils, etc.)

Then wire it through:

- `home-manager.users.${username}.imports = [ ../home/common ../home/users/${username} ../home/hosts/${hostname}.nix ];`

…and pass extra args via `home-manager.extraSpecialArgs` (you’re already doing this).

* * *

## Day-to-day ops patterns (cheatsheet)

### When HM is a NixOS module (recommended for “infra reproducibility”)

- Change HM config → apply with system:

```bash
sudo nixos-rebuild switch --flake .#workstation
```

### When HM is standalone (recommended for “rapid dotfile iteration”)

- Apply:

```bash
home-manager switch --flake .#<user>@workstation
```

- Safer preview:

```bash
home-manager build --flake .#<user>@workstation
```

- Roll back:

```bash
home-manager switch --rollback
```

(Or use `home-manager generations` + activate a specific generation if you want precise control.) ([home-manager.dev](https://home-manager.dev/manual/23.05/index.html "Home Manager Manual"))

### Decision rule for “where does this tool/config live?”

- **Needs root / is a daemon / affects networking/filesystems/kernel** → NixOS
- **Per-user UX / shell/editor / CLI tools / dotfiles / user services** → Home Manager
- **Project toolchains / versioned deps** → `devShell` + `direnv`

* * *


## Related Docs
- [Repository Index](../../README.md)
- [Primer Track Start](./01-debian-source-export.md)
- [Advanced Track Start](../advanced/00-workstation-setup.md)
