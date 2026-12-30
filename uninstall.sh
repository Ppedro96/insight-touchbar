#!/bin/zsh
# Para o app e tira do login. O app vai em zip pra backups/.
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
label="marketing.insight360.touchbar"
dest="/Applications/Insight Touch Bar.app"
plist="$HOME/Library/LaunchAgents/$label.plist"

launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
pkill -x InsightTouchBar 2>/dev/null || true
mkdir -p "$root/backups"
[[ ! -f "$plist" ]] || mv "$plist" "$root/backups/$label.plist.$(date +%Y%m%d-%H%M%S)"
if [[ -d "$dest" ]]; then
  ditto -c -k --keepParent "$dest" "$root/backups/Insight Touch Bar-removed-$(date +%Y%m%d-%H%M%S).zip"
  rm -rf "$dest"
fi
echo "Insight Touch Bar removido do login; app guardado em $root/backups"
