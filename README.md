# Dotfiles

NixOS configuration for my desktop, with flakes and Home Manager: KDE Plasma
on Wayland, themed Srcery on true black for an OLED screen.

## Features

- Flake-based NixOS system and Home Manager user config; new hosts are picked
  up from `hosts/` automatically
- Install and finish a machine with one idempotent script (disk encryption,
  Secure Boot, TPM unlock), tested in a VM in CI
- KDE Plasma declared with plasma-manager: panel, own widgets (clock, system
  load, desktops), KWin effects
- **Srcery** theme on true black across KDE (colour scheme, Plasma style, icon
  theme, wallpaper), WezTerm, Neovim and gitui
- App configs (WezTerm, Neovim, fish, mpv, gitui) are plain files, linked
  into place, so they work without Nix too

## Install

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

## Everyday use

```bash
nix-rebuild   # build (with build tree and package diff), switch, apply Plasma settings
nix-update    # same, after updating the flake inputs
nix-gc        # garbage-collect, then rebuild the boot entries
```

These are fish functions (`fish/config.fish`). They activate quietly and show
the activation log only if it fails, then apply what Plasma would otherwise
only pick up at the next login: plasma-manager's settings, KWin's config, and
a Plasma restart when one of the own widgets changed.

Edits to `fish/config.fish` apply to new shells right away. Everything else,
including `nvim/` and `wezterm/`, is copied into the Nix store and needs a
rebuild.

## Structure

```
├── flake.nix                 # Inputs, hosts, setup app and VM test
├── hosts/
│   └── nixos/                # The desktop: hardware and desktop-only settings
├── modules/                  # NixOS modules shared by all hosts
│   ├── base.nix              #   packages, services, Plasma, users
│   ├── sddm.nix              #   login screen
│   ├── amd-gpu.nix           #   GPU power and EDID pinning
│   ├── gaming.nix            #   Steam and friends
│   ├── digital-art.nix       #   art apps, tablet
│   ├── disk-layout.nix       #   filesystems by label (NIXBOOT, cryptroot, nixos-root)
│   └── secure-boot.nix       #   Lanzaboote
├── home/                     # Home Manager (the user account)
│   ├── default.nix           #   entry: git, SSH, shell, app configs, packages
│   ├── neovim.nix            #   Neovim, plugins, grammars (also `homeModules.neovim`)
│   ├── plasma.nix            #   panel, widgets, desktops, shortcuts
│   ├── theme.nix             #   colours, Plasma style, icons, wallpaper, GTK
│   ├── plasmoids/            #   own panel widgets (clock, monitors, pager)
│   └── theme/                #   colour scheme, Plasma style, icon theme
│
├── nvim/                     # Neovim config (plain Lua)
├── wezterm/                  # WezTerm config
├── fish/                     # Shell config and the nix-* functions
├── mpv/                      # Video player
├── gitui/                    # Git TUI theme
├── brave/                    # Brave theme (loaded once by hand, see modules/base.nix)
├── wallpapers/               # Wallpaper SVG and its rendered PNG
│
├── scripts/                  # setup.sh (install), capture-edid, warframe-cfg
├── tests/                    # VM test for the setup script
├── code/                     # Scaffolding for new projects in ~/code
├── games/                    # Per-game settings Steam Cloud doesn't sync
├── windows/                  # Unattended install for the Windows dual-boot
├── hooks/                    # Git pre-commit hook (nixfmt)
└── docs/                     # Documented hardware and software issues
```

## Checks

CI (`.github/workflows/nixos-check.yml`) evaluates the NixOS configuration,
checks formatting (nixfmt), runs statix and deadnix, and runs the setup
script's VM test. The pre-commit hook formats staged `.nix` files
(`hooks/README.md`).

## License

MIT
