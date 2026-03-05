# Sanitized NixOS Example Config

This repository now includes a runnable sanitized example under `examples/nixos`.

## Design Goals

- Derive from real migration and operations patterns.
- Remove user/host-specific and environment-specific data.
- Keep advanced workflows available, but opt-in for risky/customized features.

## What Was Removed or Replaced

- Host-specific autossh tunnel service:
  - replaced with `modules/profiles/network/autossh-tunnel-template.nix` (disabled by default)
- Real GPU VM/domain implementation:
  - replaced with `modules/profiles/virtualization/gpu-vm-generic.nix` (disabled by default)
- Host-local assets (Remmina profiles, custom extension payloads, VM XML):
  - replaced with documented stubs in `examples/nixos/assets/stubs/`

## Parameterization Model

Central options live in:

- `examples/nixos/modules/options/example-options.nix`

Key option namespaces:

- `example.identity.*`
- `example.nix.*`
- `example.virtualization.vfio.*`
- `example.virtualization.gpuVm.*`
- `example.tunnels.autossh.*`
- `example.liveUsb.*`
- `example.opinionated.*`

## Opinionated Profile

Opinionated packages/plugins are intentionally isolated in:

- `examples/nixos/modules/profiles/workstation/opinionated.nix`

This profile is optional and disabled by default.

## Live USB Workflow

The example flake exposes both outputs:

- `nixosConfigurations.example-iso`
- `nixosConfigurations.example-raw-efi`

Live USB persistence settings are in:

- `modules/profiles/live-usb/persistence.nix`
- `modules/profiles/live-usb/nix-settings.nix`

## Public Sanitization Guardrails

Use these checks before push:

```bash
nix run nixpkgs#gitleaks -- detect --source examples/nixos --no-git
rg -n "BEGIN [A-Z ]*PRIVATE KEY|ssh-rsa AAAA|AKIA[0-9A-Z]{16}|gh[pousr]_[0-9A-Za-z]{30,}|xox[baprs]-[0-9A-Za-z-]+" examples/nixos docs --glob '!docs/sanitized-example-config.md'
nix flake show ./examples/nixos
nix build ./examples/nixos#example-iso
nix build ./examples/nixos#example-raw-efi
```

A CI workflow is included at `.github/workflows/sanitize-examples.yml` to enforce this automatically.
