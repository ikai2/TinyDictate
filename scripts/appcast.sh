#!/bin/sh
# Generate a signed, single-version Sparkle feed without publishing anything.
set -eu
cd "$(dirname "$0")/.."
SDK=$(scripts/sparkle.sh)
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
cp "dist/TinyDictate-$VERSION.dmg" "$DIR/"
"$SDK/bin/generate_appcast" --account com.caliperdynamics.TinyDictate --maximum-deltas 0 \
    --download-url-prefix "https://github.com/ikai2/TinyDictate/releases/download/v$VERSION/" "$DIR"
xcrun swift scripts/VerifyUpdate.swift "$DIR/tinydictate-appcast.xml"
mv "$DIR/tinydictate-appcast.xml" dist/tinydictate-appcast.xml
# Keep old bundle IDs on an empty feed. A manual installation is required.
printf '%s\n' '<rss version="2.0"><channel><title>TinyDictate</title></channel></rss>' > dist/appcast.xml
