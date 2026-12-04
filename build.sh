#!/bin/zsh
# Builds "Volume Mixer.app" into ./build. Requires macOS 14.2+ and the Xcode command line tools.
set -euo pipefail
cd "${0:A:h}"

APP="build/Volume Mixer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build

echo "Compiling…"
# Universal binary, so the same app runs on Apple Silicon and Intel Macs.
for ARCH in arm64 x86_64; do
    swiftc -O -swift-version 5 \
        -target "$ARCH-apple-macos14.2" \
        -framework AppKit -framework SwiftUI -framework CoreAudio -framework ServiceManagement \
        Sources/*.swift -o "build/VolumeMixer-$ARCH"
done
lipo -create build/VolumeMixer-arm64 build/VolumeMixer-x86_64 -output "$APP/Contents/MacOS/VolumeMixer"
rm build/VolumeMixer-arm64 build/VolumeMixer-x86_64

cp Info.plist "$APP/Contents/Info.plist"

echo "Rendering icon…"
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"
swift make_icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "Signing (ad-hoc)…"
# A fixed designated requirement keeps the System Audio Recording permission across rebuilds
# (a plain ad-hoc signature is tied to the exact binary, so every rebuild would need re-approval).
codesign --force --sign - --requirements "=designated => identifier \"com.local.VolumeMixer\"" "$APP"

echo "Built: $PWD/$APP"
