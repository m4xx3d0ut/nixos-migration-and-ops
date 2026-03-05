# Repository Guidelines

## Project Structure & Module Organization
This repository is documentation-first. Canonical docs live under:
- `docs/primer/` for migration and foundational ops (A-series equivalent)
- `docs/advanced/` for the deeper 0-12 implementation path
- `examples/nixos/` for a sanitized runnable NixOS example derived from the docs

Keep substantive edits in canonical `docs/` files. Follow the numeric slug pattern used in each track (for example `docs/advanced/07-remote-install-and-fleet-deploy.md`).

## Build, Test, and Development Commands
There is no build artifact in this repo yet; contributions are primarily docs changes.

Use these checks locally:
- `rg --files docs` to confirm file placement and naming.
- `rg -n "TODO|TBD|FIXME" docs/**/*.md` to catch unfinished edits.
- `markdownlint docs/**/*.md README.md` for Markdown linting (if installed).
- `nix flake show ./examples/nixos` to validate example flake shape.
- `nix run nixpkgs#gitleaks -- detect --source examples/nixos --no-git` for leak scanning.

When editing command examples, prefer commands already used across the guides (for example `nix flake check` and `sudo nixos-rebuild switch --flake .#<host>`).

## Coding Style & Naming Conventions
Write concise, operator-focused instructions. Use ATX headings (`#`, `##`), short paragraphs, and actionable lists. Include runnable examples in fenced code blocks with language tags (for example `bash`).

Do not rename canonical files casually; keep ordering stable for consistent Git browsing.

## Testing Guidelines
Validate command snippets before committing. Keep hostnames, flake targets, and tool names consistent across files (`deploy-rs`, `colmena`, `home-manager`, `nixos-anywhere`).

For new workflows, include both the normal path and rollback/safety path so readers can recover from failures.

## Commit & Pull Request Guidelines
This repository currently has no commit history. Adopt Conventional Commits from the first contribution (example: `docs(step-8): clarify cache trust model`).

PRs should include:
1. What changed and why.
2. Which step files were updated.
3. Which commands/snippets were validated locally.
4. Any intentionally deferred follow-up work.

## Security & Configuration Tips
Never commit secrets, private keys, tokens, or real credentials. Use placeholders such as `<host>`, `<user>`, and `<ip-or-dns>` in examples.
