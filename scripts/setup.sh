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
# Steps it can run so far: prepare the disk, mount the filesystems, enroll the
# Secure Boot keys (firmware in setup mode), TPM unlock with a recovery key.
# For the rest it says what to do.
#
# For automated runs (the VM test in checks.x86_64-linux.setup), every prompt
# can be answered from the environment instead:
#   SETUP_PHASE       installer | installed   (default: detected)
#   SETUP_MODE        whole | existing        (how to prepare the disk)
#   SETUP_DISK        whole-disk mode: the disk to erase, e.g. /dev/vdb
#   SETUP_ESP         existing mode: the EFI partition to reuse
#   SETUP_ROOT        existing mode: the partition to format as root
#   SETUP_PASSPHRASE  disk passphrase (default: generated and shown once)
#   SETUP_YES=1       answer yes to every confirmation
#   SETUP_EFIVARS     where to read the firmware variables (testing)

LUKS_LABEL=cryptroot
ROOT_LABEL=nixos-root
ESP_LABEL=NIXBOOT
USER_NAME=woolw
FLAKE=${SETUP_FLAKE:-github:woolw/dotfiles}
ESP_TYPE=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
MIN_ESP_MB=500 # Lanzaboote keeps a signed file per generation on it

check_only=false only_step=
case ${1:-} in
--check) check_only=true ;;
--step) only_step=${2:?--step needs a step name, e.g. tpm} ;;
esac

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
    exec sudo --preserve-env=SETUP_FLAKE,SETUP_PHASE,SETUP_MODE,SETUP_DISK,SETUP_ESP,SETUP_ROOT,SETUP_PASSPHRASE,SETUP_YES \
      "$0" "$@"
  fi
  home=$target/home/$USER_NAME
else
  target=/
  home=$HOME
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
  gum choose --header "$header" --label-delimiter "::" "$@"
}

confirm() {
  [[ ${SETUP_YES:-} == 1 ]] && return 0
  gum confirm "$@"
}

# confirm_typed <word> <message>: the user must type <word> to go on.
confirm_typed() {
  local word=$1 typed
  warn --bold "$2"
  [[ ${SETUP_YES:-} == 1 ]] && return 0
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
  local hosts
  if [[ $phase == installed ]]; then
    echo "done|$(</proc/sys/kernel/hostname)"
  elif hosts=$(nix eval --json "$FLAKE#nixosConfigurations" --apply builtins.attrNames 2>/dev/null); then
    echo "later|chosen when installing: $(jq -r 'join(", ")' <<<"$hosts")"
  else
    echo "later|chosen when installing (couldn't list hosts from $FLAKE: network?)"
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

check_user() {
  local missing=()
  [[ -e $home/dotfiles/.git ]] || missing+=("dotfiles repo in home")
  if [[ $phase == installer ]]; then
    # A usable password hash starts with $; "!" or "*" means none set
    [[ $(awk -F: -v u="$USER_NAME" '$1 == u { print $2 }' "$target/etc/shadow" 2>/dev/null) == \$* ]] ||
      missing+=("password for $USER_NAME")
  fi
  if ((${#missing[@]} == 0)); then
    echo "done|dotfiles repo in home"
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
  # firmware rejects the GPU's option ROM (black screen) and Windows.
  as_root sbctl enroll-keys --microsoft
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
  luks=$(label_dev "$LUKS_LABEL") || {
    echo "unknown|no $LUKS_LABEL partition"
    return
  }
  $have_root || {
    echo "unknown|needs sudo to read the LUKS header"
    return
  }
  slots=$(luks_slots "$luks")
  if grep -qx tpm2 <<<"$slots" && grep -qx recovery <<<"$slots"; then
    echo "done|tpm2 and recovery key enrolled"
  elif grep -qx tpm2 <<<"$slots"; then
    echo "todo|tpm2 enrolled, no recovery key"
  else
    echo "todo|unlocks with the passphrase only"
  fi
}

# The LUKS container's unlock methods, one per line (password, recovery, tpm2)
luks_slots() { as_root systemd-cryptenroll "$1" 2>/dev/null | awk 'NR > 1 { print $2 }'; }

# Adds whatever is missing of: a recovery key (shown once) and a TPM slot
# bound to PCR 7, the Secure Boot state and keys. Kernel updates don't touch
# PCR 7; a firmware update or new Secure Boot keys do, and then the boot asks
# for the passphrase until this step runs again (rerun with --step tpm after
# wiping the old slot: systemd-cryptenroll --wipe-slot=tpm2).
do_tpm() {
  local luks slots key
  luks=$(label_dev "$LUKS_LABEL") || die "No partition labeled $LUKS_LABEL."
  slots=$(luks_slots "$luks")
  passphrase=${SETUP_PASSPHRASE:-$(gum input --password --header "Disk passphrase (to authorize the new unlock methods)")}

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

  if ! grep -qx tpm2 <<<"$slots"; then
    say "Enrolling the TPM (bound to the Secure Boot state, PCR 7)…"
    printf '%s' "$passphrase" |
      as_root systemd-cryptenroll --unlock-key-file=/dev/stdin --tpm2-device=auto --tpm2-pcrs=7 "$luks" >/dev/null ||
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
      passphrase=${SETUP_PASSPHRASE:-$(gum input --password --header "Disk passphrase for ${luks#/dev/}")}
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

# --- Your turn: steps only the user can do -----------------------------------
# howto_<step> prints the instructions, one line per argument to your_turn.

AGAIN="Then run this again: nix run github:woolw/dotfiles#setup"

your_turn() {
  local title=$1
  shift
  echo
  gum style --border rounded --border-foreground 4 --padding "0 1" \
    "$(gum style --bold --foreground 4 "Your turn: $title")" "" "$@"
}

howto_installed() {
  your_turn "Install NixOS" \
    "The script can't do this step yet. Until it can:" \
    "  sudo nixos-install --flake $FLAKE#<host> --no-root-passwd" \
    "Secure Boot keys must exist first; this is what the next version automates."
}

howto_user() {
  your_turn "Dotfiles and password" \
    "The script can't do this step yet. Until it can:" \
    "  sudo nixos-enter --root /mnt -c 'passwd $USER_NAME'" \
    "  sudo git clone https://github.com/woolw/dotfiles /mnt/home/$USER_NAME/dotfiles"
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

# Runs the next step if the script can do it; otherwise tells the user what to
# do and stops. Returns 1 when there is nothing to run.
advance() {
  if [[ -z $next ]]; then
    echo
    if [[ $phase == installer ]]; then
      say --bold "Done here. Reboot into the installed system and run this again there."
    else
      gum style --foreground 2 --bold "All done: this host is fully set up."
    fi
    return 1
  fi
  if [[ $next_status == unknown ]]; then
    your_turn "$next_title" \
      "This couldn't be checked: $next_detail" \
      "Fix that first, then run this again: nix run github:woolw/dotfiles#setup"
    return 1
  fi
  # The script runs a step when it has an action for it (do_<step>) and the
  # machine is in a state it can act on (ready_<step>, when defined);
  # otherwise the user gets instructions.
  if ! declare -F "do_$next" >/dev/null ||
    { declare -F "ready_$next" >/dev/null && ! "ready_$next"; }; then
    "howto_$next"
    return 1
  fi
  $check_only && {
    echo
    say --faint "Next: $next_title. Run without --check to do it."
    return 1
  }
  echo
  confirm "Next: $next_title. Run it now?" || return 1
  "do_$next"
  echo
}

if [[ -n $only_step ]]; then
  declare -F "do_$only_step" >/dev/null || die "No step named \"$only_step\" that the script can run."
  IFS='|' read -r status detail <<<"$("check_$only_step")"
  [[ $status == todo ]] || die "$only_step: $status ($detail), nothing to do."
  "do_$only_step"
  exit
fi

checklist
while advance; do
  checklist
done
