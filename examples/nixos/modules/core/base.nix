{ config, lib, pkgs, ... }:

let
  cfg = config.example;
in
{
  nixpkgs.config.allowUnfree = cfg.nix.allowUnfree;

  networking.hostName = cfg.identity.hostName;
  networking.networkmanager.enable = true;
  networking.firewall.enable = true;

  time.timeZone = cfg.identity.timeZone;
  i18n.defaultLocale = cfg.identity.locale;

  users.mutableUsers = true;
  users.groups.${cfg.identity.userGroup} = { };
  users.users.${cfg.identity.userName} = {
    isNormalUser = true;
    description = cfg.identity.userName;
    group = cfg.identity.userGroup;
    home = cfg.identity.userHome;
    createHome = true;
    shell = pkgs.zsh;
    extraGroups = [
      "wheel"
      "networkmanager"
      "audio"
      "video"
      "render"
    ];
  };

  systemd.tmpfiles.rules = [
    "z ${cfg.identity.userHome} 0700 ${cfg.identity.userName} ${cfg.identity.userGroup} -"
    "d ${cfg.identity.userHome}/.config 0700 ${cfg.identity.userName} ${cfg.identity.userGroup} -"
    "d ${cfg.identity.userHome}/.local 0700 ${cfg.identity.userName} ${cfg.identity.userGroup} -"
    "d ${cfg.identity.userHome}/.cache 0700 ${cfg.identity.userName} ${cfg.identity.userGroup} -"
  ];

  services.openssh.enable = true;

  users.defaultUserShell = pkgs.zsh;
  programs.zsh.enable = true;

  environment.systemPackages = with pkgs; [
    bashInteractive
    coreutils
    curl
    fd
    fzf
    git
    jq
    ripgrep
    rsync
    tree
    wget
  ];

  system.stateVersion = lib.mkDefault "25.11";
}
