# NixOS Migration - Build Host

_Track: Primer 2/4 | [Repository Index](../../README.md) | [Advanced Track](../advanced/00-workstation-setup.md) | [Previous](./01-debian-source-export.md) | [Next](./03-basic-nixos-ops.md)_


This “second script” is a **repo bootstrapper** you run *after* unpacking the Debian export tarball into a new git repo. It does **not** try to migrate the system by itself; it prepares the repo so a Codex CLI session (and humans) can plan and generate a NixOS configuration quickly and safely.

### What it assumes

* You are running it from the **repo root** created from the tar archive.
* `AGENTS.md` exists at the root and an `evidence/` directory exists (the exported Debian snapshot).
* `evidence/` is treated as **read-only**.

---

## What the script generates (high level)

It creates three kinds of outputs:

1. **Derived machine-readable inventory** (for tools/agents)
2. **Human-readable documentation summaries** (for review + parity planning)
3. **NixOS flake + host/module scaffolding** (a starting config layout)

It only writes into:

* `derived/`
* `docs/`
* `nixos/`
* `scripts/` (directory created; currently just reserved)

It **never edits** anything under `evidence/`.

---

## Step-by-step: what it does

### 1) Validates it’s in the right place

It checks that:

* `AGENTS.md` exists
* `evidence/` exists
  If not, it exits with an error.

---

### 2) Discovers basic host metadata (best effort)

It tries to infer:

* **hostname** from evidence (fallback to `"host"`)
* **time zone** from evidence (fallback to `"UTC"`)
* **architecture** (guesses `x86_64-linux`, `aarch64-linux`, etc.) using evidence `uname` output when available

It also detects “exported users” by listing directories under:

* `evidence/home/*`

This information is used to pre-fill the NixOS host scaffold and the docs.

---

### 3) Builds a structured inventory file: `derived/inventory.json`

It runs a small embedded Python program to create a machine-readable summary of what was exported, including:

* **Host + guessed Nix system**
* **Debian os-release + kernel uname**
* **Users** detected in `evidence/home`
* **APT lists**

  * `manual` and `manual_noncore`
  * whether `dpkg.tsv` is present
* **Systemd**

  * enabled unit files list
  * tunnel grep hits
  * a list of discovered unit files in exported unit directories
* **Libvirt**

  * list of domains found
  * for each domain:

    * whether `<hostdev>` passthrough devices are present (count + truncated fragments)
    * disk sources (`<source dev=...>` / `<source file=...>`) extracted from XML
* **Hardware clues**

  * lspci lines
  * IOMMU group file listings
  * whether `lsblk.json` exists
  * kernel cmdline

This `derived/inventory.json` is meant to be a “single source of truth” for agents to parse, search, and plan from without re-scraping the evidence.

---

### 4) Generates human-readable docs

It writes:

#### `docs/evidence-summary.md`

A quick narrative snapshot:

* host/timezone/arch guess
* Debian release info + kernel
* users captured
* apt package counts
* where to look for systemd tunnels and libvirt details
* a small “GPU-ish” lspci excerpt (VGA/3D/Display/Audio device lines)

#### `docs/package-map.tsv`

A tab-separated mapping worksheet:

* `debian_package` (pre-filled from `evidence/apt/manual_noncore.txt`)
* `nix_package_or_option` (blank)
* `notes` (blank)

This is your main “package parity tracking” artifact.

#### `docs/package-map.md`

Explains how to use the TSV and how to treat packages vs NixOS options.

#### `docs/systemd-tunnels.md`

A focused index of:

* where tunnel evidence lives (`tunnel-grep.txt`)
* a list of candidate unit/config paths (first ~200)
* a checklist of what needs to be extracted from each unit before translation

#### `docs/libvirt-vfio-notes.md`

Generated from `derived/inventory.json`:

* lists each libvirt domain found
* shows disk sources found in XML
* shows whether passthrough `<hostdev>` entries exist (with truncated fragments)
  This is meant to rapidly identify “the important VM” and the relevant passthrough/disk wiring.

#### `docs/plan.md`

A migration plan **scaffold** with phases and checklists:

* evidence review + parity checklist
* baseline NixOS build
* passthrough validation + pinning
* deployment/cutover and rollback strategy

---

### 5) Creates NixOS config scaffolding (flake + modules)

It generates a minimal, pinned configuration skeleton so Codex can immediately start filling in real configuration.

#### `flake.nix`

* Uses **NixOS stable** by default: `nixos-25.11`
* Defines one host: `nixosConfigurations.<hostname>`
* Uses the guessed system architecture

#### `nixos/hosts/<host>/configuration.nix`

* Imports:

  * placeholder hardware config
  * module stubs for GNOME, SSH tunnels, virtualization
* Sets `networking.hostName`, `time.timeZone`
* Adds a **placeholder users.users block** for each detected exported user with common groups (`wheel`, `networkmanager`, `libvirtd`, `kvm`)
* Enables openssh + NetworkManager
* Sets `system.stateVersion = "25.11"`

#### `nixos/hosts/<host>/hardware-configuration.nix`

A placeholder with instructions to replace it using:

* `nixos-generate-config --show-hardware-config`

#### `nixos/modules/desktop-gnome.nix`

* enables GNOME (GDM + GNOME desktop)
* enables dconf
* enables bolt for thunderbolt/eGPU support

#### `nixos/modules/ssh-tunnels.nix`

* placeholder module with an example `systemd.services` skeleton
* includes guardrails: don’t bake secrets into the Nix store, prefer secret manager

#### `nixos/modules/virtualization-libvirt.nix`

* enables libvirtd + qemu_kvm
* enables swtpm (useful for Windows TPM2)
* enables virt-manager
* includes a VFIO checklist as comments (what evidence to consult, what steps are typical)

---

### 6) Optional: locks the flake (`--lock`)

If you run the script with `--lock` and `nix` is installed:

* it runs `nix flake lock` to produce `flake.lock`

This pins nixpkgs to a specific revision for reproducibility.

---

## Safety / overwrite behavior

* By default, it **won’t overwrite** existing generated files.
* `--force` overwrites `docs/`, `derived/`, `nixos/` outputs if you want to regenerate.
* It maintains the “evidence is immutable” contract.

---

## Why this helps your workflow

After running it, you have:

* A **clean repo shape** for NixOS migration
* A **single JSON inventory** that Codex can reason over
* A **workable flake skeleton** so Codex can immediately generate real modules/configs
* Documentation scaffolding so humans can review and keep parity goals explicit

If you want, I can rewrite this explanation into a ready-to-paste section for your internal docs (shorter, more formal, with an “Inputs/Outputs/Flags” format).

```bash
#!/usr/bin/env bash
set -euo pipefail
umask 077

# bootstrap-nixos-migration-repo.sh
# Run from the repo root AFTER unpacking the Debian export tarball.
#
# It generates:
# - docs/ evidence summaries + derived inventory JSON
# - nixos/ flake + host skeleton + placeholder modules
# - scripts/ helper notes
#
# It NEVER modifies evidence/ (read-only contract).

FORCE=0
DO_LOCK=0

usage() {
  cat <<'EOF'
Usage:
  ./bootstrap-nixos-migration-repo.sh [--force] [--lock]

Options:
  --force   Overwrite previously generated files under docs/, derived/, nixos/.
  --lock    If `nix` is available, run `nix flake lock` to produce flake.lock (network required).

Assumptions:
  - You run this from the repo root (AGENTS.md and evidence/ exist).
  - evidence/ contains the Debian export structure produced by the first script.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --force) FORCE=1; shift ;;
    --lock) DO_LOCK=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; usage; exit 2 ;;
  esac
done

ROOT="$(pwd)"
if [[ ! -f "${ROOT}/AGENTS.md" || ! -d "${ROOT}/evidence" ]]; then
  echo "ERROR: Must run from repo root where AGENTS.md and evidence/ exist." >&2
  exit 1
fi

# ---------- helpers ----------
write_file() {
  local path="$1"
  local content="$2"
  mkdir -p "$(dirname "$path")"
  if [[ -e "$path" && "$FORCE" -ne 1 ]]; then
    echo "SKIP (exists): $path"
    return 0
  fi
  printf "%s" "$content" > "$path"
  echo "WROTE: $path"
}

write_file_from_stdin() {
  local path="$1"
  mkdir -p "$(dirname "$path")"
  if [[ -e "$path" && "$FORCE" -ne 1 ]]; then
    echo "SKIP (exists): $path"
    cat >/dev/null
    return 0
  fi
  cat > "$path"
  echo "WROTE: $path"
}

read_first_existing() {
  # usage: read_first_existing default path1 path2 ...
  local def="$1"; shift
  local p
  for p in "$@"; do
    if [[ -f "$p" ]]; then
      cat "$p"
      return 0
    fi
  done
  printf "%s" "$def"
}

# ---------- discover host + basics ----------
HOST="$(read_first_existing "host" \
  "${ROOT}/evidence/etc/etc/hostname" \
  "${ROOT}/evidence/etc/hostname" \
  "${ROOT}/evidence/hardware/hostname.txt" \
  | tr -d ' \t\r\n' | head -n1
)"

TZ="$(read_first_existing "UTC" \
  "${ROOT}/evidence/etc/etc/timezone" \
  "${ROOT}/evidence/etc/timezone" \
  | tr -d ' \t\r\n' | head -n1
)"

OS_RELEASE="$(read_first_existing "" "${ROOT}/evidence/hardware/os-release.txt")"
KERNEL="$(read_first_existing "" "${ROOT}/evidence/hardware/uname.txt" | head -n1)"

# Guess Nix system architecture
ARCH_GUESS="x86_64-linux"
if [[ -f "${ROOT}/evidence/hardware/uname.txt" ]]; then
  if grep -qiE 'aarch64|arm64' "${ROOT}/evidence/hardware/uname.txt"; then
    ARCH_GUESS="aarch64-linux"
  elif grep -qiE 'i386|i486|i586|i686' "${ROOT}/evidence/hardware/uname.txt"; then
    ARCH_GUESS="i686-linux"
  elif grep -qiE 'x86_64|amd64' "${ROOT}/evidence/hardware/uname.txt"; then
    ARCH_GUESS="x86_64-linux"
  fi
fi

# Users inferred from evidence/home/*
USERS=()
if [[ -d "${ROOT}/evidence/home" ]]; then
  while IFS= read -r -d '' d; do
    USERS+=( "$(basename "$d")" )
  done < <(find "${ROOT}/evidence/home" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null || true)
fi

# APT package lists
APT_MANUAL="${ROOT}/evidence/apt/manual.txt"
APT_MANUAL_NONCORE="${ROOT}/evidence/apt/manual_noncore.txt"
APT_DPKG_TSV="${ROOT}/evidence/apt/dpkg.tsv"

count_lines() { [[ -f "$1" ]] && wc -l < "$1" | tr -d ' ' || echo 0; }

MANUAL_COUNT="$(count_lines "$APT_MANUAL")"
NONCORE_COUNT="$(count_lines "$APT_MANUAL_NONCORE")"

# Systemd unit inventories (paths vary because evidence copied with parents)
SYSTEMD_ROOT="${ROOT}/evidence/systemd"
SYSTEMD_TUNNEL_GREP="${SYSTEMD_ROOT}/tunnel-grep.txt"

# Libvirt inventories
LIBVIRT_DOMAINS_DIR="${ROOT}/evidence/libvirt/domains"

mkdir -p "${ROOT}/docs" "${ROOT}/derived" "${ROOT}/nixos/hosts/${HOST}" "${ROOT}/nixos/modules" "${ROOT}/scripts"

# ---------- derived inventory JSON (for Codex + humans) ----------
# Build a structured inventory.json using python (more reliable than bash escaping).
python3 - <<PY
import json, os, glob, re
root = ${ROOT!r}
host = ${HOST!r}
tz = ${TZ!r}
arch = ${ARCH_GUESS!r}

def read(path, default=""):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read()
    except FileNotFoundError:
        return default

def read_lines(path):
    txt = read(path, "")
    return [ln.strip() for ln in txt.splitlines() if ln.strip()]

inv = {
  "host": {"name": host, "timeZone_guess": tz, "nix_system_guess": arch},
  "os_release": read(os.path.join(root, "evidence/hardware/os-release.txt"), ""),
  "kernel_uname": read(os.path.join(root, "evidence/hardware/uname.txt"), ""),
  "users": [],
  "apt": {
    "manual": [],
    "manual_noncore": [],
    "dpkg_tsv_present": os.path.exists(os.path.join(root, "evidence/apt/dpkg.tsv")),
  },
  "systemd": {
    "enabled_unit_files": read_lines(os.path.join(root, "evidence/systemd/enabled-unit-files.txt")),
    "tunnel_grep": read_lines(os.path.join(root, "evidence/systemd/tunnel-grep.txt")),
    "unit_files_found": [],
  },
  "libvirt": {
    "domains": [],
    "networks_dir_present": os.path.isdir(os.path.join(root, "evidence/libvirt/networks")),
    "pools_dir_present": os.path.isdir(os.path.join(root, "evidence/libvirt/pools")),
  },
  "hardware": {
    "lspci_nn": read_lines(os.path.join(root, "evidence/hardware/lspci-nn.txt")),
    "iommu_groups": read_lines(os.path.join(root, "evidence/hardware/iommu-groups.txt")),
    "lsblk_json_present": os.path.exists(os.path.join(root, "evidence/hardware/lsblk.json")),
    "cmdline": read(os.path.join(root, "evidence/hardware/cmdline.txt"), ""),
  }
}

# users
home_dir = os.path.join(root, "evidence/home")
if os.path.isdir(home_dir):
    inv["users"] = sorted([d for d in os.listdir(home_dir) if os.path.isdir(os.path.join(home_dir, d))])

# apt
inv["apt"]["manual"] = read_lines(os.path.join(root, "evidence/apt/manual.txt"))
inv["apt"]["manual_noncore"] = read_lines(os.path.join(root, "evidence/apt/manual_noncore.txt"))

# systemd unit files list (best-effort)
for base in [
    os.path.join(root, "evidence/systemd/etc-systemd-system"),
    os.path.join(root, "evidence/systemd/user-units"),
]:
    if os.path.isdir(base):
        for p in glob.glob(base + "/**/*.*", recursive=True):
            if os.path.isfile(p) and any(p.endswith(s) for s in (".service",".timer",".socket",".target",".mount",".path")):
                inv["systemd"]["unit_files_found"].append(os.path.relpath(p, root))
inv["systemd"]["unit_files_found"] = sorted(set(inv["systemd"]["unit_files_found"]))

# libvirt domains parse (quick & dirty: extract hostdev + disk sources)
domains_dir = os.path.join(root, "evidence/libvirt/domains")
if os.path.isdir(domains_dir):
    for xml_path in sorted(glob.glob(domains_dir + "/*.xml")):
        name = os.path.splitext(os.path.basename(xml_path))[0]
        xml = read(xml_path, "")
        hostdevs = []
        for m in re.finditer(r"<hostdev[\\s\\S]*?</hostdev>", xml, flags=re.IGNORECASE):
            frag = m.group(0)
            # compact fragment
            frag = re.sub(r"\\s+", " ", frag).strip()
            hostdevs.append(frag[:500])
        disks = []
        # match source dev/file lines
        for m in re.finditer(r"<disk[\\s\\S]*?</disk>", xml, flags=re.IGNORECASE):
            frag = m.group(0)
            src_dev = re.search(r'<source\\s+dev="([^"]+)"', frag)
            src_file = re.search(r'<source\\s+file="([^"]+)"', frag)
            src_block = re.search(r'<source\\s+name="([^"]+)"', frag)
            if src_dev:
                disks.append({"type": "dev", "path": src_dev.group(1)})
            elif src_file:
                disks.append({"type": "file", "path": src_file.group(1)})
            elif src_block:
                disks.append({"type": "name", "path": src_block.group(1)})
        inv["libvirt"]["domains"].append({
            "name": name,
            "xml_path": os.path.relpath(xml_path, root),
            "hostdev_count": len(hostdevs),
            "hostdev_fragments": hostdevs,
            "disk_sources": disks,
        })

out_path = os.path.join(root, "derived/inventory.json")
os.makedirs(os.path.dirname(out_path), exist_ok=True)
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(inv, f, indent=2, sort_keys=True)
print(f"WROTE: {out_path}")
PY

# ---------- docs: evidence summary ----------
# Extract likely tunnel unit names from tunnel-grep lines.
TUNNEL_HINTS=""
if [[ -f "${SYSTEMD_TUNNEL_GREP}" ]]; then
  # tunnel-grep lines look like: path:line:match
  TUNNEL_HINTS="$(cut -d: -f1 "${SYSTEMD_TUNNEL_GREP}" 2>/dev/null | sort -u | head -n 200 || true)"
fi

# Extract GPU-ish lines from lspci
GPU_LINES=""
if [[ -f "${ROOT}/evidence/hardware/lspci-nn.txt" ]]; then
  GPU_LINES="$(grep -Ei 'VGA compatible controller|3D controller|Display controller|Audio device' \
    "${ROOT}/evidence/hardware/lspci-nn.txt" | head -n 80 || true)"
fi

write_file_from_stdin "${ROOT}/docs/evidence-summary.md" <<EOF
# Evidence summary (Debian export)

## Host
- Hostname (from evidence): \`${HOST}\`
- Time zone guess: \`${TZ}\`
- Nix system arch guess: \`${ARCH_GUESS}\`

## Debian info
\`\`\`
${OS_RELEASE}
\`\`\`

## Kernel / uname
\`\`\`
${KERNEL}
\`\`\`

## Users exported
$(if [[ ${#USERS[@]} -gt 0 ]]; then printf -- "- %s\n" "${USERS[@]}"; else echo "- (none detected under evidence/home)"; fi)

## APT packages
- Manual packages: ${MANUAL_COUNT} (see evidence/apt/manual.txt)
- Manual non-core packages: ${NONCORE_COUNT} (see evidence/apt/manual_noncore.txt)
- dpkg inventory present: $( [[ -f "${APT_DPKG_TSV}" ]] && echo "yes" || echo "no" )

### Quick “likely relevant” keywords (best-effort)
Search in:
- evidence/apt/manual_noncore.txt (apps/CLI parity)
- evidence/apt/sources/ (Debian repos / pins)

## Systemd
- Enabled unit files snapshot: evidence/systemd/enabled-unit-files.txt
- Tunnel grep results: evidence/systemd/tunnel-grep.txt

### Candidate tunnel-related unit/config files (first 200 unique paths)
\`\`\`
${TUNNEL_HINTS}
\`\`\`

## Libvirt / KVM
- Domain XML: evidence/libvirt/domains/*.xml
- Networks: evidence/libvirt/networks/
- Pools: evidence/libvirt/pools/
- NVRAM: evidence/libvirt/nvram/

Tip: search the domain XML for:
- \`<hostdev>\` entries (PCI passthrough)
- \`<source dev="...">\` (dedicated disk passthrough)
- OVMF loader/nvram configuration

## Hardware clues (GPU-ish lines from lspci)
\`\`\`
${GPU_LINES}
\`\`\`

## Derived structured inventory
A machine-readable snapshot is available at:
- derived/inventory.json
EOF

# ---------- docs: package map scaffold ----------
# Large list? Prefer TSV for mapping.
PKG_MAP_TSV="${ROOT}/docs/package-map.tsv"
if [[ -f "${APT_MANUAL_NONCORE}" ]]; then
  if [[ ! -f "${PKG_MAP_TSV}" || "$FORCE" -eq 1 ]]; then
    {
      echo -e "debian_package\tnix_package_or_option\tnotes"
      # keep stable sort order
      sort -u "${APT_MANUAL_NONCORE}" | while IFS= read -r pkg; do
        [[ -n "${pkg}" ]] || continue
        echo -e "${pkg}\t\t"
      done
    } > "${PKG_MAP_TSV}"
    echo "WROTE: ${PKG_MAP_TSV}"
  else
    echo "SKIP (exists): ${PKG_MAP_TSV}"
  fi
else
  write_file "${PKG_MAP_TSV}" $'debian_package\tnix_package_or_option\tnotes\n'
fi

write_file_from_stdin "${ROOT}/docs/package-map.md" <<'EOF'
# Package mapping (Debian -> NixOS)

The primary mapping workspace is:

- `docs/package-map.tsv`

Columns:
- `debian_package`: from evidence/apt/manual_noncore.txt (best proxy for “apps + CLI tools”)
- `nix_package_or_option`: nixpkgs package name OR NixOS module option (e.g. services.* / programs.*)
- `notes`: special handling, replacement, split packages, etc.

Workflow suggestion:
1) Start with high-impact tools (shell/dev/virt/networking).
2) Mark anything that is better expressed as an option (GNOME, libvirt, sshd, printing, etc).
3) Keep “Debian-only workflows” inside containers (Distrobox) instead of forcing apt onto the host.
EOF

# ---------- docs: systemd tunnels extraction ----------
write_file_from_stdin "${ROOT}/docs/systemd-tunnels.md" <<EOF
# Systemd tunnel inventory

This file is generated from evidence and is meant to accelerate translation into NixOS \`systemd.services.*\`.

## Primary source
- evidence/systemd/tunnel-grep.txt

## Candidate files
\`\`\`
${TUNNEL_HINTS}
\`\`\`

## Next steps for translation
For each tunnel unit:
1) Open the unit file under evidence/ (read-only).
2) Identify:
   - ExecStart command (ssh/autossh flags)
   - user/group
   - Environment (SSH_AUTH_SOCK, key paths, known_hosts)
   - Restart semantics
   - network-online ordering
3) Translate to NixOS:
   - \`systemd.services.<name> = { ... };\`
   - use \`wantedBy = [ "multi-user.target" ];\`
   - prefer explicit IdentityFile from a secret store (avoid agent coupling for system units)
EOF

# ---------- docs: libvirt/vfio notes extraction ----------
# Pull a list of domains + whether they use hostdev and any disk source paths
python3 - <<PY
import json, os
root = ${ROOT!r}
inv_path = os.path.join(root, "derived/inventory.json")
with open(inv_path, "r", encoding="utf-8") as f:
    inv = json.load(f)

lines = []
lines.append("# Libvirt + VFIO notes (extracted)\n")
lines.append("This is a best-effort extraction from domain XML. Treat it as a pointer into evidence.\n")
domains = inv.get("libvirt", {}).get("domains", [])
if not domains:
    lines.append("No domains detected under evidence/libvirt/domains.\n")
else:
    for d in domains:
        lines.append(f"## {d['name']}\n")
        lines.append(f"- XML: `{d['xml_path']}`\n")
        lines.append(f"- hostdev entries: {d.get('hostdev_count', 0)}\n")
        ds = d.get("disk_sources", [])
        if ds:
            lines.append("- disk sources:\n")
            for s in ds:
                lines.append(f"  - {s['type']}: `{s['path']}`\n")
        if d.get("hostdev_fragments"):
            lines.append("- hostdev fragments (truncated):\n")
            for frag in d["hostdev_fragments"][:10]:
                lines.append(f"  - `{frag}`\n")
        lines.append("\n")

out_path = os.path.join(root, "docs/libvirt-vfio-notes.md")
os.makedirs(os.path.dirname(out_path), exist_ok=True)
with open(out_path, "w", encoding="utf-8") as f:
    f.write("".join(lines))
print(f"WROTE: {out_path}")
PY

# ---------- NixOS scaffolding ----------
# flake.nix
FLAKE_CONTENT=$(cat <<EOF
{
  description = "NixOS migration for ${HOST} (from Debian export evidence)";

  inputs = {
    # Prefer stable for virtualization hosts; adjust to your policy.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
  };

  outputs = { self, nixpkgs, ... }:
  let
    system = "${ARCH_GUESS}";
  in
  {
    nixosConfigurations.${HOST} = nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        ./nixos/hosts/${HOST}/configuration.nix
      ];
    };
  };
}
EOF
)
write_file "${ROOT}/flake.nix" "${FLAKE_CONTENT}"

# host configuration skeleton
# include detected users as placeholders
USER_BLOCK=""
if [[ ${#USERS[@]} -gt 0 ]]; then
  # Create a minimal users.users attrset snippet
  USER_BLOCK+="  users.users = {\n"
  for u in "${USERS[@]}"; do
    USER_BLOCK+="    ${u} = {\n"
    USER_BLOCK+="      isNormalUser = true;\n"
    USER_BLOCK+="      extraGroups = [ \"wheel\" \"networkmanager\" \"libvirtd\" \"kvm\" ];\n"
    USER_BLOCK+="    };\n"
  done
  USER_BLOCK+="  };\n"
else
  USER_BLOCK+="  # users.users.<name> = { isNormalUser = true; extraGroups = [ ... ]; };\n"
fi

HOST_CONFIG_CONTENT=$(cat <<EOF
{ config, pkgs, ... }:

{
  imports = [
    # Generate this on the installed NixOS system via:
    #   sudo nixos-generate-config --show-hardware-config
    ./hardware-configuration.nix

    ../../modules/desktop-gnome.nix
    ../../modules/ssh-tunnels.nix
    ../../modules/virtualization-libvirt.nix
  ];

  networking.hostName = "${HOST}";
  time.timeZone = "${TZ}";

${USER_BLOCK}
  # Baseline SSH server (adjust to parity needs)
  services.openssh.enable = true;

  # Good default for NetworkManager on desktops
  networking.networkmanager.enable = true;

  # Required in every NixOS config; set to the release you first deploy with.
  system.stateVersion = "25.11";
}
EOF
)
write_file "${ROOT}/nixos/hosts/${HOST}/configuration.nix" "${HOST_CONFIG_CONTENT}"

# placeholder hardware-configuration.nix
write_file_from_stdin "${ROOT}/nixos/hosts/${HOST}/hardware-configuration.nix" <<'EOF'
# PLACEHOLDER
# Generate on the actual NixOS install target:
#   sudo nixos-generate-config --show-hardware-config
#
# Then replace this file with the generated output.
{ config, lib, pkgs, modulesPath, ... }:
{
  imports = [ ];
}
EOF

# modules: GNOME
write_file_from_stdin "${ROOT}/nixos/modules/desktop-gnome.nix" <<'EOF'
{ config, pkgs, ... }:

{
  # GNOME Desktop
  services.xserver.enable = true;
  services.xserver.displayManager.gdm.enable = true;
  services.xserver.desktopManager.gnome.enable = true;

  # Recommended for GNOME settings persistence via dconf
  programs.dconf.enable = true;

  # Thunderbolt authorization daemon (helpful for eGPU enclosures)
  services.hardware.bolt.enable = true;

  # Optional: common desktop conveniences (uncomment if desired)
  # services.printing.enable = true;
  # services.flatpak.enable = true;
}
EOF

# modules: SSH tunnels (placeholder)
write_file_from_stdin "${ROOT}/nixos/modules/ssh-tunnels.nix" <<'EOF'
{ config, pkgs, lib, ... }:

{
  # SSH tunnel services translation target.
  #
  # Evidence sources:
  # - evidence/systemd/tunnel-grep.txt
  # - evidence/systemd/etc-systemd-system/** (unit files)
  # - evidence/home/**/.config/systemd/user (user units)
  #
  # Strategy:
  # - Prefer system units for always-on tunnels.
  # - Use strict Restart semantics and network-online ordering.
  # - Do NOT bake secrets into the Nix store; use a secret manager (sops-nix/agenix) for key material.

  systemd.services = {
    # Example skeleton:
    #
    # "tunnel-to-vps" = {
    #   description = "SSH tunnel to VPS (example)";
    #   wantedBy = [ "multi-user.target" ];
    #   after = [ "network-online.target" ];
    #   wants = [ "network-online.target" ];
    #   serviceConfig = {
    #     Type = "simple";
    #     User = "tunneluser";
    #     Restart = "always";
    #     RestartSec = 5;
    #     ExecStart = "${pkgs.openssh}/bin/ssh -N -L 127.0.0.1:5432:127.0.0.1:5432 vps.example.com";
    #   };
    # };
  };
}
EOF

# modules: virtualization / libvirt / vfio (placeholder + sane defaults)
write_file_from_stdin "${ROOT}/nixos/modules/virtualization-libvirt.nix" <<'EOF'
{ config, pkgs, lib, ... }:

{
  # Libvirt / QEMU / virt-manager host
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      package = pkgs.qemu_kvm;
      runAsRoot = true;

      # Useful for Windows guests (TPM 2.0)
      swtpm.enable = true;
    };
  };

  programs.virt-manager.enable = true;

  # VFIO / GPU passthrough notes:
  #
  # Evidence to consult:
  # - docs/libvirt-vfio-notes.md
  # - evidence/hardware/lspci-nn.txt (GPU + audio function PCI IDs)
  # - evidence/hardware/iommu-groups.txt (grouping)
  # - evidence/hardware/cmdline.txt (current kernel args)
  #
  # Typical steps (to be customized):
  # - enable IOMMU kernel params
  # - bind GPU to vfio-pci early (initrd)
  # - ensure host doesn't claim the passthrough GPU (blacklist driver or explicit binding)
  #
  # NixOS-specific implementation will be filled in during migration planning.
}
EOF

# ---------- docs: plan scaffold ----------
write_file_from_stdin "${ROOT}/docs/plan.md" <<EOF
# Migration plan scaffold: Debian -> NixOS (${HOST})

## Goals
- Stable, reproducible NixOS host configuration (flake-pinned nixpkgs)
- GNOME desktop
- SSH tunnels as systemd services (parity with Debian)
- Libvirt/KVM + virt-manager, retaining Windows 10 GPU passthrough + dedicated disk + eGPU

## Phases
### Phase 1: Evidence review + parity checklist
- [ ] Review docs/evidence-summary.md
- [ ] Fill docs/package-map.tsv (Debian -> nixpkgs/options)
- [ ] Identify tunnel units and translate into nixos/modules/ssh-tunnels.nix
- [ ] Review libvirt domain XML and produce a “known-good” passthrough checklist

### Phase 2: NixOS baseline build
- [ ] Create nixos/hosts/${HOST}/hardware-configuration.nix from target install
- [ ] Boot GNOME and validate networking + SSH
- [ ] Enable libvirt and confirm virt-manager connectivity

### Phase 3: Passthrough validation + pinning strategy
- [ ] VFIO binding works (GPU + audio function)
- [ ] Dedicated disk attached via stable /dev/disk/by-id path
- [ ] eGPU authorized (bolt)
- [ ] If needed: pin kernel/QEMU version for stability; document in flake

### Phase 4: Cutover / deployment
- [ ] Choose install method (local install vs nixos-anywhere)
- [ ] Migrate user data and dotfiles (Home Manager optional)
- [ ] Define rollback strategy (NixOS generations + known-good boot entry)
EOF

# ---------- optional: lock the flake ----------
if [[ "$DO_LOCK" -eq 1 ]]; then
  if command -v nix >/dev/null 2>&1; then
    echo "Running: nix flake lock (network may be required)..."
    nix flake lock
    echo "WROTE: flake.lock"
  else
    echo "WARN: --lock requested but 'nix' not found on PATH; skipping." >&2
  fi
fi

cat <<EOF

Done.

Next recommended steps:
1) Review: docs/evidence-summary.md, docs/systemd-tunnels.md, docs/libvirt-vfio-notes.md, derived/inventory.json
2) Start Codex (safe planning mode):
   codex --sandbox read-only --ask-for-approval on-request "\$(cat CODEX_START_PROMPT.md)"
3) As Codex generates files, keep evidence/ read-only and migrate secrets separately.
EOF
```

**How to use it**

1. Put that script at repo root as `bootstrap-nixos-migration-repo.sh`
2. `chmod +x bootstrap-nixos-migration-repo.sh`
3. Run: `./bootstrap-nixos-migration-repo.sh --lock` (optional `--force`)


## Related Docs
- [Repository Index](../../README.md)
- [Primer Track Start](./01-debian-source-export.md)
- [Advanced Track Start](../advanced/00-workstation-setup.md)
- [Next Primer Doc](./03-basic-nixos-ops.md)
