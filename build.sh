#!/bin/sh
# Build TinyDictate.app, linking the static tinyasr library.
#   TINYASR=/path/to/tinyasr   (default: ../tinyasr)
set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
TINYASR="${TINYASR:-$ROOT/../tinyasr}"
APP="$ROOT/build/TinyDictate.app"
RES="$APP/Contents/Resources"

if [ ! -f "$TINYASR/target/release/libtinyasr.a" ]; then
  echo "libtinyasr.a not found; building tinyasr first..." >&2
  (cd "$TINYASR" && cargo build --release --features c-api)
fi

SDK=$("$ROOT/scripts/sparkle.sh")
mkdir -p "$APP/Contents/Frameworks"
ditto "$SDK/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
mkdir -p "$APP/Contents/MacOS" "$RES/models"

xcrun swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 \
  -import-objc-header "$ROOT/Sources/bridging.h" \
  -Xcc -I"$TINYASR/include" \
  -L "$TINYASR/target/release" -ltinyasr \
  -F"$SDK" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  -framework AppKit -framework AVFoundation -framework ApplicationServices -framework CoreGraphics \
  -o "$APP/Contents/MacOS/TinyDictate" \
  "$ROOT"/Sources/*.swift

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -n "${LOCAL_BUNDLE_ID:-}" ]; then
  if [ "$LOCAL_BUNDLE_ID" != "$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")" ]; then
    plutil -replace SUFeedURL -string 'https://github.com/ikai2/TinyDictate/releases/latest/download/appcast.xml' "$APP/Contents/Info.plist"
  fi
  plutil -replace CFBundleIdentifier -string "$LOCAL_BUNDLE_ID" "$APP/Contents/Info.plist"
fi
cp "$ROOT/Resources/AppIcon.icns" "$ROOT/Resources/Mark.svg" "$RES/"
ditto "$ROOT/Resources/Integrations" "$RES/Integrations"
mkdir -p "$RES/sounds"
cp "$ROOT"/Resources/sounds/*.wav "$RES/sounds/"
mkdir -p "$RES/Licenses"
cp "$SDK/LICENSE" "$RES/Licenses/Sparkle.txt"
cp "$ROOT/LICENSE" "$ROOT/THIRD_PARTY_NOTICES.md" "$RES/Licenses/"
cp "$ROOT"/LICENSES/* "$RES/Licenses/"

# tinyasr has no English-only pack; the app exposes only "en" and "ar-EG" (Sources/Transcriber.swift).
gzip -dc "$TINYASR/models/en-ru-uk.tzf.gz" > "$RES/models/en.tzf"
gzip -dc "$TINYASR/models/ar.tzf.gz" > "$RES/models/ar.tzf"
gzip -dc "$TINYASR/models/silero_vad.onnx.gz" > "$RES/models/silero_vad.onnx"
gzip -dc "$TINYASR/models/tinypar.tpar.gz" > "$RES/models/tinypar.tpar"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development: / {print $2; exit}')}"
if [ -z "$IDENTITY" ]; then
  echo "No signing identity found. Using ad hoc signing." >&2
  IDENTITY=-
fi
# codesign takes its identifier from the built Info.plist.
codesign --force --sign "$IDENTITY" "$APP"
echo "Built $APP"
