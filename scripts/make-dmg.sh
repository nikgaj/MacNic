#!/bin/zsh
# Build MacPilot (Release) and package it as build/MacPilot.dmg with an Applications shortcut.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate --quiet
xcodebuild -project MacPilot.xcodeproj -scheme MacPilot -configuration Release \
  -derivedDataPath build/DerivedData build -quiet

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
ditto build/DerivedData/Build/Products/Release/MacPilot.app "$staging/MacPilot.app"
ln -s /Applications "$staging/Applications"

hdiutil create -volname MacPilot -srcfolder "$staging" -fs HFS+ -format UDZO -ov build/MacPilot.dmg -quiet
echo "Created $PWD/build/MacPilot.dmg"
