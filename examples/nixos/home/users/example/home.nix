{ hostVars ? {}, pkgs, ... }:

let
  userName = hostVars.userName or "example-user";
  userHome = hostVars.userHome or "/home/example-user";
in
{
  home.username = userName;
  home.homeDirectory = userHome;
  home.stateVersion = "25.11";

  programs.home-manager.enable = true;

  programs.git = {
    enable = true;
    settings.user = {
      name = "Example User";
      email = "user@example.net";
    };
  };

  programs.zsh.enable = true;
  programs.neovim.enable = true;
  programs.tmux.enable = true;

  home.packages = with pkgs; [
    bat
    eza
    fd
    fzf
    ripgrep
  ];
}
