#!/bin/bash
set -eu
cd "$(dirname "$0")"
export SDKROOT=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
testBin="$(mktemp -d)/test"
/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc -module-cache-path "$TMPDIR/PinwaySwiftCache" Bridge.swift Route.swift Test.swift -o "$testBin"
"$testBin"
