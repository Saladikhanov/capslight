#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=Capslight.app/Contents
rm -rf Capslight.app
mkdir -p $app/MacOS $app/Helpers
target=arm64-apple-macosx14.0
clang -O2 -Wall -target $target -c led.c -o led.o
common=(-O -target $target -import-objc-header led.h -framework IOKit -framework CoreFoundation led.o Shared.swift JSON.swift ClaudeCode.swift)
swiftc "${common[@]}" main.swift -o $app/Helpers/capslight &
cli=$!
swiftc "${common[@]}" -parse-as-library App.swift ConnectionAlert.swift Panel.swift Island.swift Mascot.swift -o $app/MacOS/CapslightMenu
wait $cli
rm led.o
mkdir -p $app/Resources
cp Info.plist $app/
cp AppIcon.icns $app/Resources/
codesign --force --sign - $app/Helpers/capslight
codesign --force --sign - Capslight.app
