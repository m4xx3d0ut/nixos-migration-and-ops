# Step 10 — Ergonomics: `just`/`make` wrappers + host templates + one inventory

_Track: Advanced 11/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./09-golden-path-blueprint.md) | [Next](./11-policy-and-guard-rails.md)_


At this point you’ve got all the primitives. The next “advanced dev” move is to make the *happy path* dead simple:

* **one source of truth** for nodes (system/ssh/role/tags)
* **one command** to: add host → install → deploy
* **one command** to: update → diff → roll forward safely

Below is a clean way to do it without turning your repo into a Rube Goldberg machine.

---

## 10.1 Single inventory with role + tags

Create `lib/nodes.nix`:

```nix
{
  workstation = {
    system = "x86_64-linux";
    sshHost = "workstation.example.net";
    role = "workstation";
    tags = [ "local" "secops" ];
  };

  builder = {
    system = "x86_64-linux";
    sshHost = "builder.example.net";
    role = "builder";
    tags = [ "cache" ];
  };

  core-a = {
    system = "x86_64-linux";
    sshHost = "192.0.2.10";
    role = "k3sServer";
    tags = [ "impermanent" ];
  };

  edge-a = {
    system = "x86_64-linux";
    sshHost = "192.0.2.21";
    role = "k3sAgent";
    tags = [ "impermanent" ];
  };

  gpu-a = {
    system = "x86_64-linux";
    sshHost = "192.0.2.31";
    role = "gpuNode";
    tags = [ "impermanent" "gpu" ];
  };
}
```

---

## 10.2 Map roles/tags → suites (no duplication)

Create `lib/suites-for.nix`:

```nix
{ suites }:

node:
let
  t = node.tags or [ ];

  has = tag: builtins.elem tag t;

  roleSuites =
    if node.role == "workstation" then
      suites.workstation ++ suites.k8sWorkstation ++ suites.secopsWorkstation
    else if node.role == "builder" then
      suites.server ++ suites.nixCaches ++ suites.remoteBuilderHost
    else if node.role == "k3sServer" then
      suites.server ++ suites.k3sServer
    else if node.role == "k3sAgent" then
      suites.server ++ suites.k3sAgent
    else if node.role == "gpuNode" then
      suites.server ++ suites.gpuNode
    else
      suites.server;

  tagSuites =
    (if has "impermanent" then
      suites.storageZfs
      ++ suites.impermanenceBase
      ++ suites.impermanenceZfsRollbackRoot
      ++ (if node.role == "k3sServer" || node.role == "k3sAgent"
          then suites.persistK3sNode
          else suites.persistLabWorkstation)
     else [])
    ++ (if has "nix-remote-build-client" then suites.remoteBuildClient else []);
in
  suites.base ++ roleSuites ++ tagSuites
```

Now adding a node is just: add an entry to `nodes.nix` + create `hosts/<name>/…`.

---

## 10.3 Wire flake outputs to inventory (NixOS + deploy-rs)

In `flake.nix` (outputs excerpt), drive everything off `nodes.nix`:

```nix
outputs = inputs@{ self, nixpkgs, deploy-rs, ... }:
let
  nodes = import ./lib/nodes.nix;

  suites = import ./lib/suites.nix { };
  suitesFor = import ./lib/suites-for.nix { inherit suites; };

  mkHost = import ./lib/mkHost.nix {
    inherit inputs nixpkgs
      nixpkgs-unstable
      home-manager
      sops-nix
      nix-index-database;
  };

  username = "<user>";
in
{
  nixosConfigurations =
    nixpkgs.lib.mapAttrs (name: node:
      mkHost {
        system = node.system;
        hostname = name;
        inherit username;
        suites = suitesFor node;
      }
    ) nodes;

  deploy.nodes =
    nixpkgs.lib.mapAttrs (name: node: {
      hostname = node.sshHost;
      profiles.system = {
        user = "root";
        path = deploy-rs.lib.${node.system}.activate.nixos self.nixosConfigurations.${name};
      };
    }) nodes;

  checks =
    builtins.mapAttrs (system: deployLib: deployLib.deployChecks self.deploy) deploy-rs.lib;
};
```

That’s the “one inventory powers everything” moment.

---

## 10.4 Add an ops devShell + direnv (so tools are always there)

Add a dedicated ops shell:

```nix
devShells.x86_64-linux.ops = (mkPkgs "x86_64-linux").mkShell {
  packages = with (mkPkgs "x86_64-linux"); [
    just
    git
    openssh
    nixfmt-rfc-style
    nil
    statix
    deadnix
    nix-output-monitor
    nvd
  ];
};
```

Then add `.envrc` at repo root:

```bash
use flake .#ops
```

Now `just`, formatter, lints, etc. are always available when you `cd` into the repo.

---

## 10.5 A `justfile` that encodes your daily ops

Create `justfile` in repo root:

```make
set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

default:
  @just --list

# ---------- hygiene ----------
fmt:
  nix fmt

lint:
  statix check
  deadnix

check:
  nix flake check

update:
  nix flake update

# ---------- build / diff ----------
build host:
  nix build .#nixosConfigurations.{{host}}.config.system.build.toplevel -o result-{{host}}

diff host:
  nix build .#nixosConfigurations.{{host}}.config.system.build.toplevel -o result-{{host}}
  nvd diff /run/current-system result-{{host}}

# ---------- local switch ----------
switch host:
  sudo nixos-rebuild switch --flake .#{{host}} --show-trace

rollback:
  sudo nixos-rebuild --rollback

# ---------- remote install / deploy ----------
install host target:
  nix run github:nix-community/nixos-anywhere -- \
    --flake .#{{host}} \
    --target-host {{target}}

deploy host:
  nix run github:serokell/deploy-rs -- .#{{host}}

deploy-all:
  nix run github:serokell/deploy-rs --
```

Muscle memory becomes:

* `just fmt && just lint && just check`
* `just diff workstation`
* `just deploy edge-a`
* `just install edge-b root@192.0.2.22`

---

## 10.6 Host templates (stamp out nodes fast)

## Layout

```text
templates/
  host-workstation/
    default.nix
    disko.nix
    hardware-configuration.nix.stub
  host-server/
    default.nix
    disko.nix
    hardware-configuration.nix.stub
  host-k3s-agent/
    default.nix
    disko.nix
    hardware-configuration.nix.stub
  host-gpu-node/
    default.nix
    disko.nix
    hardware-configuration.nix.stub
scripts/
  new-host
```

### Example template: `templates/host-k3s-agent/default.nix`

```nix
{ config, pkgs, hostname, username, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
  ];

  networking.hostName = hostname;

  # Impermanence toggle (your suites-for tags decide the rest)
  lab.persistence.enable = true;

  users.users.${username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" "podman" ];
    shell = pkgs.zsh;
  };

  system.stateVersion = "25.11";
}
```

### Example template: `templates/host-k3s-agent/disko.nix`

```nix
{
  disko.devices = {
    disk.main = {
      type = "disk";
      device = "/dev/nvme0n1"; # CHANGE ME
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "512M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };

          zfs = {
            size = "100%";
            content = { type = "zfs"; pool = "rpool"; };
          };
        };
      };
    };

    zpool.rpool = {
      type = "zpool";
      rootFsOptions = {
        compression = "zstd";
        atime = "off";
        xattr = "sa";
        acltype = "posixacl";
      };

      postCreateHook =
        "zfs list -t snapshot -H -o name | grep -E '^rpool/root@blank$' || zfs snapshot rpool/root@blank";

      datasets = {
        root = { type = "zfs_fs"; mountpoint = "/"; options."com.sun:auto-snapshot" = "false"; };
        nix = { type = "zfs_fs"; mountpoint = "/nix"; options."com.sun:auto-snapshot" = "false"; };
        persist = { type = "zfs_fs"; mountpoint = "/persist"; options."com.sun:auto-snapshot" = "true"; };
        home = { type = "zfs_fs"; mountpoint = "/home"; options."com.sun:auto-snapshot" = "true"; };
      };
    };
  };
}
```

---

## 10.7 `scripts/new-host` scaffolder (copy template + replace placeholders)

Create `scripts/new-host`:

```bash
#!/usr/bin/env bash
set -euo pipefail

HOST="${1:?host name required (e.g. edge-b)}"
ROLE="${2:-host-server}"          # matches templates/<ROLE>/
USER="${3:-<user>}"

TPL="templates/${ROLE}"
DEST="hosts/${HOST}"

if [[ ! -d "${TPL}" ]]; then
  echo "Template not found: ${TPL}" >&2
  exit 2
fi

if [[ -e "${DEST}" ]]; then
  echo "Host already exists: ${DEST}" >&2
  exit 3
fi

mkdir -p "${DEST}"
cp -R "${TPL}/." "${DEST}/"

# Stub hardware config file if template uses a stub
if [[ -f "${DEST}/hardware-configuration.nix.stub" && ! -f "${DEST}/hardware-configuration.nix" ]]; then
  mv "${DEST}/hardware-configuration.nix.stub" "${DEST}/hardware-configuration.nix"
fi

# Replace placeholders if you decide to use them later
# (example if you use __HOST__ / __USER__ in templates)
grep -rl '__HOST__\|__USER__' "${DEST}" | xargs -r sed -i \
  -e "s/__HOST__/${HOST}/g" \
  -e "s/__USER__/${USER}/g"

# Optional: host-scoped HM file
mkdir -p "home/hosts"
touch "home/hosts/${HOST}.nix"

cat <<EOF

✅ Scaffolded: ${DEST}

Next:
  1) Add node entry to lib/nodes.nix:
     ${HOST} = { system = "x86_64-linux"; sshHost = "X.X.X.X"; role = "..."; tags = [ "impermanent" ]; };

  2) Run install (destructive):
     just install ${HOST} root@X.X.X.X

  3) Deploy updates later:
     just deploy ${HOST}

EOF
```

Make it executable:

```bash
chmod +x scripts/new-host
```

Add a `just` target:

```make
new-host host role user="<user>":
  ./scripts/new-host {{host}} {{role}} {{user}}
```

Now stamping out `edge-b` is:

```bash
just new-host edge-b host-k3s-agent
# paste inventory line into lib/nodes.nix
just install edge-b root@192.0.2.22
```

---

## 10.8 A “golden operator loop” (what you’ll actually do)

**Change + validate (local):**

```bash
just fmt && just lint && just check
```

**Preview impact (diff):**

```bash
just diff workstation
```

**Deploy safely (remote):**

```bash
just deploy edge-a
```

**Fleet push:**

```bash
just deploy-all
```

---


## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./11-policy-and-guard-rails.md)
