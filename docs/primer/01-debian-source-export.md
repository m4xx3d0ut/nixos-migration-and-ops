# NixOS Migration

_Track: Primer 1/4 | [Repository Index](../../README.md) | [Advanced Track](../advanced/00-workstation-setup.md) | [Next](./02-build-host-bootstrap.md)_


A “Codex-first” migration approach from Debian to NixOS by shipping a repo-shaped artifact that contains:
1. **evidence/** (what Codex should read, but not edit)
2. **AGENTS.md** at repo root (what Codex auto-loads as instructions) ([OpenAI Developers][1])
3. **README.md** + a “starter prompt” file to kick off planning

Codex will automatically read `AGENTS.md` before doing any work, and it composes instruction files from repo root down to the working dir. ([OpenAI Developers][1])

Below is a practical layout + a Debian-side export script that produces a single tar archive.

---

## Target archive layout (what you unpack into a new git repo)

```
.
├── AGENTS.md
├── README.md
├── CODEX_START_PROMPT.md
└── evidence/
    ├── apt/
    │   ├── manual.txt
    │   ├── manual_noncore.txt
    │   ├── dpkg.tsv
    │   └── sources/
    ├── etc/                         # filtered /etc snapshot (no host keys by default)
    ├── home/
    │   └── <user>/                  # dotfiles + key config dirs (no private keys by default)
    ├── systemd/
    │   ├── etc-systemd-system/      # /etc/systemd/system
    │   ├── user-units/              # ~/.config/systemd/user
    │   ├── enabled-unit-files.txt
    │   └── tunnel-grep.txt
    ├── libvirt/
    │   ├── domains/*.xml
    │   ├── networks/*.xml
    │   ├── pools/*.xml
    │   ├── etc-libvirt/
    │   └── nvram/
    ├── hardware/
    │   ├── lspci-nn.txt
    │   ├── lsblk.json
    │   ├── iommu-groups.txt
    │   └── cmdline.txt
    └── fs/
        ├── df.txt
        ├── findmnt.txt
        └── fstab
```

This gives Codex enough to:

* map apt “manual” packages → nixpkgs equivalents,
* translate your systemd tunnel units → `systemd.services.*`,
* reproduce libvirt + VFIO needs, while keeping secrets out by default.

---

## Debian export script (run on the old Debian box)

Save as `export-debian-to-nixos-tar.sh`, `chmod +x`, run with `sudo`.

```bash
#!/usr/bin/env bash
set -euo pipefail
umask 077

# export-debian-to-nixos-tar.sh
# Creates a repo-shaped tarball for NixOS migration planning.

INCLUDE_SECRETS=0
OUT=""
USERS_CSV=""
HOST="$(hostname -s || echo debian)"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
WORKDIR="$(mktemp -d)"
ROOT="${WORKDIR}/${HOST}-${TS}"

cleanup() { rm -rf "${WORKDIR}"; }
trap cleanup EXIT

usage() {
  cat <<'EOF'
Usage:
  sudo ./export-debian-to-nixos-tar.sh [--out /path/export.tar.zst] [--users user1,user2] [--include-secrets]

Notes:
  - Default excludes common secret material (SSH host keys, /etc/shadow, NetworkManager secrets, private keys).
  - Use --include-secrets only if you understand the risk; prefer migrating secrets separately (sops/age, etc).
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --users) USERS_CSV="$2"; shift 2 ;;
    --include-secrets) INCLUDE_SECRETS=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; usage; exit 2 ;;
  esac
done

if [[ -z "${OUT}" ]]; then
  OUT="./debian-export-${HOST}-${TS}.tar.zst"
fi

mkdir -p "${ROOT}/evidence"/{apt/sources,etc,home,systemd,libvirt,hardware,fs}

# ----------------------------
# Write Codex-facing files
# ----------------------------
cat > "${ROOT}/AGENTS.md" <<'EOF'
# Migration planning instructions (Debian -> NixOS)

You are working in a repo generated from a Debian system export.

## Hard rules
- Treat `evidence/` as read-only. Do not rewrite or “clean up” evidence files.
- Do not invent configuration. If something is unclear, say what evidence is missing and propose how to collect it.
- Do not include private keys or secrets in generated Nix files. If evidence indicates secrets exist, create a separate `docs/secrets-migration.md` checklist.
- Prefer NixOS stable + pinned nixpkgs in a flake, with host-specific modules.

## What to produce in this repo
1) `flake.nix` + `flake.lock` (pinned nixpkgs)
2) `nixos/hosts/<host>/configuration.nix` and `hardware-configuration.nix` (placeholder ok if not derivable)
3) `nixos/modules/` for:
   - GNOME desktop enablement
   - systemd SSH tunnel services (translate from evidence/systemd)
   - libvirt/virt-manager host config + VFIO/IOMMU notes
4) `docs/plan.md` with:
   - parity checklist vs Debian (packages/services/users)
   - migration steps (install method, data moves, rollback strategy)
   - risks and mitigations (esp. VFIO + eGPU)
5) `docs/package-map.md` mapping Debian packages -> nixpkgs names (use evidence/apt/*)

## Evidence locations
- Apt packages: `evidence/apt/`
- Systemd units: `evidence/systemd/`
- Libvirt: `evidence/libvirt/`
- Hardware/VFIO clues: `evidence/hardware/`

Start by summarizing what the Debian system looks like from evidence, then generate a concrete NixOS plan and initial config scaffolding.
EOF

cat > "${ROOT}/CODEX_START_PROMPT.md" <<'EOF'
Read AGENTS.md, then:
1) Summarize the exported Debian system from evidence/ (desktop stack, packages, tunnels, libvirt layout, VFIO clues).
2) Create a migration plan (docs/plan.md) with phases and rollback points.
3) Generate a NixOS flake skeleton and host config scaffolding that targets parity.
4) Translate systemd SSH tunnel units into NixOS systemd.services.
5) Add a VFIO/libvirt section that calls out exact evidence needed for GPU passthrough + disk binding, and what to pin for stability.
EOF

cat > "${ROOT}/README.md" <<EOF
# Debian -> NixOS migration evidence bundle (${HOST} @ ${TS})

This repo is an export bundle from a Debian system intended for planning a stable, reproducible NixOS rebuild.

## Start a Codex session (recommended safe mode)
- Use read-only sandbox and approvals:

  codex --sandbox read-only --ask-for-approval on-request "\$(cat CODEX_START_PROMPT.md)"

Codex reads AGENTS.md automatically before doing any work.

## Evidence
All captured data is under ./evidence/

## Secrets
This bundle was created with INCLUDE_SECRETS=${INCLUDE_SECRETS}.
If INCLUDE_SECRETS=0, common secret locations were excluded by default.
EOF

# ----------------------------
# Select users to capture
# ----------------------------
get_users_default() {
  # UID>=1000, real home under /home, exclude nobody-ish
  awk -F: '($3>=1000)&&($6 ~ /^\/home\//){print $1}' /etc/passwd
}

if [[ -n "${USERS_CSV}" ]]; then
  IFS=',' read -r -a USERS <<< "${USERS_CSV}"
else
  mapfile -t USERS < <(get_users_default)
fi

# ----------------------------
# Helper: copy a path into evidence/ preserving parents
# ----------------------------
copy_path() {
  local src="$1"
  local dst_base="$2"
  if [[ -e "${src}" ]]; then
    mkdir -p "${dst_base}"
    # Preserve symlinks/permissions; copy into destination keeping full path relative
    ( cd / && tar -cpf - "${src#/}" ) | ( cd "${dst_base}" && tar -xpf - )
  fi
}

# ----------------------------
# Apt evidence
# ----------------------------
if command -v apt-mark >/dev/null 2>&1; then
  apt-mark showmanual | sort -u > "${ROOT}/evidence/apt/manual.txt" || true
fi

# dpkg inventory with priority/section/version for filtering
dpkg-query -W -f='${Package}\t${Version}\t${Priority}\t${Section}\n' \
  | sort -u > "${ROOT}/evidence/apt/dpkg.tsv" || true

# manual_noncore = manual intersect packages with Priority not in required/important/standard
if [[ -s "${ROOT}/evidence/apt/manual.txt" && -s "${ROOT}/evidence/apt/dpkg.tsv" ]]; then
  awk -F'\t' '($3!="required" && $3!="important" && $3!="standard"){print $1}' \
    "${ROOT}/evidence/apt/dpkg.tsv" | sort -u > "${WORKDIR}/notcore.txt"
  comm -12 "${ROOT}/evidence/apt/manual.txt" "${WORKDIR}/notcore.txt" \
    > "${ROOT}/evidence/apt/manual_noncore.txt" || true
fi

# apt sources
copy_path "/etc/apt/sources.list" "${ROOT}/evidence/apt/sources"
copy_path "/etc/apt/sources.list.d" "${ROOT}/evidence/apt/sources"
copy_path "/etc/apt/preferences" "${ROOT}/evidence/apt/sources"
copy_path "/etc/apt/preferences.d" "${ROOT}/evidence/apt/sources"

# ----------------------------
# /etc snapshot (filtered unless include-secrets)
# ----------------------------
ETC_DST="${ROOT}/evidence/etc"
mkdir -p "${ETC_DST}"

# Exclusions: avoid leaking secrets by default
EXCLUDES=(
  "--exclude=etc/ssh/ssh_host_*"
  "--exclude=etc/shadow"
  "--exclude=etc/gshadow"
  "--exclude=etc/ssl/private"
  "--exclude=etc/NetworkManager/system-connections"
)

if [[ "${INCLUDE_SECRETS}" -eq 1 ]]; then
  EXCLUDES=()
fi

# Copy /etc into evidence/etc/etc/...
( cd / && tar -cpf - "${EXCLUDES[@]}" etc ) | ( cd "${ETC_DST}" && tar -xpf - )

# ----------------------------
# systemd units + service state
# ----------------------------
copy_path "/etc/systemd/system" "${ROOT}/evidence/systemd/etc-systemd-system"
if command -v systemctl >/dev/null 2>&1; then
  systemctl list-unit-files --state=enabled > "${ROOT}/evidence/systemd/enabled-unit-files.txt" || true
  systemctl list-units --type=service --state=running > "${ROOT}/evidence/systemd/running-services.txt" || true
fi

# Per-user systemd units + dotfiles
for u in "${USERS[@]}"; do
  home_dir="$(getent passwd "${u}" | cut -d: -f6 || true)"
  [[ -n "${home_dir}" && -d "${home_dir}" ]] || continue

  u_dst="${ROOT}/evidence/home/${u}"
  mkdir -p "${u_dst}"

  # Copy common rc files
  for f in .bashrc .profile .bash_profile .zshrc .zprofile .zshenv .vimrc .tmux.conf .gitconfig; do
    [[ -f "${home_dir}/${f}" ]] && copy_path "${home_dir}/${f}" "${u_dst}"
  done

  # Copy select config dirs useful for parity (desktop + tunnels)
  for d in \
    ".config/systemd/user" \
    ".config/autostart" \
    ".config/gtk-3.0" \
    ".config/gtk-4.0" \
    ".config/gnome-shell" \
    ".config/dconf" \
    ".local/share/applications" \
    ".ssh/config"
  do
    [[ -e "${home_dir}/${d}" ]] && copy_path "${home_dir}/${d}" "${u_dst}"
  done

  # Exclude private keys unless include-secrets
  if [[ "${INCLUDE_SECRETS}" -eq 0 ]]; then
    rm -f "${u_dst}/${home_dir#/}/.ssh/id_"* 2>/dev/null || true
    rm -rf "${u_dst}/${home_dir#/}/.gnupg" 2>/dev/null || true
  fi

  # Capture user units in a central place too
  if [[ -d "${home_dir}/.config/systemd/user" ]]; then
    mkdir -p "${ROOT}/evidence/systemd/user-units/${u}"
    ( cd / && tar -cpf - "${home_dir#/}/.config/systemd/user" ) \
      | ( cd "${ROOT}/evidence/systemd/user-units/${u}" && tar -xpf - )
  fi
done

# Grep for likely tunnel units (ssh/autossh)
grep -RIn --binary-files=without-match -E '\b(autossh|ssh)\b.*\b(-N|-L|-R|-D)\b' \
  "${ROOT}/evidence/systemd" "${ROOT}/evidence/home" \
  > "${ROOT}/evidence/systemd/tunnel-grep.txt" || true

# ----------------------------
# libvirt / virt-manager evidence
# ----------------------------
if command -v virsh >/dev/null 2>&1; then
  mkdir -p "${ROOT}/evidence/libvirt"/{domains,networks,pools}
  while IFS= read -r dom; do
    [[ -n "${dom}" ]] || continue
    virsh dumpxml "${dom}" > "${ROOT}/evidence/libvirt/domains/${dom}.xml" || true
  done < <(virsh list --all --name || true)

  while IFS= read -r net; do
    [[ -n "${net}" ]] || continue
    virsh net-dumpxml "${net}" > "${ROOT}/evidence/libvirt/networks/${net}.xml" || true
  done < <(virsh net-list --all --name || true)

  while IFS= read -r pool; do
    [[ -n "${pool}" ]] || continue
    virsh pool-dumpxml "${pool}" > "${ROOT}/evidence/libvirt/pools/${pool}.xml" || true
  done < <(virsh pool-list --all --name || true)
fi

copy_path "/etc/libvirt" "${ROOT}/evidence/libvirt/etc-libvirt"
copy_path "/var/lib/libvirt/qemu/nvram" "${ROOT}/evidence/libvirt/nvram"

# ----------------------------
# hardware / VFIO clues
# ----------------------------
uname -a > "${ROOT}/evidence/hardware/uname.txt" || true
cat /etc/os-release > "${ROOT}/evidence/hardware/os-release.txt" || true
cat /proc/cmdline > "${ROOT}/evidence/hardware/cmdline.txt" || true

if command -v lspci >/dev/null 2>&1; then
  lspci -nn > "${ROOT}/evidence/hardware/lspci-nn.txt" || true
fi
if command -v lsblk >/dev/null 2>&1; then
  lsblk -a -o NAME,KNAME,PATH,MODEL,SERIAL,WWN,SIZE,TYPE,FSTYPE,MOUNTPOINT,UUID,PARTUUID -J \
    > "${ROOT}/evidence/hardware/lsblk.json" 2>/dev/null || lsblk -a > "${ROOT}/evidence/hardware/lsblk.txt" || true
fi
if [[ -d /sys/kernel/iommu_groups ]]; then
  find /sys/kernel/iommu_groups -type l -maxdepth 4 -print \
    > "${ROOT}/evidence/hardware/iommu-groups.txt" 2>/dev/null || true
fi

# ----------------------------
# filesystem structure
# ----------------------------
df -hT > "${ROOT}/evidence/fs/df.txt" || true
if command -v findmnt >/dev/null 2>&1; then
  findmnt -a > "${ROOT}/evidence/fs/findmnt.txt" || true
fi
copy_path "/etc/fstab" "${ROOT}/evidence/fs"
copy_path "/etc/crypttab" "${ROOT}/evidence/fs"

# ----------------------------
# Create tarball
# ----------------------------
cd "${WORKDIR}"

if command -v zstd >/dev/null 2>&1; then
  # Prefer tar --zstd if supported; otherwise stream.
  if tar --help 2>/dev/null | grep -q -- '--zstd'; then
    tar --zstd -cf "${OUT}" "$(basename "${ROOT}")"
  else
    tar -cf - "$(basename "${ROOT}")" | zstd -T0 -19 -o "${OUT}"
  fi
else
  # fallback gzip
  OUT_GZ="${OUT%.zst}.tar.gz"
  tar -czf "${OUT_GZ}" "$(basename "${ROOT}")"
  OUT="${OUT_GZ}"
fi

echo "Wrote: ${OUT}"
echo "Next (on dev box):"
echo "  mkdir -p migration-repo && cd migration-repo"
echo "  tar -xf ${OUT} --strip-components=1"
echo "  git init"
echo "  codex --sandbox read-only --ask-for-approval on-request \"\$(cat CODEX_START_PROMPT.md)\""
```

### Why the “read-only + approval” Codex invocation?

Codex CLI supports `--sandbox read-only|workspace-write|danger-full-access` and `--ask-for-approval ...` so you can keep the agent from doing anything risky while it’s just planning. ([OpenAI Developers][2])

---

## What you’ll get out of this (in practice)

* A **package inventory** in `evidence/apt/` with:

  * `manual.txt` (what was explicitly installed)
  * `manual_noncore.txt` (manual minus required/important/standard—usually closer to “apps + CLI tools”)
* All custom system/service definitions in `evidence/systemd/` plus a “tunnel grep” to find ssh/autossh flags.
* Libvirt domains/networks/pools exported as XML, plus `nvram/` and `/etc/libvirt/` snapshots.
* Hardware and VFIO signals (cmdline, lspci, IOMMU groups, lsblk-by-identity data).

---

## Small but important notes (so this doesn’t bite you)

### 1) Secrets handling

Default behavior excludes common secret hotspots (host SSH keys, shadow, NM connection secrets, private keys). If you *must* include them, `--include-secrets` exists—but I’d strongly recommend keeping secrets out of the planning repo and migrating via sops/age later.

### 2) GNOME parity

GNOME state is mostly dconf; copying `~/.config/dconf` helps, but it won’t be “perfectly reproducible” in the Nix sense. This export is aimed at **functional parity**, not pixel-perfect desktop state.

### 3) VM disks

This script intentionally avoids VM disk images. For your “dedicated drive bound to the VM”, the key is to capture:

* disk identity (`/dev/disk/by-id/...`) from `lsblk.json`,
* libvirt XML showing how it’s attached.

---

## Codex instruction mechanism (why AGENTS.md works)

Codex reads `AGENTS.md` before doing work and composes an instruction chain from global + repo + subdir overrides. ([OpenAI Developers][1])
So dropping `AGENTS.md` at repo root is the simplest “ship instructions in the tarball” mechanism.

---

[1]: https://developers.openai.com/codex/guides/agents-md "Custom instructions with AGENTS.md"
[2]: https://developers.openai.com/codex/cli/reference/ "Command line options"



## Related Docs
- [Repository Index](../../README.md)
- [Primer Track Start](./01-debian-source-export.md)
- [Advanced Track Start](../advanced/00-workstation-setup.md)
- [Next Primer Doc](./02-build-host-bootstrap.md)
