_:

# Disk layout shared by every NixOS host, found by filesystem label rather
# than by UUID, so no host config depends on one disk. The setup script
# (`nix run .#setup`) creates exactly these labels:
#
#   NIXBOOT     vfat EFI partition, mounted at /boot (may be shared with Windows)
#   cryptroot   LUKS2 container holding the root filesystem
#   nixos-root  ext4 inside it, mounted at /
#
# The root unlocks from the TPM without a prompt, bound to PCR 7 (Secure Boot
# state and keys), so kernel updates don't affect it. If the TPM refuses (a
# firmware update or a Secure Boot key change), the boot asks for the
# passphrase instead; the setup script enrolls the TPM again.
{
  boot.initrd.luks.devices.cryptroot = {
    device = "/dev/disk/by-label/cryptroot";
    allowDiscards = true; # TRIM for the SSD
    crypttabExtraOpts = [ "tpm2-device=auto" ];
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos-root";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/NIXBOOT";
    fsType = "vfat";
    options = [
      "fmask=0077"
      "dmask=0077"
    ];
  };

  # zram only (see the host config); no swap partition
  swapDevices = [ ];
}
