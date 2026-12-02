#!/bin/bash
# Builds the check stick image (needs internet, once, on a Debian/Ubuntu computer like your Blank laptop) and writes it to a USB stick.
#   sudo bash make-the-stick.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
[ "$(id -u)" -eq 0 ] || { echo "Run it like this:  sudo bash make-the-stick.sh"; exit 1; }
WORK="${WORK:-$HOME/check-stick-build}"
ISO="$HERE/computer-check-stick.iso"
if [ ! -f "$ISO" ]; then
  echo "==> Installing build tools"; apt-get update; apt-get install -y live-build debootstrap squashfs-tools xorriso isolinux syslinux-common mtools dosfstools grub-efi-amd64-bin
  rm -rf "$WORK"; mkdir -p "$WORK"; cd "$WORK"
  lb config --distribution trixie --archive-areas "main contrib non-free non-free-firmware" --architectures amd64 --binary-images iso-hybrid \
    --bootloaders syslinux,grub-efi --debian-installer none --iso-application "Computer check" --iso-volume "COMPUTER_CHECK" --memtest none \
    --bootappend-live "boot=live components loglevel=3 hostname=check"
  cat > config/package-lists/check.list.chroot <<L
python3
smartmontools
pciutils
usbutils
dmidecode
lm-sensors
memtester
stress-ng
efibootmgr
iw
rfkill
ntfs-3g
exfatprogs
dosfstools
util-linux
less
alsa-utils
mesa-utils
L
  mkdir -p config/includes.chroot/opt/check config/includes.chroot/root config/includes.chroot/etc/systemd/system/getty@tty1.service.d
  cp "$HERE/blank-diagnose" "$HERE/autorun.sh" config/includes.chroot/opt/check/; chmod +x config/includes.chroot/opt/check/*
  printf '[Service]\nExecStart=\nExecStart=-/sbin/agetty --autologin root --noclear %%I $TERM\n' > config/includes.chroot/etc/systemd/system/getty@tty1.service.d/autologin.conf
  printf '[ "$(tty)" = /dev/tty1 ] && exec /opt/check/autorun.sh\n' > config/includes.chroot/root/.bash_profile
  echo "==> Building the image (about 20-40 minutes, downloads ~1 GB)"
  lb build
  mv live-image-amd64.hybrid.iso "$ISO"
fi
echo; echo "Image ready: $ISO"
[ "${1:-}" = build ] && exit 0
if [ "${1:-}" = write ]; then
  DEV="${2:?device}"
  case "$(lsblk -dno TRAN "$DEV" 2>/dev/null)" in usb) ;; *) echo "Not a USB stick - refusing."; exit 1;; esac
  umount "$DEV"* 2>/dev/null || true
  dd if="$ISO" of="$DEV" bs=4M conv=fsync && sync && echo "WRITTEN"
  exit 0
fi
echo "==> Which USB stick should it be written to? (EVERYTHING on that stick will be erased.)"
mapfile -t DEVS < <(lsblk -dnpo NAME,TRAN,SIZE,MODEL | awk '$2=="usb"')
[ ${#DEVS[@]} -gt 0 ] || { echo "No USB stick found. Plug one in and run this again (the image is kept, so it will be quick)."; exit 1; }
i=1; for d in "${DEVS[@]}"; do echo "  $i) $d"; i=$((i+1)); done
read -rp "Type the number (or press Enter to cancel): " n
[ -n "$n" ] && [ "$n" -ge 1 ] 2>/dev/null && [ "$n" -le ${#DEVS[@]} ] || { echo "Cancelled. Nothing was written."; exit 0; }
DEV=$(echo "${DEVS[$((n-1))]}" | awk '{print $1}')
read -rp "Erase $DEV and write the check stick? Type YES: " y; [ "$y" = YES ] || { echo "Cancelled."; exit 0; }
umount "$DEV"* 2>/dev/null || true
dd if="$ISO" of="$DEV" bs=4M status=progress conv=fsync; sync
echo; echo "DONE. Unplug the stick. Plug it into the computer to check, turn it on, tap the boot-menu key (F11/F12/F8/Esc) and pick the USB stick."
echo "It does everything by itself."
