#!/bin/zsh
# Compila o Insight Touch Bar em build/Insight Touch Bar.app
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
app="$root/build/Insight Touch Bar.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  -framework AppKit -lsqlite3 "$root"/Sources/*.swift \
  -o "$app/Contents/MacOS/InsightTouchBar"
cp "$root/Info.plist" "$app/Contents/Info.plist"
# Assinar sempre com o mesmo certificado mantém a permissão de Acessibilidade entre builds.
# Outro certificado: SIGN_IDENTITY="nome" ./build.sh. Sem nenhum, assina ad-hoc.
identity="${SIGN_IDENTITY:-Insight Notch Local Signing}"
if security find-identity -v -p codesigning | grep -q "$identity"; then
  codesign --force --sign "$identity" "$app"
else
  codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
echo "build ok: $app"
