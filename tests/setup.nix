{
  testers,
  setup,
  gptfdisk,
  dosfstools,
  e2fsprogs,
  cryptsetup,
  git,
  tpm2-tools,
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
      git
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
      environment.systemPackages = [ tpm2-tools ]; # to change PCR 7 in the test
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

    def strip(out):
        return re.sub(r"\x1b\[[0-9;]*m", "", out)

    # The install runs with nixos-install and nixos-enter stubbed: a real
    # install would pull a whole system into the VM. The stubs record their
    # calls and leave what a finished install leaves. The dotfiles come from a
    # local stand-in for the GitHub repo with one host, testhost.
    STUBBED = f"PATH=/stub:$PATH {ENV} SETUP_REPO=/srv/dotfiles.git"

    def install_stubs(node):
        node.succeed(
            "mkdir -p /stub",
            "cat > /stub/nixos-install <<'EOF'\n"
            "#!/bin/sh\n"
            'echo "$@" > /tmp/install-args\n'
            "test -e /mnt/var/lib/sbctl/keys/db/db.pem || { echo 'no keys before install' >&2; exit 1; }\n"
            "mkdir -p /mnt/etc /mnt/nix/var/nix/profiles /mnt/home/tester\n"
            "touch /mnt/etc/NIXOS /mnt/nix/var/nix/profiles/system\n"
            "echo 'tester:x:1000:100::/home/tester:/bin/sh' > /mnt/etc/passwd\n"
            "echo 'tester:!:1::::::' > /mnt/etc/shadow\n"
            "EOF",
            "cat > /stub/nixos-enter <<'EOF'\n"
            "#!/bin/sh\n"
            "cat > /tmp/chpasswd\n"
            "sed -i 's/^tester:!:/tester:$6$stub:/' /mnt/etc/shadow\n"
            "EOF",
            "chmod +x /stub/*",
            "git init -q --bare -b main /srv/dotfiles.git",
            "mkdir -p /tmp/src/hosts/testhost && cd /tmp/src && git init -q"
            " && echo hi > README && echo '{ }' > hosts/testhost/hardware-configuration.nix && git add ."
            " && git -c user.name=t -c user.email=t@t commit -qm init && git push -q /srv/dotfiles.git HEAD:main",
        )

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
        whole.succeed(f"{ENV} SETUP_MODE=whole SETUP_DISK=/dev/vdb setup --step disk >&2")
        whole.succeed(f"{ENV} setup --step mounted >&2")
        assert_prepared(whole)
        whole.succeed('test "$(lsblk -dno PARTLABEL /dev/vdb1)" = NIXBOOT')

    with subtest("unattended: a missing answer stops the script instead of hanging"):
        install_stubs(whole)
        # No terminal (</dev/null), as in an unattended run. Next is the
        # install: no SETUP_YES for its confirmation...
        out = whole.fail("SETUP_PHASE=installer SETUP_FLAKE=/nonexistent timeout 60 setup </dev/null 2>&1")
        assert "No terminal to ask" in out and "SETUP_YES" in out, out
        # ...and no SETUP_HOST to pick the host with
        out = whole.fail(f"{ENV} SETUP_REPO=/srv/dotfiles.git timeout 60 setup </dev/null 2>&1")
        assert "No terminal to ask" in out and "SETUP_HOST" in out, out

    with subtest("whole disk: the passphrase unlocks it"):
        whole.succeed("umount /mnt/boot /mnt && cryptsetup close cryptroot")
        whole.succeed(f"printf %s '{PASS}' | cryptsetup open --test-passphrase --key-file=- /dev/disk/by-label/cryptroot")
        whole.fail("printf %s 'wrong words' | cryptsetup open --test-passphrase --key-file=- /dev/disk/by-label/cryptroot")

    with subtest("whole disk: a rerun only unlocks and mounts again"):
        # Closed and unmounted by the previous subtest
        table = whole.succeed("sfdisk -d /dev/vdb")
        whole.succeed(f"{ENV} setup --step mounted >&2")
        assert_prepared(whole)
        assert whole.succeed("sfdisk -d /dev/vdb") == table, "rerun changed the partition table"

    with subtest("install an existing host, then dotfiles and password"):
        out = whole.succeed(f"{STUBBED} SETUP_HOST=testhost SETUP_USER_PASSWORD=hunter2 setup")
        args = whole.succeed("cat /tmp/install-args")
        assert "--root /mnt --flake /mnt/var/lib/setup/dotfiles#testhost --no-root-password" in args, args
        assert "experimental-features nix-command flakes" in args, args
        whole.succeed("test -s /mnt/var/lib/sbctl/GUID")
        # The clone the install ran from moved into the user's home
        whole.succeed("test ! -e /mnt/var/lib/setup/dotfiles")
        whole.succeed("test -e /mnt/home/tester/dotfiles/hosts/testhost/hardware-configuration.nix")
        whole.succeed('test "$(stat -c %u /mnt/home/tester/dotfiles/README)" = 1000')
        assert whole.succeed("cat /tmp/chpasswd").strip() == "tester:hunter2"
        assert "Done here" in strip(out), out

    with subtest("a failing step stops the script"):
        # The clone fails: the script must exit with the error, not retry
        # forever or carry on with the step's next commands
        out = whole.fail(f"{ENV} SETUP_REPO=/srv/missing.git timeout 60 setup </dev/null 2>&1")
        assert "does not exist" in out, out
        assert out.count("fatal:") == 1, out

    with subtest("install: a rerun keeps the keys and has nothing to do"):
        guid = whole.succeed("cat /mnt/var/lib/sbctl/GUID")
        out = whole.succeed(f"{STUBBED} SETUP_HOST=testhost setup")
        assert whole.succeed("cat /mnt/var/lib/sbctl/GUID") == guid, "keys were recreated"
        assert "Done here" in strip(out), out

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

        existing.succeed(f"{ENV} SETUP_MODE=existing SETUP_ESP=/dev/vdb1 SETUP_ROOT=/dev/vdb3 setup --step disk >&2")
        existing.succeed(f"{ENV} setup --step mounted >&2")

        assert_prepared(existing)
        assert existing.succeed("sfdisk -d /dev/vdb") == table, "partition table changed"
        assert existing.succeed("sha256sum < /dev/vdb2") == windows, "Windows partition changed"
        existing.succeed("test -e /mnt/boot/EFI/Microsoft/marker")
        existing.succeed('test "$(lsblk -dno LABEL /dev/vdb1)" = NIXBOOT')

    with subtest("install a new host: its config is generated and installed"):
        install_stubs(existing)
        existing.succeed(f"{STUBBED} SETUP_HOST=newbox SETUP_USER_PASSWORD=pw setup >&2")
        repo = "/mnt/home/tester/dotfiles"
        args = existing.succeed("cat /tmp/install-args")
        assert "--flake /mnt/var/lib/setup/dotfiles#newbox" in args, args
        # Generated for this machine, with the shared parts left to the modules
        hw = existing.succeed(f"cat {repo}/hosts/newbox/hardware-configuration.nix")
        assert "boot.initrd.availableKernelModules" in hw, hw
        assert "fileSystems" not in hw, "disks belong to modules/disk-layout.nix"
        conf = existing.succeed(f"cat {repo}/hosts/newbox/configuration.nix")
        assert 'networking.hostName = "newbox";' in conf, conf
        assert "system.stateVersion" in conf, conf
        # Staged, so the flake sees the files; committing is the user's call
        staged = existing.succeed(f"git -c safe.directory={repo} -C {repo} diff --cached --name-only")
        assert "hosts/newbox/configuration.nix" in staged, staged

    with subtest("tpm: a LUKS disk and fake firmware"):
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
        tpm_env = f"{ENV} SETUP_PHASE=installed SETUP_EFIVARS=/fake-efivars SETUP_RUNDIR=/fake-run"

    with subtest("kek: Microsoft's KEKs hold the TPM step back"):
        G = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
        # Only the certificates' text matters to the check
        tpm.succeed(f"printf '\\x07\\x00\\x00\\x00Key Exchange Key Microsoft Corporation KEK CA' > /fake-efivars/KEK-{G}")
        out = checklist_env(tpm, tpm_env)
        assert "○ Lock the Secure Boot lists" in out, out
        assert "· TPM unlock" in out, out

    with subtest("kek: our own KEK alone, then a reboot, opens the TPM step"):
        tpm.succeed(f"printf '\\x07\\x00\\x00\\x00Key Exchange Key' > /fake-efivars/KEK-{G}")
        tpm.succeed("mkdir -p /fake-run && touch /fake-run/setup-kek-changed")
        out = checklist_env(tpm, tpm_env)
        assert "✓ Lock the Secure Boot lists" in out, out
        assert "reboot first" in out, out
        tpm.succeed("rm /fake-run/setup-kek-changed")

    with subtest("tpm: adds a recovery key and a TPM slot"):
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

    with subtest("tpm: a changed PCR 7 is noticed, and a rerun replaces the slot"):
        # What a db/dbx update does on the next boot
        tpm.succeed("tpm2_pcrextend 7:sha256=" + "ab" * 32)
        tpm.fail("systemd-cryptsetup attach t /dev/disk/by-label/cryptroot - tpm2-device=auto,headless=true")
        out = checklist_env(tpm, tpm_env)
        assert "○ TPM unlock" in out and "refuses" in out, out
        tpm.succeed(f"{tpm_env} setup --step tpm")
        slots = tpm.succeed("systemd-cryptenroll /dev/disk/by-label/cryptroot")
        assert slots.count("tpm2") == 1, slots
        tpm.succeed("systemd-cryptsetup attach t /dev/disk/by-label/cryptroot - tpm2-device=auto,headless=true")
        tpm.succeed("test -e /dev/mapper/t && systemd-cryptsetup detach t")
        assert "✓ TPM unlock" in checklist_env(tpm, tpm_env)
  '';
}
