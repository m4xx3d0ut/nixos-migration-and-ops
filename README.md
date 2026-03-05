# NixOS Migration and Ops Documentation

This repository is organized into two tracks:
- **Primer track (`A.*` equivalent):** migration and foundational operations.
- **Advanced track (`0-12` equivalent):** deeper implementation patterns for multi-host NixOS operations.

## Start Here: Primer Path
1. [Primer 01: Debian Source Export](docs/primer/01-debian-source-export.md)
2. [Primer 02: Build Host Bootstrap](docs/primer/02-build-host-bootstrap.md)
3. [Primer 03: Basic NixOS Ops](docs/primer/03-basic-nixos-ops.md)
4. [Primer 04: Home Manager Basics](docs/primer/04-home-manager-basics.md)

## Advanced Path
1. [Step 00: Workstation Setup](docs/advanced/00-workstation-setup.md)
2. [Step 01: Advanced Dev Ops](docs/advanced/01-advanced-dev-ops.md)
3. [Step 02: Multi-host Flake Layout](docs/advanced/02-multi-host-flake-layout.md)
4. [Step 03: GPU Workstation](docs/advanced/03-gpu-workstation.md)
5. [Step 04: K8s Lab Host](docs/advanced/04-k8s-lab-host.md)
6. [Step 05: Security and OffSec Lab](docs/advanced/05-security-offsec-lab.md)
7. [Step 06: Impermanence and ZFS](docs/advanced/06-impermanence-and-zfs.md)
8. [Step 07: Remote Install and Fleet Deploy](docs/advanced/07-remote-install-and-fleet-deploy.md)
9. [Step 08: Binary Cache and CI](docs/advanced/08-binary-cache-and-ci.md)
10. [Step 09: Golden Path Blueprint](docs/advanced/09-golden-path-blueprint.md)
11. [Step 10: Ergonomics and Automation](docs/advanced/10-ergonomics-and-automation.md)
12. [Step 11: Policy and Guard Rails](docs/advanced/11-policy-and-guard-rails.md)
13. [Step 12: Release and Rollout Policy](docs/advanced/12-release-and-rollout-policy.md)

## Quick Links by Task
- Migration export and evidence capture: [Primer 01](docs/primer/01-debian-source-export.md)
- Repo bootstrap on build host: [Primer 02](docs/primer/02-build-host-bootstrap.md)
- Day-to-day package/update/rollback ops: [Primer 03](docs/primer/03-basic-nixos-ops.md)
- Home Manager operating model: [Primer 04](docs/primer/04-home-manager-basics.md)
- Sanitized runnable config example: [examples/nixos](examples/nixos/README.md)
- Sanitization approach and guardrails: [sanitized-example-config](docs/sanitized-example-config.md)
- Remote provisioning and deploy tooling: [Step 07](docs/advanced/07-remote-install-and-fleet-deploy.md)
- Builder/cache/CI acceleration: [Step 08](docs/advanced/08-binary-cache-and-ci.md)
- Promotion and rollout contracts: [Step 12](docs/advanced/12-release-and-rollout-policy.md)

## Navigation Notes
- Canonical docs live in `docs/primer/` and `docs/advanced/`.
- Each canonical doc includes top navigation (index, previous, next) and related links.
