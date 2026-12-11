{ pkgs, ... }:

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
  ];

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
