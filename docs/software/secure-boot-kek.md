# Secure Boot - Windows Update breaks the TPM unlock

**Status**: SOLVED
**Date Documented**: 2026-12-22
**Affected System**: NixOS Desktop (dual boot with Windows)

---

## Problem

After a Windows update, NixOS asks for the disk passphrase at boot again,
although Secure Boot is still on with our own keys.

## Root Cause

The disk key is sealed in the TPM to PCR 7 (`modules/disk-layout.nix`). PCR 7
records the Secure Boot state, including the contents of db (allowed
signers) and dbx (revocations). The keys were enrolled with
`sbctl enroll-keys --microsoft`, which also puts Microsoft's KEKs (KEK CA 2011
and KEK 2K CA 2023) in the KEK list. Any update signed by a KEK may rewrite db
and dbx, and Windows Update ships such updates: the 2023 certificates that
replace the ones expiring in 2026, and new revocations. Each one changes
PCR 7, and the TPM then refuses to release the key.

## Solution

Keep only our own key in KEK. db keeps Microsoft's certificates, so Windows
and the GPU's option ROM still pass Secure Boot, but the firmware rejects
db/dbx updates signed by Microsoft. Our PK signs the new KEK list, so the
firmware doesn't need to be in setup mode.

The setup script does this as the step "Lock the Secure Boot lists":

```bash
nix run github:woolw/dotfiles#setup -- --step kek   # then reboot (passphrase once)
nix run github:woolw/dotfiles#setup -- --step tpm   # seal the key to the new PCR 7
```

By hand:

```bash
cd /sys/firmware/efi/efivars
sudo chattr -i PK-8be4df61-93ca-11d2-aa0d-00e098032b8c \
  KEK-8be4df61-93ca-11d2-aa0d-00e098032b8c db-d719b2cb-3d3a-4596-a3bc-dad00e67656f
# The flag gets past sbctl's option-ROM guard: db (which the GPU's ROM needs)
# isn't written, only KEK
sudo sbctl enroll-keys --partial KEK --yes-this-might-brick-my-machine
# reboot, then:
sudo systemd-cryptenroll /dev/disk/by-label/cryptroot --wipe-slot=tpm2 \
  --tpm2-device=auto --tpm2-pcrs=7
```

## Verification

```bash
sudo sbctl list-enrolled-keys
```

**Expected output:** KEK lists only our own key.
```
KEK:
  Key Exchange Key
```

## Notes

- Windows logs failed Secure Boot updates (event IDs 1795/1796) and may keep
  retrying or warn about outdated certificates. That's expected. Disabling the
  scheduled task `\Microsoft\Windows\PI\Secure-Boot-Update` stops the retries.
- New revocations (dbx) no longer arrive, from Windows or from fwupd. Our own
  boot chain is signed with our own keys, so this matters little here.
- If Microsoft ever ships a Windows boot loader signed by a certificate that
  isn't in db, Windows won't boot until that certificate is added with our
  KEK (`sbctl enroll-keys --partial db --microsoft`, which writes the db list again).
- A firmware (BIOS) update can still change PCR 7 or reset the keys. The
  setup script's TPM step notices when the TPM refuses and replaces the slot.
- To undo: `sudo sbctl enroll-keys --partial KEK --microsoft`.
