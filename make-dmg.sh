#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
ditto Capslight.app "$folder/Capslight.app"
cp first-start.txt "$folder/How to install.txt"
cp LICENSE "$folder/Licence.txt"
ln -s /Applications "$folder/Applications"
hdiutil create -volname Capslight -srcfolder "$folder" -format UDZO -ov Capslight.dmg
