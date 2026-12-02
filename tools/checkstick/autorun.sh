#!/bin/bash
# Runs by itself as soon as the check stick has started. Reads the computer, never changes it.
export TERM=${TERM:-linux}
D=/opt/check
clear
cat <<'T'

   ====================================================
     COMPUTER CHECK  -  nothing on this computer is
     changed or erased. It only looks.
   ====================================================

   Starting... the full test takes about 4 minutes.
   (processor heat test, memory test, then a list of
    every part and its driver)

T
STAMP=$(date +%Y%m%d-%H%M)
mkdir -p /tmp/out; cd /tmp/out
python3 $D/blank-diagnose --full > "check-$STAMP.txt" 2>&1 &
PID=$!
while kill -0 $PID 2>/dev/null; do printf "."; sleep 3; done; echo
echo; echo "Capturing every part and its driver..."
BLANK_SAVE_DIR=/tmp/out python3 $D/blank-diagnose --capture > /tmp/out/capture-log.txt 2>&1
clear
cat "check-$STAMP.txt"
echo
echo "   ---- end of report (Shift+PageUp scrolls back up) ----"
echo
# save onto a second USB stick if one is plugged in (never onto the computer's own drives)
BOOTDEV=$(findmnt -n -o SOURCE /run/live/medium 2>/dev/null | sed 's/[0-9]*$//')
save_to_stick() {
  for p in $(lsblk -nrpo NAME,TYPE,TRAN,HOTPLUG,RM 2>/dev/null | awk '$2=="part"||$2=="disk"{print $1}'); do
    case "$p" in "$BOOTDEV"*) continue;; esac
    fs=$(lsblk -nro FSTYPE "$p" 2>/dev/null | head -1)
    case "$fs" in vfat|exfat|ntfs|ext4|ext3|ext2) ;; *) continue;; esac
    pk=$(lsblk -ndo PKNAME "$p" 2>/dev/null); [ -z "$pk" ] && pk=$(basename "$p")
    [ "$(cat /sys/block/$pk/removable 2>/dev/null)" = 1 ] || [ "$(lsblk -ndo TRAN /dev/$pk 2>/dev/null)" = usb ] || continue
    mkdir -p /mnt/save; umount /mnt/save 2>/dev/null
    if mount -o rw "$p" /mnt/save 2>/dev/null || mount -t ntfs-3g "$p" /mnt/save 2>/dev/null; then
      if cp /tmp/out/check-*.txt /tmp/out/hardware-capture-*.tar.gz /mnt/save/ 2>/dev/null; then sync; umount /mnt/save; echo "$p"; return 0; fi
      umount /mnt/save 2>/dev/null
    fi
  done; return 1
}
while true; do
  if s=$(save_to_stick); then
    echo "   SAVED two files onto the other USB stick ($s):"
    echo "      check-$STAMP.txt   and   hardware-capture-....tar.gz"
    echo "   Take that stick to another computer and send me both files."
    break
  fi
  echo "   To keep the results: plug in ANY other USB stick (it can have other files on it), then press Enter."
  echo "   Or take a photo of the screen and press  S  to skip."
  read -rsn1 k; [ "$k" = s ] || [ "$k" = S ] && break
done
echo
echo "   Press  P  to power off, or  R  to restart."
while true; do read -rsn1 k; case "$k" in p|P) poweroff;; r|R) reboot;; esac; done
