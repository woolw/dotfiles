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
    tpm = {
      imports = [ machine ];
      virtualisation.tpm.enable = true; # software TPM (swtpm)
    };
  };

  testScript = ''
    import re

    PASS = "alpha bravo charlie delta echo foxtrot"
    # Answers every prompt; /nonexistent keeps the host check from going online
    ENV = f"SETUP_PHASE=installer SETUP_FLAKE=/nonexistent SETUP_YES=1 SETUP_PASSPHRASE='{PASS}'"

    def checklist_env(node, env):
        out = node.succeed(f"{env} setup --check")
        return re.sub(r"\x1b\[[0-9;]*m", "", out)

    def checklist(node):
        return checklist_env(node, ENV)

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

    with subtest("tpm: adds a recovery key and a TPM slot"):
        tpm.wait_for_unit("multi-user.target")
        tpm.succeed("test -e /dev/tpmrm0")
        tpm.succeed(
            f"printf %s '{PASS}' | cryptsetup luksFormat --batch-mode --type luks2 --label cryptroot --key-file=- /dev/vdb",
            "udevadm trigger --action=change /dev/vdb && udevadm settle",
            # Fake firmware: Secure Boot on, platform key owned by our sbctl GUID
            "mkdir -p /var/lib/sbctl /fake-efivars",
            "echo 11223344-5566-7788-99aa-bbccddeeff00 > /var/lib/sbctl/GUID",
            "G=8be4df61-93ca-11d2-aa0d-00e098032b8c;"
            " printf '\\x07\\x00\\x00\\x00\\x01' > /fake-efivars/SecureBoot-$G;"
            " printf '\\x07\\x00\\x00\\x00\\x00' > /fake-efivars/SetupMode-$G;"
            " { printf '\\x07\\x00\\x00\\x00'; head -c 28 /dev/zero;"
            "   printf '\\x44\\x33\\x22\\x11\\x66\\x55\\x88\\x77\\x99\\xaa\\xbb\\xcc\\xdd\\xee\\xff\\x00'; } > /fake-efivars/PK-$G",
        )
        tpm_env = f"{ENV} SETUP_PHASE=installed SETUP_EFIVARS=/fake-efivars"
        assert "○ TPM unlock" in checklist_env(tpm, tpm_env), "TPM step not open"

        out = tpm.succeed(f"{tpm_env} setup --step tpm")
        found = re.search(r"Recovery key: (\S+)", out)
        assert found, out
        key = found.group(1)
        slots = tpm.succeed("systemd-cryptenroll /dev/disk/by-label/cryptroot")
        assert "recovery" in slots and "tpm2" in slots, slots

    with subtest("tpm: the recovery key and the TPM each unlock the disk"):
        tpm.succeed(f"printf %s '{key}' | cryptsetup open --test-passphrase --key-file=- /dev/disk/by-label/cryptroot")
        # No passphrase given: only the TPM can open it
        tpm.succeed("systemd-cryptsetup attach t /dev/disk/by-label/cryptroot - tpm2-device=auto,headless=true")
        tpm.succeed("test -e /dev/mapper/t && systemd-cryptsetup detach t")

    with subtest("tpm: a rerun has nothing to do"):
        assert "✓ TPM unlock" in checklist_env(tpm, tpm_env)
        tpm.fail(f"{tpm_env} setup --step tpm")
  '';
}
