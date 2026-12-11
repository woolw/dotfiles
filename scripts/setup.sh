# shellcheck shell=bash
# setup: install and finish a NixOS host from this flake, idempotently.
#
#   nix run github:woolw/dotfiles#setup           checklist, then offer the next step
#   nix run github:woolw/dotfiles#setup -- --check checklist only, change nothing
#
# Run it from the NixOS installer and again on the installed system. It keeps
# no state of its own: every run checks the machine and shows what's done,
# then offers the next step that it can do.
#
# Steps that can run so far: prepare the disk, mount the filesystems.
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

LUKS_LABEL=cryptroot
ROOT_LABEL=nixos-root
ESP_LABEL=NIXBOOT
USER_NAME=woolw
FLAKE=${SETUP_FLAKE:-github:woolw/dotfiles}
ESP_TYPE=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
MIN_ESP_MB=500 # Lanzaboote keeps a signed file per generation on it

check_only=false
[[ ${1:-} == --check ]] && check_only=true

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

# "enabled (user)", "disabled (setup)", "disabled", ... as bootctl reports it
sb_state() { bootctl status 2>/dev/null | awk -F': *' '/Secure Boot:/ { print $2; exit }'; }

check_secure_boot() {
  local state
  [[ $phase == installer ]] && {
    echo "later|after the first boot"
    return
  }
  state=$(sb_state)
  case $state in
  "enabled (user)") echo "done|enabled with our own keys" ;;
  *setup*) echo "todo|firmware in setup mode, keys not enrolled yet" ;;
  disabled*) echo "todo|off" ;;
  *) echo "unknown|bootctl reports: ${state:-nothing}" ;;
  esac
}

check_tpm() {
  local luks slots
  [[ $phase == installer ]] && {
    echo "later|after Secure Boot"
    return
  }
  [[ $(sb_state) == "enabled (user)" ]] || {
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
  slots=$(as_root systemd-cryptenroll "$luks" 2>/dev/null | awk 'NR > 1 { print $2 }')
  if grep -qx tpm2 <<<"$slots" && grep -qx recovery <<<"$slots"; then
    echo "done|tpm2 and recovery key enrolled"
  elif grep -qx tpm2 <<<"$slots"; then
    echo "todo|tpm2 enrolled, no recovery key"
  else
    echo "todo|unlocks with the passphrase only"
  fi
}

check_restore() {
  local missing=()
  [[ $phase == installer ]] && {
    echo "later|after the first boot"
    return
  }
  local keys=("$home"/.ssh/*_ed25519)
  [[ -e ${keys[0]} ]] || missing+=("SSH key")
  [[ -e $home/.local/share/kwalletd/kdewallet.kwl ]] || missing+=("KWallet")
  if ((${#missing[@]} == 0)); then
    echo "done|SSH key and KWallet in place"
  else
    echo "todo|missing: $(join "${missing[@]}")"
  fi
}

# --- Step: prepare the disk ----------------------------------------------------

# Sets $passphrase: six random words, shown once. Nothing writes it to disk;
# it goes from here into cryptsetup's stdin.
new_passphrase() {
  local last
  if [[ -n ${SETUP_PASSPHRASE:-} ]]; then
    passphrase=$SETUP_PASSPHRASE
    return
  fi
  passphrase=$(xkcdpass --numwords 6 --delimiter ' ')
  while true; do
    clear
    gum style --border double --padding "1 4" --margin 1 --bold \
      "Disk passphrase" "" "$passphrase" "" \
      "Write it down now. It won't be shown again." \
      "It's the fallback whenever the TPM won't unlock the disk."
    gum confirm --affirmative "Written down" --negative "Cancel" "Saved it somewhere safe and offline?" ||
      die "Cancelled; nothing on the disk was changed."
    clear
    last=$(gum input --header "To confirm, type the passphrase's last word" --placeholder "last word")
    [[ $last == "${passphrase##* }" ]] && return
    warn "That isn't the last word."
    confirm "Show the passphrase again?" || die "Cancelled; nothing on the disk was changed."
  done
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
  *setup*)
    your_turn "Secure Boot: enroll the keys" \
      "The firmware is in setup mode. Enroll our keys together with Microsoft's:" \
      "  sudo sbctl enroll-keys --microsoft" \
      "Never leave out --microsoft: without it the graphics card's firmware and" \
      "Windows are rejected at boot (possibly a black screen)." \
      "" \
      "Then turn Secure Boot on:" \
      "  1. systemctl reboot --firmware-setup" \
      "  2. Boot tab → Secure Boot → Enabled. Save & Exit." \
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

howto_tpm() {
  your_turn "TPM unlock" \
    "The script can't do this step yet. Until it can:" \
    "  1. A recovery key, to store offline next to the passphrase:" \
    "     sudo systemd-cryptenroll --recovery-key /dev/disk/by-label/$LUKS_LABEL" \
    "  2. The TPM, tied to the Secure Boot state:" \
    "     sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/disk/by-label/$LUKS_LABEL" \
    "  3. Restart: the disk unlocks without a prompt." \
    "" \
    "$AGAIN"
}

howto_restore() {
  your_turn "Restore the backup" \
    "Copy the backup zip (SSH key, KWallet, Claude memory) to this machine, then:" \
    "  unzip -o <backup>.zip -d ~" \
    "Log out and back in so KWallet picks up the restored wallet." \
    "" \
    "$AGAIN"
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
  "restore|Restore the backup"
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
      "Fix that first (often: run with sudo available, or check the network)." \
      "" \
      "$AGAIN"
    return 1
  fi
  if ! declare -F "do_$next" >/dev/null; then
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

checklist
while advance; do
  checklist
done
