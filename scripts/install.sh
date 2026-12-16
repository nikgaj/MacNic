#!/bin/zsh
# Build MacNic, install it to ~/Applications and relaunch it.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate --quiet
xcodebuild -project MacNic.xcodeproj -scheme MacNic -configuration Release \
  -derivedDataPath build/DerivedData build -quiet

pkill -x MacNic 2>/dev/null && sleep 1 || true
rm -rf ~/Applications/MacNic.app
# The app was called MacPilot before. Remove that copy, but not another company's app of the same name.
old=~/Applications/MacPilot.app
if [[ "$(defaults read "$old/Contents/Info" CFBundleIdentifier 2>/dev/null)" == com.macpilot.app ]]; then
  pkill -f "$old/Contents/MacOS/MacPilot" && sleep 1 || true
  rm -rf "$old"
fi
mkdir -p ~/Applications
cp -R build/DerivedData/Build/Products/Release/MacNic.app ~/Applications/
open ~/Applications/MacNic.app
echo "Installed and launched ~/Applications/MacNic.app"
