{ config, lib, pkgs, ... }:

let
  cfg = config.example;
  persistMount = cfg.liveUsb.persistMountPoint;
  persistLabel = cfg.liveUsb.persistLabel;
in
lib.mkIf cfg.liveUsb.enable {
  networking.firewall.allowedTCPPorts = [ 22 ];

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  users.users.nixos.openssh.authorizedKeys.keys = cfg.liveUsb.authorizedKeys;

  fileSystems.${persistMount} = {
    device = "/dev/disk/by-label/${persistLabel}";
    fsType = "ext4";
    options = [
      "nofail"
      "x-systemd.device-timeout=2s"
      "x-systemd.automount"
      "x-systemd.idle-timeout=10min"
      "users"
      "rw"
    ];
  };

  systemd.services.liveUsbPersistBootstrap = {
    description = "Prepare live USB persistence directories";
    wantedBy = [ "multi-user.target" ];
    after = [ "local-fs.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      ${pkgs.coreutils}/bin/mkdir -p ${persistMount}
      ${pkgs.coreutils}/bin/ls ${persistMount} >/dev/null 2>&1 || true

      if ! ${pkgs.util-linux}/bin/findmnt -T ${persistMount} >/dev/null 2>&1; then
        persist_dev="$(${pkgs.util-linux}/bin/blkid -L ${persistLabel} 2>/dev/null || true)"
        if [ -n "$persist_dev" ] && [ -b "$persist_dev" ]; then
          ${pkgs.util-linux}/bin/mount -t ext4 "$persist_dev" ${persistMount} >/dev/null 2>&1 || true
        fi
      fi

      src="$(${pkgs.util-linux}/bin/findmnt -n -o SOURCE -T ${persistMount} 2>/dev/null || true)"
      fstype="$(${pkgs.util-linux}/bin/findmnt -n -o FSTYPE -T ${persistMount} 2>/dev/null || true)"
      if [ "$fstype" != "ext4" ]; then
        echo "liveUsbPersistBootstrap: persistence unavailable (source=''${src:-none}, fstype=''${fstype:-none})" >&2
        exit 0
      fi

      ${pkgs.coreutils}/bin/install -d -m 0755 ${persistMount}/repo
      ${pkgs.coreutils}/bin/install -d -m 0755 ${persistMount}/logs
      ${pkgs.coreutils}/bin/install -d -m 0700 ${persistMount}/tmp
      ${pkgs.coreutils}/bin/install -d -m 0755 ${persistMount}/home
      ${pkgs.coreutils}/bin/date -u +%Y-%m-%dT%H:%M:%SZ > ${persistMount}/.mounted-ok || true
      ${pkgs.coreutils}/bin/chown -R nixos:users ${persistMount}
    '';
  };
}
