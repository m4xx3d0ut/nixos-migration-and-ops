# Sanitized NixOS Example

This directory contains a runnable, sanitized NixOS example derived from a real migration workflow.

## Scope

- Multi-module host config with strong parameterization (`example.*` options).
- Optional and disabled-by-default high-risk modules:
  - VFIO/GPU passthrough
  - autossh reverse tunnel template
- Live migration workflows:
  - minimal installer ISO output
  - raw-efi image output

## Build Targets

```bash
nix flake show ./examples/nixos
nix build ./examples/nixos#nixosConfigurations.example-workstation.config.system.build.toplevel
nix build ./examples/nixos#example-iso
nix build ./examples/nixos#example-raw-efi
```

## Opinionated Choices

Opinionated desktop/dev package choices are isolated in:

- `modules/profiles/workstation/opinionated.nix`

Enable only if you want that exact workflow:

```nix
example.opinionated.enable = true;
```

## Required Local Additions (Private)

Do not commit private host assets. Use private overlays or local paths for:

- custom GNOME extensions
- Remmina profiles
- VM XML and USB passthrough definitions
- SSH keys and tunnel destinations

See `assets/stubs/README.md` for placeholder structure.
