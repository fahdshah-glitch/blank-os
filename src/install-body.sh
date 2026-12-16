set -e
DEST="$HOME/.local/share/storm/app"
echo "Installing Storm apps (TickStorm, PolyStorm, ForexStorm) for $(whoami)..."
command -v python3 >/dev/null || { echo "Python 3 is missing."; exit 1; }
command -v chromium >/dev/null || command -v chromium-browser >/dev/null || command -v google-chrome-stable >/dev/null || { echo "Chromium is missing. On Blank OS it should already be there."; exit 1; }
mkdir -p "$DEST" "$HOME/.local/bin" "$HOME/.local/share/applications" "$HOME/.local/share/icons" "$HOME/.config/systemd/user"
cp -r "$PAYLOAD"/storm.py "$PAYLOAD"/apps "$DEST"/
cp "$PAYLOAD"/icon.svg "$HOME/.local/share/icons/storm.svg"
chmod +x "$DEST/storm.py"
cat > "$HOME/.local/bin/storm" <<EOS
#!/bin/sh
exec python3 "$DEST/storm.py" "\$@"
EOS
chmod +x "$HOME/.local/bin/storm"
for rc in "$HOME/.bashrc" "$HOME/.profile"; do
  grep -q 'storm: local bin' "$rc" 2>/dev/null || printf '\n# storm: local bin\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$rc"
done
for a in tickstorm:TickStorm:"Crypto HFT paper-trading bot" polystorm:PolyStorm:"Polymarket paper bot and 5-minute Bitcoin lab" forexstorm:ForexStorm:"Forex paper-trading bot on OANDA prices" fivestorm:FiveStorm:"5-minute Bitcoin lab (paper)" forecaststorm:ForecastStorm:"Forecast contracts paper lab and backtest"; do
  k=${a%%:*}; rest=${a#*:}; n=${rest%%:*}; d=${rest#*:}
  cat > "$HOME/.local/share/applications/storm-$k.desktop" <<EOD
[Desktop Entry]
Type=Application
Name=$n
Comment=$d
Exec=$HOME/.local/bin/storm open $k
Icon=$HOME/.local/share/icons/storm.svg
Terminal=false
Categories=Finance;Office;
StartupWMClass=Storm-$k
EOD
done
cat > "$HOME/.config/systemd/user/storm.service" <<EOD
[Unit]
Description=Storm apps server (keeps paper-trading engines running in the background)
After=network-online.target

[Service]
ExecStart=/usr/bin/python3 $DEST/storm.py serve
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
EOD
if systemctl --user daemon-reload 2>/dev/null && systemctl --user enable --now storm.service 2>/dev/null; then
  echo "Background server: on (starts by itself after a restart)."
  loginctl enable-linger "$(whoami)" 2>/dev/null || sudo -n loginctl enable-linger "$(whoami)" 2>/dev/null || true
else
  nohup python3 "$DEST/storm.py" serve >/dev/null 2>&1 &
  echo "Background server: started (it also starts whenever you open an app)."
fi
echo
echo "Done. Open them from your app list (TickStorm, PolyStorm, ForexStorm),"
echo "or type:  storm open tickstorm   (or polystorm / forexstorm / fivestorm / forecaststorm)"
echo "(In this same window, type the full path once:  $HOME/.local/bin/storm open polystorm )"
