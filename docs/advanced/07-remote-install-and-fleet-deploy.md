# Step 7 — Remote installs + fleet deploy (Day-0 bootstrap → Day-2 ops)

_Track: Advanced 8/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./06-impermanence-and-zfs.md) | [Next](./08-binary-cache-and-ci.md)_


This is the “advanced dev” workflow that makes adding a new VM/NUC/node feel like: **add host → install over SSH → push updates safely**.

---

## 7.1 Day-0 prerequisites (what must be true)

### Target machine requirements (for unattended `nixos-anywhere`)

* Linux on **x86-64 or aarch64**
* **kexec support**
* **~1.5 GB RAM** available (excluding swap) ([Nix Community][1])

### Access requirements

* Reachable via SSH as `root` **or** as a user with passwordless sudo (recommended by nixos-anywhere quickstart) ([Nix Community][2])

---

## 7.2 Day-0 repo work: “declare the node”

For each new host, advanced setups typically add:

1. `hosts/<name>/default.nix` (host facts + enable the right suites)
2. `hosts/<name>/hardware-configuration.nix` (or generate it during install) ([Nix Community][2])
3. `hosts/<name>/disko.nix` (disk layout)
4. Add `nixosConfigurations.<name>` (you already have `mkHost` + suites)

That’s it. Everything else is reusable modules.

---

## 7.3 Day-0 install: `nixos-anywhere` (the fast lane)

### The canonical command (run from your workstation)

`nixos-anywhere` can be run directly from GitHub, no local install needed. ([Nix Community][2])

```bash
nix run github:nix-community/nixos-anywhere -- \
  --flake /path/to/your/flake#<hostName> \
  --target-host root@<ip-or-dns>
```

That exact pattern is shown in the quickstart. ([Nix Community][2])

### Optional: generate hardware config during the run

If you don’t already have `hardware-configuration.nix` checked in:

```bash
nix run github:nix-community/nixos-anywhere -- \
  --generate-hardware-config nixos-generate-config ./hardware-configuration.nix \
  --flake /path/to/flake#<hostName> \
  --target-host root@<ip-or-dns>
```

(Quickstart shows both `nixos-generate-config` and `nixos-facter` variants.) ([Nix Community][2])

---

## 7.3.1 Build locality controls (important for small/slow nodes)

### If the target is RAM/CPU constrained

Use `--build-on` to force where builds happen (auto/local/remote). ([GitHub][3])

* `--build-on local` → build on your workstation, then ship closures
* `--build-on remote` → build on the target (only if it’s beefy enough)

### Fully deterministic “prebuild then install” (store paths)

Nix.dev documents a pattern where you build the `toplevel` + `diskoScript` first, then run `nixos-anywhere --store-paths …`. ([Nix][4])

---

## 7.4 Day-2 updates: `nixos-rebuild` over SSH (simple + solid)

After install, `nixos-anywhere` is “done”; future changes are pushes. ([Nix Community][2])

### Build locally, activate remotely

```bash
sudo nixos-rebuild switch --flake .#<hostName> --target-host root@<ip-or-dns>
```

`--target-host` is explicitly supported and documented. ([ManKier][5])

### Build on a dedicated builder, activate on target

```bash
sudo nixos-rebuild switch --flake .#<hostName> \
  --build-host builder@<build-host> \
  --target-host root@<ip-or-dns>
```

Both `--build-host` and `--target-host` are first-class options. ([ManKier][5])

### Deploy as non-root (remote sudo)

```bash
nixos-rebuild switch --flake .#<hostName> \
  --target-host user@<ip-or-dns> \
  --use-remote-sudo
```

`--use-remote-sudo` is documented for this exact case. ([ManKier][5])

---

## 7.5 Fleet deploy: pick your “push tool”

Once you’re beyond 1–2 nodes, you usually want inventory + parallelism + guardrails.

## Option A: deploy-rs (push-based, multi-profile, safety rollback)

deploy-rs is built around deploying flake-defined “profiles” to nodes, and it has a built-in “magic rollback” safety mechanism that verifies the machine is still reachable post-activation and rolls back if not. ([GitHub][6])

### Minimal integration (drop into your `flake.nix`)

Add input + `deploy.nodes`:

```nix
inputs.deploy-rs.url = "github:serokell/deploy-rs";

outputs = { self, nixpkgs, deploy-rs, ... }: {
  deploy.nodes.<hostName> = {
    hostname = "<ip-or-dns>";
    profiles.system = {
      user = "root";
      path = deploy-rs.lib.x86_64-linux.activate.nixos self.nixosConfigurations.<hostName>;
    };
  };

  checks = builtins.mapAttrs (system: deployLib: deployLib.deployChecks self.deploy) deploy-rs.lib;
};
```

This is essentially the README example. ([GitHub][6])

### Day-to-day usage

Basic usage is `deploy [options] <flake>`, and you can scope to a node (`flake#node`) or a specific profile (`flake#node.profile`). ([GitHub][6])

```bash
# Run without installing:
nix run github:serokell/deploy-rs -- .#<hostName>

# Or, if you have deploy in PATH:
deploy .#<hostName>
```

The `nix run` workflow is explicitly documented. ([GitHub][6])

---

## Option B: Colmena (parallel apply, tags, exec, key staging)

Colmena is a stateless deploy tool built for parallel NixOS deployments. ([GitHub][7])
It reads a `colmena` output from your flake. ([colmena.cli.rs][8])

### Minimal flake output example

Colmena’s docs show this shape (with `deployment.targetHost/targetPort/targetUser`). ([colmena.cli.rs][8])

```nix
outputs = { nixpkgs, ... }: {
  colmena = {
    meta.nixpkgs = import nixpkgs { system = "x86_64-linux"; };

    edge-a = {
      deployment.targetHost = "192.0.2.21";
      deployment.targetUser = "root";
      # imports = [ ./hosts/edge-a ... ];
    };
  };
};
```

### Day-to-day usage

* Install/run: `nix shell nixpkgs#colmena` ([colmena.cli.rs][8])
* Deploy all: `colmena apply` ([colmena.cli.rs][8])
* Build only: `colmena build` ([colmena.cli.rs][8])
* Run commands across nodes: `colmena exec --on @tag -- <cmd…>` (node/tag selection is part of CLI) ([colmena.cli.rs][9])

Colmena also supports:

* forcing build-on-target (`--build-on-target`) ([colmena.cli.rs][9])
* key staging (`upload-keys`, `--no-keys`) ([colmena.cli.rs][9])

---

## 7.6 What advanced day-2 ops looks like (repeatable loop)

### For a single host / quick changes

* `nixos-rebuild switch --flake .#host --target-host root@host` ([Nix Community][2])

### For a small fleet where you want “don’t brick SSH” safety

* deploy-rs + magicRollback as the default guardrail ([GitHub][6])

### For a bigger fleet (or when you want “do this on 20 nodes now”)

* Colmena `apply` + tags + parallel exec ([GitHub][7])

---


[1]: https://nix-community.github.io/nixos-anywhere/ "System Requirements - nixos-anywhere - install NixOS everywhere"
[2]: https://nix-community.github.io/nixos-anywhere/quickstart.html "Quickstart - nixos-anywhere - install NixOS everywhere"
[3]: https://github.com/nix-community/nixos-anywhere/blob/main/docs/reference.md "nixos-anywhere/docs/reference.md at main · nix-community/nixos-anywhere · GitHub"
[4]: https://nix.dev/tutorials/nixos/provisioning-remote-machines.html "Provisioning remote machines via SSH — nix.dev  documentation"
[5]: https://www.mankier.com/8/nixos-rebuild "nixos-rebuild: reconfigure a NixOS machine | Man Page | System Administration | NixOS | ManKier"
[6]: https://github.com/serokell/deploy-rs "GitHub - serokell/deploy-rs: A simple multi-profile Nix-flake deploy tool. · GitHub"
[7]: https://github.com/zhaofengli/colmena "GitHub - zhaofengli/colmena: A simple, stateless NixOS deployment tool · GitHub"
[8]: https://colmena.cli.rs/0.3/tutorial/flakes.html "Usage with Flakes - Colmena 0.3"
[9]: https://colmena.cli.rs/0.3/reference/cli.html "Command Line Options - Colmena 0.3"

## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./08-binary-cache-and-ci.md)
