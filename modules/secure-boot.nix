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
  # Microsoft keys must stay in db or the GPU's option ROM and Windows are
  # rejected. Microsoft's KEKs are then taken out again (`sudo sbctl
  # enroll-keys --partial KEK`): with them, Windows Update rewrites db/dbx,
  # which changes PCR 7 and breaks the TPM unlock. The setup script does both.
  # See docs/software/secure-boot-kek.md.
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";
  };

  environment.systemPackages = [ pkgs.sbctl ];
}
