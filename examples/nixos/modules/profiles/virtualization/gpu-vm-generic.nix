{ config, lib, pkgs, ... }:

let
  cfg = config.example;
  vm = cfg.virtualization.gpuVm;
in
lib.mkIf vm.enable {
  networking.networkmanager.ensureProfiles.profiles = {
    "${vm.bridgeName}" = {
      connection = {
        id = vm.bridgeName;
        type = "bridge";
        interface-name = vm.bridgeName;
        autoconnect = true;
      };
      bridge.stp = false;
      ipv4.method = "auto";
      ipv6.method = "auto";
    };

    "${vm.bridgeName}-slave-${vm.bridgeInterface}" = {
      connection = {
        id = "${vm.bridgeName}-slave-${vm.bridgeInterface}";
        type = "ethernet";
        interface-name = vm.bridgeInterface;
        master = vm.bridgeName;
        slave-type = "bridge";
        autoconnect = true;
      };
      ipv4.method = "disabled";
      ipv6.method = "ignore";
    };
  };

  assertions = [
    {
      assertion = builtins.match "^/.+$" vm.nvramPath != null;
      message = "example.virtualization.gpuVm.nvramPath must be an absolute path.";
    }
  ];

  systemd.tmpfiles.rules = [
    "d ${vm.storageDir} 0755 root root -"
    "d ${builtins.dirOf vm.nvramPath} 0755 root root -"
  ];

  environment.etc."example/gpu-vm/README".text = ''
    GPU VM profile is enabled in generic mode.

    Domain placeholder:
      ${vm.domainName}

    Add your guest definition privately using local paths and PCI IDs.
    This public example intentionally ships no real domain XML, UUID, disk paths,
    or USB passthrough mappings.
  '';

  environment.systemPackages = with pkgs; [
    libvirt
    qemu
    virt-manager
  ];
}
