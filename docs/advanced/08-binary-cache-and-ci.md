# Step 8 — Binary caches + remote builders + CI/CD (so rebuilds feel instant)

_Track: Advanced 9/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./07-remote-install-and-fleet-deploy.md) | [Next](./09-golden-path-blueprint.md)_


The “advanced dev” target state is:

* **Most builds never compile locally** (they substitute from a cache)
* Heavy builds go to a **builder** (or CI) and get **pushed to a cache**
* Deployments become “download closure + activate”

That’s how you keep laptops cool, edge nodes tiny, and rollouts fast.

---

## 8.1 Trust model (the rules everything else hangs on)

* Nix **substitution** (downloading prebuilt store paths) is controlled by:

  * `substituters`
  * `trusted-public-keys`
  * plus trust gates like `trusted-users` / `trusted-substituters` for who is allowed to add/use extra caches. ([Nix][1])

* By default, Nix requires signatures for substituted paths (`require-sigs` defaults to true), and a signature must match a key in `trusted-public-keys`. ([Nix][2])

**Practical rule:** you generally want caches configured **system-wide** (NixOS `nix.settings.*`), not ad-hoc per user, unless you *really* understand trust boundaries.

---

## 8.2 Drop-in profiles for your flake repo (caches + builder client)

Below are modules that fit directly into your `modules/profiles/...` + `suites` design.

## Profile: `modules/profiles/nix/caches.nix`

```nix
{ config, lib, ... }:
{
  nix.settings = {
    substituters = [
      "https://cache.nixos.org"
      # Add your org cache(s) here (Cachix/Attic/etc)
      # "https://<your-cache-host>"
    ];

    trusted-public-keys = [
      # cache.nixos.org key is commonly included; keep it explicit for clarity
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      # Add your cache's public key(s) here:
      # "<your-cache-host>-1:BASE64PUBKEY="
    ];

    # Good default: let wheel do “advanced Nix things” on dev boxes
    trusted-users = [ "root" "@wheel" ];

    # Optional: if you rely on per-project or user-provided substituters,
    # you often want to define which substituters untrusted users may name.
    # trusted-substituters = [ "https://cache.nixos.org" "https://<your-cache-host>" ];
  };
}
```

Why these knobs:

* `substituters` + `trusted-public-keys` are the canonical way to add a cache. ([Nix][1])
* `trusted-users` grants the ability to specify extra binary caches and other privileged daemon settings—so keep it tight (root + wheel is typical). ([MyNixOS][3])

## Profile: `modules/profiles/nix/remote-build-client.nix`

```nix
{ config, lib, pkgs, ... }:
{
  nix = {
    distributedBuilds = true;

    settings.builders-use-substitutes = true;

    buildMachines = [
      {
        hostName = "builder.example.net";
        sshUser = "remotebuild";
        sshKey = "/root/.ssh/remotebuild";
        system = pkgs.stdenv.hostPlatform.system;

        # Tune to your builder’s capacity
        maxJobs = 8;
        speedFactor = 4;

        # These features matter for “big builds” / VM tests
        supportedFeatures = [ "nixos-test" "big-parallel" "kvm" ];
      }
    ];
  };
}
```

This matches the NixOS “distributed builds” shape and the recommended `builders-use-substitutes` pattern. ([Nix][4])

**Operator tip:** to force *everything* to the remote builder for a run, use `--max-jobs 0` (local jobs disabled). ([Nix][5])

---

## 8.3 Remote builder host (the “compile furnace”)

## Profile: `modules/profiles/nix/remote-builder-host.nix`

```nix
{ config, lib, ... }:
{
  users.groups.remotebuild = {};
  users.users.remotebuild = {
    isSystemUser = true;
    group = "remotebuild";
    useDefaultShell = true;
    openssh.authorizedKeys.keyFiles = [ ./remotebuild.pub ];
  };

  nix.settings.trusted-users = [ "remotebuild" ];

  services.openssh.enable = true;
}
```

This is essentially the “remote builder” user setup recommended by nix.dev’s distributed builds tutorial. ([Nix][4])

**Important security note:** adding a user to `trusted-users` is powerful; only do it for the dedicated builder account you control. ([MyNixOS][3])

---

## 8.4 Pick a cache strategy (three common patterns)

## Pattern A: Cachix (hosted cache, easiest)

* `cachix use <cache>` will update `nix.conf` / NixOS config by appending substituters + keys. ([docs.cachix.org][6])
* CI pushes build results to Cachix (best ROI for a lab).

Cachix also explicitly recommends “one cache per trust model” (e.g., one public, one private). ([docs.cachix.org][7])

## Pattern B: Attic (self-hosted, S3/R2/etc)

Attic is self-hostable and supports access tokens + GC/dedup. ([NixOS Discourse][8])
You push artifacts with `attic push …`. ([docs.attic.rs][9])

## Pattern C: nix-serve / nix-serve-ng (simple LAN cache)

`nix-serve` serves whatever is already in that machine’s `/nix/store`. ([GitHub][10])
If you want a more reliable drop-in, `nix-serve-ng` is positioned as a faster replacement and can be selected via `services.nix-serve.package = pkgs.nix-serve-ng;`. ([GitHub][11])
For a “proper” HTTP cache setup, nix.dev has a dedicated tutorial. ([Nix][12])

**Personal-lab default:** Cachix (Pattern A) or Attic (Pattern B) + a dedicated builder. nix-serve is great for “just the LAN”, but Attic/Cachix are better for “push from CI / multiple nodes / WAN”.

---

## 8.5 CI/CD: fastest practical setups

## Option 1: GitHub Actions + Magic Nix Cache (no secrets, zero-config cache)

Add after installing Nix; it caches build outputs across runs without you managing keys/secrets. ([GitHub][13])

```yaml
name: ci
on:
  pull_request:
  push:
    branches: [ main ]
jobs:
  build:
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

## Option 2: GitHub Actions + Cachix push (best for “fleet substitutes from our cache”)

Use:

* install Nix action ([GitHub][14])
* Cachix action to push build outputs ([GitHub][15])

```yaml
name: ci
on:
  pull_request:
  push:
    branches: [ main ]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: cachix/install-nix-action@v31
      - uses: cachix/cachix-action@v16
        with:
          name: your-cache-name
          authToken: ${{ secrets.CACHIX_AUTH_TOKEN }}
      - run: nix flake check
```

**Important:** Cachix action “store scan mode” can be unsafe on multi-user stores (it can upload unrelated store paths); daemon mode is the default and is generally the safer CI path. ([GitHub][15])

## Option 3: GitHub cache of /nix/store (not a real binary cache, but handy)

`nix-community/cache-nix-action` saves/restores store paths via GitHub’s cache. ([GitHub][16])

---

## 8.6 Day-2 operator workflow (how it all fits together)

### The “fast laptop + big builder” loop

1. Laptop runs `nixos-rebuild switch …` but **builds remotely** (builder compiles). ([Nix][4])
2. Builder substitutes dependencies directly (`builders-use-substitutes = true`) instead of your laptop uploading huge inputs. ([Nix][5])
3. CI or builder pushes results to your cache (Cachix/Attic)
4. Edge nodes deploy by *substituting*, not compiling

### When copying closures, note the behavior change

Recent Nix release notes call out that `nix copy` to `ssh-ng` now requires `--substitute-on-destination` to do substitution on the destination; previously this behavior was tied to `builders-use-substitutes`. ([Nix][17])
(So if you have older muscle memory here, that’s why it “suddenly changed”.)

---

## 8.7 Suites wiring (so hosts stay one-liners)

In `lib/suites.nix`:

```nix
{
  nixCaches = [ ../modules/profiles/nix/caches.nix ];

  remoteBuildClient = [ ../modules/profiles/nix/remote-build-client.nix ];

  remoteBuilderHost = [ ../modules/profiles/nix/remote-builder-host.nix ];
}
```

Then:

* Workstation: `... ++ suites.nixCaches ++ suites.remoteBuildClient`
* Builder machine: `... ++ suites.nixCaches ++ suites.remoteBuilderHost`

---

[1]: https://nix.dev/guides/recipes/add-binary-cache.html "Configure Nix to use a custom binary cache"
[2]: https://nix.dev/manual/nix/2.18/command-ref/conf-file "nix.conf - Nix Reference Manual"
[3]: https://mynixos.com/nixpkgs/option/nix.settings.trusted-users "nix.settings.trusted-users"
[4]: https://nix.dev/tutorials/nixos/distributed-builds-setup.html "Setting up distributed builds"
[5]: https://nix.dev/manual/nix/2.20/advanced-topics/distributed-builds "Remote Builds - Nix Reference Manual"
[6]: https://docs.cachix.org/faq "Frequently Asked Questions"
[7]: https://docs.cachix.org/getting-started "Getting Started"
[8]: https://discourse.nixos.org/t/introducing-attic-a-self-hostable-nix-binary-cache-server/24343 "Introducing Attic, a self-hostable Nix Binary Cache server"
[9]: https://docs.attic.rs/user-guide/index.html "User Guide - Attic"
[10]: https://github.com/edolstra/nix-serve "edolstra/nix-serve: A standalone Nix binary cache server"
[11]: https://github.com/aristanetworks/nix-serve-ng "aristanetworks/nix-serve-ng: A drop-in replacement ..."
[12]: https://nix.dev/tutorials/nixos/binary-cache-setup.html "Setting up an HTTP binary cache"
[13]: https://github.com/DeterminateSystems/magic-nix-cache "DeterminateSystems/magic-nix-cache"
[14]: https://github.com/cachix/install-nix-action "cachix/install-nix-action"
[15]: https://github.com/marketplace/actions/cachix "Cachix · Actions · GitHub Marketplace"
[16]: https://github.com/nix-community/cache-nix-action "nix-community/cache-nix-action"
[17]: https://nix.dev/manual/nix/2.30/release-notes/rl-2.20.html "Release 2.20 (2024-01-29) - Nix 2.30.4 Reference Manual"

## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./09-golden-path-blueprint.md)
