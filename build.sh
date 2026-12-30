#!/bin/bash
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export SDKROOT="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
export SWIFT_MODULECACHE_PATH="$TMPDIR/PinwaySwiftCache"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Pinway.app"
mkdir -p "$APP/Contents/"{MacOS,Resources}
cp Info.plist "$APP/Contents/"
if test -f Pinway.icns; then cp Pinway.icns "$APP/Contents/Resources/"; fi
"$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc" -module-cache-path "$SWIFT_MODULECACHE_PATH" -target arm64-apple-macosx27.0 -parse-as-library Bridge.swift Route.swift Editor.swift Board.swift MacControl.swift MacProbe.swift Pinway.swift -o "$APP/Contents/MacOS/Pinway"
/usr/bin/codesign -fs - "$APP"
/usr/bin/codesign --verify --strict "$APP"
DEST=../outputs
if [[ "$(basename "$PWD")" == v11 && "$(basename "$(dirname "$PWD")")" == work ]]; then DEST=../../outputs; fi
DEST=${PINWAY_DEST:-$DEST}
mkdir -p "$DEST"
ditto --norsrc "$APP" "$DEST/Pinway.app"
/usr/bin/codesign --verify "$DEST/Pinway.app"
