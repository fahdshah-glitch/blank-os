#!/usr/bin/env bash
# Blank OS — build a bootable USB image for the Dell Inspiron 17 5737
# Runs on any Debian/Ubuntu machine (or a Debian live USB) with internet.
# Output: blank-os-inspiron5737.iso  (hybrid USB image: starts in legacy BIOS mode AND in UEFI mode with Secure Boot on)
#
# This script only builds an image file. It never touches the laptop's disk.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
KIT="$(cd "$HERE/.." && pwd)"
WORK="${WORK:-$HOME/blank-os-build}"
ISO_NAME="${BLANK_ISO_NAME:-blank-os-inspiron5737}"

if [ "$(id -u)" -ne 0 ]; then
  echo "Run with sudo: sudo $0"; exit 1
fi

echo "==> Installing build tools"
apt-get update
apt-get install -y live-build debootstrap squashfs-tools xorriso isolinux syslinux-common mtools dosfstools grub-efi-amd64-bin grub-efi-amd64-signed shim-signed

echo "==> Preparing build folder at $WORK"
# Keep downloaded packages from earlier builds so rebuilds are faster
CACHE_KEEP="$(dirname "$WORK")/.blank-os-cache"
if [ -d "$WORK/cache" ]; then rm -rf "$CACHE_KEEP"; mv "$WORK/cache" "$CACHE_KEEP"; fi
if [ -d "$WORK" ]; then (cd "$WORK" && lb clean --purge >/dev/null 2>&1 || true); fi
rm -rf "$WORK"; mkdir -p "$WORK"; cd "$WORK"
if [ -d "$CACHE_KEEP" ]; then mv "$CACHE_KEEP" "$WORK/cache"; echo "    reusing downloads from last build"; fi

# The stick starts BOTH ways: the old BIOS way (the Dell Inspiron) and UEFI with Secure Boot ON (newer laptops such as the
# HP OMEN 16) — via Debian's Microsoft-signed shim + signed GRUB, so Secure Boot never has to be switched off (switching it
# off would make Windows' BitLocker ask for its recovery key). BLANK_LEGACY_ONLY=1 builds the old BIOS-only stick.
BOOTLOADERS=syslinux,grub-efi; SECBOOT=(--uefi-secure-boot enable)
if [ -n "${BLANK_LEGACY_ONLY:-}" ]; then BOOTLOADERS=syslinux; SECBOOT=(); fi
lb config \
  --distribution trixie \
  --archive-areas "main contrib non-free non-free-firmware" \
  --architectures amd64 \
  --binary-images iso-hybrid \
  --bootloaders "$BOOTLOADERS" "${SECBOOT[@]}" \
  --debian-installer none \
  --iso-application "Blank OS" \
  --iso-volume "BLANK_OS" \
  --memtest none \
  --bootappend-live "boot=live components quiet splash loglevel=3 amdgpu.si_support=1 radeon.si_support=0 zswap.enabled=1 hostname=blank username=blank persistence"

echo "==> Adding package list"
grep -vE '^\s*(#|$)' "$KIT/build/packages.list" > config/package-lists/blank-os.list.chroot

# BLANK_BACKPORTS_KERNEL=1: the newest Debian Linux kernel + firmware (from trixie-backports) — for newer laptops such as the
# HP OMEN 16 (Realtek RTL8852BE-VT Wi-Fi, Ryzen 9 8940HX, RTX 5070). A USB stick can't change its kernel later, so it must
# be right from the start. Headers come along so the NVIDIA driver can be built on the stick.
if [ -n "${BLANK_BACKPORTS_KERNEL:-}" ]; then
  echo "==> Using the newest Linux kernel and firmware (Debian backports)"
  mkdir -p config/archives
  echo "deb http://deb.debian.org/debian trixie-backports main contrib non-free non-free-firmware" > config/archives/backports.list.chroot
  cp config/archives/backports.list.chroot config/archives/backports.list.binary
  cat > config/archives/backports.pref.chroot <<'PREF'
Package: linux-base linux-image-* linux-headers-* linux-kbuild-* linux-compiler-* firmware-*
Pin: release n=trixie-backports
Pin-Priority: 990
PREF
  cp config/archives/backports.pref.chroot config/archives/backports.pref.binary
  echo "linux-headers-amd64" >> config/package-lists/blank-os.list.chroot
fi

# BLANK_OMEN=1: HP OMEN 16. Keep Debian's long-term Linux 6.12 (NVIDIA's driver builds on it, and hybrid-graphics laptops
# behave on it — newer Linux versions broke the NVIDIA build), take only the newer FIRMWARE from backports (the Wi-Fi
# needs rtw8852bt_fw.bin), and build the NVIDIA driver INTO the image. The build stops with a clear message if the
# graphics or Wi-Fi driver can't be put in.
if [ -n "${BLANK_OMEN:-}" ]; then
  echo "==> HP OMEN 16: Linux 6.12 LTS + newest firmware + NVIDIA driver built in"
  mkdir -p config/archives
  echo "deb http://deb.debian.org/debian trixie-backports main contrib non-free non-free-firmware" > config/archives/backports.list.chroot
  cp config/archives/backports.list.chroot config/archives/backports.list.binary
  cat > config/archives/backports.pref.chroot <<'PREF'
Package: firmware-*
Pin: release n=trixie-backports
Pin-Priority: 990
PREF
  cp config/archives/backports.pref.chroot config/archives/backports.pref.binary
  echo "linux-headers-amd64" >> config/package-lists/blank-os.list.chroot
fi

echo "==> Adding build hooks (AI engine, voice, Blank session)"
cp "$KIT"/build/hooks/*.hook.chroot config/hooks/live/
[ -n "${BLANK_OMEN:-}" ] && cp "$KIT"/build/hooks-omen/*.hook.* config/hooks/live/
chmod +x config/hooks/live/*.hook.chroot

echo "==> Adding Blank OS files (interface, services)"
mkdir -p config/includes.chroot/opt/blank-os config/includes.chroot/etc/systemd/system
cp -r "$KIT/ui" config/includes.chroot/opt/blank-os/
cp -r "$KIT/brain" config/includes.chroot/opt/blank-os/
cp "$KIT"/system/*.service config/includes.chroot/etc/systemd/system/
mkdir -p config/includes.chroot/etc/tmpfiles.d
printf 'd /run/blank 0755 blank blank -\n' > config/includes.chroot/etc/tmpfiles.d/blank.conf
install -m 755 "$KIT/system/blank-windows" config/includes.chroot/opt/blank-os/bin/blank-windows 2>/dev/null || true
mkdir -p config/includes.chroot/opt/blank-os/bin
install -m 755 "$KIT/system/blank-screen" config/includes.chroot/opt/blank-os/bin/blank-screen
mkdir -p config/includes.chroot/usr/local/sbin config/includes.chroot/opt/blank-os/docs
install -m 755 "$KIT/system/blank-helper.py" config/includes.chroot/usr/local/sbin/blank-helper
install -m 755 "$KIT/system/blank-persist"   config/includes.chroot/usr/local/sbin/blank-persist
install -m 755 "$KIT/system/blank-update"    config/includes.chroot/usr/local/sbin/blank-update
install -m 755 "$KIT/system/blank-library-sync" config/includes.chroot/usr/local/sbin/blank-library-sync
install -m 755 "$KIT/system/blank-install"     config/includes.chroot/usr/local/sbin/blank-install
install -m 755 "$KIT/system/blank-nvidia"      config/includes.chroot/usr/local/sbin/blank-nvidia
install -m 755 "$KIT/system/blank-wifi"        config/includes.chroot/usr/local/sbin/blank-wifi
install -m 755 "$KIT/system/blank-draw-setup"  config/includes.chroot/usr/local/sbin/blank-draw-setup
install -m 755 "$KIT/system/blank-compositor" config/includes.chroot/opt/blank-os/bin/blank-compositor
install -m 755 "$KIT/system/blank-launch-agent" config/includes.chroot/opt/blank-os/bin/blank-launch-agent
mkdir -p config/includes.chroot/home/blank/.config/labwc
cp "$KIT"/system/labwc/rc.xml "$KIT"/system/labwc/menu.xml "$KIT"/system/labwc/environment "$KIT"/system/labwc/autostart config/includes.chroot/home/blank/.config/labwc/
chmod +x config/includes.chroot/home/blank/.config/labwc/autostart
install -m 755 "$KIT/system/blank-import-key" config/includes.chroot/usr/local/sbin/blank-import-key
cp "$KIT/README.md" "$KIT/HARDWARE.md" config/includes.chroot/opt/blank-os/docs/
cp "$KIT/VERSION" config/includes.chroot/opt/blank-os/VERSION
cp "$KIT/kernel/blank-os-inspiron5737.config" config/includes.chroot/opt/blank-os/

echo "==> Adding the newest Blank release (put in place on the first start-up, like an update)"
if [ -f "$KIT/blank-update.zip" ]; then
  mkdir -p config/includes.chroot/opt/blank-os/pristine
  cp "$KIT/blank-update.zip" config/includes.chroot/opt/blank-os/pristine/blank-update.zip
else
  echo "    (no blank-update.zip next to the kit — the image will have the files copied above only)"
fi
install -m 755 "$KIT/build/blank-firstboot" config/includes.chroot/usr/local/sbin/blank-firstboot
cp "$KIT/build/blank-firstboot.service" config/includes.chroot/etc/systemd/system/
mkdir -p config/includes.chroot/etc/systemd/system/multi-user.target.wants
ln -sf /etc/systemd/system/blank-firstboot.service config/includes.chroot/etc/systemd/system/multi-user.target.wants/blank-firstboot.service

echo "==> Building image (30–90 minutes, downloads ~3 GB)"
lb build
if [ -n "${BLANK_OMEN:-}" ] && [ ! -f chroot/etc/blank-nvidia-prebuilt ]; then
  echo "BLANK OS BUILD STOPPED: the NVIDIA driver didn't get built into the image (see the 0600-nvidia messages above)."; exit 1
fi

if [ -n "${BLANK_OMEN:-}" ]; then
  # check the finished stick really has MokManager on its boot partition (the blue "Enroll MOK" screen needs it)
  E=$(xorriso -indev live-image-amd64.hybrid.iso -find / -name 'efi*.img' 2>/dev/null | tr -d "'" | head -1)
  rm -f /tmp/blank-efi.img; xorriso -osirrox on -indev live-image-amd64.hybrid.iso -extract "$E" /tmp/blank-efi.img >/dev/null 2>&1
  if ! mdir -i /tmp/blank-efi.img ::/EFI/boot/ 2>/dev/null | grep -qi mmx64; then
    echo "BLANK OS BUILD STOPPED: MokManager isn't on the stick's boot partition."; exit 1
  fi
  echo "Blank OS: MokManager is on the stick's boot partition — good."
fi
mv live-image-amd64.hybrid.iso "$KIT/$ISO_NAME.iso"
echo
echo "Done: $KIT/$ISO_NAME.iso"
echo "Write it to a USB stick with Rufus (DD mode) or balenaEtcher, then boot the laptop with F12."
echo "Then, in Blank, say: install Blank on this laptop   (it will ask you to choose a disk password — the drive is locked with AES-256)."
echo "On a laptop with Windows (UEFI), Blank installs NEXT TO Windows in free space you make with Windows' Disk Management — nothing is erased."
