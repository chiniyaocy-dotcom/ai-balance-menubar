#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="AI 余额"
BUILD="build"
APP="$BUILD/$APP_NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -swift-version 5 -O -o "$APP/Contents/MacOS/AIBalance" Sources/main.swift \
  -framework AppKit -framework SwiftUI

cp Sources/Info.plist "$APP/Contents/Info.plist"
codesign --force -s - "$APP"

echo "✅ 已生成 $APP"
