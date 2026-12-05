#!/bin/bash
# Builds "Antigravity Switcher.app" into ~/Applications, starts it at login
# and links the CLI into ~/.local/bin.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$HOME/Applications/Antigravity Switcher.app"
LOGIN_AGENT="$HOME/Library/LaunchAgents/com.antigravity-switcher.app.plist"

"$REPO_DIR/build-app.sh"

pkill -f "Antigravity Switcher.app/Contents/MacOS/AntigravitySwitcher" 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Antigravity Switcher.app"
ditto "$REPO_DIR/build/Antigravity Switcher.app" "$APP_DIR"

echo "Linking CLI to ~/.local/bin/antigravity-switcher…"
mkdir -p "$HOME/.local/bin"
ln -sf "$APP_DIR/Contents/Resources/antigravity-switcher" "$HOME/.local/bin/antigravity-switcher"

echo "Starting at login…"
mkdir -p "$(dirname "$LOGIN_AGENT")"
cat > "$LOGIN_AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.antigravity-switcher.app</string>
  <key>ProgramArguments</key>
  <array><string>/usr/bin/open</string><string>-a</string><string>$APP_DIR</string></array>
  <key>RunAtLoad</key><true/>
</dict>
</plist>
PLIST

open "$APP_DIR"
echo "Done. Look for the atom icon in the menu bar."
