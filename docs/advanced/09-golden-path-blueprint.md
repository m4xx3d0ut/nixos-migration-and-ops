# Step 9 — Golden path blueprint (install → cache/build → deploy → rollback)

_Track: Advanced 10/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./08-binary-cache-and-ci.md) | [Next](./10-ergonomics-and-automation.md)_


End-state loop:

```text
Git commit
  ├─ CI/build-host builds NixOS closures (systems / images)
  ├─ Push closures to binary cache (Attic or hosted)
  └─ deploy-rs activates on nodes (nodes mostly substitute, not compile)
        ↳ magicRollback protects connectivity
```

This gives you “add a node” + “update a fleet” with **repeatable, low-drama ops**.

---

## 9.1 Pin to a supported channel (baseline hygiene)

NixOS **25.11 “Xantusia”** is the current stable line, with security updates through **2026-06-30**; 25.05 is deprecated/EOL. ([NixOS][1])

Keep your `flake.lock` pinned; update deliberately.

---

## 9.2 Pick canonical tools (the golden path defaults)

* **Disk + install**: `disko` + `nixos-anywhere`
  `nixos-anywhere` runs directly from GitHub, installs over SSH, and expects a flake + disk config + root (or passwordless sudo). ([GitHub][2])
* **Deploy**: `deploy-rs`
  You define `deploy.nodes.*.profiles.system.path = deploy-rs.lib.<system>.activate.nixos …` and you get **magicRollback** (it checks connectivity after activation and rolls back if not confirmed). ([GitHub][3])
* **Cache**: Attic (self-host) for lab realism
  Attic has a NixOS deployment module and a straightforward CLI (`login`, `use`, `push`, `watch-store`). ([Attic][4])
  (If you prefer “boring SaaS”, swap cache to Cachix later—the rest of the blueprint stays the same.)
* **Build locality**: distributed builds to a dedicated builder (or CI), and nodes **substitute** from cache.

---

## 9.3 Define inventory once (reuse for nixosConfigurations + deploy)

Create a single inventory file and drive both the NixOS build graph and deploy graph from it.

### `lib/inventory.nix`

```nix
{
  workstation = {
    system = "x86_64-linux";
    sshHost = "workstation.example.net";
  };

  builder = {
    system = "x86_64-linux";
    sshHost = "builder.example.net";
  };

  core-a = {
    system = "x86_64-linux";
    sshHost = "192.0.2.10";
  };

  edge-a = {
    system = "x86_64-linux";
    sshHost = "192.0.2.21";
  };
}
```

### `flake.nix` (outputs excerpt)

```nix
{
  inputs.deploy-rs.url = "github:serokell/deploy-rs";

  outputs = inputs@{ self, nixpkgs, deploy-rs, ... }:
  let
    inv = import ./lib/inventory.nix;

    mk = name: h:
      # your mkHost from earlier steps
      self.lib.mkHost {
        system = h.system;
        hostname = name;
        username = "<user>";
        suites = self.lib.suitesFor name; # your suites selector
      };
  in
  {
    nixosConfigurations =
      nixpkgs.lib.mapAttrs mk inv;

    deploy.nodes =
      nixpkgs.lib.mapAttrs (name: h: {
        hostname = h.sshHost;
        profiles.system = {
          user = "root";
          path = deploy-rs.lib.${h.system}.activate.nixos self.nixosConfigurations.${name};
        };
      }) inv;

    checks =
      builtins.mapAttrs (system: deployLib: deployLib.deployChecks self.deploy) deploy-rs.lib;
  };
}
```

That `deploy-rs.lib.<system>.activate.nixos …` + `deployChecks` wiring is exactly the recommended pattern. ([GitHub][3])

---

## 9.4 Builder + Cache host (Attic + remote builder)

## 9.4.1 Attic server (NixOS module)

Attic’s NixOS guide shows the shape:

* set `services.atticd.enable = true`
* point `environmentFile` at an env file containing `ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=...`
* configure `settings.listen = "[::]:8080"`
* put it behind a reverse proxy (HTTPS recommended) ([Attic][4])

Example module fragment for your `builder` host:

```nix
{
  services.atticd = {
    enable = true;
    environmentFile = "/persist/secrets/attic/atticd.env";
    settings = {
      listen = "[::]:8080";
      jwt = { };
    };
  };

  networking.firewall.allowedTCPPorts = [ 8080 ];
}
```

**Generating the RS256 secret** (Attic doc):

```bash
nix run nixpkgs#openssl -- genrsa -traditional 4096 | base64 -w0
```

Then write:

```bash
ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64="…"
```

into `/persist/secrets/attic/atticd.env` with root-only perms. ([Attic][4])

## 9.4.2 Create a cache + tokens (CLI)

Attic tutorial shows the minimal loop:

* run server
* `attic login …`
* `attic cache create <name>`
* `attic use <name>` (writes substituter + public key + token into nix.conf)
* `attic push <name> <store-paths…>` ([Attic][5])

---

## 9.5 Node-side rules (so deploys don’t compile)

On every node:

1. Configure `nix.settings.substituters` + `trusted-public-keys` for your Attic cache (or run `attic use <cache>` as a trusted user for quick bootstrap). ([Attic][5])
2. Keep `deploy-rs` **substitution-first**. In deploy-rs terms: leave `fastConnection=false` (default), so it doesn’t try to SCP entire closures. ([GitHub][3])

---

## 9.6 Day-0: add & install a new node (single command)

1. Add `hosts/<node>/default.nix` + `disko.nix` + inventory entry
2. Install over SSH with nixos-anywhere (runs directly from GitHub): ([GitHub][2])

```bash
nix run github:nix-community/nixos-anywhere -- \
  --flake .#edge-a \
  --target-host root@192.0.2.21
```

That’s the “provision from flake + disk config + SSH” path. ([GitHub][2])

---

## 9.7 Day-2: deploy updates safely (single host or fleet)

Deploy one node:

```bash
nix run github:serokell/deploy-rs -- .#edge-a
```

Deploy-rs magicRollback will confirm the machine is still reachable post-activation and roll back if not confirmed. ([GitHub][3])

Deploy the whole fleet:

```bash
nix run github:serokell/deploy-rs -- .
```

---

## 9.8 CI pattern (build → push to cache → deploy)

Minimal reliable approach:

1. CI builds:

   * `nix build .#nixosConfigurations.edge-a.config.system.build.toplevel`
2. CI pushes to Attic:

   * `attic push <cache> $(readlink -f result)`
3. CI deploys:

   * `deploy .#edge-a`

Attic supports pushing closures (`attic push`) and even store watching (`attic watch-store`) depending on your workflow. ([Attic][6])

---

## 9.9 Rollback story (stacked safety nets)

You now have **three** rollback planes:

1. **deploy-rs magicRollback** (prevents “brick SSH” class mistakes). ([GitHub][3])
2. **NixOS generations** (boot prior system generation)
3. **ZFS snapshots / impermanence** (your Step 6 posture)

---


[1]: https://nixos.org/blog/announcements/2025/nixos-2511/ "NixOS 25.11 released | Blog | Nix & NixOS"
[2]: https://github.com/nix-community/nixos-anywhere/blob/main/docs/quickstart.md "nixos-anywhere/docs/quickstart.md at main · nix-community/nixos-anywhere · GitHub"
[3]: https://github.com/serokell/deploy-rs "GitHub - serokell/deploy-rs: A simple multi-profile Nix-flake deploy tool. · GitHub"
[4]: https://docs.attic.rs/admin-guide/deployment/nixos.html "Deploying to NixOS - Attic"
[5]: https://docs.attic.rs/tutorial.html "Tutorial - Attic"
[6]: https://docs.attic.rs/reference/attic-cli.html "attic - Attic"

## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./10-ergonomics-and-automation.md)
