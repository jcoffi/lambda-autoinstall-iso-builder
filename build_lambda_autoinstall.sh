
#!/usr/bin/env bash
set -euo pipefail

# ========= Config =========
ISO_NAME="lambda-recovery-jammy-20241108.iso"
ISO_URL_DEFAULT="https://files.lambdalabs.com/recovery/${ISO_NAME}"
ISO_URL="$ISO_URL_DEFAULT"
ISO_PATH="$HOME/${ISO_NAME}"
WORKDIR="$HOME/lambda-iso-work"
MOUNTDIR="$HOME/lambda-iso-mount"
EXTRACTDIR="$HOME/lambda-iso-extract"
OUTPUT_ISO="$HOME/lambda-recovery-autoinstall.iso"

HOSTNAME_DEFAULT="lambda-server"
USERNAME_DEFAULT="ubuntu"

SSH_KEY_FILE=""
KEY_AUTH_ONLY="0"
HOSTNAME="$HOSTNAME_DEFAULT"
USERNAME="$USERNAME_DEFAULT"

STEP="init"
trap 'echo "[-] Failed at step: ${STEP}"; exit 1' ERR

log(){ echo "[*] $*"; }
die(){ echo "[-] $*"; exit 1; }

usage() {
  cat <<USAGE
Usage:
  $0 [options] <passphrase ...>
  $0 [options] -

Options:
  --ssh-key <file>       Path to SSH public key to inject into ${USERNAME_DEFAULT}'s authorized_keys
  --key-auth-only        Disable SSH password authentication (requires --ssh-key)
  --iso-url <url>        Override ISO download URL (default: ${ISO_URL_DEFAULT})
  --hostname <name>      Hostname for installed system (default: ${HOSTNAME_DEFAULT})
  --username <name>      Username to create (default: ${USERNAME_DEFAULT})
  -h, --help             Show this help

Examples:
  $0 "Correct Horse Battery Staple" --ssh-key ~/.ssh/id_ed25519.pub
  $0 --ssh-key ~/.ssh/id_ed25519.pub --key-auth-only -
USAGE
  exit 1
}

# ========= Parse args =========
if [[ $# -lt 1 ]]; then usage; fi
args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ssh-key)       [[ $# -ge 2 ]] || die "--ssh-key requires a file"; SSH_KEY_FILE="$2"; shift 2;;
    --key-auth-only) KEY_AUTH_ONLY="1"; shift;;
    --iso-url)       [[ $# -ge 2 ]] || die "--iso-url requires a value"; ISO_URL="$2"; shift 2;;
    --hostname)      [[ $# -ge 2 ]] || die "--hostname requires a value"; HOSTNAME="$2"; shift 2;;
    --username)      [[ $# -ge 2 ]] || die "--username requires a value"; USERNAME="$2"; shift 2;;
    -h|--help)       usage;;
    *)               args+=("$1"); shift;;
  esac
done

PLAINTEXT_PASS=""
if [[ ${#args[@]} -eq 1 && "${args[0]}" == "-" ]]; then
  read -r -s -p "Passphrase: " PLAINTEXT_PASS; echo
else
  PLAINTEXT_PASS="$(printf '%s ' "${args[@]}")"; PLAINTEXT_PASS="${PLAINTEXT_PASS% }"
fi
[[ -n "$PLAINTEXT_PASS" ]] || die "Empty passphrase not allowed."
if [[ "$KEY_AUTH_ONLY" == "1" && -z "$SSH_KEY_FILE" ]]; then
  die "--key-auth-only requires --ssh-key <file>"
fi

# ========= Dependencies =========
STEP="install-deps"
log "Installing required packages…"
sudo apt-get update -y
sudo apt-get install -y xorriso p7zip-full genisoimage rsync wget whois

command -v mkpasswd >/dev/null || die "mkpasswd not found (whois pkg)"
command -v xorriso  >/dev/null || die "xorriso not found"
command -v 7z       >/dev/null || die "7z (p7zip-full) not found"

# ========= Get ISO =========
STEP="download-iso"
if [[ ! -f "$ISO_PATH" ]]; then
  log "ISO not found at ${ISO_PATH}; downloading ${ISO_URL}"
  wget -O "$ISO_PATH" "$ISO_URL"
fi

# ========= Hash passphrase =========
STEP="hash-passphrase"
log "Hashing passphrase with SHA-512…"
HASHED_PASS="$(mkpasswd -m sha-512 "$PLAINTEXT_PASS")"

# ========= SSH key (optional) =========
STEP="ssh-key"
SSH_KEY_CONTENT=""
if [[ -n "$SSH_KEY_FILE" ]]; then
  [[ -f "$SSH_KEY_FILE" ]] || die "SSH key file not found: $SSH_KEY_FILE"
  SSH_KEY_CONTENT="$(cat "$SSH_KEY_FILE")"
  log "Will inject SSH key from: $SSH_KEY_FILE"
fi

# ========= Build late_command =========
STEP="late-commands"
LATE_CMDS=()
LATE_CMDS+=("in-target wget -nv -O- https://lambdalabs.com/install-lambda-stack.sh | in-target env I_AGREE_TO_THE_CUDNN_LICENSE=1 sh -")

if [[ -n "$SSH_KEY_CONTENT" ]]; then
  LATE_CMDS+=("mkdir -p /target/home/${USERNAME}/.ssh")
  LATE_CMDS+=("chmod 700 /target/home/${USERNAME}/.ssh")
  # write key safely
  LATE_CMDS+=("bash -c 'cat > /target/home/${USERNAME}/.ssh/authorized_keys <<KEYEOF
${SSH_KEY_CONTENT}
KEYEOF'")
  LATE_CMDS+=("chmod 600 /target/home/${USERNAME}/.ssh/authorized_keys")
  LATE_CMDS+=("chroot /target chown -R ${USERNAME}:${USERNAME} /home/${USERNAME}/.ssh")
fi

if [[ "$KEY_AUTH_ONLY" == "1" ]]; then
  LATE_CMDS+=("chroot /target /bin/bash -c \"mkdir -p /etc/ssh/sshd_config.d && printf '%s\n' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' > /etc/ssh/sshd_config.d/99-hardening.conf\"")
  LATE_CMDS+=("chroot /target /bin/systemctl enable ssh || true")
fi

# Join late commands
LATE_COMMAND_JOINED=""
for cmd in "${LATE_CMDS[@]}"; do
  if [[ -z "$LATE_COMMAND_JOINED" ]]; then LATE_COMMAND_JOINED="$cmd"; else LATE_COMMAND_JOINED="${LATE_COMMAND_JOINED} ; ${cmd}"; fi
done

# ========= Workspace =========
STEP="workspace"
rm -rf "$WORKDIR" "$MOUNTDIR" "$EXTRACTDIR"
mkdir -p "$WORKDIR" "$MOUNTDIR" "$EXTRACTDIR"

# ========= Extract ISO (mount if possible; else 7z) =========
STEP="extract-iso"
if sudo mount -o loop "$ISO_PATH" "$MOUNTDIR" 2>/dev/null; then
  log "Loop-mounted ISO → copying files…"
  rsync -a --info=progress2 "$MOUNTDIR/" "$EXTRACTDIR/"
  sudo umount "$MOUNTDIR"
else
  log "Loop-mount unavailable → extracting with 7z…"
  7z x -y -o"$EXTRACTDIR" "$ISO_PATH" > /dev/null
fi

# ========= Compose preseed into temp file =========
STEP="compose-preseed"
PRESEED_TMP="$(mktemp)"
cat > "$PRESEED_TMP" <<EOF
##### Localization
d-i debian-installer/locale string en_US.UTF-8
d-i keyboard-configuration/xkb-keymap select us

##### Network
d-i netcfg/choose_interface select auto
d-i netcfg/disable_dhcp boolean false
d-i netcfg/get_hostname string ${HOSTNAME}
d-i netcfg/get_domain string local

##### Mirror
d-i mirror/country string manual
d-i mirror/http/hostname string archive.ubuntu.com
d-i mirror/http/directory string /ubuntu
d-i mirror/http/proxy string

##### Users
d-i passwd/user-fullname string Lambda User
d-i passwd/username string ${USERNAME}
d-i passwd/user-password-crypted password ${HASHED_PASS}
d-i user-setup/allow-password-weak boolean false
d-i user-setup/encrypt-home boolean false
d-i clock-setup/utc boolean true
d-i time/zone string UTC
d-i clock-setup/ntp boolean true

##### Partitioning
d-i partman-auto/method string lvm
d-i partman-lvm/device_remove_lvm boolean true
d-i partman-auto/choose_recipe select atomic
d-i partman-auto/confirm boolean true
d-i partman/confirm_nooverwrite boolean true
d-i partman/confirm boolean true

##### Packages
tasksel tasksel/first multiselect ubuntu-desktop
d-i apt-setup/extras boolean true
d-i base-installer/kernel/altmeta string hwe-22.04

##### Bootloader
d-i grub-installer/only_debian boolean true
d-i grub-installer/with_other_os boolean true

##### Updates
d-i pkgsel/update-policy select none
d-i pkgsel/upgrade select none

##### Hooks
d-i preseed/early_command string \
  if grep -q AuthenticAMD /proc/cpuinfo; then debconf-set debian-installer/add-kernel-opts iommu=soft; fi

d-i preseed/late_command string ${LATE_COMMAND_JOINED}
EOF

# ========= Write preseed into ISO tree =========
STEP="write-preseed"
if [[ -f "$EXTRACTDIR/preseed.cfg" ]]; then
  cp "$PRESEED_TMP" "$EXTRACTDIR/preseed.cfg"
elif [[ -f "$EXTRACTDIR/preseed/preseed.cfg" ]]; then
  cp "$PRESEED_TMP" "$EXTRACTDIR/preseed/preseed.cfg"
else
  cp "$PRESEED_TMP" "$EXTRACTDIR/preseed.cfg"
fi
rm -f "$PRESEED_TMP"

# ========= Force kernel cmdline to use preseed =========
STEP="edit-boot-cmdline"
if [[ -f "$EXTRACTDIR/isolinux/txt.cfg" ]]; then
  sed -i 's@append @append auto=true priority=critical file=/cdrom/preseed.cfg @' "$EXTRACTDIR/isolinux/txt.cfg" || true
fi
if [[ -f "$EXTRACTDIR/boot/grub/grub.cfg" ]]; then
  sed -i 's@---@auto=true priority=critical file=/cdrom/preseed.cfg ---@' "$EXTRACTDIR/boot/grub/grub.cfg" || true
fi

# ========= Rebuild ISO (UEFI/BIOS preserved) =========
STEP="rebuild-iso"
log "Rebuilding ISO with xorriso (large file support)…"
xorriso -as mkisofs \
  -r -V "Lambda_Recovery_autoinstall" \
  -iso-level 3 \
  -J -l -b isolinux/isolinux.bin \
  -c isolinux/boot.cat \
  -no-emul-boot \
  -boot-load-size 4 \
  -boot-info-table \
  -eltorito-alt-boot \
  -e boot/grub/efi.img \
  -no-emul-boot \
  -isohybrid-gpt-basdat \
  -isohybrid-mbr /usr/lib/ISOLINUX/isohdpfx.bin \
  -o "$OUTPUT_ISO" \
  "$EXTRACTDIR"

STEP="done"
echo "[+] Done!"
echo "Rebuilt ISO: $OUTPUT_ISO"
