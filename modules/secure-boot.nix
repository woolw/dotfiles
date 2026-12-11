{ lib, pkgs, ... }:

{
  # Secure Boot via Lanzaboote: it replaces systemd-boot's installer and signs
  # the boot loader and each generation's kernel + initrd with our own keys.
  # systemd-boot settings (boot.loader.timeout, the auto-detected Windows
  # entry) carry over.
  #
  # Keys live in /var/lib/sbctl, created once with `sudo sbctl create-keys`
  # before the first build. Enrolling them in the firmware is a manual step
  # (`sudo sbctl enroll-keys --microsoft`, firmware in setup mode); the
  # Microsoft keys must stay or the GPU's option ROM and Windows are rejected.
  # Full procedure: the "Secure Boot & disk encryption runbook" doc.
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";
  };

  environment.systemPackages = [ pkgs.sbctl ];
}
