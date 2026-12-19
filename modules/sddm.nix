# SDDM login screen, matching the desktop and lock screen: Breeze with a
# dimmed copy of the wallpaper, and the Srcery colour scheme and Plasma style.
#
# Breeze's SDDM theme only takes a background and a few switches from its
# theme.conf. Text, input fields, the selected user's ring and the login
# button take their colours from the `sddm` user's own KDE settings, so those
# are written to /var/lib/sddm/.config below.
{ pkgs, ... }:

let
  # The wallpaper, blurred and darkened so the clock and fields stand out.
  # Done here instead of by Breeze's own wallpaper filter, which also lowers
  # the contrast and so turns black into #121212 (switched off below).
  dimmedWallpaper =
    pkgs.runCommand "srcery_doors-login.png" { nativeBuildInputs = [ pkgs.imagemagick ]; }
      ''
        magick ${../wallpapers/srcery_doors.png} -blur 0x12 -fill black -colorize 55% $out
      '';

  # The Srcery colour scheme with a pure black Complementary background:
  # Breeze's login screen lays that colour over the blurred wallpaper, and
  # Srcery's #1c1b19 there turns the screen dark grey instead of OLED black.
  colors = pkgs.runCommand "SrceryOledLogin.colors" { } ''
    sed '/^\[Colors:Complementary\]$/,/^\[/ s/^BackgroundNormal=.*/BackgroundNormal=0,0,0/' \
      ${../home/theme/SrceryOled.colors} > $out
  '';

  # Plasma style "srcery-oled" with those colours, installed system-wide for
  # the greeter (the user's own copy in ~/.local/share takes precedence in
  # the desktop session)
  plasmaStyle = pkgs.callPackage ../home/theme/plasma-style { inherit colors; };

  # The sddm user's KDE settings: the colour scheme (a scheme file is valid
  # kdeglobals as is) plus the icon theme, and the Plasma style
  kdeglobals = pkgs.runCommand "sddm-kdeglobals" { } ''
    cat ${colors} > $out
    printf '\n[Icons]\nTheme=breeze-dark\n' >> $out
  '';
  plasmarc = pkgs.writeText "sddm-plasmarc" ''
    [Theme]
    name=srcery-oled
  '';
in
{
  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
    # Breeze has no user-config override (no theme.conf.user support), so
    # this is a copy of it (sddm-theme-breeze-nixos below).
    theme = "breeze-nixos";
    settings.Theme = {
      # Lost by renaming away from "breeze" — the module only special-cases
      # that exact name (see nixos/modules/.../sddm.nix), restore manually.
      CursorTheme = "breeze_cursors";
      CursorSize = 24;
    };
  };

  environment.systemPackages = [
    (pkgs.runCommand "sddm-theme-breeze-nixos" { } ''
      mkdir -p $out/share/sddm/themes
      cp -r ${pkgs.kdePackages.plasma-desktop}/share/sddm/themes/breeze $out/share/sddm/themes/breeze-nixos
      chmod -R u+w $out/share/sddm/themes/breeze-nixos
      cd $out/share/sddm/themes/breeze-nixos
      sed -i -e "s|^background=.*|background=${dimmedWallpaper}|" \
        -e "s|^color=.*|color=#000000|" theme.conf
      # Breeze's wallpaper filter (WallpaperFader) off; the wallpaper above
      # is blurred and darkened already. Fails the build if Breeze changes.
      grep -q 'visible: config.type === "image"' Main.qml
      sed -i '/WallpaperFader {/,/}/ s/visible: config.type === "image"/visible: false/' Main.qml
      grep -q 'visible: false' Main.qml
    '')
    (pkgs.runCommand "plasma-style-srcery-oled-system" { } ''
      mkdir -p $out/share/plasma/desktoptheme
      ln -s ${plasmaStyle} $out/share/plasma/desktoptheme/srcery-oled
    '')
  ];

  # /var/lib/sddm is the sddm user's home
  systemd.tmpfiles.rules = [
    "d /var/lib/sddm/.config 0755 sddm sddm -"
    "L+ /var/lib/sddm/.config/kdeglobals - - - - ${kdeglobals}"
    "L+ /var/lib/sddm/.config/plasmarc - - - - ${plasmarc}"
  ];
}
