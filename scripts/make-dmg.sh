#!/bin/bash
# Puts an app and a shortcut to Applications in a disk image.
# usage: make-dmg.sh APP DMG
set -euo pipefail
folder=$(mktemp -d)
ditto "$1" "$folder/Silver.app"
ln -s /Applications "$folder/Applications"
hdiutil create -quiet -ov -volname Silver -srcfolder "$folder" -fs HFS+ -format UDZO "$2"
rm -rf "$folder"
