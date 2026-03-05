{ lib, ... }:

{
  imports = [
    ./hardware-configuration.example.nix
    ../../modules/options/example-options.nix
    ../../modules/core/base.nix
    ../../modules/core/nix-host-settings.nix
    ../../modules/profiles/workstation/dev-workstation.nix
    ../../modules/profiles/workstation/opinionated.nix
    ../../modules/profiles/desktop/gnome-desktop.nix
    ../../modules/profiles/virtualization/libvirt-vfio.nix
    ../../modules/profiles/virtualization/gpu-vm-generic.nix
    ../../modules/profiles/network/autossh-tunnel-template.nix
  ];

  boot.loader = {
    systemd-boot.enable = true;
    grub.enable = false;
    efi = {
      canTouchEfiVariables = true;
      efiSysMountPoint = "/boot/efi";
    };
  };

  # High-signal defaults. Override in your own host module or flake specialArgs.
  example.identity = {
    hostName = lib.mkDefault "example-workstation";
    userName = lib.mkDefault "example-user";
    userGroup = lib.mkDefault "example-user";
    userHome = lib.mkDefault "/home/example-user";
    timeZone = lib.mkDefault "UTC";
    locale = lib.mkDefault "en_US.UTF-8";
  };

  example.features = {
    desktopEnable = true;
    devWorkstationEnable = true;
  };

  # Keep high-risk/specialized features disabled until explicitly configured.
  example.virtualization.vfio.enable = false;
  example.virtualization.gpuVm.enable = false;
  example.tunnels.autossh.enable = false;

  # Opinionated tooling and plugin picks are optional by design.
  example.opinionated.enable = false;
}
