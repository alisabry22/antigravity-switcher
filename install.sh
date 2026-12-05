#!/bin/bash
# Builds "Antigravity Switcher.app" into ~/Applications, starts it at login
# and links the CLI into ~/.local/bin.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$HOME/Applications/Antigravity Switcher.app"
LOGIN_AGENT="$HOME/Library/LaunchAgents/com.antigravity-switcher.app.plist"
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

echo "Building Antigravity Switcher.app…"
swiftc -O -o "$BUILD_DIR/AntigravitySwitcher" "$REPO_DIR/app/AntigravitySwitcher.swift"

pkill -f "Antigravity Switcher.app/Contents/MacOS/AntigravitySwitcher" 2>/dev/null || true
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BUILD_DIR/AntigravitySwitcher" "$APP_DIR/Contents/MacOS/AntigravitySwitcher"
cp "$REPO_DIR/antigravity-switcher" "$APP_DIR/Contents/Resources/antigravity-switcher"
chmod +x "$APP_DIR/Contents/Resources/antigravity-switcher"
cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Antigravity Switcher</string>
  <key>CFBundleDisplayName</key><string>Antigravity Switcher</string>
  <key>CFBundleIdentifier</key><string>com.antigravity-switcher.app</string>
  <key>CFBundleExecutable</key><string>AntigravitySwitcher</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP_DIR" >/dev/null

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
launchctl bootout "gui/$(id -u)" "$LOGIN_AGENT" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$LOGIN_AGENT"

echo "Done. Look for the atom icon in the menu bar."
