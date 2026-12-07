#!/bin/bash
# Removes DisplayDial, its login item and its settings. Your monitor keeps its current brightness.
LABEL=io.github.sarab-des.displaydial
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x DisplayDial 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/DisplayDial.app"
defaults delete "$LABEL" 2>/dev/null || true
echo "DisplayDial removed."
