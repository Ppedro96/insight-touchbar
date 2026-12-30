#!/bin/zsh
# Builda, instala em /Applications e registra o LaunchAgent (abre no login, reabre se cair).
# Não toca no Insight Notch nem no hook do Claude Code.
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
label="marketing.insight360.touchbar"
dest="/Applications/Insight Touch Bar.app"
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"

"$root/build.sh"

launchctl bootout "$domain/$label" 2>/dev/null || true
pkill -x InsightTouchBar 2>/dev/null || true
sleep 1

if [[ -d "$dest" ]]; then
  # Em zip: várias cópias .app com o mesmo nome confundem a lista de Acessibilidade do macOS.
  mkdir -p "$root/backups"
  ditto -c -k --keepParent "$dest" "$root/backups/Insight Touch Bar-$(date +%Y%m%d-%H%M%S).zip"
  rm -rf "$dest"
fi
mv "$root/build/Insight Touch Bar.app" "$dest"

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>$dest/Contents/MacOS/InsightTouchBar</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/InsightTouchBar.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/InsightTouchBar.log</string>
</dict>
</plist>
EOF

launchctl bootstrap "$domain" "$plist"
sleep 2
if pgrep -x InsightTouchBar >/dev/null; then
  echo "Insight Touch Bar rodando (log: ~/Library/Logs/InsightTouchBar.log)"
else
  echo "Falhou ao iniciar — veja ~/Library/Logs/InsightTouchBar.log" >&2
  exit 1
fi
