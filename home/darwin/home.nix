{ username, ... }:

{
  imports = [ ../shared ];

  home.username = username;
  home.homeDirectory = "/Users/${username}";
  home.stateVersion = "25.11";

  programs.home-manager.enable = true;

  programs.ssh = {
    enableDefaultConfig = false;
    settings."github.com" = {
      IdentityFile = "~/.ssh/darwin_ed25519";
      IdentitiesOnly = true;
    };
  };

  programs.git.settings.user.signingkey = "~/.ssh/darwin_ed25519.pub";

  # Wallpapers symlink
  home.file."Pictures/Wallpapers".source = ../../wallpapers;
}
