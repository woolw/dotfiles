# Plasma style "srcery-oled": Breeze with its task graphics changed by
# patch.py (an underlined instead of filled active task) and its opaque popup
# background. Everything else falls back to Breeze, and the colours come from
# its copy of the colour scheme. Built from the installed Breeze, so it
# follows Plasma updates. The output is the style's folder itself.
#
# Used for the user (home/theme.nix) and the SDDM login screen
# (modules/sddm.nix), which passes its own adjusted colour scheme.
{
  runCommand,
  python3,
  kdePackages,
  colors ? ../SrceryOled.colors,
}:

runCommand "plasma-style-srcery-oled" { nativeBuildInputs = [ python3 ]; } ''
  breeze=${kdePackages.libplasma}/share/plasma/desktoptheme/default/widgets
  mkdir -p $out/widgets
  cp ${./metadata.json} $out/metadata.json
  # Its own copy of the colour scheme: without one, graphics such as the
  # notification bell fall back to Breeze's white
  cp ${colors} $out/colors
  zcat $breeze/tasks.svgz | python3 ${./patch.py} tasks | gzip -9n > $out/widgets/tasks.svgz
  # Popups (notifications, calendar, panel popups) solid black with a thin
  # frame instead of see-through: Breeze's opaque variant
  mkdir -p $out/dialogs
  cp $breeze/../opaque/dialogs/background.svgz $out/dialogs/background.svgz
''
