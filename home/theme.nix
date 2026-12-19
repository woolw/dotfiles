# Look of the desktop: Srcery on true black (OLED) with an orange accent.
# Everything it installs lives in theme/:
#
# - theme/SrceryOled.colors: KDE colour scheme, the one place the KDE-side
#   colours are defined (Plasma style and icons take theirs from it)
# - theme/plasma-style/: Plasma style "srcery-oled", generated from Breeze
# - theme/icon-theme/: icon theme "srcery", own icons on top of Breeze Dark
# - ../wallpapers/srcery_doors.{svg,png}: desktop and lock screen wallpaper
#
# App configs (wezterm/, nvim/, gitui/) carry their own copy of the palette,
# so they stay plain files.
{
  pkgs,
  lib,
  ...
}:

let
  # Content-addressed copy of the wallpaper. Referencing the file directly
  # embeds the whole flake source's store path, which changes on every commit —
  # making plasma-manager wipe and regenerate the desktop config on the next
  # login (a race with plasmashell startup that can leave the default
  # wallpaper) and leaving GC-able stale paths in the applet config.
  wallpaperImage = builtins.path {
    path = ../wallpapers/srcery_doors.png;
    name = "srcery_doors.png";
  };

  # Plasma style: Breeze with its task graphics changed by
  # plasma-style/patch.py (an underlined instead of filled active task) and
  # its opaque popup background. Everything else falls back to Breeze, and
  # the colours come from its copy of the colour scheme. Built from the
  # installed Breeze, so it follows Plasma updates.
  plasmaStyle =
    pkgs.runCommand "plasma-style-srcery-oled" { nativeBuildInputs = [ pkgs.python3 ]; }
      ''
        breeze=${pkgs.kdePackages.libplasma}/share/plasma/desktoptheme/default/widgets
        mkdir -p $out/widgets
        cp ${./theme/plasma-style/metadata.json} $out/metadata.json
        # Its own copy of the colour scheme: without one, graphics such as
        # the notification bell fall back to Breeze's white
        cp ${./theme/SrceryOled.colors} $out/colors
        zcat $breeze/tasks.svgz | python3 ${./theme/plasma-style/patch.py} tasks | gzip -9n > $out/widgets/tasks.svgz
        # Popups (notifications, calendar, panel popups) solid black with a
        # thin frame instead of see-through: Breeze's opaque variant
        mkdir -p $out/dialogs
        cp $breeze/../opaque/dialogs/background.svgz $out/dialogs/background.svgz
      '';
in
{
  programs.plasma = {
    workspace = {
      colorScheme = "SrceryOled";
      theme = "srcery-oled"; # Plasma style, see plasmaStyle above
      iconTheme = "srcery";
      wallpaper = wallpaperImage;
      wallpaperFillMode = "preserveAspectCrop";
    };

    # Separate from both the SDDM greeter theme and the desktop wallpaper —
    # this is what shows on the lock screen after inactivity/sleep/resume,
    # and defaults to Breeze's own stock wallpaper unless set explicitly.
    kscreenlocker.appearance.wallpaper = wallpaperImage;

    # Rounded corners and a Srcery orange outline on the active window
    # (kde-rounded-corners, installed in modules/base.nix). Maximized and
    # fullscreen windows keep square corners and no outline (the effect's
    # defaults), so games are left alone. KWin only picks up a newly enabled
    # effect at login or when told to reload, and the effect keeps the
    # colours it loaded with; nix-rebuild handles both (fish/config.fish).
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
  };

  # The colour scheme, with a pure black Window colorset: the Plasma panel
  # background is drawn from it, and there's no other supported way to
  # flatten just the panel to true black for OLED.
  home.file.".local/share/color-schemes/SrceryOled.colors".source = ./theme/SrceryOled.colors;

  home.file.".local/share/plasma/desktoptheme/srcery-oled".source = plasmaStyle;

  # Icon theme "srcery": outline icons for the pinned apps, the NixOS
  # snowflake (launcher, KRunner) and Steam's tray icon, on top of Breeze
  # Dark. They take the colour scheme's text colour, like Breeze's monochrome
  # icons. Add an icon by dropping an SVG named after the app's icon into
  # apps/scalable (or status/scalable for tray icons).
  xdg.dataFile."icons/srcery".source = ./theme/icon-theme;

  # KDE's icon loader (KIconLoader) persists a disk cache of resolved icon
  # theme + name lookups; icons changed above aren't picked up for
  # already-cached names until it is cleared.
  home.activation.clearIconCache = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    rm -f "$HOME/.cache/icon-cache.kcache"
  '';

  # Breeze cursor everywhere, matching Plasma/SDDM (Adwaita here made the
  # cursor change when hovering GTK/XWayland windows)
  home.pointerCursor = {
    enable = true;
    name = "breeze_cursors";
    size = 24;
    package = pkgs.kdePackages.breeze;
    gtk.enable = true;
  };

  # GTK apps: dark Adwaita with Papirus icons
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
}
