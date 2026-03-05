{ config, lib, pkgs, ... }:

let
  cfg = config.example;
in
lib.mkIf cfg.features.desktopEnable {
  services.xserver.enable = true;
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;

  # Keep this profile generic. Host-specific extension payloads should stay
  # outside the public repo and be mounted/copied privately by each operator.
  environment.systemPackages = with pkgs;
    [
      gnomeExtensions.appindicator
      gnomeExtensions.caffeine
      gnomeExtensions.ddterm
      gnomeExtensions.night-theme-switcher
      gnome-tweaks
    ]
    ++ lib.optionals cfg.opinionated.enable (with pkgs; [
      remmina
      virt-manager
    ]);
}
