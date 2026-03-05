# Step 11 — Policy + guardrails (pre-commit + CI gates + lockfile discipline)

_Track: Advanced 12/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./10-ergonomics-and-automation.md) | [Next](./12-release-and-rollout-policy.md)_


The goal is: **make the right thing the easiest thing**, and make “oops” harder than “do it properly”.

---

## 11.1 Pre-commit, but Nix-native (git-hooks.nix)

The cleanest pattern is `cachix/git-hooks.nix`: it generates the pre-commit config from Nix, wires hooks into `nix develop`, and lets you run them in CI via `nix flake check`. ([GitHub][1])

### Add inputs

In `flake.nix`:

```nix
inputs = {
  systems.url = "github:nix-systems/default";
  git-hooks.url = "github:cachix/git-hooks.nix";
};
```

### Wire checks + devShell (copy/paste baseline)

Add something like this to `outputs` (you can fold it into your existing `mkPkgs`/`forEachSystem` style):

```nix
outputs = inputs@{ self, nixpkgs, systems, git-hooks, ... }:
let
  forEachSystem = nixpkgs.lib.genAttrs (import systems);
in
{
  checks = forEachSystem (system: {
    pre-commit-check = git-hooks.lib.${system}.run {
      src = ./.;
      hooks = {
        # Nix hygiene
        nixfmt-rfc-style.enable = true;
        statix.enable = true;
        deadnix.enable = true;
        nil.enable = true;

        # Repo hygiene
        editorconfig-checker.enable = true;
        typos.enable = true;
        check-yaml.enable = true;
        check-json.enable = true;

        # CI hygiene
        actionlint.enable = true;
        shellcheck.enable = true;

        # Optional “stop foot-guns”
        # no-commit-to-branch.enable = true;
      };
    };
  });

  # In nix develop, hooks get installed automatically.
  devShells = forEachSystem (system: {
    ops =
      let
        pkgs = nixpkgs.legacyPackages.${system};
        pc = self.checks.${system}.pre-commit-check;
      in
      pkgs.mkShell {
        shellHook = pc.shellHook;
        buildInputs = pc.enabledPackages ++ (with pkgs; [
          just
          nix-output-monitor
          nvd
        ]);
      };
  });
};
```

Hooks like `deadnix`, `nixfmt-rfc-style`, `statix`, `nil`, `actionlint`, etc. are all first-class built-ins. ([GitHub][1])

### Repo hygiene: ignore the generated config

Add this to `.gitignore` (recommended by git-hooks.nix):

```gitignore
/.pre-commit-config.yaml
```

([GitHub][1])

### Daily usage

* Auto-install hooks when you enter the repo:

  ```bash
  nix develop .#ops
  ```

  (Hooks install automatically via the shell hook.) ([GitHub][1])

* Run all hooks locally (and allow auto-fixes where relevant):

  ```bash
  nix develop .#ops -c pre-commit run -a
  ```

  ([GitHub][1])

* CI / read-only check:

  ```bash
  nix flake check
  ```

  Note: `nix flake check` runs sandboxed (no internet, read-only FS), which is why for “formatters that fix files” you usually run them via `nix develop … pre-commit` or a `nix fmt` wrapper. ([GitHub][1])

---

## 11.2 CI gates (fast, reproducible, cached)

### Baseline CI (GitHub Actions) with Determinate Nix + Magic Nix Cache

This is the “minimal, very fast feedback loop” pattern:

```yaml
name: CI
on:
  pull_request:
  push:
    branches: [ main ]

jobs:
  checks:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    steps:
      - uses: actions/checkout@v4
      - uses: DeterminateSystems/nix-installer-action@main
      - uses: DeterminateSystems/magic-nix-cache-action@main
      - run: nix flake check
```

The installer action usage is documented here, and it installs Determinate Nix by default. ([GitHub][2])

**Pinning for reproducibility:** if you want CI pinned to an exact Determinate Nix version, use `DeterminateSystems/determinate-nix-action@v3.x.y` (the nix-installer-action README explicitly calls this out). ([GitHub][2])

**Cache reality:** Magic Nix Cache is great for CI speed, but it’s a workflow-local cache, not a general-purpose shared binary cache for your whole team/fleet. ([determinate.systems][3])

### “Build the actual systems” gate (merge-to-main only)

Add a second job for merges that proves your NixOS configs still build:

```yaml
  build-systems:
    if: github.event_name == 'push'
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    steps:
      - uses: actions/checkout@v4
      - uses: DeterminateSystems/nix-installer-action@main
      - uses: DeterminateSystems/magic-nix-cache-action@main
      - run: nix build .#nixosConfigurations.workstation.config.system.build.toplevel
      - run: nix build .#nixosConfigurations.core-a.config.system.build.toplevel
      - run: nix build .#nixosConfigurations.edge-a.config.system.build.toplevel
```

That gives you: PRs are fast; main is “actually buildable”.

---

## 11.3 Lockfile discipline (avoid “random Tuesday breakage”)

**Policy that works well in practice:**

* Treat `flake.lock` like a dependency bump: **separate PR**, separate review.
* Update on a cadence:

  * `nixpkgs` stable: weekly/biweekly
  * `nixpkgs-unstable`: monthly (or only when you need a specific fix)
* “One update PR at a time” so you don’t mix breaks.

If you do use `cachix/install-nix-action`, it now uses semver releases and major tags like `v31` track the latest patch in that major line. ([GitHub][4])
(nix.dev also documents the Cachix-based CI flow if you go that direction for a true shared cache.) ([Nix.dev][5])

---

## 11.4 Branch protection / repo guardrails (low effort, high value)

**Git hosting settings (GitHub/Gitea equivalents):**

* Protect `main` (no direct pushes)
* Require CI checks (`nix flake check` + optional system builds)
* Require at least 1 review (CODEOWNERS if you want)
* Optionally require signed commits (if you already do that)

**Local guardrail (optional):**

* Enable `no-commit-to-branch` hook so `git commit` on `main` is blocked by default (git-hooks.nix provides it). ([GitHub][1])

---

[1]: https://github.com/cachix/git-hooks.nix "GitHub - cachix/git-hooks.nix: Seamless integration of https://pre-commit.com git hooks with Nix. · GitHub"
[2]: https://github.com/DeterminateSystems/nix-installer-action "GitHub - DeterminateSystems/nix-installer-action: The Github Action for the Determinate Nix Installer · GitHub"
[3]: https://determinate.systems/blog/bringing-back-magic-nix-cache-action/ "Bringing back the Magic Nix Cache Action"
[4]: https://github.com/cachix/install-nix-action/releases "Releases · cachix/install-nix-action"
[5]: https://nix.dev/guides/recipes/continuous-integration-github-actions.html "Continuous integration with GitHub Actions — nix.dev  documentation"

## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./12-release-and-rollout-policy.md)
