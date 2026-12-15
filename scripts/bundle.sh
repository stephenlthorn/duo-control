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
codesign --force --sign - "$APP"
echo "Built $APP"
