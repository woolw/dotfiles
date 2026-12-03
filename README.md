# Dotfiles

Personal Nix configurations with flakes and Home Manager.

## Platforms

- **NixOS** (Linux) - Full system configuration
- **nix-darwin** (macOS) - Apple Silicon (aarch64-darwin)

## Features

- Flake-based configuration
- Home Manager for user-level configs
- Cross-platform shell, editor, and terminal configs
- **One Dark Pro** theme
- KDE Plasma desktop (declarative via plasma-manager)

## Quick Start

### NixOS

```bash
git clone https://github.com/woolw/dotfiles ~/dotfiles
cd ~/dotfiles
sudo nixos-rebuild switch --flake .#nixos
```

### macOS

```bash
git clone https://github.com/woolw/dotfiles ~/dotfiles

# 1. Install Nix (Determinate installer)
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install

# 2. Bootstrap nix-darwin (first time only)
nix run nix-darwin -- switch --flake ~/dotfiles#darwin

# Subsequent rebuilds
nix-rebuild
```

## Structure

```
├── flake.nix                 # Main flake configuration
├── hosts/                    # Platform-specific system configs
│   ├── nixos/                # NixOS configuration
│   └── darwin/               # macOS configuration
├── modules/                  # NixOS modules
├── home/                     # Home Manager configs
│   ├── modules/              # Reusable HM modules (neovim)
│   ├── shared/               # Cross-platform (git, ssh, zsh, neovim, wezterm)
│   ├── woolw/                # NixOS-specific (KDE Plasma, GTK)
│   └── woolw-darwin/         # macOS-specific
│
├── code/                     # Project scaffolding script for ~/code
├── docs/                     # Documented hardware/software issues
├── gitui/                    # Git TUI theme
├── hooks/                    # Git hooks
├── mpv/                      # Video player (cross-platform)
├── nvim/                     # Neovim editor (cross-platform)
├── wallpapers/
├── windows/                  # Unattended install for the dual-boot
├── wezterm/                  # Terminal (cross-platform)
└── zsh/                      # Shell (cross-platform)
```

## Shell Aliases

```bash
nix-rebuild  # Rebuild and switch (works on both platforms)
nix-update   # Update flake inputs and rebuild
nix-gc       # Garbage collect
v            # Open neovim
```

## License

MIT
