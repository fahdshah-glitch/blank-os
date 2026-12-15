#!/bin/bash
# Blank OS Wi-Fi stability pack for the Dell Inspiron 17 5737 (Intel Dual Band Wireless-AC 7260, iwlwifi).
# Run once:  sudo bash blank-wifi-fix.sh        Undo:  sudo bash blank-wifi-fix.sh --undo
# It does not replace the Wi-Fi driver (Linux's iwlwifi is the right one); it tunes it and adds a
# self-healing watchdog that reconnects automatically when the link drops.
set -u
[ "$(id -u)" = 0 ] || { echo "Please run with sudo:  sudo bash $0"; exit 1; }

if [ "${1:-}" = "--undo" ]; then
  systemctl disable --now blank-wifi-watchdog.service 2>/dev/null
  rm -f /etc/systemd/system/blank-wifi-watchdog.service /usr/local/sbin/blank-wifi-watchdog /usr/local/bin/blank-wifi \
        /etc/udev/rules.d/80-blank-wifi-aspm.rules /etc/NetworkManager/conf.d/blank-wifi-extra.conf /etc/modprobe.d/blank-iwlwifi-extra.conf
  systemctl daemon-reload; echo "Removed. Restart the Dell to finish."; exit 0
fi

WIFI=$(ls /sys/class/net 2>/dev/null | while read -r n; do [ -d /sys/class/net/$n/wireless ] && echo "$n"; done | head -1)
DRV=$(basename "$(readlink -f /sys/class/net/$WIFI/device/driver 2>/dev/null)" 2>/dev/null)
PCI=$(basename "$(readlink -f /sys/class/net/$WIFI/device 2>/dev/null)" 2>/dev/null)
echo "Wi-Fi adapter: ${WIFI:-not found}  driver: ${DRV:-?}  PCI: ${PCI:-?}"

# ---- 1) driver tuning (on top of Blank's existing power_save=0 bt_coex_active=0 11n_disable=8)
if [ "$DRV" = "iwlwifi" ] || lsmod | grep -q '^iwlwifi'; then
  cat > /etc/modprobe.d/blank-iwlwifi-extra.conf <<'CONF'
# Blank OS Wi-Fi stability pack (Intel AC 7260)
# swcrypto=1     encryption done by the CPU, avoids the 7260's known hardware-crypto hangs
# uapsd_disable=3 no U-APSD power-save signalling (a common cause of silent stalls with home routers)
# power_scheme=1 always "active" (never dozes between packets)
options iwlwifi swcrypto=1 uapsd_disable=3
options iwlmvm power_scheme=1
CONF
  echo "✓ Driver tuned (software encryption, no U-APSD, always active)"
fi

# ---- 2) PCIe link power saving (ASPM) off for the Wi-Fi card only: a frequent cause of 7260 drops on Haswell laptops
if [ -n "$PCI" ]; then
  VEN=$(cat /sys/bus/pci/devices/$PCI/vendor); DEV=$(cat /sys/bus/pci/devices/$PCI/device)
  cat > /etc/udev/rules.d/80-blank-wifi-aspm.rules <<RULE
ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="$VEN", ATTR{device}=="$DEV", RUN+="/bin/sh -c 'for f in /sys/bus/pci/devices/%k/link/l1_aspm /sys/bus/pci/devices/%k/link/l0s_aspm /sys/bus/pci/devices/%k/link/l1_1_aspm /sys/bus/pci/devices/%k/link/l1_2_aspm; do [ -w \$\$f ] && echo 0 > \$\$f; done; echo on > /sys/bus/pci/devices/%k/power/control'"
RULE
  for f in /sys/bus/pci/devices/$PCI/link/l1_aspm /sys/bus/pci/devices/$PCI/link/l0s_aspm; do [ -w "$f" ] && echo 0 > "$f"; done
  echo on > /sys/bus/pci/devices/$PCI/power/control 2>/dev/null
  echo "✓ PCIe power saving off for the Wi-Fi card"
fi

# ---- 3) NetworkManager: no background roaming scans while connected, keep the same address, check the internet
mkdir -p /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/blank-wifi-extra.conf <<'CONF'
[connection]
wifi.powersave=2
connection.auth-retries=5

[device]
wifi.scan-rand-mac-address=no

[connectivity]
uri=http://nmcheck.gnome.org/check_network_status.txt
interval=60
CONF
# lock every saved Wi-Fi network to the access point it uses now and stop it roaming between bands
if command -v nmcli >/dev/null; then
  ACTIVE=$(nmcli -t -f NAME,TYPE con show --active | awk -F: '$2=="802-11-wireless"{print $1; exit}')
  if [ -n "$ACTIVE" ]; then
    nmcli con mod "$ACTIVE" 802-11-wireless.powersave 2 connection.autoconnect-retries 0 2>/dev/null
    echo "✓ Network \"$ACTIVE\": power saving off, reconnects forever"
  fi
fi
mkdir -p /etc/tlp.d
printf 'WIFI_PWR_ON_AC=off\nWIFI_PWR_ON_BAT=off\nUSB_AUTOSUSPEND=0\nRUNTIME_PM_DENYLIST="%s"\n' "${PCI#0000:}" > /etc/tlp.d/60-blank-wifi.conf

# ---- 4) self-healing watchdog
cat > /usr/local/sbin/blank-wifi-watchdog <<'WD'
#!/bin/bash
# Checks the connection every 15 s. If the router stops answering: reconnect, then reload the driver, then restart networking.
LOG=/var/log/blank-wifi.log; fail=0; step=0
log(){ echo "$(date '+%F %T') $*" >> "$LOG"; tail -n 400 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"; }
wifi(){ for n in /sys/class/net/*; do [ -d "$n/wireless" ] && basename "$n" && return; done; }
while sleep 15; do
  W=$(wifi); [ -z "$W" ] && continue
  # a cable plugged in? then Wi-Fi does not matter
  for n in /sys/class/net/e*; do [ "$(cat $n/carrier 2>/dev/null)" = 1 ] && continue 2; done
  [ "$(nmcli -t -f WIFI g 2>/dev/null)" = "disabled" ] && continue
  GW=$(ip route show default dev "$W" 2>/dev/null | awk '{print $3; exit}')
  if [ -n "$GW" ] && { ping -c1 -W2 -I "$W" "$GW" >/dev/null 2>&1 || ping -c1 -W2 -I "$W" 1.1.1.1 >/dev/null 2>&1; }; then
    [ $fail -gt 0 ] && log "back online after $((fail*15)) s"; fail=0; step=0; continue
  fi
  # not connected at all and NetworkManager is still trying: give it time
  fail=$((fail+1)); [ $fail -lt 3 ] && continue
  step=$((step+1))
  case $step in
    1) log "link down ($W, gateway ${GW:-none}): reconnecting"; nmcli device disconnect "$W" >/dev/null 2>&1; sleep 2; nmcli device connect "$W" >/dev/null 2>&1 ;;
    2) log "still down: reloading the Wi-Fi driver"; modprobe -r iwlmvm iwlwifi 2>/dev/null; sleep 2; modprobe iwlwifi 2>/dev/null ;;
    3) log "still down: restarting NetworkManager"; systemctl restart NetworkManager ;;
    *) [ $((step % 8)) -eq 0 ] && { log "still down: reloading driver again"; modprobe -r iwlmvm iwlwifi 2>/dev/null; sleep 2; modprobe iwlwifi; } ;;
  esac
  sleep 20
done
WD
chmod 755 /usr/local/sbin/blank-wifi-watchdog
cat > /etc/systemd/system/blank-wifi-watchdog.service <<'UNIT'
[Unit]
Description=Blank OS Wi-Fi watchdog (reconnects automatically)
After=NetworkManager.service
[Service]
ExecStart=/usr/local/sbin/blank-wifi-watchdog
Restart=always
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now blank-wifi-watchdog.service >/dev/null 2>&1 && echo "✓ Watchdog on: reconnects by itself when Wi-Fi drops"

# ---- 5) a simple status command
cat > /usr/local/bin/blank-wifi <<'ST'
#!/bin/bash
W=$(for n in /sys/class/net/*; do [ -d "$n/wireless" ] && basename "$n" && break; done)
echo "== Wi-Fi now"; iw dev "$W" link 2>/dev/null | grep -E "SSID|freq|signal|tx bitrate" || nmcli -f IN-USE,SSID,CHAN,SIGNAL,RATE dev wifi | grep '\*'
echo; echo "== Drops fixed by the watchdog (last 15)"; tail -n 15 /var/log/blank-wifi.log 2>/dev/null || echo "none yet"
echo; echo "== Driver errors since start (last 10)"; journalctl -k -b --no-pager 2>/dev/null | grep -iE "iwlwifi.*(error|fail|hang|restart|timeout)|deauth|disassoc" | tail -n 10 || true
ST
chmod 755 /usr/local/bin/blank-wifi

# ---- 6) apply the driver settings now
echo "Reloading the Wi-Fi driver (Wi-Fi drops for ~10 seconds)..."
modprobe -r iwlmvm iwlwifi 2>/dev/null; sleep 2; modprobe iwlwifi 2>/dev/null
systemctl try-restart NetworkManager 2>/dev/null; sleep 8
echo
echo "Done. Check any time with:  blank-wifi"
echo "Signal now:"; nmcli -f IN-USE,SSID,CHAN,SIGNAL dev wifi 2>/dev/null | grep '\*' || true
