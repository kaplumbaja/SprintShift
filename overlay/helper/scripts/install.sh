#!/bin/bash
# Builds the app, copies it to ~/Applications and starts it.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
pkill -x SprintShiftOverlay 2>/dev/null && sleep 0.5 || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/SprintShift Overlay.app"
cp -R "build/SprintShift Overlay.app" "$HOME/Applications/"
open "$HOME/Applications/SprintShift Overlay.app"
echo "Installed and started: ~/Applications/SprintShift Overlay.app (bike icon in the menu bar)"
