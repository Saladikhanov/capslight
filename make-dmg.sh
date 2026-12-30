#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
ditto Capslight.app "$folder/Capslight.app"
cp first-start.txt "$folder/How to install.txt"
ln -s /Applications "$folder/Applications"
hdiutil create -volname Capslight -srcfolder "$folder" -format UDZO -ov "Capslight-$version.dmg"
