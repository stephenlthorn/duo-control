#!/bin/bash
# Builds "build/Duo Control.app" from the Swift package.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="build/Duo Control.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/DuoControl "$APP/Contents/MacOS/DuoControl"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Sign with an Apple Development identity if present, so macOS keeps the Bluetooth and
# Accessibility permissions across rebuilds; otherwise fall back to ad-hoc signing.
IDENTITY=$(security find-identity -v -p codesigning | awk -F\" '/Apple Development/ {print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"
