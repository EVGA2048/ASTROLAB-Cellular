#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
USB_PREFIX="$(brew --prefix libusb)"
APP="$PWD/build/ASTROLAB Cellular.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset
cp Config/Info.plist "$APP/Contents/Info.plist"
clang -O2 -Wall -I"$USB_PREFIX/include/libusb-1.0" Sources/wwan.c \
 "$USB_PREFIX/lib/libusb-1.0.a" -framework IOKit -framework CoreFoundation -framework Security \
 -o "$APP/Contents/Resources/wwanctl"
swift Assets/GenerateIcon.swift "$PWD/build/icon.iconset"
iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
swiftc -parse-as-library -O Sources/*.swift -o "$APP/Contents/MacOS/WWAN"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
printf 'Built: %s\n' "$APP"
