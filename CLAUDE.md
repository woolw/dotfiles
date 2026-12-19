# System Configuration

What this repo is, how to install and rebuild, and the full folder layout:
see `README.md`. This file adds what's needed to change things safely.

## Where to edit

| To change... | Edit |
|---|---|
| System packages, services, users (all hosts) | `modules/base.nix` |
| SDDM login screen | `modules/sddm.nix` |
| Desktop-only hardware (Wi-Fi card, RGB, CPU governor) | `hosts/nixos/configuration.nix` (imports gaming, digital art, AMD GPU) |
| Add a host | a folder `hosts/<name>/` with `configuration.nix` + `hardware-configuration.nix` is picked up automatically; `nix run .#setup` creates it on a new machine |
| Gaming / GPU power / art apps | `modules/gaming.nix` / `modules/amd-gpu.nix` / `modules/digital-art.nix` |
| Disk layout (labels: NIXBOOT, cryptroot, nixos-root) | `modules/disk-layout.nix` |
| Secure Boot (Lanzaboote) | `modules/secure-boot.nix` |
| Fresh install / finishing a host | `scripts/setup.sh`; VM test: `nix build .#checks.x86_64-linux.setup` |
| User packages, git, SSH, app config links | `home/default.nix` |
| Panel, widgets, desktops, shortcuts | `home/plasma.nix`; widget code in `home/plasmoids/` |
| Colours, Plasma style, icons, wallpaper, window outline, GTK | `home/theme.nix`; files in `home/theme/` |
| Neovim | `nvim/lua/config/` (options, theme, languages, ui, editing; `nvim/init.lua` only loads them; language servers come from whatever is on PATH, usually a project devShell), `home/neovim.nix` (Neovim, plugins, grammars) |
| WezTerm | `wezterm/wezterm.lua` (window, colours, keys); `workspaces.lua` (project switcher), `status.lua` (status bar, tab titles, notifications) |
| fish / mpv / gitui | `fish/config.fish` / `mpv/mpv.conf` / `gitui/theme.ron` |
| Brave theme | `brave/srcery-theme/manifest.json` (Brave reads it through a Flatpak permission in `modules/base.nix`; reload it in `brave://extensions` after changes) |

## Conventions

- **App configs stay plain files.** `nvim/`, `wezterm/`, `fish/`, `mpv/` and
  `gitui/` are linked into place by Home Manager and must not need Nix to be
  read. They carry their own copy of the Srcery palette; the KDE-side colours
  are defined once in `home/theme/SrceryOled.colors`.
- **Comments explain why**, especially for workarounds; keep them when moving
  code.
- **The repo is public**: comments, commits and docs never point to private
  documents, artifacts or conversations.
- Commit with descriptive conventional messages (`feat(nixos): …`, `fix: …`).

## Rebuilding and what applies when

`nix-rebuild` (fish function) is the normal way; `nixos-rebuild build --flake
.#nixos` checks a change without sudo. What needs more than a rebuild:

- **fish**: `fish/config.fish` is sourced live from the repo; new shells pick
  up changes, running ones need `source ~/dotfiles/fish/config.fish`.
- **nvim, wezterm**: copied into the Nix store, so only a rebuild applies
  them (WezTerm then reloads on its own; Neovim on restart).
- **Plasma settings**: plasma-manager's scripts normally run at login;
  `nix-rebuild` runs them right after the switch.
- **KWin**: reads `kwinrc` only at login; `nix-rebuild` tells it to reload.
  The rounded-corners effect also keeps the colours it loaded with, so it is
  unloaded and loaded again.
- **Power (PowerDevil)**: reads `powerdevilrc` only at start or when asked;
  `nix-rebuild` asks it to reload.
- **Own widgets** (`home/plasmoids/`): plasmashell keeps the code it loaded
  first; `nix-rebuild` restarts it when a widget changed. A widget with only a
  `compactRepresentation` stays blank: use `fullRepresentation` with
  `preferredRepresentation: fullRepresentation`.
- **Icons**: the icon theme needs `FollowsColorScheme=true` to recolour
  monochrome icons; KDE's icon cache is cleared on activation.

## System

- Hostname `nixos`, `linuxPackages_latest`, NixOS unstable, KDE Plasma 6
  (Wayland, SDDM). User `woolw` (set once as `username` in `flake.nix`),
  login shell fish. Audio: PipeWire.
- Font: JetBrainsMono Nerd Font (terminal, icons), Noto Sans (UI).

## Hardware

- **GPU**: AMD Radeon RX 7900 XT (20GB VRAM) — **CRITICAL**: requires forced
  high performance mode via udev rule (`KERNEL=="card[0-9]*"` in
  `modules/amd-gpu.nix`) to prevent display artifacts at high refresh rates
- **Monitor**: MSI MAG321UP (32" 4K QD-OLED, native 165Hz via DisplayPort,
  card1/DP-1; currently capped to 120Hz in KDE while troubleshooting gaming
  artifacts), 100% scaling

## Docs

Issues are documented in `docs/hardware/` and `docs/software/`; template in
`docs/hardware/README.md`.
