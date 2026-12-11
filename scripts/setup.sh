# shellcheck shell=bash
# setup: install and finish a NixOS host from this flake, idempotently.
#
#   nix run github:woolw/dotfiles#setup
#
# Run it from the NixOS installer and again on the installed system. It keeps
# no state of its own: every run checks the machine and shows what's done.
#
# This version only checks; it changes nothing.

LUKS_LABEL=cryptroot
ROOT_LABEL=nixos-root
ESP_LABEL=NIXBOOT
USER_NAME=woolw
FLAKE=${SETUP_FLAKE:-github:woolw/dotfiles}

# --- Environment -------------------------------------------------------------

# The installer runs from RAM (tmpfs root); an installed system doesn't.
if [[ $(findmnt -no FSTYPE /) == tmpfs ]]; then
  phase=installer
  target=/mnt
else
  phase=installed
  target=/
fi

home=$target/home/$USER_NAME
[[ $phase == installed ]] && home=$HOME

# Root-only checks (LUKS header, /boot, /mnt/etc/shadow) go through sudo; ask
# once up front rather than in the middle of the list.
have_root=false
if sudo -n true 2>/dev/null; then
  have_root=true
else
  gum style --faint "Some checks read the disk header and need sudo."
  sudo -v && have_root=true
fi

# --- Output ------------------------------------------------------------------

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

label_dev() { [[ -e /dev/disk/by-label/$1 ]] && readlink -f "/dev/disk/by-label/$1"; }

# "a, b, c" from the arguments
join() {
  local IFS=,
  local s="$*"
  echo "${s//,/, }"
}

# --- Checks ------------------------------------------------------------------
# Each prints "<status>|<detail>".

check_host() {
  local hosts
  if [[ $phase == installed ]]; then
    echo "done|$(hostname)"
  elif hosts=$(nix eval --json "$FLAKE#nixosConfigurations" --apply builtins.attrNames 2>/dev/null); then
    echo "todo|choose one of: $(jq -r 'join(", ")' <<<"$hosts")"
  else
    echo "unknown|couldn't read hosts from $FLAKE (network?)"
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
    if ! $have_root; then
      echo "unknown|needs sudo to read $target/etc/shadow"
      return
    fi
    # A usable password hash starts with $; "!" or "*" means none set
    [[ $(sudo awk -F: -v u="$USER_NAME" '$1 == u { print $2 }' "$target/etc/shadow" 2>/dev/null) == \$* ]] ||
      missing+=("password for $USER_NAME")
  fi
  if ((${#missing[@]} == 0)); then
    echo "done|dotfiles repo in home"
  else
    echo "todo|missing: $(join "${missing[@]}")"
  fi
}

check_secure_boot() {
  local state
  [[ $phase == installer ]] && {
    echo "later|after the first boot"
    return
  }
  state=$(bootctl status 2>/dev/null | awk -F': *' '/Secure Boot:/ { print $2; exit }')
  case $state in
  "enabled (user)") echo "done|enabled with our own keys" ;;
  *setup*) echo "todo|firmware in setup mode: rebuild and reboot to enroll the keys" ;;
  disabled*) echo "todo|off: put the firmware in setup mode (Factory Key Provision off)" ;;
  *) echo "unknown|bootctl reports: ${state:-nothing}" ;;
  esac
}

check_tpm() {
  local luks slots
  [[ $phase == installer ]] && {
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
  slots=$(sudo systemd-cryptenroll "$luks" 2>/dev/null | awk 'NR > 1 { print $2 }')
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

# --- Checklist ---------------------------------------------------------------

gum style --border rounded --padding "0 1" --bold \
  "setup · $phase · $(hostname)"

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

for step in "${steps[@]}"; do
  IFS='|' read -r check title <<<"$step"
  IFS='|' read -r status detail <<<"$("check_$check")"
  row "$status" "$title" "$detail"
done
