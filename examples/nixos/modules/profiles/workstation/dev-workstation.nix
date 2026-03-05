{ config, lib, pkgs, ... }:

let
  cfg = config.example;
in
lib.mkIf cfg.features.devWorkstationEnable {
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
    withNodeJs = true;
    withPython3 = true;
  };

  virtualisation.containers.enable = true;
  virtualisation.podman = {
    enable = true;
    dockerCompat = true;
    defaultNetwork.settings.dns_enabled = true;
  };

  environment.systemPackages = with pkgs; [
    age
    direnv
    docker-compose
    just
    kubectl
    k9s
    nil
    nixfmt-rfc-style
    opentofu
    pyright
    python313
    shellcheck
    shfmt
    statix
    tmux
    yq-go
  ];

  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
  };
}
