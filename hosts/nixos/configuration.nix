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

  # Desktop always on wall power, doing gaming/dev work — trade the minor
  # extra idle power draw for no frequency-ramp latency. Was "powersave".
  powerManagement.cpuFreqGovernor = "performance";

  # Plasma pulls this in by default (it's what the power-profile widget
  # talks to), but it actively re-applies its own governor/EPP policy based
  # on the selected profile ("balanced" by default) shortly after boot —
  # it was silently overriding cpuFreqGovernor above right after it ran.
  # Laptop-oriented feature; this is a desktop with no battery to manage.
  services.power-profiles-daemon.enable = false;

  # Compressed RAM-based swap (the only swap; no disk swap partition), so
  # memory pressure spikes (gaming + browser + Electron apps) hit fast
  # compressed RAM instead of NVMe.
  zramSwap.enable = true;

  # Was uncapped (658M and growing).
  services.journald.settings.Journal.SystemMaxUse = "500M";

  # Networking
  networking.hostName = "nixos";
  networking.networkmanager.enable = true;
  boot.kernelModules = [ "rtw89_8852ce" ];

  # RTL8852CE firmware fails to wake from its low-power states ("failed to
  # leave lps state", "SER catches error"), stalling traffic for ~300 ms every
  # few seconds. Keep the card and its PCIe link out of power saving.
  boot.extraModprobeConfig = ''
    options rtw89_core disable_ps_mode=Y
    options rtw89_pci disable_aspm_l1=Y disable_aspm_l1ss=Y disable_clkreq=Y
  '';
  networking.networkmanager.wifi.powersave = false;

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

  # Display
  services.xserver.enable = true;
  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
    # Breeze has no user-config override (no theme.conf.user support), so
    # this is a copy of it with just the background swapped.
    theme = "breeze-nixos";
    settings.Theme = {
      # Lost by renaming away from "breeze" — the module only special-cases
      # that exact name (see nixos/modules/.../sddm.nix), restore manually.
      CursorTheme = "breeze_cursors";
      CursorSize = 24;
    };
  };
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

  # macOS-style Super+key → Ctrl+key for copy/paste/etc.
  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" ];
      settings = {
        main = {
          leftmeta = "layer(super)";
          rightmeta = "layer(super)";
        };
        # :M hint passes all unmapped Super+key combos through to the compositor unchanged
        "super:M" = {
          a = "C-a";
          c = "C-c";
          r = "C-r";
          s = "C-s";
          t = "C-t";
          v = "C-v";
          w = "C-w";
          x = "C-x";
          z = "C-z";
        };
      };
    };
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
    # SDDM login theme — copy of Breeze with the background swapped
    (pkgs.runCommand "sddm-theme-breeze-nixos" { } ''
      mkdir -p $out/share/sddm/themes
      cp -r ${pkgs.kdePackages.plasma-desktop}/share/sddm/themes/breeze $out/share/sddm/themes/breeze-nixos
      chmod -R u+w $out/share/sddm/themes/breeze-nixos
      sed -i "s|^background=.*|background=${../../wallpapers/od_nixos.png}|" \
        $out/share/sddm/themes/breeze-nixos/theme.conf
    '')

    # Browsers & Communication (Brave is a Flatpak, see services.flatpak.packages)
    discord
    signal-desktop

    # Development & Editors
    wezterm
    claude-code

    # Media
    inputs.ani-cli-woolw.packages.${pkgs.stdenv.hostPlatform.system}.default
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

  # RGB control (RAM via SMBus, GPU/board LEDs). The openrgb system service
  # loads the profile named "off" from /var/lib/OpenRGB/profiles on every
  # boot; if that profile doesn't exist yet the server just logs a warning and keeps running.
  services.hardware.openrgb = {
    enable = true;
    motherboard = "amd"; # loads i2c-piix4 so the DIMMs are reachable
    startupProfile = "off";
  };
  # Gigabyte's ACPI tables claim the SMBus I/O range (0xB00, \GSA1.SMBI), so
  # the kernel refuses to bind i2c-piix4 and the DIMMs never show up. Relax
  # the check so the SMBus adapter can load.
  boot.kernelParams = [ "acpi_enforce_resources=lax" ];

  # Disable USB mouse wakeup — mouse movement was waking the system from sleep
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="usb", ATTR{product}=="Razer Cobra Pro", ATTR{power/wakeup}="disabled"
  '';

  nixpkgs.config.allowUnfree = true;

  system.stateVersion = "25.11";
}
