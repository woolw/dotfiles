# Dotfiles

Personal Nix configurations with flakes and Home Manager.

## Platforms

- **NixOS** (Linux) - Full system configuration
- **nix-darwin** (macOS) - Apple Silicon (aarch64-darwin)

## Features

- Flake-based configuration
- Home Manager for user-level configs
- Cross-platform shell, editor, and terminal configs
- **Srcery** theme on true black (OLED), across KDE, WezTerm, Neovim and gitui
- KDE Plasma desktop (declarative via plasma-manager)

## Quick Start

### NixOS

Boot the NixOS installer (turn Secure Boot off first if the firmware still has
its factory keys), connect to the network, then:

```bash
nix run github:woolw/dotfiles#setup
# if the installer has flakes switched off:
nix --extra-experimental-features 'nix-command flakes' run github:woolw/dotfiles#setup
```

It shows a checklist and works through it: encrypt and lay out the disk (a
whole disk, or existing partitions next to Windows), install a host from the
repo (a new machine gets `hosts/<name>/` generated), the dotfiles and a
password. After rebooting, run it again for Secure Boot and TPM unlocking. It
tells you when something is yours to do, like firmware settings. Running it
again is always safe: it checks what's done first.

On an existing install:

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
│   ├── shared/               # Cross-platform (git, ssh, fish, neovim, wezterm)
│   ├── nixos/                # NixOS-specific (KDE Plasma, GTK)
│   └── darwin/               # macOS-specific
│
├── code/                     # Project scaffolding script for ~/code
├── docs/                     # Documented hardware/software issues
├── fish/                     # Shell (cross-platform)
├── gitui/                    # Git TUI theme
├── hooks/                    # Git hooks
├── mpv/                      # Video player (cross-platform)
├── nvim/                     # Neovim editor (cross-platform)
├── wallpapers/
├── windows/                  # Unattended install for the dual-boot
└── wezterm/                  # Terminal (cross-platform)
```

## Shell Aliases

```bash
nix-rebuild  # Rebuild and switch (works on both platforms)
nix-update   # Update flake inputs and rebuild
nix-gc       # Garbage collect
```

## License

MIT
