{ pkgs, ... }:

let
  # Chokistream: streams the (New) 2DS XL's screens to the PC over Wi-Fi.
  # A Java rewrite of Snickerstream, which is Windows-only. Not in nixpkgs,
  # so the release jar is pinned here; bump version and hash by hand.
  # Stream with ChirunoMod (HzMod's successor) rather than NTR: NTR's
  # frames have the blue channel wrong in Virtual Console games (white
  # turns yellow), which Chokistream's "VC Blue Shift" can't undo.
  chokistream =
    let
      version = "2.2";
      jar = pkgs.fetchurl {
        url = "https://github.com/Eiim/Chokistream/releases/download/v${version}/chokistream.jar";
        sha256 = "0d2aggiqpzwcdy48d9dmhxg49vy3jbbfnlgp1wmihv2n7qjx7xgs";
      };
      desktopItem = pkgs.makeDesktopItem {
        name = "chokistream";
        desktopName = "Chokistream";
        comment = "Stream a 3DS's screens over Wi-Fi (NTR / HzMod)";
        exec = "chokistream";
        icon = "video-display";
        categories = [ "Game" ];
      };
    in
    pkgs.runCommand "chokistream-${version}" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
      mkdir -p $out/bin $out/share/applications
      # It keeps chokistream.ini in the working directory, so run it from a
      # writable one instead of wherever it was launched.
      makeWrapper ${pkgs.jre}/bin/java $out/bin/chokistream \
        --run 'mkdir -p "''${XDG_CONFIG_HOME:-$HOME/.config}/chokistream" && cd "''${XDG_CONFIG_HOME:-$HOME/.config}/chokistream"' \
        --add-flags "-jar ${jar}"
      cp ${desktopItem}/share/applications/* $out/share/applications/
    '';
in
{
  # Steam
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true; # Steam Frame streaming
    # GE-Proton from nixpkgs (shows up in Steam as "GE-Proton"), updated with
    # the flake instead of downloaded unpinned by protonup-qt
    extraCompatPackages = [ pkgs.proton-ge-bin ];
  };

  # Gaming utilities
  environment.systemPackages = with pkgs; [
    mangohud
    gamescope
    chokistream
  ];

  # NTR(-HR) on the 3DS pushes its video to the PC as UDP on port 8001.
  # HzMod works the other way round (the PC connects to the 3DS), so it
  # needs nothing opened here.
  networking.firewall.allowedUDPPorts = [ 8001 ];

  # GameMode
  programs.gamemode.enable = true;

  # Don't throttle processes that do split locks. With the default (1) the
  # kernel deliberately stalls the offending thread on every bus lock as a
  # penalty — Steam/Proton games trip this constantly (journal showed
  # thousands of traps), causing hitches/freezes. SteamOS ships 0 as well.
  boot.kernel.sysctl."kernel.split_lock_mitigate" = 0;

  # In-kernel Windows sync primitives for Wine/Proton. Nothing autoloads the
  # module, so /dev/ntsync is missing and Proton silently falls back to fsync.
  boot.kernelModules = [ "ntsync" ];
}
