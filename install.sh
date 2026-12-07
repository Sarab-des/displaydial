#!/bin/bash
# Installs DisplayDial into ~/Applications and starts it at every login.
set -euo pipefail
cd "$(dirname "$0")"
[ "$(uname -m)" = "arm64" ] || { echo "DisplayDial needs an Apple Silicon Mac (m1ddc only works there)."; exit 1; }
command -v brew >/dev/null || { echo "Install Homebrew first: https://brew.sh"; exit 1; }
command -v m1ddc >/dev/null || brew install m1ddc
command -v swiftc >/dev/null || { echo "Install Xcode command line tools first: xcode-select --install"; exit 1; }
./build.sh
LABEL=io.github.sarab-des.displaydial
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
rm -rf "$HOME/Applications/DisplayDial.app" && cp -R build/DisplayDial.app "$HOME/Applications/"
cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>$HOME/Applications/DisplayDial.app/Contents/MacOS/DisplayDial</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ProcessType</key><string>Interactive</string>
</dict></plist>
PLIST
launchctl bootstrap "gui/$(id -u)" "$AGENT"
# Put the menu-bar icon at the right end, next to Control Center (Cmd-drag to move it).
defaults write io.github.sarab-des.displaydial "NSStatusItem Preferred Position Item-0" -float 30
echo "DisplayDial is running. Look for the sun icon in your menu bar (it shows while an external monitor is connected)."
