# Home Manager entry point: the user account's programs and dotfiles. The
# desktop is split out into plasma.nix (panel, widgets, KWin) and theme.nix
# (colours, icons, wallpaper); Neovim into neovim.nix.
{
  config,
  pkgs,
  inputs,
  username,
  ...
}:

{
  imports = [
    inputs.plasma-manager.homeModules.plasma-manager
    ./neovim.nix
    ./plasma.nix
    ./theme.nix
  ];

  home.username = username;
  home.homeDirectory = "/home/${username}";
  home.stateVersion = "25.11";

  # Let Home Manager manage itself
  programs.home-manager.enable = true;

  # Both nixpkgs and HM track unstable; version numbers diverge cosmetically
  home.enableNixpkgsReleaseCheck = false;

  # Git
  programs.git = {
    enable = true;
    package = null; # git itself comes from modules/base.nix
    # Installs git-lfs and its filters (large assets, e.g. game textures)
    lfs.enable = true;
    settings = {
      user.name = "woolw";
      user.email = "git@woolw.dev";
      user.signingkey = "~/.ssh/nixos_ed25519.pub";
      init.defaultBranch = "main";
      pull.rebase = false;
      # SSH signing
      gpg.format = "ssh";
      commit.gpgsign = true;
      gpg.ssh.allowedSignersFile = "~/.config/git/allowed_signers";
      fetch.prune = true;
      core.autocrlf = false;
      core.eol = "lf";
    };
  };

  # SSH
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings."github.com" = {
      IdentityFile = "~/.ssh/nixos_ed25519";
      IdentitiesOnly = true;
    };
  };

  # direnv (used by ~/code scaffolding for flake devShells)
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  # nh: rebuild/clean wrapper with nix-output-monitor build output and a
  # closure diff before activation. NH_FLAKE lets bare `nh os switch` find
  # this repo.
  programs.nh = {
    enable = true;
    flake = "${config.home.homeDirectory}/dotfiles";
  };

  # Fish (config lives in the repo, sourced live so edits need no rebuild).
  # HM also wires in direnv, nh's NH_FLAKE and other session variables.
  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      if test -f ~/dotfiles/fish/config.fish
        source ~/dotfiles/fish/config.fish
      end
    '';
  };

  # App configs: plain files from the repo, linked into ~/.config
  xdg.configFile = {
    # wezterm.lua and the modules it requires
    "wezterm/wezterm.lua".source = ../wezterm/wezterm.lua;
    "wezterm/workspaces.lua".source = ../wezterm/workspaces.lua;
    "wezterm/status.lua".source = ../wezterm/status.lua;
    "mpv/mpv.conf".source = ../mpv/mpv.conf;
    "gitui/theme.ron".source = ../gitui/theme.ron;

    # Keys that sign my commits (git log --show-signature). The darwin key
    # signed commits from the former Mac and stays so those still verify.
    "git/allowed_signers".text = ''
      git@woolw.dev ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKeWdDMgrleosabhUYRqpfRIQO+0WLRpH7Ks/9Wa8S8b nixos
      git@woolw.dev ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA3/4FacAUmrDnJQF+rGZ0l+lVSTUhcG6uN3IoURC3Ok darwin
    '';

    # Global stylua style, used when a project has no stylua.toml of its own
    "stylua/stylua.toml".text = ''
      indent_type = "Spaces"
      indent_width = 2
      column_width = 120
    '';
  };

  # WezTerm's own launcher entry (used by the panel), with every window in
  # its own process. A running WezTerm shows only the windows of its active
  # workspace, so a window added to it would hide whenever another window
  # switches workspace. Separate processes don't share workspaces.
  xdg.desktopEntries."org.wezfurlong.wezterm" = {
    name = "WezTerm";
    comment = "Wez's Terminal Emulator";
    icon = "org.wezfurlong.wezterm";
    exec = "wezterm start --always-new-process --cwd .";
    categories = [
      "System"
      "TerminalEmulator"
      "Utility"
    ];
    settings = {
      StartupWMClass = "org.wezfurlong.wezterm";
      Keywords = "shell;prompt;command;commandline;cmd;";
    };
  };

  # Proton VPN at login. Starting minimized to the tray and connecting to the
  # fastest server are the app's own settings (~/.config/Proton/VPN).
  xdg.autostart = {
    enable = true;
    entries = [ "${pkgs.protonvpn-gui}/share/applications/proton.vpn.app.gtk.desktop" ];
  };

  # ~/code — scaffolding script for new projects (git + direnv-managed flake devShell)
  home.file."code/new_project.sh" = {
    source = ../code/new_project.sh;
    executable = true;
  };

  home.file."Pictures/Screenshots/.keep".text = "";

  home.packages = with pkgs; [
    # Global language servers/formatters for common file types; Neovim enables
    # whatever is on PATH, and project-specific ones come from each project's
    # devShell
    nil # Nix
    nixfmt
    statix # Nix linter (also run in CI)
    deadnix # finds unused Nix code (also run in CI)
    lua-language-server
    stylua
    vscode-langservers-extracted # JSON, HTML, CSS (servers also format)
    yaml-language-server
    taplo # TOML

    ripgrep
    fd
    wl-clipboard # wl-copy/wl-paste, for terminal programs
    gh # GitHub CLI

    # git TUI, patched for two things its theme can't do: the status tab
    # stacks the file lists above the diff instead of beside it, and the
    # diff's @@ hunk headers are bright cyan instead of the disabled grey.
    (gitui.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace src/tabs/status.rs \
          --replace-fail "Direction::Horizontal" "Direction::Vertical"
        sed -i '/DiffLineType::Header => Style::default()/{n;s/self\.disabled_fg/Color::LightCyan/}' \
          src/ui/style.rs
        grep -q "Color::LightCyan" src/ui/style.rs
      '';
    }))
  ];
}
