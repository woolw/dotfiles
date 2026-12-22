# shellcheck shell=bash
# setup: install and finish a NixOS host from this flake, idempotently.
#
#   nix run github:woolw/dotfiles#setup                 checklist, then offer the next step
#   nix run github:woolw/dotfiles#setup -- --check      checklist only, change nothing
#   nix run github:woolw/dotfiles#setup -- --step tpm   run one step (if its check says it's open)
#
# Run it from the NixOS installer and again on the installed system. It keeps
# no state of its own: every run checks the machine and shows what's done,
# then offers the next step that it can do.
#
# It runs every step itself (disk, mount, install, dotfiles and password,
# Secure Boot keys, KEK lock, TPM unlock) except what only the user can do,
# like firmware settings; for those it says exactly what to do.
#
# For automated runs (the VM test in checks.x86_64-linux.setup), every prompt
# can be answered from the environment instead:
#   SETUP_PHASE       installer | installed   (default: detected)
#   SETUP_MODE        whole | existing        (how to prepare the disk)
#   SETUP_DISK        whole-disk mode: the disk to erase, e.g. /dev/vdb
#   SETUP_ESP         existing mode: the EFI partition to reuse
#   SETUP_ROOT        existing mode: the partition to format as root
#   SETUP_PASSPHRASE  disk passphrase (default: generated and shown once)
#   SETUP_HOST        the flake host to install
#   SETUP_REPO        where to clone the dotfiles from (default: from SETUP_FLAKE)
#   SETUP_USER        the user that gets the dotfiles, if the host has several
#   SETUP_USER_PASSWORD  login password for that user
#   SETUP_YES=1       answer yes to every confirmation
#   SETUP_EFIVARS     where to read the firmware variables (testing)
#   SETUP_RUNDIR      where to note a KEK change until reboot (default: /run)

LUKS_LABEL=cryptroot
ROOT_LABEL=nixos-root
ESP_LABEL=NIXBOOT
FLAKE=${SETUP_FLAKE:-github:woolw/dotfiles}
ESP_TYPE=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
MIN_ESP_MB=500 # Lanzaboote keeps a signed file per generation on it

check_only=false only_step=
case ${1:-} in
--check) check_only=true ;;
--step) only_step=${2:?--step needs a step name, e.g. tpm} ;;
esac

# Where the dotfiles are cloned from (HTTPS, works without keys) and pushed to
# (SSH), and their folder name in the user's home: all derived from $FLAKE.
case $FLAKE in
github:*)
  repo_slug=${FLAKE#github:}
  repo_slug=${repo_slug%%[?#]*}
  REPO_URL=https://github.com/$repo_slug
  REPO_PUSH=git@github.com:$repo_slug.git
  ;;
*)
  REPO_URL=$FLAKE
  REPO_PUSH=
  ;;
esac
REPO_URL=${SETUP_REPO:-$REPO_URL}
REPO_DIR=$(basename "${REPO_URL%/}" .git)

# --- Environment -------------------------------------------------------------

# The installer runs from RAM (tmpfs root); an installed system doesn't.
phase=${SETUP_PHASE:-}
if [[ -z $phase ]]; then
  [[ $(findmnt -no FSTYPE /) == tmpfs ]] && phase=installer || phase=installed
fi

if [[ $phase == installer ]]; then
  target=/mnt
  # Everything on the installer is root's work; its sudo needs no password.
  if ((EUID != 0)); then
    exec sudo --preserve-env=SETUP_FLAKE,SETUP_PHASE,SETUP_MODE,SETUP_DISK,SETUP_ESP,SETUP_ROOT,SETUP_PASSPHRASE,SETUP_HOST,SETUP_REPO,SETUP_USER,SETUP_USER_PASSWORD,SETUP_YES,SETUP_EFIVARS \
      "$0" "$@"
  fi
else
  target=/
fi

as_root() { if ((EUID == 0)); then "$@"; else sudo "$@"; fi; }

# Root-only checks (LUKS header, /mnt/etc/shadow) need sudo; ask once up
# front rather than in the middle of the list.
have_root=false
if ((EUID == 0)) || sudo -n true 2>/dev/null; then
  have_root=true
elif [[ -t 0 ]]; then
  gum style --faint "Some checks read the disk header and need sudo."
  sudo -v && have_root=true
fi

# --- Output and prompts ------------------------------------------------------

# One checklist line: status (done | todo | later | unknown), title, detail.
row() {
  local mark color
  case $1 in
  done) mark="✓" color=2 ;;
  todo) mark="○" color=3 ;;
  later) mark="·" color=8 ;;
  *) mark="?" color=1 ;;
  esac
  printf '%s %s  %s\n' \
    "$(gum style --foreground "$color" "$mark")" \
    "$(gum style --bold "$2")" \
    "$(gum style --faint "$3")"
}

say() { gum style "$@"; }
warn() { gum style --foreground 3 "$@"; }
die() {
  gum style --foreground 1 --bold "$@" >&2
  exit 1
}

# need_tty <question> <env var>: stop instead of waiting forever on a prompt
# nobody can answer (an unattended run with an answer missing).
need_tty() {
  [[ -t 0 ]] || die "No terminal to ask: $1. Set $2 to answer it."
}

# pick <env var> <header> <label::value>...: prints the chosen value. The env
# var, when set, answers instead.
pick() {
  local env=$1 header=$2
  shift 2
  if [[ -n ${!env:-} ]]; then
    echo "${!env}"
    return
  fi
  (($# > 0)) || die "Nothing to choose from: $header"
  need_tty "$header" "$env"
  gum choose --header "$header" --label-delimiter "::" "$@"
}

confirm() {
  [[ ${SETUP_YES:-} == 1 ]] && return 0
  need_tty "$*" SETUP_YES=1
  gum confirm "$@"
}

# ask_secret <env var> <header>: a hidden answer, from the env var if set
ask_secret() {
  if [[ -n ${!1:-} ]]; then
    echo "${!1}"
    return
  fi
  need_tty "$2" "$1"
  gum input --password --header "$2"
}

# confirm_typed <word> <message>: the user must type <word> to go on.
confirm_typed() {
  local word=$1 typed
  warn --bold "$2"
  [[ ${SETUP_YES:-} == 1 ]] && return 0
  need_tty "type $word to continue" SETUP_YES=1
  typed=$(gum input --placeholder "type $word to continue")
  [[ $typed == "$word" ]] || die "Cancelled: \"$typed\" isn't \"$word\"."
}

label_dev() { [[ -e /dev/disk/by-label/$1 ]] && readlink -f "/dev/disk/by-label/$1"; }

# Make udev pick up new labels now, so /dev/disk/by-label is current.
refresh() {
  udevadm trigger --action=change "$@"
  udevadm settle
}

# "a, b, c" from the arguments
join() {
  local IFS=,
  local s="$*"
  echo "${s//,/, }"
}

# A block device is in use when it, or anything on it, is mounted or holds
# another device (an open LUKS container, the installer stick's mapping).
in_use() { lsblk -nro TYPE,MOUNTPOINTS "$1" | awk 'NR > 1 && $1 != "part" { u = 1 } $2 != "" { u = 1 } END { exit !u }'; }

# --- Checks ------------------------------------------------------------------
# Each prints "<status>|<detail>".

check_host() {
  if [[ $phase == installed ]]; then
    echo "done|$(</proc/sys/kernel/hostname)"
  else
    echo "later|picked during the install: one in the repo, or a new one"
  fi
}

check_disk() {
  local luks esp
  luks=$(label_dev "$LUKS_LABEL") || true
  esp=$(label_dev "$ESP_LABEL") || true
  if [[ -n $luks && -n $esp ]]; then
    if [[ $(lsblk -dno FSTYPE "$luks") == crypto_LUKS ]]; then
      echo "done|$LUKS_LABEL on ${luks#/dev/}, $ESP_LABEL on ${esp#/dev/}"
    else
      echo "unknown|$LUKS_LABEL exists but isn't LUKS"
    fi
  elif [[ -n $luks ]]; then
    echo "todo|$LUKS_LABEL found, no $ESP_LABEL partition"
  else
    echo "todo|no partition labeled $LUKS_LABEL"
  fi
}

check_mounted() {
  local missing=()
  findmnt -n -S "LABEL=$ROOT_LABEL" -M "$target" >/dev/null || missing+=("$ROOT_LABEL at $target")
  findmnt -n -S "LABEL=$ESP_LABEL" -M "${target%/}/boot" >/dev/null || missing+=("$ESP_LABEL at ${target%/}/boot")
  if ((${#missing[@]} == 0)); then
    echo "done|$ROOT_LABEL at $target, $ESP_LABEL at ${target%/}/boot"
  else
    echo "todo|not mounted: $(join "${missing[@]}")"
  fi
}

check_installed() {
  if [[ -e ${target%/}/etc/NIXOS && -e ${target%/}/nix/var/nix/profiles/system ]]; then
    echo "done|system profile present"
  else
    echo "todo|no NixOS system at $target"
  fi
}

# The login user: on an installed system whoever runs this; on the installer
# the installed system's only normal user (uid 1000-59999), or SETUP_USER.
# Prints "?" when there are several, and fails when there's none yet.
login_user() {
  local users
  if [[ $phase == installed ]]; then
    id -un
    return
  fi
  if [[ -n ${SETUP_USER:-} ]]; then
    echo "$SETUP_USER"
    return
  fi
  users=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }' "$target/etc/passwd" 2>/dev/null)
  [[ -n $users ]] || return 1
  if [[ $users == *$'\n'* ]]; then echo "?"; else echo "$users"; fi
}

# user_home <user>: the user's home folder, under $target on the installer
user_home() {
  if [[ $phase == installed ]]; then
    echo "$HOME"
  else
    echo "$target$(awk -F: -v u="$1" '$1 == u { print $6 }' "$target/etc/passwd")"
  fi
}

# A usable password hash starts with $; "!" or "*" means none is set
has_password() { [[ $(awk -F: -v u="$1" '$1 == u { print $2 }' "$target/etc/shadow" 2>/dev/null) == \$* ]]; }

check_user() {
  local missing=() user
  user=$(login_user) || {
    echo "todo|no login user yet (comes with the install)"
    return
  }
  [[ $user != "?" ]] || {
    echo "unknown|several users in the installed system: set SETUP_USER"
    return
  }
  [[ -e $(user_home "$user")/$REPO_DIR/.git ]] || missing+=("$REPO_DIR repo in ~$user")
  if [[ $phase == installer ]]; then
    has_password "$user" || missing+=("password for $user")
  fi
  if ((${#missing[@]} == 0)); then
    echo "done|$REPO_DIR repo in ~$user"
  else
    echo "todo|missing: $(join "${missing[@]}")"
  fi
}

# Secure Boot state, from the firmware's variables (world-readable, so no
# sudo). Prints one of:
#   ours-on     Secure Boot on with our keys (Lanzaboote's, in /var/lib/sbctl)
#   ours-off    our keys enrolled, Secure Boot switched off
#   setup       firmware in setup mode: ready for enrolling our keys
#   foreign     other keys enrolled (factory or someone else's)
#   no-keys     our keys don't exist yet (/var/lib/sbctl)
#   no-uefi     not booted with UEFI
sb_state() {
  local vars=${SETUP_EFIVARS:-/sys/firmware/efi/efivars} g=8be4df61-93ca-11d2-aa0d-00e098032b8c
  local ours owner sb setup
  [[ -d $vars ]] || {
    echo no-uefi
    return
  }
  ours=$(</var/lib/sbctl/GUID) 2>/dev/null || {
    echo no-keys
    return
  }
  # Byte 4 of each variable is its value (bytes 0-3 are attributes)
  sb=$(od -An -tu1 -j4 -N1 "$vars/SecureBoot-$g" 2>/dev/null | xargs)
  setup=$(od -An -tu1 -j4 -N1 "$vars/SetupMode-$g" 2>/dev/null | xargs)
  if [[ $setup == 1 ]]; then
    echo setup
    return
  fi
  # The PK's owner GUID: attributes (4) + signature list header (28) in,
  # stored with its first three fields little-endian
  owner=$(od -An -tx1 -j32 -N16 "$vars/PK-$g" 2>/dev/null | xargs | awk '{
    printf "%s%s%s%s-%s%s-%s%s-%s%s-%s%s%s%s%s%s",
      $4, $3, $2, $1, $6, $5, $8, $7, $9, $10, $11, $12, $13, $14, $15, $16 }')
  if [[ ${owner,,} != "${ours,,}" ]]; then
    echo foreign
  elif [[ $sb == 1 ]]; then
    echo ours-on
  else
    echo ours-off
  fi
}

check_secure_boot() {
  [[ $phase == installer ]] && {
    echo "later|after the first boot"
    return
  }
  case $(sb_state) in
  ours-on) echo "done|on, with our own keys" ;;
  ours-off) echo "todo|our keys are enrolled; Secure Boot is switched off" ;;
  setup) echo "todo|firmware in setup mode, ready to enroll our keys" ;;
  foreign) echo "todo|the firmware holds other keys (factory defaults?)" ;;
  no-keys) echo "unknown|no Secure Boot keys in /var/lib/sbctl (is Lanzaboote enabled for this host?)" ;;
  *) echo "unknown|not booted with UEFI" ;;
  esac
}

# The script enrolls the keys itself, but only while the firmware is in
# setup mode; every other state needs the user in the firmware first.
ready_secure_boot() { [[ $(sb_state) == setup ]]; }

do_secure_boot() {
  # --microsoft keeps Microsoft's keys next to ours: without them the
  # firmware rejects the GPU's option ROM (black screen) and Windows. It also
  # puts Microsoft's KEKs in, which the next step takes out again.
  as_root sbctl enroll-keys --microsoft
}

# --- Step: keep Microsoft from changing the Secure Boot lists ------------------

# A firmware variable's file: efivar <name> [guid] (default: the global one)
efivar() {
  echo "${SETUP_EFIVARS:-/sys/firmware/efi/efivars}/$1-${2:-8be4df61-93ca-11d2-aa0d-00e098032b8c}"
}

# Whether Microsoft's KEKs are enrolled. Anything signed by a KEK may rewrite
# db and dbx, and Windows Update does: new certificates, new revocations. That
# changes PCR 7, so the TPM stops unlocking the disk. With only our own KEK
# ("Key Exchange Key"), only we can change them. db keeps Microsoft's
# certificates either way, so Windows and the GPU's option ROM still load.
kek_has_microsoft() { grep -qa Microsoft "$(efivar KEK)" 2>/dev/null; }

# Set after the KEK changes. PCR 7 shows the new KEK only from the next boot
# on, and /run is emptied on reboot.
KEK_CHANGED=${SETUP_RUNDIR:-/run}/setup-kek-changed

check_kek() {
  [[ $phase == installer ]] && {
    echo "later|after Secure Boot"
    return
  }
  case $(sb_state) in
  ours-on | ours-off) ;;
  *)
    echo "later|after Secure Boot"
    return
    ;;
  esac
  if kek_has_microsoft; then
    echo "todo|Microsoft's KEKs are enrolled: Windows Update can change db/dbx and break the TPM unlock"
  else
    echo "done|only our key can change db/dbx"
  fi
}

do_kek() {
  say "Replacing the KEK list with only our key (signed with our PK)…"
  # efivarfs marks these immutable against accidental writes, and sbctl
  # checks all three. The flag comes back on the next boot.
  as_root chattr -i "$(efivar PK)" "$(efivar KEK)" "$(efivar db d719b2cb-3d3a-4596-a3bc-dad00e67656f)"
  # sbctl refuses any enrollment while an option ROM (the GPU's) is in the
  # boot chain, in case the certificate that signs it goes missing. That
  # certificate is in db, and --partial KEK writes only KEK, so the override
  # is safe here.
  as_root sbctl enroll-keys --partial KEK --yes-this-might-brick-my-machine
  as_root touch "$KEK_CHANGED"
  say "Done. Windows will log failed Secure Boot updates from now on; that's expected." \
    "PCR 7 changes with the KEK, so the next boot asks for the passphrase once." \
    "Reboot, then run this again to enroll the TPM for the new state."
}

check_tpm() {
  local luks slots
  [[ $phase == installer ]] && {
    echo "later|after Secure Boot"
    return
  }
  [[ $(sb_state) == ours-on ]] || {
    echo "later|after Secure Boot"
    return
  }
  # PCR 7 changes with the KEK: a TPM slot enrolled before that lasts one boot
  if kek_has_microsoft; then
    echo "later|after locking the Secure Boot lists"
    return
  fi
  [[ -e $KEK_CHANGED ]] && {
    echo "later|reboot first: the KEK changed since this boot"
    return
  }
  luks=$(label_dev "$LUKS_LABEL") || {
    echo "unknown|no $LUKS_LABEL partition"
    return
  }
  $have_root || {
    echo "unknown|needs sudo to read the LUKS header"
    return
  }
  slots=$(luks_slots "$luks")
  if grep -qx tpm2 <<<"$slots" && ! tpm_unlocks "$luks"; then
    echo "todo|the TPM refuses to unlock (the firmware or Secure Boot lists changed)"
  elif grep -qx tpm2 <<<"$slots" && grep -qx recovery <<<"$slots"; then
    echo "done|tpm2 and recovery key enrolled"
  elif grep -qx tpm2 <<<"$slots"; then
    echo "todo|tpm2 enrolled, no recovery key"
  else
    echo "todo|unlocks with the passphrase only"
  fi
}

# The LUKS container's unlock methods, one per line (password, recovery, tpm2)
luks_slots() { as_root systemd-cryptenroll "$1" 2>/dev/null | awk 'NR > 1 { print $2 }'; }

# Whether the TPM would release the key right now, without opening anything.
# The tpm2 token plugin is systemd's. This cryptsetup looks for plugins only
# in its own folder and ignores --external-tokens-path, but then falls back to
# loading the plugin by name, which LD_LIBRARY_PATH can point at systemd's
# folder. env passes it through sudo, which drops it otherwise.
tpm_unlocks() {
  local plugins
  plugins=$(readlink -f "$(dirname "$(readlink -f "$(command -v systemd-cryptenroll)")")/../lib/cryptsetup")
  as_root env LD_LIBRARY_PATH="$plugins" \
    cryptsetup open --test-passphrase --token-only --token-type systemd-tpm2 "$1" </dev/null >/dev/null 2>&1
}

# Adds whatever is missing of: a recovery key (shown once) and a TPM slot
# bound to PCR 7, the Secure Boot state and keys. Kernel updates don't touch
# PCR 7; a firmware update or new Secure Boot keys or lists do, and then the
# boot asks for the passphrase until this step runs again (--step tpm): it
# sees that the TPM refuses and replaces the slot.
do_tpm() {
  local luks slots key
  luks=$(label_dev "$LUKS_LABEL") || die "No partition labeled $LUKS_LABEL."
  slots=$(luks_slots "$luks")
  passphrase=$(ask_secret SETUP_PASSPHRASE "Disk passphrase (to authorize the new unlock methods)")

  if ! grep -qx recovery <<<"$slots"; then
    say "Creating a recovery key…"
    key=$(printf '%s' "$passphrase" |
      as_root systemd-cryptenroll --unlock-key-file=/dev/stdin --recovery-key "$luks" 2>/dev/null |
      grep -oE '[a-z]{8}(-[a-z]{8}){7}') ||
      die "Couldn't add a recovery key (wrong passphrase?). Nothing was changed."
    show_once "Recovery key" "$key" \
      "It unlocks the disk if both the TPM and the passphrase fail." \
      "The recovery key is enrolled, but you didn't confirm saving it. If it's lost, remove it with: sudo systemd-cryptenroll --wipe-slot=recovery /dev/disk/by-label/$LUKS_LABEL, then run this again."
  fi

  if ! grep -qx tpm2 <<<"$slots" || ! tpm_unlocks "$luks"; then
    say "Enrolling the TPM (bound to the Secure Boot state, PCR 7)…"
    # --wipe-slot drops a stale tpm2 slot, only after the new one is added
    printf '%s' "$passphrase" |
      as_root systemd-cryptenroll --unlock-key-file=/dev/stdin --wipe-slot=tpm2 \
        --tpm2-device=auto --tpm2-pcrs=7 "$luks" >/dev/null ||
      die "Couldn't enroll the TPM (wrong passphrase, or no TPM?)."
    say "Done. From the next boot on, the disk unlocks without a prompt."
  fi
}

# --- Step: prepare the disk ----------------------------------------------------

# Sets $passphrase: six random words, shown once. Nothing writes it to disk;
# it goes from here into cryptsetup's stdin.
# show_once <title> <secret> <why> <cancelled>: shows a secret full screen
# until the user confirms they wrote it down by typing its last part (word
# or dash-separated group). <cancelled> is said when they back out.
show_once() {
  local title=$1 secret=$2 why=$3 cancelled=$4 last
  if [[ ${SETUP_YES:-} == 1 ]]; then
    # Automated run: print it for the caller instead of a full-screen prompt
    echo "$title: $secret"
    return
  fi
  need_tty "confirm you saved: $title" SETUP_YES=1
  while true; do
    clear
    gum style --border double --padding "1 4" --margin 1 --bold \
      "$title" "" "$secret" "" \
      "Write it down now. It won't be shown again." \
      "$why"
    gum confirm --affirmative "Written down" --negative "Cancel" "Saved it somewhere safe and offline?" ||
      die "$cancelled"
    clear
    last=$(gum input --header "To confirm, type its last part (after the last space or dash)" --placeholder "last part")
    [[ $last == "${secret##*[ -]}" ]] && return
    warn "That isn't the last part."
    confirm "Show it again?" || die "$cancelled"
  done
}

new_passphrase() {
  if [[ -n ${SETUP_PASSPHRASE:-} ]]; then
    passphrase=$SETUP_PASSPHRASE
    return
  fi
  passphrase=$(xkcdpass --numwords 6 --delimiter ' ')
  show_once "Disk passphrase" "$passphrase" \
    "It's the fallback whenever the TPM won't unlock the disk." \
    "Cancelled; nothing on the disk was changed."
}

# format_root <partition>: LUKS2 (labeled) with ext4 (labeled) inside, opened
# as /dev/mapper/cryptroot.
format_root() {
  local part=$1
  new_passphrase
  say "Encrypting ${part#/dev/}…"
  printf '%s' "$passphrase" |
    cryptsetup luksFormat --batch-mode --type luks2 --label "$LUKS_LABEL" --key-file=- "$part"
  printf '%s' "$passphrase" | cryptsetup open --key-file=- "$part" cryptroot
  mkfs.ext4 -q -L "$ROOT_LABEL" /dev/mapper/cryptroot
  refresh "$part" /dev/mapper/cryptroot
}

prepare_whole_disk() {
  local disks=() d size model disk name esp root
  while read -r d; do
    [[ $d == /dev/zram* ]] && continue
    in_use "$d" && continue
    size=$(lsblk -dno SIZE "$d" | xargs)
    model=$(lsblk -dno MODEL "$d" | xargs)
    disks+=("$d  $size  ${model:-unknown model}::$d")
  done < <(lsblk -dnpo PATH,TYPE | awk '$2 == "disk" { print $1 }')

  disk=$(pick SETUP_DISK "Disk to erase (disks in use, like the installer stick, aren't listed)" "${disks[@]}")
  name=${disk#/dev/}
  confirm_typed "$name" "This erases everything on $disk ($(lsblk -dno SIZE,MODEL "$disk" | xargs))."

  say "Partitioning $disk…"
  sgdisk --zap-all "$disk" >/dev/null
  sgdisk -n1:0:+1G -t1:ef00 -c1:"$ESP_LABEL" -n2:0:0 -t2:8309 -c2:"$LUKS_LABEL" "$disk" >/dev/null
  udevadm settle
  esp=$(lsblk -lnpo PATH,PARTN "$disk" | awk '$2 == 1 { print $1 }')
  root=$(lsblk -lnpo PATH,PARTN "$disk" | awk '$2 == 2 { print $1 }')
  mkfs.vfat -F 32 -n "$ESP_LABEL" "$esp" >/dev/null
  refresh "$esp"
  format_root "$root"
}

prepare_existing_partitions() {
  local esps=() roots=() p type size fs label esp root esp_mb
  while read -r p type; do
    in_use "$p" && continue
    size=$(lsblk -dno SIZE "$p" | xargs)
    fs=$(lsblk -dno FSTYPE "$p" | xargs)
    label=$(lsblk -dno LABEL "$p" | xargs)
    if [[ $type == "$ESP_TYPE" ]]; then
      esps+=("$p  $size  ${label:-no label}::$p")
    else
      roots+=("$p  $size  ${fs:-empty}${label:+ ($label)}::$p")
    fi
  done < <(lsblk -lnpo PATH,TYPE,PARTTYPE | awk '$2 == "part" { print $1, $3 }')

  ((${#esps[@]} > 0)) || die "No EFI partition found. Create one first, or prepare a whole disk instead."
  esp=$(pick SETUP_ESP "EFI partition to share (kept as is, only relabeled $ESP_LABEL)" "${esps[@]}")
  esp_mb=$(($(lsblk -bdno SIZE "$esp") / 1024 / 1024))
  if ((esp_mb < MIN_ESP_MB)); then
    warn "$esp is only $esp_mb MB. Each NixOS generation adds a signed file there, so it fills up quickly."
    confirm "Use it anyway?" || die "Cancelled; nothing was changed."
  fi

  ((${#roots[@]} > 0)) || die "No free partition for NixOS. Create one in the free space first (the partition table is never changed here)."
  root=$(pick SETUP_ROOT "Partition to format as the encrypted NixOS root" "${roots[@]}")
  [[ $root != "$esp" ]] || die "The root can't be the EFI partition."
  fs=$(lsblk -dno FSTYPE "$root" | xargs)
  confirm_typed "${root#/dev/}" "Formatting erases ${root}${fs:+, which holds $fs data}."

  fatlabel "$esp" "$ESP_LABEL" >/dev/null
  refresh "$esp"
  format_root "$root"
}

do_disk() {
  local mode
  mode=$(pick SETUP_MODE "How should NixOS get its disk?" \
    "Whole disk: erase one disk and lay it out for NixOS::whole" \
    "Existing partitions: keep the partition table, e.g. next to Windows::existing")
  case $mode in
  whole) prepare_whole_disk ;;
  existing) prepare_existing_partitions ;;
  *) die "Unknown mode: $mode" ;;
  esac
}

# --- Step: mount the filesystems -----------------------------------------------

do_mounted() {
  local luks
  if [[ ! -e /dev/mapper/cryptroot ]]; then
    luks=$(label_dev "$LUKS_LABEL") || die "No partition labeled $LUKS_LABEL."
    if [[ -z ${passphrase:-} ]]; then
      passphrase=$(ask_secret SETUP_PASSPHRASE "Disk passphrase for ${luks#/dev/}")
    fi
    printf '%s' "$passphrase" | cryptsetup open --key-file=- "$luks" cryptroot
    udevadm settle
  fi
  if ! findmnt -n -M "$target" >/dev/null; then
    mkdir -p "$target"
    mount "/dev/disk/by-label/$ROOT_LABEL" "$target"
  fi
  if ! findmnt -n -M "$target/boot" >/dev/null; then
    mkdir -p "$target/boot"
    mount -o fmask=0077,dmask=0077 "/dev/disk/by-label/$ESP_LABEL" "$target/boot"
  fi
}

# --- Step: install NixOS -----------------------------------------------------

# The repo is cloned onto the new system's disk before the install, so the
# install runs from it (with a new host's files added) and nothing is lost if
# the installer reboots. The dotfiles step moves it into the user's home.
STAGING=/var/lib/setup

# Hosts are the folders in hosts/ with a hardware-configuration.nix, the same
# rule flake.nix uses to build nixosConfigurations.
repo_hosts() {
  local f
  for f in "$1"/hosts/*/hardware-configuration.nix; do
    [[ -e $f ]] && basename "$(dirname "$f")"
  done
}

# new_host <repo> <name>: hosts/<name>/ with this machine's hardware config
# (disks come from modules/disk-layout.nix) and a minimal configuration.nix;
# everything shared comes from modules/base.nix. Staged in git, since a flake
# only sees files git knows about; committing is left to the user.
new_host() {
  local repo=$1 name=$2 dir release
  dir=$repo/hosts/$name
  release=$(nixos-version | cut -d. -f1,2)
  say "Creating hosts/$name for this machine…"
  mkdir -p "$dir"
  nixos-generate-config --root "$target" --no-filesystems --show-hardware-config >"$dir/hardware-configuration.nix"
  cat >"$dir/configuration.nix" <<NIX
# $name: what's specific to this machine. Settings shared by every NixOS host
# are in modules/base.nix, the disk layout in modules/disk-layout.nix.
{ ... }:

{
  networking.hostName = "$name";

  # The NixOS release this machine was installed with. Leave it as is when
  # updating: it pins defaults that would otherwise change under existing data.
  system.stateVersion = "$release";
}
NIX
  git -C "$repo" add "hosts/$name"
}

do_installed() {
  local repo=$target$STAGING/$REPO_DIR host hosts=() h sbctl_dir=$target/var/lib/sbctl

  if [[ ! -e $repo/.git ]]; then
    say "Cloning $REPO_URL…"
    mkdir -p "$(dirname "$repo")"
    git clone --quiet "$REPO_URL" "$repo"
    [[ -z $REPO_PUSH ]] || git -C "$repo" remote set-url --push origin "$REPO_PUSH"
  fi

  while read -r h; do hosts+=("$h::$h"); done < <(repo_hosts "$repo")
  host=$(pick SETUP_HOST "Which host is this machine?" "${hosts[@]}" "A new host::new")
  if [[ $host == new ]]; then
    need_tty "name for the new host" SETUP_HOST
    host=$(gum input --header "Name for this machine (lowercase letters, digits, dashes)" --placeholder "e.g. laptop")
  fi
  [[ $host =~ ^[a-z][a-z0-9-]*$ ]] || die "\"$host\" isn't a usable host name (lowercase letters, digits, dashes)."
  [[ -e $repo/hosts/$host/hardware-configuration.nix ]] || new_host "$repo" "$host"

  # Lanzaboote signs the boot files during the install, so the keys must
  # exist inside the new system first. Enrolling them into the firmware is
  # the Secure Boot step, after the first boot.
  if [[ ! -e $sbctl_dir/GUID ]]; then
    say "Creating Secure Boot keys in $sbctl_dir…"
    mkdir -p "$sbctl_dir"
    sbctl create-keys --disable-landlock -d "$sbctl_dir/GUID" -e "$sbctl_dir/keys" >/dev/null
  fi

  say "Installing $host (downloads and builds; this takes a while)…"
  # Flakes are switched on for this command, whatever the installer's setting
  nixos-install --root "$target" --flake "$repo#$host" --no-root-password \
    --option experimental-features "nix-command flakes"
}

# --- Step: dotfiles and password ---------------------------------------------

do_user() {
  local user dir staged owner pw again
  user=$(login_user) || die "No login user in the installed system."
  [[ $user != "?" ]] || die "Several users in the installed system: set SETUP_USER to the one that gets the dotfiles."
  dir=$(user_home "$user")/$REPO_DIR
  staged=${target%/}$STAGING/$REPO_DIR

  if [[ ! -e $dir/.git ]]; then
    if [[ -e $staged/.git ]]; then
      # The clone the install ran from, with any new host's files in it
      say "Moving the dotfiles into $dir…"
      as_root mv "$staged" "$dir"
    else
      say "Cloning $REPO_URL into $dir…"
      as_root git clone --quiet "$REPO_URL" "$dir"
      [[ -z $REPO_PUSH ]] || as_root git -C "$dir" remote set-url --push origin "$REPO_PUSH"
    fi
    owner=$(awk -F: -v u="$user" '$1 == u { print $3 ":" $4 }' "${target%/}/etc/passwd")
    as_root chown -R "$owner" "$dir"
    if [[ -n $(git -c safe.directory="$dir" -C "$dir" status --porcelain) ]]; then
      warn "New files in $dir (this machine's host config): commit and push them once you're set up."
    fi
  fi

  [[ $phase == installer ]] || return 0
  has_password "$user" && return 0
  if [[ -n ${SETUP_USER_PASSWORD:-} ]]; then
    pw=$SETUP_USER_PASSWORD
  else
    need_tty "login password for $user" SETUP_USER_PASSWORD
    while true; do
      pw=$(gum input --password --header "Login password for $user")
      again=$(gum input --password --header "The same password again")
      [[ -n $pw && $pw == "$again" ]] && break
      warn "Empty or not the same; try again."
    done
  fi
  # chpasswd reads "user:password" from stdin, so it never shows in ps
  printf '%s:%s\n' "$user" "$pw" | nixos-enter --root "$target" -c chpasswd >/dev/null
}

# --- Your turn: steps only the user can do -----------------------------------
# howto_<step> prints the instructions, one line per argument to your_turn.

AGAIN="Then run this again: nix run $FLAKE#setup"

your_turn() {
  local title=$1
  shift
  echo
  gum style --border rounded --border-foreground 4 --padding "0 1" \
    "$(gum style --bold --foreground 4 "Your turn: $title")" "" "$@"
}

howto_secure_boot() {
  case $(sb_state) in
  ours-off)
    your_turn "Secure Boot: switch it on" \
      "Our keys are enrolled; only the switch in the firmware is left:" \
      "  1. systemctl reboot --firmware-setup" \
      "  2. Boot tab → Secure Boot → Enabled. Save & Exit." \
      "If NixOS or Windows then won't start, switch it off again the same way." \
      "" \
      "$AGAIN"
    ;;
  *)
    your_turn "Secure Boot: put the firmware in setup mode" \
      "  1. systemctl reboot --firmware-setup (press F2 for Advanced Mode if needed)" \
      "  2. Boot tab: CSM Support → Disabled" \
      "  3. Boot tab → Secure Boot → Secure Boot Mode → Custom" \
      "  4. Key Management → Factory Key Provision → Disabled" \
      "  5. Key Management → Reset To Setup Mode (not \"Restore Factory Keys\")" \
      "  6. Leave Secure Boot itself disabled. Save & Exit, boot NixOS." \
      "Menu names are from Gigabyte/AMI firmware and vary a little elsewhere." \
      "" \
      "$AGAIN"
    ;;
  esac
}

# --- Checklist and main loop -------------------------------------------------

steps=(
  "host|Choose the host"
  "disk|Prepare the disk"
  "mounted|Mount the filesystems"
  "installed|Install NixOS"
  "user|Dotfiles and password"
  "secure_boot|Secure Boot"
  "kek|Lock the Secure Boot lists"
  "tpm|TPM unlock"
)

# Shows the checklist; sets $next to the first step that isn't done (todo or
# unknown), with $next_title and $next_status. Steps marked "later" wait.
checklist() {
  local step check title status detail
  next=
  gum style --border rounded --padding "0 1" --bold "setup · $phase · $(</proc/sys/kernel/hostname)"
  for step in "${steps[@]}"; do
    IFS='|' read -r check title <<<"$step"
    IFS='|' read -r status detail <<<"$("check_$check")"
    row "$status" "$title" "$detail"
    if [[ -z $next && ($status == todo || $status == unknown) ]]; then
      next=$check next_title=$title next_status=$status next_detail=$detail
    fi
  done
}

# Picks what happens after the checklist and sets $run to the step to run
# now, or leaves it empty to stop: everything done, an unknown state, a step
# that's the user's (they get instructions), or they said no.
decide() {
  run=
  if [[ -z $next ]]; then
    echo
    if [[ $phase == installer ]]; then
      say --bold "Done here. Reboot into the installed system and run this again there."
    else
      gum style --foreground 2 --bold "All done: this host is fully set up."
    fi
    return
  fi
  if [[ $next_status == unknown ]]; then
    your_turn "$next_title" \
      "This couldn't be checked: $next_detail" \
      "Fix that first, then run this again: nix run $FLAKE#setup"
    return
  fi
  # The script runs a step when it has an action for it (do_<step>) and the
  # machine is in a state it can act on (ready_<step>, when defined);
  # otherwise the user gets instructions.
  if ! declare -F "do_$next" >/dev/null ||
    { declare -F "ready_$next" >/dev/null && ! "ready_$next"; }; then
    "howto_$next"
    return
  fi
  if $check_only; then
    echo
    say --faint "Next: $next_title. Run without --check to do it."
    return
  fi
  echo
  confirm "Next: $next_title. Run it now?" || return 0
  run=$next
}

# Steps run as plain commands, never inside a condition (if, ||, a loop's
# test): bash switches errexit off there, and a failed command in the middle
# of a step must stop the script, not carry on to the next command.
if [[ -n $only_step ]]; then
  declare -F "do_$only_step" >/dev/null || die "No step named \"$only_step\" that the script can run."
  IFS='|' read -r status detail <<<"$("check_$only_step")"
  [[ $status == todo ]] || die "$only_step: $status ($detail), nothing to do."
  "do_$only_step"
  exit
fi

while true; do
  checklist
  decide
  [[ -n $run ]] || break
  "do_$run"
  echo
done
