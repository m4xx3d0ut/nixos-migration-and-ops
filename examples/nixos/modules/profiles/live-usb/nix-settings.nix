{ config, lib, ... }:

let
  cfg = config.example;
in
lib.mkIf cfg.liveUsb.enable {
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    require-sigs = true;
    trusted-users = [ "root" "nixos" ];
    substituters = cfg.nix.substituters;
    trusted-public-keys = cfg.nix.trustedPublicKeys;
  };
}
