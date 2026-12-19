# NixOS-specific Home Manager configuration
{
  config,
  pkgs,
  lib,
  inputs,
  username,
  ...
}:

let
  # Content-addressed copy of the wallpaper. Referencing the file directly
  # embeds the whole flake source's store path, which changes on every commit —
  # making plasma-manager wipe and regenerate the desktop config on the next
  # login (a race with plasmashell startup that can leave the default
  # wallpaper) and leaving GC-able stale paths in the applet config.
  wallpaperImage = builtins.path {
    path = ../../wallpapers/srcery_doors.png;
    name = "srcery_doors.png";
  };

  # Plasma style: Breeze with its task graphics changed by
  # plasma-style/patch.py (an underlined instead of filled active task) and
  # its opaque popup background. Everything else falls back to Breeze, and
  # the colours come from its copy of the colour scheme. Built from the
  # installed Breeze, so it follows Plasma updates.
  srceryPlasmaStyle =
    pkgs.runCommand "plasma-style-srcery-oled" { nativeBuildInputs = [ pkgs.python3 ]; }
      ''
        breeze=${pkgs.kdePackages.libplasma}/share/plasma/desktoptheme/default/widgets
        mkdir -p $out/widgets
        cp ${./plasma-style/metadata.json} $out/metadata.json
        # Its own copy of the colour scheme: without one, graphics such as
        # the notification bell fall back to Breeze's white
        cp ${./SrceryOled.colors} $out/colors
        zcat $breeze/tasks.svgz | python3 ${./plasma-style/patch.py} tasks | gzip -9n > $out/widgets/tasks.svgz
        # Popups (notifications, calendar, panel popups) solid black with a
        # thin frame instead of see-through: Breeze's opaque variant
        mkdir -p $out/dialogs
        cp $breeze/../opaque/dialogs/background.svgz $out/dialogs/background.svgz
      '';
in
{
  imports = [
    inputs.plasma-manager.homeModules.plasma-manager
    ../shared # Cross-platform config
  ];

  home.username = username;
  home.homeDirectory = "/home/${username}";
  home.stateVersion = "25.11";

  # Let Home Manager manage itself
  programs.home-manager.enable = true;

  programs.ssh = {
    enableDefaultConfig = false;
    settings."github.com" = {
      IdentityFile = "~/.ssh/nixos_ed25519";
      IdentitiesOnly = true;
    };
  };

  programs.git.settings.user.signingkey = "~/.ssh/nixos_ed25519.pub";

  # KDE's icon loader (KIconLoader) persists a disk cache of resolved icon
  # theme + name lookups. Icon overrides under ~/.local/share/icons dropped
  # by home.file won't be picked up by already-cached names/themes until
  # this is cleared.
  home.activation.clearIconCache = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    rm -f "$HOME/.cache/icon-cache.kcache"
  '';

  home.file."Pictures/Screenshots/.keep".text = "";

  # Breeze everywhere, matching Plasma/SDDM (Adwaita here made the cursor
  # change when hovering GTK/XWayland windows)
  home.pointerCursor = {
    enable = true;
    name = "breeze_cursors";
    size = 24;
    package = pkgs.kdePackages.breeze;
    gtk.enable = true;
  };

  # GTK dark theme
  gtk = {
    enable = true;
    gtk4.theme = null;
    theme = {
      name = "Adwaita-dark";
      package = pkgs.gnome-themes-extra;
    };
    iconTheme = {
      name = "Papirus-Dark";
      # Folders in Srcery orange, like the KDE accent
      package = pkgs.papirus-icon-theme.override { color = "orange"; };
    };
    cursorTheme = {
      name = "breeze_cursors";
      size = 24;
      package = pkgs.kdePackages.breeze;
    };
    font = {
      name = "Noto Sans";
      size = 10;
      package = pkgs.noto-fonts;
    };
    gtk2.extraConfig = ''
      gtk-enable-animations=1
      gtk-primary-button-warps-slider=1
      gtk-toolbar-style=3
      gtk-menu-images=1
      gtk-button-images=1
      gtk-cursor-blink-time=1000
      gtk-cursor-blink=1
      gtk-sound-theme-name="ocean"
    '';
    gtk3.extraConfig = {
      gtk-application-prefer-dark-theme = true;
      gtk-button-images = true;
      gtk-cursor-blink = true;
      gtk-cursor-blink-time = 1000;
      gtk-decoration-layout = "icon:minimize,maximize,close";
      gtk-enable-animations = true;
      gtk-menu-images = true;
      gtk-primary-button-warps-slider = true;
      gtk-sound-theme-name = "ocean";
      gtk-toolbar-style = 3;
    };
    gtk4.extraConfig = {
      gtk-application-prefer-dark-theme = true;
      gtk-cursor-blink = true;
      gtk-cursor-blink-time = 1000;
      gtk-decoration-layout = "icon:minimize,maximize,close";
      gtk-enable-animations = true;
      gtk-primary-button-warps-slider = true;
      gtk-sound-theme-name = "ocean";
    };
    gtk4.extraCss = "@import 'colors.css';";
  };
  gtk.gtk2.force = true;

  programs.plasma = {
    enable = true;

    shortcuts = {
      # Close (not kill) the active window; keep Alt+F4 too. Meta+Q was
      # freed from the Activity Switcher below. KWin's force-kill stays
      # on its default Meta+Ctrl+Esc.
      kwin."Window Close" = [
        "Meta+Q"
        "Alt+F4"
      ];
      plasmashell."manage activities" = [ ];
    };
    workspace = {
      colorScheme = "SrceryOled";
      theme = "srcery-oled"; # Plasma style, see srceryPlasmaStyle above
      iconTheme = "srcery"; # Breeze Dark plus own icons, see icon-theme below
      wallpaper = wallpaperImage;
      wallpaperFillMode = "preserveAspectCrop";
    };

    # Separate from both the SDDM greeter theme and the desktop wallpaper —
    # this is what shows on the lock screen after inactivity/sleep/resume,
    # and defaults to Breeze's own stock wallpaper unless set explicitly.
    kscreenlocker.appearance.wallpaper = wallpaperImage;

    kwin.virtualDesktops = {
      number = 4;
      rows = 1;
    };

    # Rounded corners and a Srcery orange outline on the active window
    # (kde-rounded-corners, installed in modules/base.nix). Maximized and
    # fullscreen windows keep square corners and no outline (the effect's
    # defaults), so games are left alone. KWin only picks up a newly enabled
    # effect at login or on `qdbus org.kde.KWin /KWin reconfigure`.
    configFile.kwinrc = {
      Plugins.kwin4_effect_shapecornersEnabled = true;
      "Round-Corners" = {
        Size = 10;
        InactiveCornerRadius = 10;
        # Switch the outline instantly on focus changes instead of fading
        AnimationDuration = 0;
        # 1 px is barely visible on a 32" 4K screen at 100% scaling
        OutlineThickness = 2;
        OutlineColor = "255,95,0";
        InactiveOutlineThickness = 2;
        InactiveOutlineColor = "38,38,38";
        # The effect draws a second, white outline by default
        SecondOutlineThickness = 0;
        InactiveSecondOutlineThickness = 0;
        # Polonium tiles every window, and the effect skips tiled ones by
        # default
        DisableRoundTile = false;
        DisableOutlineTile = false;
      };
    };

    panels = [
      {
        location = "top";
        height = 44;
        widgets = [
          {
            kickoff.icon = "nix-snowflake"; # from the srcery icon theme
          }
          # Own pager widget (home/nixos/plasmoids/pager): small rounded boxes,
          # the current desktop outlined in the accent colour
          "dev.woolw.pager"
          {
            iconTasks = {
              launchers = [
                "applications:org.wezfurlong.wezterm.desktop"
                "applications:com.brave.Browser.desktop"
                "applications:steam.desktop"
                "applications:discord.desktop"
                "applications:signal.desktop"
              ];
            };
          }
          # Own monitor widget (home/nixos/plasmoids/monitors): CPU, GPU and
          # RAM load as a dim label and a bold value in a Srcery colour,
          # which the stock text-only system monitor can't style
          "dev.woolw.monitors"
          "org.kde.plasma.marginsseparator"
          {
            systemTray.items = rec {
              # Always in the bar
              shown = [
                # also provides the keyboard volume keys, so it must stay loaded
                "org.kde.plasma.volume"
                "org.kde.plasma.networkmanagement"
                "org.kde.plasma.bluetooth"
              ];
              # Only these tray widgets are loaded at all; everything else
              # (volume, clipboard, contacts, printers, weather, ...) is left
              # out, so the popup and its arrow stay empty. The media player
              # isn't pinned, so it shows only while something plays.
              extra = shown ++ [ "org.kde.plasma.mediacontroller" ];
            };
          }
          # Outside the tray, so it is always the rightmost icon (the tray
          # orders its own icons)
          "org.kde.plasma.notifications"
          # Own clock widget (home/nixos/plasmoids/clock): bold HH:mm beside a
          # smaller, dimmer yyyy-MM-dd, which the stock clock can't style
          "dev.woolw.clock"
        ];
      }
    ];

    # Always boot into a clean session instead of reopening whatever windows
    # were open at last logout/reboot.
    session.sessionRestore.restoreOpenApplicationsOnLogin = "startWithEmptySession";

    # Keep the desktop empty: point the desktop containment's Folder View at
    # a directory that's never written to instead of the default `desktop:/`
    # (~/Desktop), so no icons ever appear regardless of what lands there.
    startup.desktopScript."empty_desktop" = {
      text = ''
        let allDesktops = desktops();
        for (const d of allDesktops) {
          d.currentConfigGroup = ["General"];
          d.writeConfig("url", "file://${config.home.homeDirectory}/.local/share/empty-desktop");
        }
      '';
      priority = 3;
    };
  };

  home.file.".local/share/empty-desktop/.keep".text = "";

  # Own panel widgets, found by Plasma under their plugin Id
  home.file.".local/share/plasma/plasmoids/dev.woolw.clock".source = ./plasmoids/clock;
  home.file.".local/share/plasma/plasmoids/dev.woolw.monitors".source = ./plasmoids/monitors;
  home.file.".local/share/plasma/plasmoids/dev.woolw.pager".source = ./plasmoids/pager;
  home.file.".local/share/plasma/desktoptheme/srcery-oled".source = srceryPlasmaStyle;

  # Icon theme "srcery" (home/nixos/icon-theme): outline icons for the pinned
  # apps, the NixOS snowflake (launcher, KRunner) and Steam's tray icon, on
  # top of Breeze Dark. They take the colour scheme's text colour, like
  # Breeze's monochrome icons. Add an icon by dropping an SVG named after the
  # app's icon into apps/scalable (or status/scalable for tray icons).
  xdg.dataFile."icons/srcery".source = ./icon-theme;

  # Srcery colours with a pure black Window colorset: the Plasma panel
  # background is drawn from it, and there's no other supported way to
  # flatten just the panel to true black for OLED. Referenced above as
  # workspace.colorScheme.
  home.file.".local/share/color-schemes/SrceryOled.colors".source = ./SrceryOled.colors;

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

  # NixOS-specific packages
  home.packages = with pkgs; [
    wl-clipboard # wl-copy/wl-paste, for terminal programs
  ];
}
