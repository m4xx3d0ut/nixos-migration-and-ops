# Step 3 — GPU workstation module set (NVIDIA + containers + CUDA ergonomics)

_Track: Advanced 4/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./02-multi-host-flake-layout.md) | [Next](./04-k8s-lab-host.md)_


This step turns “GPU on NixOS” into **two clean, composable profiles**:

1. **Driver + graphics stack** (works for desktop + headless compute)
2. **GPU in containers** (CDI-based, works with Docker/Podman)

And we keep CUDA/toolchains where they belong: **devShells**, not global installs.

---

## 3.0 Decide your baseline knobs

### NVIDIA (most common lab/workstation)

Minimum enablement is:

* `hardware.graphics.enable = true` (renamed from `hardware.opengl.enable` in 24.11) ([NixOS Wiki][1])
* add `"nvidia"` to `services.xserver.videoDrivers` ([NixOS Wiki][1])
* choose `hardware.nvidia.open = true|false` (required since driver 560; open modules only support Turing+; some datacenter GPUs require open) ([NixOS Wiki][1])
* enable KMS for Wayland: `hardware.nvidia.modesetting.enable = true` ([NixOS Wiki][1])

### AMD (if/when)

Basic acceleration is just:

```nix
hardware.graphics = { enable = true; enable32Bit = true; };
```

([NixOS Wiki][2])

---

## 3.1 Profile: `modules/profiles/gpu-nvidia.nix`

Create `modules/profiles/gpu-nvidia.nix`:

```nix
{ config, lib, pkgs, ... }:

{
  # Needed for graphics acceleration; name changed from hardware.opengl.enable in 24.11
  hardware.graphics = {
    enable = true;
    # enable32Bit = true; # uncomment if you need Steam/32-bit GL/Vulkan
  };

  # Load NVIDIA for Xorg/Wayland sessions
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    # Wayland strongly prefers KMS
    modesetting.enable = lib.mkDefault true;

    # Since driver 560 you must choose open vs proprietary kernel modules.
    # Open modules are preferred, but require Turing+ GPUs.
    open = lib.mkDefault true; # flip to false if you have pre-Turing or hit regressions

    # Optional tools
    nvidiaSettings = lib.mkDefault true;

    # Power mgmt can help some resume corruption, but can also break suspend on some setups.
    powerManagement.enable = lib.mkDefault false;
    powerManagement.finegrained = lib.mkDefault false;

    # Optional: pin a driver branch (stable is default)
    # package = config.boot.kernelPackages.nvidiaPackages.production;
    # package = config.boot.kernelPackages.nvidiaPackages.beta;
    # package = config.boot.kernelPackages.nvidiaPackages.legacy_470;
  };

  environment.systemPackages = with pkgs; [
    pciutils
    # nvtopPackages.nvidia  # nice-to-have if you want GPU utilization in TUI
  ];
}
```

Why these defaults:

* `hardware.nvidia.open` is now an explicit decision point in modern drivers ([NixOS Wiki][1])
* KMS (`modesetting.enable`) is the “good Wayland path” ([NixOS Wiki][1])
* Open modules are preferred long-term, but are not universal; you may need `open = false` on older GPUs or if you hit broken acceleration ([NixOS Wiki][1])

---

## 3.2 Profile: `modules/profiles/gpu-nvidia-containers.nix` (CDI)

NixOS has moved to **CDI** for NVIDIA device injection. With `hardware.nvidia-container-toolkit.enable = true`, you typically **do not** use `--gpus all` anymore; you use `--device nvidia.com/gpu=all`. ([NixOS Discourse][3])

Create `modules/profiles/gpu-nvidia-containers.nix`:

```nix
{ config, lib, pkgs, ... }:

{
  hardware.nvidia-container-toolkit.enable = true;

  # Docker: enable CDI feature flag (rootful or rootless)
  virtualisation.docker.daemon.settings.features.cdi = lib.mkDefault true;
  # If you use rootless docker:
  # virtualisation.docker.rootless.daemon.settings.features.cdi = true;
}
```

## How you run it day-to-day

### Docker (rootful) sanity test

```bash
docker run --rm --device nvidia.com/gpu=all nvidia/cuda:12.1.0-base-ubuntu22.04 nvidia-smi
```

Using `--device nvidia.com/gpu=all` is the key difference under CDI. ([NixOS Discourse][3])

### Docker Compose: switch from “nvidia” driver to “cdi”

The official Docker wiki shows the shape (example uses `device_ids: nvidia.com/gpu=all`). ([NixOS Wiki][4])

### Quick troubleshooting checks

* CDI spec exists:

  ```bash
  ls -l /var/run/cdi/nvidia-container-toolkit.json
  ```
* If it’s weird after a driver update, a **reboot** often matters (CDI generator sees the driver state). ([NixOS Discourse][3])

---

## 3.3 Wire these profiles into your suites

Update `lib/suites.nix` so GPU is just a suite selection:

```nix
{ }:
{
  # ...

  gpuWorkstation = [
    ../modules/profiles/gpu-nvidia.nix
    ../modules/profiles/gpu-nvidia-containers.nix
  ];

  gpuNode = [
    ../modules/roles/gpu-node.nix
    ../modules/profiles/gpu-nvidia.nix
    ../modules/profiles/gpu-nvidia-containers.nix
    ../modules/profiles/containers-podman.nix
    ../modules/profiles/observability.nix
  ];
}
```

Then on a host, you just include `suites.base ++ suites.workstation ++ suites.gpuWorkstation`.

---

## 3.4 CUDA “advanced dev” pattern: keep it in devShells + enable the CUDA cache

Two high-signal points from the official CUDA page:

* There’s a dedicated CUDA binary cache you can add (saves huge build time). ([NixOS Wiki][5])
* If you need CUDA-enabled builds from nixpkgs, you can import nixpkgs with `cudaSupport = true` (often in a devShell, not system-wide). ([NixOS Wiki][5])

### Add CUDA cache (system-wide)

```nix
nix.settings = {
  substituters = [ "https://cache.nixos-cuda.org" ];
  trusted-public-keys = [ "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M=" ];
};
```

([NixOS Wiki][5])

### Prefer per-project CUDA devShell (example shape)

Import nixpkgs with:

* `config.allowUnfree = true`
* `config.cudaSupport = true`
* `config.cudaVersion = "12"`

That pattern is shown on the CUDA wiki (even though parts of the page are flagged “outdated”, the import knobs and cache are the key stable ideas). ([NixOS Wiki][5])

---

## 3.5 Pinning strategy (because NVIDIA updates can be spicy)

You have three “normal” levels:

1. **Default stable branch** (lowest friction) ([NixOS Wiki][1])
2. Switch to `production` or `beta` driver packages when needed ([NixOS Wiki][1])
3. Hard pin a specific driver version with `mkDriver` if you need exact behavior across kernel bumps ([NixOS Wiki][1])

---

## 3.6 Ops checklist after any update

1. `nvidia-smi` works (host)
2. GUI stack ok (if applicable)
3. Container injection works:

   * Docker: `--device nvidia.com/gpu=all … nvidia-smi` ([NixOS Discourse][3])
4. If using Wayland: ensure `hardware.nvidia.modesetting.enable = true` is still set ([NixOS Wiki][1])
5. If suspend breaks: keep `powerManagement.enable = false` unless you’re specifically chasing resume corruption ([nixos.wiki][6])

---

[1]: https://wiki.nixos.org/wiki/NVIDIA "NVIDIA - Official NixOS Wiki"
[2]: https://wiki.nixos.org/wiki/AMD_GPU "AMD GPU - Official NixOS Wiki"
[3]: https://discourse.nixos.org/t/nvidia-docker-container-runtime-doesnt-detect-my-gpu/51336 "Nvidia docker container runtime doesn't detect my gpu - Help - NixOS Discourse"
[4]: https://wiki.nixos.org/wiki/Docker "Docker - Official NixOS Wiki"
[5]: https://wiki.nixos.org/wiki/CUDA "CUDA - Official NixOS Wiki"
[6]: https://nixos.wiki/wiki/Nvidia "Nvidia - NixOS Wiki"

## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./04-k8s-lab-host.md)
