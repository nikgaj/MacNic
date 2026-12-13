#!/bin/zsh
# Build MacPilot, install it to ~/Applications and relaunch it.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate --quiet
xcodebuild -project MacPilot.xcodeproj -scheme MacPilot -configuration Debug \
  -derivedDataPath build/DerivedData build -quiet

pkill -x MacPilot 2>/dev/null && sleep 1 || true
rm -rf ~/Applications/MacPilot.app
cp -R build/DerivedData/Build/Products/Debug/MacPilot.app ~/Applications/
open ~/Applications/MacPilot.app
echo "Installed and launched ~/Applications/MacPilot.app"
