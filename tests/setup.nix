{
  testers,
  setup,
  gptfdisk,
  dosfstools,
  e2fsprogs,
  cryptsetup,
}:

# VM test for scripts/setup.sh's disk steps, on throwaway virtual disks:
#   nix build .#checks.x86_64-linux.setup
#
# whole:    a blank disk is erased, partitioned, encrypted and mounted.
# existing: a dual-boot layout (EFI partition with Windows files, a Windows
#           partition, a free partition) keeps its partition table, Windows
#           data and EFI files; only the free partition is formatted.
let
  machine = {
    virtualisation.emptyDiskImages = [ 2048 ]; # /dev/vdb
    environment.systemPackages = [
      setup
      gptfdisk
      dosfstools
      e2fsprogs
      cryptsetup
    ];
  };
in
testers.runNixOSTest {
  name = "setup";
  nodes = {
    whole = machine;
    existing = machine;
  };

  testScript = ''
    import re

    PASS = "alpha bravo charlie delta echo foxtrot"
    # Answers every prompt; /nonexistent keeps the host check from going online
    ENV = f"SETUP_PHASE=installer SETUP_FLAKE=/nonexistent SETUP_YES=1 SETUP_PASSPHRASE='{PASS}'"

    def checklist(node):
        out = node.succeed(f"{ENV} setup --check")
        return re.sub(r"\x1b\[[0-9;]*m", "", out)

    def assert_prepared(node):
        node.succeed("findmnt -S LABEL=nixos-root -M /mnt")
        node.succeed("findmnt -S LABEL=NIXBOOT -M /mnt/boot")
        node.succeed('test "$(lsblk -dno FSTYPE /dev/disk/by-label/cryptroot)" = crypto_LUKS')
        out = checklist(node)
        assert "✓ Prepare the disk" in out, out
        assert "✓ Mount the filesystems" in out, out

    start_all()

    with subtest("whole disk: erase, partition, encrypt, mount"):
        whole.wait_for_unit("multi-user.target")
        out = whole.succeed(f"{ENV} SETUP_MODE=whole SETUP_DISK=/dev/vdb setup")
        assert_prepared(whole)
        # The next step isn't automated yet, so it hands over with instructions
        assert "Your turn: Install NixOS" in re.sub(r"\x1b\[[0-9;]*m", "", out), out
        whole.succeed('test "$(lsblk -dno PARTLABEL /dev/vdb1)" = NIXBOOT')

    with subtest("whole disk: the passphrase unlocks it"):
        whole.succeed("umount /mnt/boot /mnt && cryptsetup close cryptroot")
        whole.succeed(f"printf %s '{PASS}' | cryptsetup open --test-passphrase --key-file=- /dev/disk/by-label/cryptroot")
        whole.fail("printf %s 'wrong words' | cryptsetup open --test-passphrase --key-file=- /dev/disk/by-label/cryptroot")

    with subtest("whole disk: a rerun only unlocks and mounts again"):
        # Closed and unmounted by the previous subtest
        table = whole.succeed("sfdisk -d /dev/vdb")
        whole.succeed(f"{ENV} setup >&2")
        assert_prepared(whole)
        assert whole.succeed("sfdisk -d /dev/vdb") == table, "rerun changed the partition table"

    with subtest("existing partitions: keep the table, Windows and its EFI files"):
        existing.wait_for_unit("multi-user.target")
        existing.succeed(
            "sgdisk -n1:0:+600M -t1:ef00 -n2:0:+500M -t2:0700 -n3:0:0 -t3:8300 /dev/vdb",
            "udevadm settle",
            "mkfs.vfat -F 32 /dev/vdb1",
            "mkdir /esp && mount /dev/vdb1 /esp && mkdir -p /esp/EFI/Microsoft && echo windows > /esp/EFI/Microsoft/marker && umount /esp",
            "head -c 100M /dev/urandom > /dev/vdb2",
            "mkfs.ext4 -q -L olddata /dev/vdb3",
        )
        table = existing.succeed("sfdisk -d /dev/vdb")
        windows = existing.succeed("sha256sum < /dev/vdb2")

        existing.succeed(f"{ENV} SETUP_MODE=existing SETUP_ESP=/dev/vdb1 SETUP_ROOT=/dev/vdb3 setup >&2")

        assert_prepared(existing)
        assert existing.succeed("sfdisk -d /dev/vdb") == table, "partition table changed"
        assert existing.succeed("sha256sum < /dev/vdb2") == windows, "Windows partition changed"
        existing.succeed("test -e /mnt/boot/EFI/Microsoft/marker")
        existing.succeed('test "$(lsblk -dno LABEL /dev/vdb1)" = NIXBOOT')
  '';
}
