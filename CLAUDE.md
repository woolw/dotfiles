# System Configuration

## Quick Reference

### NixOS (x86_64-linux)
| To modify... | Edit this file |
|--------------|----------------|
| System packages, services (all NixOS hosts) | `modules/base.nix` |
| Desktop-only hardware (Wi-Fi card, RGB, CPU governor) | `hosts/nixos/configuration.nix` (imports gaming, digital art, AMD GPU) |
| Add a NixOS host | a folder `hosts/<name>/` with `configuration.nix` + `hardware-configuration.nix` is picked up automatically; `nix run .#setup` creates it on a new machine |
| User packages, git, SSH | `home/nixos/home.nix` |
| KDE Plasma (panels, theme, kwin) | `home/nixos/home.nix` (`programs.plasma`, via plasma-manager) |
| Gaming (Steam, etc.) | `modules/gaming.nix` |
| GPU power management | `modules/amd-gpu.nix` |
| Digital art apps, tablet | `modules/digital-art.nix` |
| Disk layout (labels: NIXBOOT, cryptroot, nixos-root) | `modules/disk-layout.nix` |
| Secure Boot (Lanzaboote) | `modules/secure-boot.nix` |
| Fresh install / finishing a host | `scripts/setup.sh` (`nix run github:woolw/dotfiles#setup`, idempotent: disk, install from a clone of the repo, Secure Boot, TPM); VM test: `nix build .#checks.x86_64-linux.setup` |

### macOS / nix-darwin (aarch64-darwin)
| To modify... | Edit this file |
|--------------|----------------|
| System settings, Homebrew | `hosts/darwin/configuration.nix` |
| User packages, git, SSH | `home/darwin/home.nix` |

Rebuild macOS: `darwin-rebuild switch --flake ~/dotfiles#darwin`

### Cross-platform
| To modify... | Edit this file |
|--------------|----------------|
| Terminal (WezTerm) | `wezterm/wezterm.lua` |
| Editor (Neovim) | `nvim/init.lua` (config; language servers are enabled implicitly from whatever is on PATH, usually a project devShell), `home/modules/neovim.nix` (Neovim, plugins, tree-sitter grammars; also exported as `homeModules.neovim`) |
| Shell (fish) | `fish/config.fish` |
| Video player (mpv) | `mpv/mpv.conf` |
| Shared HM config (git, SSH, symlinks) | `home/shared/default.nix` |

**Theme**: Srcery on true black (OLED), accent orange `#ff5f00`: KDE colour scheme `home/nixos/SrceryOled.colors` (icon theme `home/nixos/icon-theme`: own outline icons on top of Breeze Dark, coloured by the scheme; rounded corners + active-window outline via `kde-rounded-corners`), WezTerm palette in `wezterm/wezterm.lua`, Neovim `srcery-vim`, `gitui/theme.ron`; wallpaper `wallpapers/srcery_doors.svg` (rendered to the `.png`); GTK apps themed separately (Adwaita-dark + Papirus-Dark)
**Font**: JetBrainsMono Nerd Font (icons), SF Pro Text/Noto Sans (UI)
**Audio**: PipeWire

## System Info

**NixOS** (primary desktop): hostname `nixos`, `linuxPackages_latest` kernel, NixOS 27.05 (unstable), KDE Plasma 6 (Wayland, SDDM)

**macOS** (laptop): hostname `darwin`, aarch64-darwin, nix-darwin + nix-homebrew, Determinate Nix (`nix.enable = false` — daemon managed externally)

Both: user `woolw` (set once as `username` in `flake.nix`), shell fish (NixOS login shell; on macOS zsh stays the login shell and WezTerm starts fish)

## Hardware
- **GPU**: AMD Radeon RX 7900 XT (20GB VRAM) — **CRITICAL**: requires forced high performance mode via udev rule (`KERNEL=="card[0-9]*"` in `modules/amd-gpu.nix`) to prevent display artifacts at high refresh rates
- **Monitor**: MSI MAG321UP (32" 4K QD-OLED, native 165Hz via DisplayPort, card1/DP-1; currently capped to 120Hz in KDE while troubleshooting gaming artifacts)

## Commands

```bash
# Shell aliases (auto-detect OS)
nix-rebuild   # Rebuild and switch
nix-update    # Update flake inputs and rebuild
nix-gc        # Garbage collect and rebuild boot

# NixOS manual
sudo nixos-rebuild switch --flake ~/dotfiles#nixos
sudo nixos-rebuild build --flake ~/dotfiles#nixos  # dry-run

# macOS manual
darwin-rebuild switch --flake ~/dotfiles#darwin
```

## Development Workflow

1. Edit the appropriate file (see Quick Reference)
2. Build to check: `sudo nixos-rebuild build --flake ~/dotfiles#nixos`
3. Switch: `sudo nixos-rebuild switch --flake ~/dotfiles#nixos`
4. Commit with descriptive message

Pre-commit hook auto-formats `.nix` files via `nixfmt`. CI (`.github/workflows/nixos-check.yml`, GitHub Actions) does NixOS and darwin dry-run builds, runs formatting (nixfmt), statix and deadnix, and runs the setup script's VM test on every push. The dry-runs only evaluate; verify darwin changes on the Mac with `darwin-rebuild build --flake ~/dotfiles#darwin`.

## Cross-Platform Design

Pure config files (WezTerm, Neovim, fish, mpv) are symlinked via Home Manager — no Nix lock-in, same experience on NixOS and macOS. OS-specific modules stay separate. nix-darwin config lives in `hosts/darwin/`.

## Docs

Issues documented in `docs/hardware/` and `docs/software/`. See template at `docs/hardware/README.md`.
