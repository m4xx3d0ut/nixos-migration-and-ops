{ config, lib, pkgs, ... }:

let
  cfg = config.example;
  vfio = cfg.virtualization.vfio;

  vfioIdsCsv = lib.concatStringsSep "," vfio.pciIds;
  iommuParam = if vfio.iommuMode == "amd" then "amd_iommu=on" else "intel_iommu=on";
in
lib.mkIf vfio.enable {
  boot.extraModprobeConfig = lib.optionalString (vfio.pciIds != [ ]) ''
    options vfio-pci ids=${vfioIdsCsv}
  '';

  boot.kernelModules = [
    "vfio"
    "vfio_pci"
    "vfio_iommu_type1"
  ];

  boot.initrd.availableKernelModules = [
    "nvme"
    "ahci"
    "xhci_pci"
    "vfio"
    "vfio_pci"
    "vfio_iommu_type1"
  ];

  boot.kernelParams =
    [
      iommuParam
      "iommu=pt"
    ]
    ++ lib.optionals vfio.ignoreMsrs [ "kvm.ignore_msrs=1" ]
    ++ lib.optionals (vfio.pciIds != [ ]) [ "vfio-pci.ids=${vfioIdsCsv}" ];

  virtualisation.libvirtd = {
    enable = true;
    onBoot = "start";
    qemu.package = pkgs.qemu;
  };

  virtualisation.spiceUSBRedirection.enable = true;

  environment.systemPackages = with pkgs; [
    OVMF
    bridge-utils
    qemu
    virt-manager
    virt-viewer
  ];

  systemd.tmpfiles.rules =
    [ "d /var/lib/libvirt/images/pool 0711 root root 30d" ]
    ++ map (dir: "d ${cfg.identity.userHome}/${dir} 0755 ${cfg.identity.userName} ${cfg.identity.userGroup} 30d") vfio.extraTmpDirs;

  users.users.${cfg.identity.userName}.extraGroups = lib.mkAfter [
    "libvirtd"
    "kvm"
    "input"
  ];
}
