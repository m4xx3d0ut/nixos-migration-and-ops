{ config, ... }:

let
  cfg = config.example;
in
{
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    require-sigs = true;
    auto-optimise-store = true;
    trusted-users = [ "root" "@wheel" ];
    substituters = cfg.nix.substituters;
    trusted-public-keys = cfg.nix.trustedPublicKeys;
  };

  nix.gc = {
    automatic = cfg.nix.gcAutomatic;
    dates = "weekly";
    options = "--delete-older-than ${cfg.nix.gcRetention}";
  };

  nix.optimise.automatic = true;
}
