#!/bin/sh
# Runs once, as root, when a quick update is applied at startup.
HERE=$(dirname "$0")

# 1) Claude API key from a text file on the Windows Desktop (blank-key.txt)
install -m 755 "$HERE/system/blank-import-key" /usr/local/sbin/blank-import-key
/usr/local/sbin/blank-import-key

# 2) Wi-Fi stability for the Intel AC 7260: no power saving, no Bluetooth interference
#    handling that drops the link, steady MAC address while scanning.
cat > /etc/modprobe.d/blank-iwlwifi.conf <<'CONF'
options iwlwifi power_save=0 bt_coex_active=0 11n_disable=8
options iwlmvm power_scheme=1
CONF
mkdir -p /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/blank-wifi.conf <<'CONF'
[connection]
wifi.powersave=2
ipv6.ip6-privacy=0

[device]
wifi.scan-rand-mac-address=no
CONF
mkdir -p /etc/tlp.d
printf 'WIFI_PWR_ON_AC=off\nWIFI_PWR_ON_BAT=off\nUSB_AUTOSUSPEND=0\n' > /etc/tlp.d/60-blank-wifi.conf
# Apply now (the driver has not connected yet this early in startup)
modprobe -r iwlmvm iwlwifi 2>/dev/null && modprobe iwlwifi 2>/dev/null
systemctl --no-block try-restart NetworkManager 2>/dev/null

# 3) Aggressive CPU unthrottle. The dead battery makes the Dell firmware assert
#    BD PROCHOT, which pins the CPU near 0.8 GHz (why the local AI crawls). We clear
#    that bit (MSR 0x1FC bit 0) on every core, force the performance governor, and
#    lift the running-average power limit so turbo can actually engage.
modprobe msr 2>/dev/null
cat > /usr/local/sbin/blank-unthrottle <<'UNTHR'
#!/bin/sh
# Clear Dell BD PROCHOT and push the CPU to full speed. Runs at boot and every 10s.
# ONLY on the Dell Inspiron 5737 (its dead-battery throttling bug). On any other laptop — e.g. the HP OMEN — do nothing:
# forcing full power or rewriting power limits there would only make it run hotter (or even slower).
case "$(cat /sys/class/dmi/id/product_name 2>/dev/null)" in *5737*) ;; *) exit 0 ;; esac
modprobe msr 2>/dev/null
# Temperature guard: at 88 C or hotter, hand control back to the firmware (PROCHOT stays,
# power-saving governor) until it cools down. The chip's own thermal cut-out always stays active.
T=0
for z in /sys/class/hwmon/hwmon*/temp1_input /sys/class/thermal/thermal_zone*/temp; do
  v=$(cat "$z" 2>/dev/null || echo 0)
  [ "$v" -gt "$T" ] 2>/dev/null && T=$v
done
if [ "$T" -ge 88000 ]; then
  for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do echo powersave > "$g" 2>/dev/null; done
  echo "$T" > /run/blank-unthrottle.hot
  exit 0
fi
rm -f /run/blank-unthrottle.hot
NCPU=$(nproc 2>/dev/null || echo 4)
i=0
while [ "$i" -lt "$NCPU" ]; do
  # MSR 0x1FC: clear bit 0 (BD PROCHOT) if it is set
  V=$(rdmsr -p "$i" 0x1fc 2>/dev/null)
  if [ -n "$V" ]; then
    DEC=$(printf '%d' "0x$V" 2>/dev/null)
    if [ -n "$DEC" ] && [ $((DEC & 1)) -eq 1 ]; then
      NEW=$((DEC & 0xFFFFFFFE))
      wrmsr -p "$i" 0x1fc "$NEW" 2>/dev/null
    fi
  fi
  i=$((i + 1))
done
# Favor performance: governor + no deep idle stalls
for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
  [ -w "$g" ] && echo performance > "$g" 2>/dev/null
done
# Intel P-state: no artificial ceiling, allow turbo
[ -w /sys/devices/system/cpu/intel_pstate/max_perf_pct ] && echo 100 > /sys/devices/system/cpu/intel_pstate/max_perf_pct 2>/dev/null
[ -w /sys/devices/system/cpu/intel_pstate/no_turbo ] && echo 0 > /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null
# Lift the package power limit (RAPL) so the firmware stops holding the clock down
for c in /sys/class/powercap/intel-rapl:*/constraint_*_power_limit_uw; do
  [ -w "$c" ] && echo 25000000 > "$c" 2>/dev/null
done

exit 0
UNTHR
chmod 755 /usr/local/sbin/blank-unthrottle
# (fixed in 0.20.0: this block used to sit inside blank-unthrottle and ran every 10 s)
# Drivers: Bluetooth (Atheros/Intel), sound profiles, other firmware for the Dell 5737.
( export DEBIAN_FRONTEND=noninteractive
  grep -q non-free-firmware /etc/apt/sources.list 2>/dev/null || \
    sed -i 's/^\(deb .* main\)\( contrib\)\?\( non-free\)\?$/\1 contrib non-free non-free-firmware/' /etc/apt/sources.list
  need=""
  for p in firmware-atheros firmware-misc-nonfree firmware-intel-sound alsa-ucm-conf pipewire-alsa kiwix-tools gocryptfs fuse3; do
    dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"
  done
  if [ -n "$need" ]; then
    apt-get -o DPkg::Lock::Timeout=600 update -qq >/dev/null 2>&1
    apt-get -o DPkg::Lock::Timeout=600 install -y -qq --no-install-recommends $need >/dev/null 2>&1
    modprobe -r btusb >/dev/null 2>&1; sleep 1; modprobe btusb >/dev/null 2>&1
  fi
  rfkill unblock bluetooth 2>/dev/null; systemctl enable --now bluetooth >/dev/null 2>&1 ) &
/usr/local/sbin/blank-unthrottle 2>/dev/null

# 4) Library (local AI reads books). Install the root sync script and prepare the inbox.
# NVIDIA driver installer (used on laptops with an NVIDIA card, e.g. the HP OMEN). Installing the script changes nothing by itself.
# A complete kit for building a fresh Blank USB stick on this laptop ("make the installer stick"): this exact release.
if [ -f "$HERE/build/build-blank-os.sh" ]; then
  KITD=/opt/blank-os/kit
  rm -rf "$KITD.new"; mkdir -p "$KITD.new/brain"
  cp -r "$HERE/build" "$HERE/system" "$HERE/ui" "$KITD.new/" 2>/dev/null
  [ -d "$HERE/kernel" ] && cp -r "$HERE/kernel" "$KITD.new/"
  cp "$HERE/brain/brain.py" "$KITD.new/brain/"
  cp "$HERE/README.md" "$HERE/HARDWARE.md" "$HERE/VERSION" "$HERE/update.sh" "$KITD.new/" 2>/dev/null
  # Same shape as a real update (everything inside a "blank-os/" folder) — blank-update and the stick's first start-up expect that.
  python3 - "$HERE" "$KITD.new/blank-update.zip" <<'PY' >/dev/null 2>&1
import os, sys, zipfile
src, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for r, ds, fs in os.walk(src):
        for f in fs:
            p = os.path.join(r, f)
            z.write(p, os.path.join("blank-os", os.path.relpath(p, src)))
PY
  chmod +x "$KITD.new"/build/*.sh "$KITD.new"/build/blank-firstboot 2>/dev/null
  rm -rf "$KITD"; mv "$KITD.new" "$KITD"
fi
[ -f "$HERE/docs/DUAL-BOOT-OMEN.txt" ] && { mkdir -p /opt/blank-os/docs; cp "$HERE/docs/DUAL-BOOT-OMEN.txt" /opt/blank-os/docs/; }
[ -f "$HERE/system/blank-nvidia" ] && install -m 755 "$HERE/system/blank-nvidia" /usr/local/sbin/blank-nvidia
# Realtek 8852BE / 8852BE-VT Wi-Fi fixer + its steadier settings (offline; does nothing on a laptop without that card)
[ -f "$HERE/system/blank-wifi" ] && install -m 755 "$HERE/system/blank-wifi" /usr/local/sbin/blank-wifi && /usr/local/sbin/blank-wifi tune
[ -f "$HERE/system/blank-draw-setup" ] && install -m 755 "$HERE/system/blank-draw-setup" /usr/local/sbin/blank-draw-setup
if [ -f "$HERE/system/blank-library-sync" ]; then
  install -m 755 "$HERE/system/blank-library-sync" /usr/local/sbin/blank-library-sync
fi

# 4a) Runtime folder the screen session can write to (screenshots, recording, volume bar, open-app icons).
#     /run is wiped at every restart, so systemd recreates it at boot.
printf 'd /run/blank 0755 blank blank -\n' > /etc/tmpfiles.d/blank.conf
mkdir -p /run/blank && chown blank:blank /run/blank && chmod 755 /run/blank

# 4b) In-session launch agent so games/browser/terminal open as real windows.
if [ -f "$HERE/system/blank-launch-agent" ]; then
  mkdir -p /opt/blank-os/bin
  install -m 755 "$HERE/system/blank-launch-agent" /opt/blank-os/bin/blank-launch-agent
fi
if [ -f "$HERE/system/blank-windows" ]; then
  mkdir -p /opt/blank-os/bin
  install -m 755 "$HERE/system/blank-windows" /opt/blank-os/bin/blank-windows
  # restart the tracker so a new version takes over (the brain starts it again within seconds)
  pkill -f /opt/blank-os/bin/blank-windows 2>/dev/null
  rm -f /run/blank-windows /run/blank-windows.* 2>/dev/null
fi
mkdir -p /opt/blank-os/state/library/inbox
chown -R blank:blank /opt/blank-os/state/library 2>/dev/null

# 5) PDF reading support, best-effort (needs internet; .txt/.md/.epub work without it)
if [ -x /opt/blank-os/venv/bin/pip ]; then
  /opt/blank-os/venv/bin/pip install --no-cache-dir pypdf >/dev/null 2>&1 &
fi

# 6) XWayland so X11 games/apps can show as windows under labwc (best-effort; the brain also
#    installs it once online). labwc enables it automatically on the next start.
if ! command -v Xwayland >/dev/null 2>&1; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends xwayland >/dev/null 2>&1 &
fi

# 7) Trash backend so the file manager's Trash (open/restore/empty) works.
if [ ! -e /usr/lib/gvfs/gvfsd-trash ] && [ ! -e /usr/libexec/gvfsd-trash ]; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends gvfs gvfs-backends >/dev/null 2>&1 &
fi

# 8) Documents & Downloads folders (office apps save to Documents by default, in Word/Excel/
#    PowerPoint formats so files open on school and Windows computers).
mkdir -p /home/blank/Documents /home/blank/Downloads
chown blank:blank /home/blank/Documents /home/blank/Downloads 2>/dev/null

# 9) The installer (puts Blank permanently on the laptop's own drive; only runs from the USB stick,
#    only after the owner types the drive name to confirm).
if [ -f "$HERE/system/blank-install" ]; then
  install -m 755 "$HERE/system/blank-install" /usr/local/sbin/blank-install
fi

# 9b) Computer check ("check this computer"): hardware report that also works on a computer with no OS
[ -f "$HERE/system/blank-diagnose" ] && install -m 755 "$HERE/system/blank-diagnose" /usr/local/sbin/blank-diagnose
command -v smartctl >/dev/null || apt-get install -y --no-install-recommends smartmontools lm-sensors pciutils usbutils dmidecode memtester stress-ng >/dev/null 2>&1 || true
if [ -d "$HERE/docs/linux-course" ]; then mkdir -p /home/blank/Documents/Library/Linux-Course; cp "$HERE"/docs/linux-course/*.md /home/blank/Documents/Library/Linux-Course/; chown -R blank:blank /home/blank/Documents/Library 2>/dev/null; fi
if [ -d "$HERE/tools/checkstick" ]; then mkdir -p /opt/blank-os/checkstick; cp "$HERE"/tools/checkstick/autorun.sh "$HERE"/tools/checkstick/make-the-stick.sh /opt/blank-os/checkstick/; cp "$HERE/system/blank-diagnose" /opt/blank-os/checkstick/blank-diagnose; chmod +x /opt/blank-os/checkstick/*; fi
command -v 7z >/dev/null || apt-get install -y --no-install-recommends 7zip >/dev/null 2>&1 || true

# 10) Battery & charging status service (best-effort; needs internet).
if ! command -v upower >/dev/null 2>&1; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends upower >/dev/null 2>&1 &
fi

# 11) Face engine for "who's in this photo" and face unlock (best-effort, needs internet; the
#     brain installs it on first use otherwise). Models download on first use, checked by fingerprint.
if [ -x /opt/blank-os/venv/bin/pip ] && ! /opt/blank-os/venv/bin/python -c "import cv2" 2>/dev/null; then
  /opt/blank-os/venv/bin/pip install --no-cache-dir opencv-python-headless >/dev/null 2>&1 &
fi

# 12) wlrctl: lets Blank list open windows and bring minimised ones back (app icons on the home screen).
if ! command -v wlrctl >/dev/null 2>&1; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends wlrctl >/dev/null 2>&1 &
fi

# 13) Screenshots (PrtSc) and screen recording (Win+Shift+R): scripts, keys, and the two tools.
for t in blank-shot blank-record blank-osd blank-tasks; do
  [ -f "$HERE/system/$t" ] && install -m 755 "$HERE/system/$t" /opt/blank-os/bin/$t
done
if [ -f "$HERE/system/labwc/rc.xml" ]; then
  install -D -m 644 -o blank -g blank "$HERE/system/labwc/rc.xml" /home/blank/.config/labwc/rc.xml 2>/dev/null \
    || cp -f "$HERE/system/labwc/rc.xml" /home/blank/.config/labwc/rc.xml
  pkill -HUP -x labwc 2>/dev/null || true      # re-read the window rules now (no restart needed)
fi
pkill -x wob 2>/dev/null || true               # next volume/brightness press shows the new thin bar

# 13b) Trackpad: the kernel's native Synaptics/ELAN drivers plus libinput (Debian's current stack) do the work.
#      On Dell's Synaptics pads, "intertouch" switches them to the modern multi-touch (RMI4) mode: real
#      two/three-finger gestures and smoother palm rejection. If the laptop can't do it the driver quietly
#      keeps the normal mode. Takes effect after the next restart. Settings live in labwc's rc.xml above.
if [ ! -f /etc/modprobe.d/blank-touchpad.conf ]; then
  echo "options psmouse synaptics_intertouch=1" > /etc/modprobe.d/blank-touchpad.conf
fi
# 13c) The best graphics/sound drivers for this laptop (Vulkan, video decoding, Bluetooth audio, thermal control), once, quietly.
if [ ! -f /opt/blank-os/state/.best-drivers ]; then
  ( export DEBIAN_FRONTEND=noninteractive
    grep -q non-free-firmware /etc/apt/sources.list 2>/dev/null || sed -i 's/^\(deb .* main\)\( contrib\)\?\( non-free\)\?$/\1 contrib non-free non-free-firmware/' /etc/apt/sources.list
    apt-get -o DPkg::Lock::Timeout=600 update -qq >/dev/null 2>&1
    apt-get -o DPkg::Lock::Timeout=900 install -y -qq --no-install-recommends mesa-vulkan-drivers mesa-va-drivers i965-va-driver vainfo vulkan-tools mesa-utils firmware-amd-graphics intel-microcode thermald wireplumber pipewire-pulse pipewire-alsa libspa-0.2-bluetooth alsa-ucm-conf alsa-utils >/dev/null 2>&1 \
      && { systemctl enable --now thermald >/dev/null 2>&1; mkdir -p /opt/blank-os/state; touch /opt/blank-os/state/.best-drivers; } ) &
fi
command -v wlsunset >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends wlsunset >/dev/null 2>&1 &
command -v wg >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends wireguard-tools >/dev/null 2>&1 &
command -v setfacl >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends acl >/dev/null 2>&1 &
command -v libinput >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends libinput-tools >/dev/null 2>&1 &
mkdir -p /home/blank/Captures/Screenshots /home/blank/Captures/Recordings
# move any earlier screenshots / recordings into the new Captures folder
for pair in "Pictures/Screenshots:Screenshots" "Videos/Recordings:Recordings"; do
  old="/home/blank/${pair%%:*}"; new="/home/blank/Captures/${pair##*:}"
  if [ -d "$old" ]; then mv -n "$old"/* "$new"/ 2>/dev/null; rmdir "$old" 2>/dev/null; fi
done
chown -R blank:blank /home/blank/Captures 2>/dev/null
[ -f "$HERE/system/wob.ini" ] && install -m 644 "$HERE/system/wob.ini" /opt/blank-os/wob.ini
[ -f "$HERE/system/wob-basic.ini" ] && install -m 644 "$HERE/system/wob-basic.ini" /opt/blank-os/wob-basic.ini
if ! command -v grim >/dev/null 2>&1 || ! command -v wf-recorder >/dev/null 2>&1 || ! command -v wob >/dev/null 2>&1; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends grim wf-recorder wob >/dev/null 2>&1 &
fi
# Inter: the typeface Blank's screen is designed around (falls back to the system font until it is installed)
if ! fc-list 2>/dev/null | grep -qi "Inter"; then
  (DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y --no-install-recommends fonts-inter >/dev/null 2>&1; fc-cache -f >/dev/null 2>&1) &
fi


# Offline encyclopedia server (Wikipedia .zim in ~/Encyclopedia, served only to this laptop)
cat > /etc/systemd/system/blank-kiwix.service <<'KIWIX'
[Unit]
Description=Blank OS offline encyclopedia (kiwix-serve, this laptop only)
After=network.target

[Service]
User=blank
Nice=10
IOSchedulingClass=best-effort
IOSchedulingPriority=5
CPUQuota=150%
MemoryHigh=3G
MemoryMax=5G
ExecStart=/bin/sh -c 'Z=$(ls /home/blank/Encyclopedia/wikipedia_*.zim 2>/dev/null | sort | tail -1); [ -n "$Z" ] && command -v kiwix-serve >/dev/null || exec sleep infinity; exec kiwix-serve --address=127.0.0.1 --port=8095 --threads=2 "$Z"'
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
KIWIX
mkdir -p /home/blank/Encyclopedia && chown blank:blank /home/blank/Encyclopedia
systemctl daemon-reload; systemctl enable blank-kiwix >/dev/null 2>&1; systemctl restart blank-kiwix >/dev/null 2>&1 || true

# Bluetooth as a music player: cars and speakers see Blank as a media source (A2DP), not a phone.
# Turning off the hands-free "audio gateway" roles stops head units (e.g. the Atlas) treating it as a phone.
mkdir -p /etc/wireplumber/wireplumber.conf.d
cat > /etc/wireplumber/wireplumber.conf.d/51-blank-bluetooth.conf <<'WPCONF'
# Blank OS: Bluetooth audio = music only (no phone/hands-free roles)
monitor.bluez.properties = {
  bluez5.roles = [ a2dp_sink a2dp_source bap_sink bap_source ]
  bluez5.hfphsp-backend = "none"
  bluez5.enable-msbc = false
}
WPCONF
if [ -f /etc/bluetooth/main.conf ] && ! grep -q '^Class = 0x20041C' /etc/bluetooth/main.conf; then
  sed -i '/^Class = /d' /etc/bluetooth/main.conf
  sed -i '0,/^\[General\]/s//[General]\nClass = 0x20041C/' /etc/bluetooth/main.conf   # audio/video device, "portable audio"
  systemctl restart bluetooth 2>/dev/null || true
fi
BUID=$(id -u blank 2>/dev/null || echo 1000)
runuser -u blank -- env XDG_RUNTIME_DIR=/run/user/$BUID systemctl --user restart wireplumber 2>/dev/null || true

cat > /usr/local/sbin/blank-timesync <<'TSYNC'
#!/bin/sh
# Set the clock from the internet right away (HTTPS "Date" header — works even where NTP is blocked),
# then save it to the hardware clock in UTC. Runs at every start and on "fix the time".
for u in https://www.google.com https://cloudflare.com https://www.microsoft.com; do
  D=$(curl -sI --max-time 8 "$u" 2>/dev/null | tr -d '\r' | grep -i '^date:' | cut -d' ' -f2-)
  if [ -n "$D" ]; then date -u -s "$D" >/dev/null 2>&1 && hwclock --systohc --utc >/dev/null 2>&1; echo "synced from $u: $(date)"; exit 0; fi
done
echo "no internet time source reachable"; exit 1
TSYNC
chmod 755 /usr/local/sbin/blank-timesync

# ---- Clock: Toronto (Eastern) time with automatic daylight saving, unless the owner picked another zone.
TZWANT=$(cat /opt/blank-os/state/timezone 2>/dev/null || echo America/Toronto)
TZNOW=$(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null)
if [ "$TZNOW" != "$TZWANT" ]; then
  timedatectl set-timezone "$TZWANT" 2>/dev/null || { ln -sf "/usr/share/zoneinfo/$TZWANT" /etc/localtime && echo "$TZWANT" > /etc/timezone; }
fi
timedatectl set-ntp true 2>/dev/null || true          # keep the clock right from the internet
# The laptop's hardware clock was kept in local time (as Windows does); Linux reads it as UTC, so the
# clock was hours off. Set the time from the internet now, store it in UTC, and keep it synced.
( dpkg -s systemd-timesyncd >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y -q systemd-timesyncd >/dev/null 2>&1
  timedatectl set-local-rtc 0 2>/dev/null
  /usr/local/sbin/blank-timesync
  timedatectl set-ntp true 2>/dev/null ) &


# ---- Look & feel for everything outside the Blank screen (windows, Files, browser, dialogs) ----
mkdir -p /usr/share/themes/Blank/labwc /usr/share/themes/Blank/openbox-3
cp -f "$HERE/system/theme/themerc" /usr/share/themes/Blank/labwc/themerc
cp -f "$HERE/system/theme/themerc" /usr/share/themes/Blank/openbox-3/themerc
# icons for Files and dialogs (Papirus, dark) — in the background, only if missing
( dpkg -s papirus-icon-theme >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y -q papirus-icon-theme >/dev/null 2>&1 ) &
BH=/home/blank
mkdir -p $BH/.config/gtk-3.0 $BH/.config/gtk-4.0 $BH/.config/pcmanfm/default $BH/.config/libfm
cat > $BH/.config/gtk-3.0/settings.ini <<'GTK'
[Settings]
gtk-theme-name=Adwaita-dark
gtk-application-prefer-dark-theme=1
gtk-icon-theme-name=Papirus-Dark
gtk-font-name=Inter 11
gtk-cursor-theme-size=24
gtk-enable-animations=1
gtk-decoration-layout=:minimize,maximize,close
GTK
cp -f $BH/.config/gtk-3.0/settings.ini $BH/.config/gtk-4.0/settings.ini
cp -f "$HERE/system/theme/gtk.css" $BH/.config/gtk-3.0/gtk.css
# Terminal (foot) and video player (mpv): the same calm dark look for every account
mkdir -p /etc/xdg/foot /etc/mpv/script-opts
cp -f "$HERE/system/theme/foot.ini" /etc/xdg/foot/foot.ini
cp -f "$HERE/system/theme/mpv.conf" /etc/mpv/mpv.conf
cp -f "$HERE/system/theme/mpv-osc.conf" /etc/mpv/script-opts/osc.conf
( dpkg -s fonts-jetbrains-mono >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y -q fonts-jetbrains-mono >/dev/null 2>&1 ) &
# Files (pcmanfm): big icons, places in the side pane, folders first, tidy toolbar
cat > $BH/.config/pcmanfm/default/pcmanfm.conf <<'PCM'
[config]
bm_open_method=0

[volume]
mount_on_startup=0
mount_removable=0
autorun=0

[ui]
always_show_tabs=0
max_tab_chars=32
win_width=1100
win_height=720
splitter_pos=190
media_in_new_tab=0
desktop_folder_new_win=0
change_tab_on_drop=1
close_on_unmount=1
focus_previous=0
side_pane_mode=places
view_mode=icon
show_hidden=0
sort=name;ascending;
toolbar=newtab;navigation;home;
show_statusbar=1
pathbar_mode_buttons=1
PCM
cat > $BH/.config/libfm/libfm.conf <<'LFM'
[config]
single_click=0
use_trash=1
confirm_del=1
confirm_trash=0
show_thumbnail=1
thumbnail_local=1
thumbnail_max=4096
quick_exec=0

[ui]
big_icon_size=64
small_icon_size=20
pane_icon_size=20
thumbnail_size=128
show_thumbnail=1
shadow_hidden=1

[places]
places_home=1
places_desktop=1
places_root=0
places_computer=0
places_trash=1
places_applications=0
places_network=0
places_unmounted=1
LFM
chown -R blank:blank $BH/.config/gtk-3.0 $BH/.config/gtk-4.0 $BH/.config/pcmanfm $BH/.config/libfm
# GTK4/libadwaita apps follow the system dark preference
runuser -u blank -- env XDG_RUNTIME_DIR=/run/user/$(id -u blank 2>/dev/null || echo 1000) dbus-run-session gsettings set org.gnome.desktop.interface color-scheme prefer-dark >/dev/null 2>&1 || true
runuser -u blank -- env XDG_RUNTIME_DIR=/run/user/$(id -u blank 2>/dev/null || echo 1000) dbus-run-session gsettings set org.gnome.desktop.interface icon-theme Papirus-Dark >/dev/null 2>&1 || true

# Heritage Hill is no longer part of Blank (removed at the owner's request): delete it, and keep it deleted.
rm -rf /opt/blank-os/ui/apps/heritagehill
grep -qx heritagehill /opt/blank-os/state/removed_apps.txt 2>/dev/null || echo heritagehill >> /opt/blank-os/state/removed_apps.txt

# Browser downloads: save straight to Downloads (the "where to save?" window can't open here, so downloads were cancelled)
if [ -f /etc/chromium/policies/managed/blank.json ]; then
  python3 - <<'PYP' || true
import json
p = "/etc/chromium/policies/managed/blank.json"
d = json.load(open(p))
d["PromptForDownloadLocation"] = False
d["DownloadDirectory"] = "${home}/Downloads"
json.dump(d, open(p, "w"), indent=2)
PYP
fi
for h in /home/*; do [ -d "$h" ] && [ ! -d "$h/Downloads" ] && install -d -o "$(stat -c %U "$h")" -g "$(stat -c %G "$h")" "$h/Downloads"; done 2>/dev/null || true

# No more freezes (0.25.12):
#  - save to the USB stick little and often (64 MB) instead of letting 1.6 GB pile up and then stalling everything
#  - earlyoom: when memory is about to run out, end the biggest runaway job (a build, the AI engine) instead of freezing
cat > /etc/sysctl.d/99-blank-nofreeze.conf <<'SYS'
vm.dirty_bytes=67108864
vm.dirty_background_bytes=16777216
vm.swappiness=60
SYS
sed -i 's/^vm\.dirty_ratio=.*//; s/^vm\.dirty_background_ratio=.*//' /etc/sysctl.d/*.conf 2>/dev/null || true
sysctl -q -p /etc/sysctl.d/99-blank-nofreeze.conf 2>/dev/null || true
if ! command -v earlyoom >/dev/null 2>&1; then
  apt-get -o DPkg::Lock::Timeout=300 install -y -qq --no-install-recommends earlyoom >/dev/null 2>&1 || true
fi
if command -v earlyoom >/dev/null 2>&1; then
  cat > /etc/default/earlyoom <<'EOOM'
# Blank: act at 6% free memory and 10% free swap; protect the screen, the brain and sound; end builds / the AI engine first
EARLYOOM_ARGS="-m 6 -s 10 -r 0 -n --avoid (^|/)(labwc|Xwayland|python3|blank-brain|pipewire|wireplumber|systemd|NetworkManager)$ --prefer (^|/)(cc1plus|cc1|ld|make|cmake|ninja|sd-cli|sd|ollama|ollama_llama_server)$"
EOOM
  systemctl enable earlyoom >/dev/null 2>&1; systemctl restart earlyoom >/dev/null 2>&1 || true
fi

# Website uploads (0.25.16): the browser asks a "desktop portal" for its file chooser; the wlr portal has none, so "Upload"
# did nothing. Add the GTK portal (file chooser) and say which portal does what.
if ! dpkg -s xdg-desktop-portal-gtk >/dev/null 2>&1; then
  apt-get -o DPkg::Lock::Timeout=300 install -y -qq --no-install-recommends xdg-desktop-portal-gtk >/dev/null 2>&1 || true
fi
mkdir -p /etc/xdg/xdg-desktop-portal
for f in portals.conf labwc-portals.conf wlroots-portals.conf; do
  cat > /etc/xdg/xdg-desktop-portal/$f <<'PORT'
[preferred]
default=gtk
org.freedesktop.impl.portal.FileChooser=gtk
org.freedesktop.impl.portal.ScreenCast=wlr
org.freedesktop.impl.portal.Screenshot=wlr
PORT
done
# restart the portals in the running session so it works without logging out
for u in $(loginctl list-users --no-legend 2>/dev/null | awk '{print $2}'); do
  systemctl --user -M "$u@" restart xdg-desktop-portal xdg-desktop-portal-gtk >/dev/null 2>&1 || true
done

# Refresh mode: keep a copy of this package (the updater after 0.19.0 does this itself as well).
if [ -f "$HERE/VERSION" ]; then
  mkdir -p /opt/blank-os/pristine
  ( cd "$HERE/.." && python3 -m zipfile -c /opt/blank-os/pristine/blank-update.zip "$(basename "$HERE")" ) >/dev/null 2>&1 || true
fi

# Pick up the new root helper (kids' real accounts). Gently, after this script finishes.
( sleep 5; systemctl restart blank-helper >/dev/null 2>&1 ) &
exit 0
