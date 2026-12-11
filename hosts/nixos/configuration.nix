# The desktop: what's specific to this machine. Everything shared by all
# NixOS hosts (desktop, user, packages) is in modules/base.nix.
{ ... }:

{
  imports = [
    ../../modules/amd-gpu.nix
    ../../modules/digital-art.nix
    ../../modules/gaming.nix
  ];

  networking.hostName = "nixos";

  # Desktop always on wall power, doing gaming/dev work — trade the minor
  # extra idle power draw for no frequency-ramp latency. Was "powersave".
  powerManagement.cpuFreqGovernor = "performance";

  # Plasma pulls this in by default (it's what the power-profile widget
  # talks to), but it actively re-applies its own governor/EPP policy based
  # on the selected profile ("balanced" by default) shortly after boot —
  # it was silently overriding cpuFreqGovernor above right after it ran.
  # Laptop-oriented feature; this is a desktop with no battery to manage.
  services.power-profiles-daemon.enable = false;

  # Realtek RTL8852CE Wi-Fi card
  boot.kernelModules = [ "rtw89_8852ce" ];

  # RTL8852CE firmware fails to wake from its low-power states ("failed to
  # leave lps state", "SER catches error"), stalling traffic for ~300 ms every
  # few seconds. Keep the card and its PCIe link out of power saving.
  boot.extraModprobeConfig = ''
    options rtw89_core disable_ps_mode=Y
    options rtw89_pci disable_aspm_l1=Y disable_aspm_l1ss=Y disable_clkreq=Y
  '';
  networking.networkmanager.wifi.powersave = false;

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

  system.stateVersion = "25.11";
}
