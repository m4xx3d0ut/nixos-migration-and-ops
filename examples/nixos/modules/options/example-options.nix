{ lib, hostVars ? {}, config, ... }:

let
  inherit (lib) attrByPath mkOption types;

  defaultFrom = path: fallback: attrByPath path fallback hostVars;
in
{
  options.example = {
    identity = {
      hostName = mkOption {
        type = types.str;
        default = defaultFrom [ "hostName" ] "example-workstation";
        description = "Example host name used by this sanitized template.";
      };

      userName = mkOption {
        type = types.str;
        default = defaultFrom [ "userName" ] "example-user";
        description = "Primary local user for workstation and Home Manager examples.";
      };

      userGroup = mkOption {
        type = types.str;
        default = defaultFrom [ "userGroup" ] "example-user";
        description = "Primary group for the example user.";
      };

      userHome = mkOption {
        type = types.str;
        default = defaultFrom [ "userHome" ] "/home/example-user";
        description = "Home directory for the example user.";
      };

      timeZone = mkOption {
        type = types.str;
        default = "UTC";
        description = "System timezone for the example host.";
      };

      locale = mkOption {
        type = types.str;
        default = "en_US.UTF-8";
        description = "Default locale for the example host.";
      };
    };

    features = {
      desktopEnable = mkOption {
        type = types.bool;
        default = true;
        description = "Enable desktop profile module.";
      };

      devWorkstationEnable = mkOption {
        type = types.bool;
        default = true;
        description = "Enable developer workstation baseline packages/tools.";
      };
    };

    nix = {
      allowUnfree = mkOption {
        type = types.bool;
        default = false;
        description = "Allow unfree packages in this example.";
      };

      gcAutomatic = mkOption {
        type = types.bool;
        default = true;
        description = "Enable automatic Nix garbage collection.";
      };

      gcRetention = mkOption {
        type = types.str;
        default = "14d";
        description = "Retention period used by automatic GC.";
      };

      substituters = mkOption {
        type = types.listOf types.str;
        default = [ "https://cache.nixos.org/" ];
        description = "Trusted binary cache URLs.";
      };

      trustedPublicKeys = mkOption {
        type = types.listOf types.str;
        default = [
          "cache.nixos.org-1:6NCHdD59X431o0gWypbVQMW6Qb0A+2f3M9hM7kN7mjo="
        ];
        description = "Trusted binary cache public keys.";
      };
    };

    virtualization = {
      vfio = {
        enable = mkOption {
          type = types.bool;
          default = false;
          description = "Enable VFIO/libvirt passthrough baseline.";
        };

        pciIds = mkOption {
          type = types.listOf types.str;
          default = [ ];
          example = [ "10de:2684" "10de:22ba" ];
          description = "PCI IDs bound to vfio-pci.";
        };

        iommuMode = mkOption {
          type = types.enum [ "intel" "amd" ];
          default = "intel";
          description = "IOMMU kernel mode for the host CPU vendor.";
        };

        ignoreMsrs = mkOption {
          type = types.bool;
          default = true;
          description = "Whether to set kvm.ignore_msrs=1 for broader guest compatibility.";
        };

        extraTmpDirs = mkOption {
          type = types.listOf types.str;
          default = [ "VMs" "OsImages" "libvirt" ];
          description = "Per-user directories created for virtualization assets.";
        };
      };

      gpuVm = {
        enable = mkOption {
          type = types.bool;
          default = false;
          description = "Enable generic GPU VM helper profile (disabled by default).";
        };

        domainName = mkOption {
          type = types.str;
          default = "vm-gpu";
          description = "Generic VM domain name used by the helper profile.";
        };

        storageDir = mkOption {
          type = types.str;
          default = "/var/lib/libvirt/images";
          description = "Directory for guest disk images.";
        };

        nvramPath = mkOption {
          type = types.str;
          default = "/var/lib/libvirt/qemu/nvram/vm-gpu_VARS.fd";
          description = "Path to UEFI NVRAM file for the guest.";
        };

        bridgeName = mkOption {
          type = types.str;
          default = "br0";
          description = "Linux bridge name for VM networking.";
        };

        bridgeInterface = mkOption {
          type = types.str;
          default = "eno1";
          description = "Host interface enslaved into the VM bridge.";
        };
      };
    };

    tunnels.autossh = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Enable generic autossh reverse tunnel service template.";
      };

      name = mkOption {
        type = types.str;
        default = "example-autossh-tunnel";
        description = "Systemd service name for the tunnel.";
      };

      localUser = mkOption {
        type = types.str;
        default = defaultFrom [ "userName" ] "example-user";
        description = "Local user that runs autossh.";
      };

      identityFile = mkOption {
        type = types.str;
        default = "/home/example-user/.ssh/id_ed25519";
        description = "Path to SSH key used by autossh.";
      };

      remoteUser = mkOption {
        type = types.str;
        default = "tunnel-user";
        description = "Remote SSH user.";
      };

      remoteHost = mkOption {
        type = types.str;
        default = "example.net";
        description = "Remote SSH host for reverse tunnel endpoint.";
      };

      remotePort = mkOption {
        type = types.port;
        default = 22;
        description = "Remote SSH port.";
      };

      reverseForwards = mkOption {
        type = types.listOf types.str;
        default = [ "6666:localhost:22" ];
        description = "List of reverse forwards in <remote>:<local-host>:<local-port> format.";
      };

      monitorPort = mkOption {
        type = types.int;
        default = 0;
        description = "autossh monitor port. Use 0 to disable monitor port.";
      };
    };

    liveUsb = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Enable live USB persistence and migration helper settings.";
      };

      persistLabel = mkOption {
        type = types.str;
        default = "NIXPERSIST";
        description = "Filesystem label used for persistence partition.";
      };

      persistMountPoint = mkOption {
        type = types.str;
        default = "/home/nixos/persist";
        description = "Mountpoint for live USB persistence partition.";
      };

      authorizedKeys = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Public keys for the live `nixos` user. Keep empty by default.";
      };

      seedRepoPath = mkOption {
        type = types.str;
        default = "/etc/example-migration-repo";
        description = "Path where the example repo is embedded on live media.";
      };

      enableRawEfi = mkOption {
        type = types.bool;
        default = true;
        description = "Expose raw-efi image output in the example flake.";
      };

      enableIso = mkOption {
        type = types.bool;
        default = true;
        description = "Expose ISO output in the example flake.";
      };
    };

    opinionated = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Enable explicit opinionated package/plugin choices profile.";
      };

      desktopAppsEnable = mkOption {
        type = types.bool;
        default = true;
        description = "Install opinionated desktop apps when opinionated profile is enabled.";
      };

      nvimProfileEnable = mkOption {
        type = types.bool;
        default = true;
        description = "Enable opinionated Neovim package set when opinionated profile is enabled.";
      };

      tmuxProfileEnable = mkOption {
        type = types.bool;
        default = true;
        description = "Enable opinionated tmux tooling when opinionated profile is enabled.";
      };

      gnomeTweaksEnable = mkOption {
        type = types.bool;
        default = true;
        description = "Enable opinionated GNOME extras when opinionated profile is enabled.";
      };

      notes = mkOption {
        type = types.listOf types.str;
        default = [
          "Opinionated plugin and app selections reflect one workstation workflow."
          "Treat this profile as an opt-in baseline, not universal best practice."
        ];
        description = "Human-readable guidance shown in docs/comments.";
      };
    };
  };

  config = {
    assertions = [
      {
        assertion = lib.hasPrefix "/home/" config.example.identity.userHome;
        message = "example.identity.userHome must be an absolute /home path.";
      }
      {
        assertion = (!config.example.virtualization.vfio.enable) || (config.example.virtualization.vfio.pciIds != [ ]);
        message = "Set example.virtualization.vfio.pciIds when enabling VFIO.";
      }
      {
        assertion = (!config.example.virtualization.gpuVm.enable) || config.example.virtualization.vfio.enable;
        message = "example.virtualization.gpuVm.enable requires example.virtualization.vfio.enable.";
      }
      {
        assertion = (!config.example.tunnels.autossh.enable) || (config.example.tunnels.autossh.remoteHost != "example.net");
        message = "Set a real remote host before enabling autossh tunnel template.";
      }
    ];
  };
}
