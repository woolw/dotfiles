# KDE Plasma: panel and its widgets, virtual desktops, shortcuts and session
# behaviour (via plasma-manager). Colours, icons and wallpaper are in
# theme.nix.
{ config, ... }:

{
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

    kwin.virtualDesktops = {
      number = 4;
      rows = 1;
    };

    panels = [
      {
        location = "top";
        height = 44;
        widgets = [
          {
            kickoff.icon = "nix-snowflake"; # from the srcery icon theme
          }
          # Own pager widget (plasmoids/pager): small rounded boxes, the
          # current desktop outlined in the accent colour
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
          # Own monitor widget (plasmoids/monitors): CPU, GPU and RAM load as
          # a dim label and a bold value in a Srcery colour, which the stock
          # text-only system monitor can't style
          "dev.woolw.monitors"
          "org.kde.plasma.marginsseparator"
          # Written as a plain widget rather than plasma-manager's systemTray
          # helper, which has no way to set knownItems (below)
          {
            name = "org.kde.plasma.systemtray";
            config.General =
              let
                # Always in the bar
                shown = [
                  # also provides the keyboard volume keys, so it must stay loaded
                  "org.kde.plasma.volume"
                  "org.kde.plasma.networkmanagement"
                  "org.kde.plasma.bluetooth"
                ];
              in
              {
                shownItems = shown;
                # Only these tray widgets are loaded at all; everything else
                # (clipboard, contacts, printers, weather, ...) is left out, so
                # the popup and its arrow stay empty. That includes the media
                # player: it never hides itself, it only drops into the popup
                # when nothing plays. The media keys don't need it (a KDE
                # background service handles them).
                extraItems = shown;
                # The tray loads every tray widget it hasn't seen before by
                # itself (KDE Connect's did this after an update, bringing the
                # arrow back). Listing them as already known keeps them out; a
                # widget that is new to this list can still slip in.
                knownItems = [
                  "org.kde.plasma.mediacontroller"
                  "org.kde.plasma.devicenotifier"
                  "org.kde.plasma.clipboard"
                  "org.kde.plasma.notifications"
                  "org.kde.plasma.manage-inputmethod"
                  "org.kde.plasma.cameraindicator"
                  "org.kde.plasma.printmanager"
                  "org.kde.plasma.battery"
                  "org.kde.merkuro.contact.applet"
                  "org.kde.kscreen"
                  "org.kde.plasma.networkmanagement"
                  "org.kde.plasma.brightness"
                  "org.kde.plasma.bluetooth"
                  "org.kde.plasma.volume"
                  "org.kde.plasma.keyboardindicator"
                  "org.kde.plasma.dwellclicker"
                  "org.kde.plasma.keyboardlayout"
                  "org.kde.plasma.weather"
                  "org.kde.kdeconnect"
                ];
              };
          }
          # Outside the tray, so it is always the rightmost icon (the tray
          # orders its own icons)
          "org.kde.plasma.notifications"
          # Own clock widget (plasmoids/clock): bold HH:mm beside a smaller,
          # dimmer yyyy-MM-dd, which the stock clock can't style
          "dev.woolw.clock"
        ];
      }
    ];

    # Always boot into a clean session instead of reopening whatever windows
    # were open at last logout/reboot.
    session.sessionRestore.restoreOpenApplicationsOnLogin = "startWithEmptySession";

    # Desktop on mains power: never dim, blank or sleep on idle.
    # Battery profiles don't apply to this desktop.
    powerdevil.AC = {
      dimDisplay.enable = false;
      turnOffDisplay.idleTimeout = "never";
      autoSuspend.action = "nothing";
    };

    # No automatic lock on idle; locking stays manual (Meta+L).
    kscreenlocker.autoLock = false;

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

  # Own panel widgets (plasmoids/), found by Plasma under their plugin Id.
  # nix-rebuild restarts plasmashell when one of them changes, since it keeps
  # the widget code it loaded first (fish/config.fish, _plasma_apply).
  home.file.".local/share/plasma/plasmoids/dev.woolw.clock".source = ./plasmoids/clock;
  home.file.".local/share/plasma/plasmoids/dev.woolw.monitors".source = ./plasmoids/monitors;
  home.file.".local/share/plasma/plasmoids/dev.woolw.pager".source = ./plasmoids/pager;
}
