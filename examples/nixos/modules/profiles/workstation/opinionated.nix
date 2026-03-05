{ config, lib, pkgs, ... }:

let
  cfg = config.example;
in
lib.mkIf cfg.opinionated.enable {
  # Opinionated defaults from one workflow. Keep opt-in and adjust per team.
  environment.systemPackages =
    lib.optionals cfg.opinionated.desktopAppsEnable (with pkgs; [
      discord
      joplin-desktop
      remmina
    ])
    ++ lib.optionals cfg.opinionated.nvimProfileEnable (with pkgs; [
      nil
      nodePackages.pyright
      tree-sitter
    ])
    ++ lib.optionals cfg.opinionated.tmuxProfileEnable (with pkgs; [
      tmux
    ])
    ++ lib.optionals cfg.opinionated.gnomeTweaksEnable (with pkgs; [
      gnomeExtensions.appindicator
      gnomeExtensions.ddterm
      gnome-tweaks
    ]);
}
