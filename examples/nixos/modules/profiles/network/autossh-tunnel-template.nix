{ config, lib, pkgs, ... }:

let
  tunnel = config.example.tunnels.autossh;
  reverseArgs = lib.concatMapStringsSep " " (forward: "-R ${lib.escapeShellArg forward}") tunnel.reverseForwards;
in
lib.mkIf tunnel.enable {
  systemd.services.${tunnel.name} = {
    description = "Generic autossh reverse tunnel template";
    after = [ "network-online.target" "ssh.service" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];

    serviceConfig = {
      Type = "simple";
      User = tunnel.localUser;
      Environment = [ "AUTOSSH_GATETIME=0" ];
      ExecStart = ''
        ${pkgs.autossh}/bin/autossh -N -M ${toString tunnel.monitorPort} \
          -o "PubkeyAuthentication=yes" \
          -o "PasswordAuthentication=no" \
          -i ${lib.escapeShellArg tunnel.identityFile} \
          ${reverseArgs} \
          ${lib.escapeShellArg tunnel.remoteUser}@${lib.escapeShellArg tunnel.remoteHost} \
          -p ${toString tunnel.remotePort}
      '';
      Restart = "always";
      RestartSec = "5s";
    };
  };
}
