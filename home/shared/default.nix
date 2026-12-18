# Cross-platform Home Manager configuration
# Shared between NixOS and nix-darwin
{ config, pkgs, ... }:

{
  # Neovim: editor, plugins and config (reusable, see the module header)
  imports = [ ../modules/neovim.nix ];

  # Git configuration
  programs.git = {
    enable = true;
    package = null; # don't install via Nix; macOS provides git via Xcode CLT
    # Installs git-lfs and its filters (large assets, e.g. game textures)
    lfs.enable = true;
    settings = {
      user.name = "woolw";
      user.email = "git@woolw.dev";
      init.defaultBranch = "main";
      pull.rebase = false;
      # SSH signing
      gpg.format = "ssh";
      commit.gpgsign = true;
      gpg.ssh.allowedSignersFile = "~/.config/git/allowed_signers";
      # Additional git settings
      fetch.prune = true;
      core.autocrlf = false;
      core.eol = "lf";
    };
  };

  # SSH configuration (settings set per device in machine-specific home files)
  programs.ssh.enable = true;

  # direnv (used by ~/code scaffolding for flake devShells)
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  # nh: rebuild/clean wrapper with nix-output-monitor build output and a
  # closure diff before activation. NH_FLAKE lets bare `nh os switch` /
  # `nh darwin switch` find this repo.
  programs.nh = {
    enable = true;
    flake = "${config.home.homeDirectory}/dotfiles";
  };

  # Both nixpkgs and HM track unstable; version numbers diverge cosmetically
  home.enableNixpkgsReleaseCheck = false;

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

  # Cross-platform config symlinks
  xdg.configFile = {
    # WezTerm configuration (pure Lua config)
    "wezterm/wezterm.lua".source = ../../wezterm/wezterm.lua;

    # mpv configuration
    "mpv/mpv.conf".source = ../../mpv/mpv.conf;

    # Keys that sign my commits, one per machine (git log --show-signature)
    "git/allowed_signers".text = ''
      git@woolw.dev ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKeWdDMgrleosabhUYRqpfRIQO+0WLRpH7Ks/9Wa8S8b nixos
      git@woolw.dev ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA3/4FacAUmrDnJQF+rGZ0l+lVSTUhcG6uN3IoURC3Ok darwin
    '';

    # gitui theme
    "gitui/theme.ron".source = ../../gitui/theme.ron;

    # Global stylua style, used when a project has no stylua.toml of its own
    # (stylua checks ~/.config/stylua on macOS too)
    "stylua/stylua.toml".text = ''
      indent_type = "Spaces"
      indent_width = 2
      column_width = 120
    '';
  };

  # ~/code — scaffolding script for new projects (git + direnv-managed flake devShell)
  home.file."code/new_project.sh" = {
    source = ../../code/new_project.sh;
    executable = true;
  };

  # Cross-platform packages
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
    gh # GitHub CLI
  ];
}
