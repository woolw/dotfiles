# Shared by every NixOS host (found from hosts/*/ by flake.nix): boot, Nix,
# desktop, audio, the user, packages. Machine-specific settings, the
# hostname and system.stateVersion live in hosts/<name>/configuration.nix.
{
  pkgs,
  lib,
  inputs,
  username,
  ...
}:

{
  # Bootloader
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # Default is 5s, spent waiting in case you want to pick another generation.
  # Hold Space/Esc during boot to force the menu open when needed.
  boot.loader.timeout = 0;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Enable flakes
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # Store was at 43G with no automatic cleanup — only the manual nix-gc alias.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  # Hard-link identical files in the store (weekly, off the rebuild path)
  nix.optimise.automatic = true;

  # Compressed RAM-based swap (the only swap; no disk swap partition), so
  # memory pressure spikes (gaming + browser + Electron apps) hit fast
  # compressed RAM instead of NVMe.
  zramSwap.enable = true;

  # Firmware updates (SSD, motherboard where supported, peripherals) from
  # LVFS. Nothing is installed by itself: check and apply with
  # `fwupdmgr refresh && fwupdmgr update`, or in Discover.
  services.fwupd.enable = true;

  # Was uncapped (658M and growing).
  services.journald.settings.Journal.SystemMaxUse = "500M";

  # Networking (the hostname is set per host)
  networking.networkmanager.enable = true;

  # Proton VPN's official app; it sets up its connections in NetworkManager
  # and keeps the login in the system keyring (KWallet). The strict
  # reverse-path check would drop the replies on a VPN that takes over the
  # default route.
  networking.firewall.checkReversePath = "loose";

  # KDE Connect (Android phone): notifications, clipboard, files, remote
  # input. Also opens its ports (1714-1764). It runs in the background and is
  # paired in System Settings; its tray widget is kept out (home/plasma.nix).
  programs.kdeconnect.enable = true;

  # KDE Connect finds devices with IPv4 broadcasts (255.255.255.255) and mDNS
  # (224.0.0.251). Proton VPN's WireGuard connection routes everything that
  # the main table only covers with its default route into the tunnel, and
  # that includes those two, so the phone was never found while the VPN was
  # up (an existing connection survived: it is unicast to the LAN, which has
  # its own route). Giving broadcast and multicast a route out of the
  # Wi-Fi/Ethernet link in the main table keeps them on the LAN; both stay
  # on the local network anyway, so nothing bypasses the tunnel.
  networking.networkmanager.dispatcherScripts = [
    {
      type = "basic";
      source = pkgs.writeShellScript "lan-discovery-routes" ''
        iface="$1" action="$2"
        [ -n "$CONNECTION_UUID" ] || exit 0
        type=$(${pkgs.networkmanager}/bin/nmcli -g connection.type connection show "$CONNECTION_UUID" 2>/dev/null)
        case "$type" in 802-3-ethernet | 802-11-wireless) ;; *) exit 0 ;; esac
        for dest in 255.255.255.255/32 224.0.0.0/4; do
          case "$action" in
            up) ${pkgs.iproute2}/bin/ip route replace "$dest" dev "$iface" metric 1000 ;;
            down | pre-down) ${pkgs.iproute2}/bin/ip route del "$dest" dev "$iface" 2>/dev/null || true ;;
          esac
        done
      '';
    }
  ];

  # Locale
  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Fonts
  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    noto-fonts
    noto-fonts-color-emoji
    noto-fonts-cjk-sans
  ];

  # Display (the SDDM login screen is set up in sddm.nix)
  services.xserver.enable = true;
  services.desktopManager.plasma6.enable = true;
  # Hide "Plasma (X11)" from the SDDM session picker — only ever want
  # Wayland. Session list is a plain merged list across modules, so a
  # normal reassignment wouldn't drop plasma6's own contribution; this
  # replaces it outright with a copy that's missing the xsessions entry.
  services.displayManager.sessionPackages = lib.mkForce [
    (pkgs.runCommand "plasma-sessions-wayland-only"
      {
        passthru.providedSessions = [ "plasma" ];
      }
      ''
        mkdir -p $out/share
        cp -r ${pkgs.kdePackages.plasma-workspace.sessions}/share/wayland-sessions $out/share/
      ''
    )
  ];
  services.xserver.xkb = {
    layout = "us";
    # "mac" variant: AltGr dead keys for umlauts/ß (RAlt+u then u → ü, etc).
    # Was set on Hyprland's own kb_variant before the KDE switch dropped it.
    variant = "mac";
  };

  # Audio
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.extraConfig = {
      # Prevent DP/HDMI audio nodes from being suspended when idle.
      # Without this, the audio device disappears after a period of silence
      # and doesn't always recover when the DP connection renegotiates.
      "10-dp-audio-no-suspend" = {
        "monitor.alsa.rules" = [
          {
            matches = [ { "node.name" = "~alsa_output.pci-*.hdmi.*"; } ];
            actions.update-props = {
              "session.suspend-timeout-seconds" = 0;
              "node.pause-on-idle" = false;
            };
          }
        ];
      };
    };
  };

  # Keep audio running across a switch; updates apply at the next login.
  # Restarting also recreates the sockets, and running Flatpaks (Brave) keep
  # the old one in their sandbox: no sound until the app is restarted.
  systemd.user.services = {
    pipewire.restartIfChanged = false;
    pipewire-pulse.restartIfChanged = false;
    wireplumber.restartIfChanged = false;
  };

  # Printing
  services.printing.enable = true;

  # Bluetooth — adapter (hci0) was present but unused since BlueZ was never
  # enabled, so KDE's Bluetooth settings page had nothing to talk to.
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;

  # User
  users.users.${username} = {
    isNormalUser = true;
    description = username;
    extraGroups = [
      "networkmanager"
      "wheel"
      "gamemode" # lets gamemoded use its polkit rules
    ];
    shell = pkgs.fish;
  };

  # KWallet auto-unlock on login (Brave and yt-dlp's cookie access use it)
  security.pam.services.sddm.kwallet.enable = true;
  security.pam.services.login.kwallet.enable = true;

  # Flatpak — remotes and some apps managed declaratively via nix-flatpak; others
  # installed imperatively (e.g. `flatpak install`) on top of this
  services.flatpak.enable = true;
  services.flatpak.remotes = [
    {
      name = "flathub";
      location = "https://dl.flathub.org/repo/flathub.flatpakrepo";
    }
  ];
  # Brave was removed from nixpkgs (2026-11, no committer maintainers)
  services.flatpak.packages = [ "com.brave.Browser" ];
  # Read-only access to the repo's Brave theme (brave/srcery-theme), loaded
  # once by hand: brave://extensions → Developer mode → Load unpacked
  services.flatpak.overrides.settings."com.brave.Browser".Context.filesystems = [
    "/home/${username}/dotfiles/brave:ro"
  ];
  # Flatpaks update on their own, unlike the rest of the system: Brave is the
  # biggest attack surface here and ships security fixes often.
  services.flatpak.update.auto = {
    enable = true;
    onCalendar = "daily";
  };
  xdg.portal.enable = true;

  # Programs
  programs.git.enable = true;
  programs.fish.enable = true;

  # System packages
  environment.systemPackages = with pkgs; [
    # notify-send, used by WezTerm for finished-command notifications
    # (wezterm/wezterm.lua calls it by its /run/current-system path)
    libnotify
    # KWin effect: rounded window corners and an outline on the active
    # window (configured in home/theme.nix)
    kde-rounded-corners

    # Browsers & Communication (Brave is a Flatpak, see services.flatpak.packages)
    discord
    signal-desktop
    protonvpn-gui # official Proton VPN app (see networking above)

    # Development & Editors
    wezterm
    claude-code

    # Media
    inputs.ani-rs.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.syncplay-rs.packages.${pkgs.stdenv.hostPlatform.system}.default
    mpv

    # Utilities
    wget
    curl
    htop
    btop
    fastfetch
    jq
  ];

  nixpkgs.config.allowUnfree = true;

}
