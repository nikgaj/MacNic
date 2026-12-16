#!/bin/zsh
# Build MacNic (Release) and package it as build/MacNic.dmg with an Applications shortcut.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate --quiet
xcodebuild -project MacNic.xcodeproj -scheme MacNic -configuration Release \
  -derivedDataPath build/DerivedData build -quiet

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
ditto build/DerivedData/Build/Products/Release/MacNic.app "$staging/MacNic.app"
ln -s /Applications "$staging/Applications"

hdiutil create -volname MacNic -srcfolder "$staging" -fs HFS+ -format UDZO -ov build/MacNic.dmg -quiet
echo "Created $PWD/build/MacNic.dmg"
