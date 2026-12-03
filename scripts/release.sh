#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="$ROOT/build/release"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Config/Info.plist)
USB_VERSION=1.0.30
USB_SHA=fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf
mkdir -p "$OUT"
TAR="$OUT/libusb-$USB_VERSION.tar.bz2"
if [[ ! -f "$TAR" ]]; then
 curl -fL --retry 2 "https://github.com/libusb/libusb/releases/download/v$USB_VERSION/libusb-$USB_VERSION.tar.bz2" -o "$TAR"
fi
printf '%s  %s\n' "$USB_SHA" "$TAR" | shasum -a 256 -c
WORK=$(mktemp -d "$OUT/work.XXXXXX")
tar -xjf "$TAR" -C "$WORK"
USB="$WORK/libusb-$USB_VERSION"
(
 cd "$USB"
 CC=clang CFLAGS="-O2 -mmacosx-version-min=13.0 -arch arm64" LDFLAGS="-mmacosx-version-min=13.0 -arch arm64" \
  ./configure --disable-dependency-tracking --disable-static --enable-shared
 make -j4
)
APP="$WORK/ASTROLAB Cellular.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks" "$WORK/icon.iconset"
cp Config/Info.plist "$APP/Contents/Info.plist"
LIB="$APP/Contents/Frameworks/libusb-1.0.0.dylib"
cp "$USB/libusb/.libs/libusb-1.0.0.dylib" "$LIB"
chmod u+w "$LIB"
install_name_tool -id '@rpath/libusb-1.0.0.dylib' "$LIB"
clang -arch arm64 -mmacosx-version-min=13.0 -O2 -Wall -I"$USB/libusb" Sources/wwan.c "$LIB" \
 -Wl,-rpath,@executable_path/../Frameworks -framework IOKit -framework CoreFoundation -framework Security \
 -o "$APP/Contents/Resources/wwanctl"
swift Assets/GenerateIcon.swift "$WORK/icon.iconset"
iconutil -c icns "$WORK/icon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
swiftc -target arm64-apple-macosx13.0 -parse-as-library -O Sources/*.swift -o "$APP/Contents/MacOS/WWAN"
mkdir -p "$APP/Contents/Resources/Licenses"
cp "$USB/COPYING" "$APP/Contents/Resources/Licenses/libusb-LGPL-2.1.txt"
cp "$USB/AUTHORS" "$APP/Contents/Resources/Licenses/libusb-AUTHORS.txt"
cat > "$APP/Contents/Resources/Licenses/libusb-NOTICE.txt" <<NOTICE
libusb $USB_VERSION (LGPL-2.1-or-later), dynamically linked.
Source: https://github.com/libusb/libusb/releases/download/v$USB_VERSION/libusb-$USB_VERSION.tar.bz2
Corresponding source archive is also provided alongside this release.
The library may be replaced with a compatible modified build; re-sign the app and nested binaries locally as needed.
NOTICE
codesign --force --sign - "$LIB"
codesign --force --sign - "$APP/Contents/Resources/wwanctl"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
ZIP="$OUT/ASTROLAB-Cellular-v$VERSION-macOS-arm64.zip"
test ! -e "$ZIP" || { echo "Archive already exists; use a fresh output directory."; exit 1; }
ditto -c -k --keepParent "$APP" "$ZIP"
(cd "$OUT"; shasum -a 256 "$(basename "$ZIP")" "$(basename "$TAR")" > SHA256SUMS.txt)
printf '%s\n' "$APP" > "$OUT/app-path.txt"
printf 'Release archive: %s\n' "$ZIP"
