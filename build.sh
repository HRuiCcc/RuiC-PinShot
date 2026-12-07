#!/bin/bash
#
# PinShot 一键构建
# 需要：macOS 14+、Command Line Tools（swiftc）
#
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="PinShot"
EXECUTABLE="PinShot"
BUILD_DIR="build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

SDK=$(xcrun --show-sdk-path)
echo "编译中（${SDK}）…"
swiftc \
    -O \
    -swift-version 5 \
    -sdk "$SDK" \
    -target arm64-apple-macos14.0 \
    -framework Cocoa \
    -framework ScreenCaptureKit \
    -framework Vision \
    -framework Carbon \
    -framework CoreImage \
    -framework UniformTypeIdentifiers \
    Sources/*.swift \
    -o "$APP_DIR/Contents/MacOS/$EXECUTABLE"

echo "签名中…"
IDENTITY="RuiC-FoldScreen Local Signing"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
    codesign --force --sign "$IDENTITY" --timestamp=none "$APP_DIR" >/dev/null 2>&1 || \
        codesign --force --sign - "$APP_DIR" >/dev/null 2>&1
    echo "已用本机证书签名（屏幕录制权限可跨重新编译保留）"
else
    codesign --force --sign - "$APP_DIR" >/dev/null 2>&1
    echo "已用 ad-hoc 签名"
fi

echo "构建完成：$APP_DIR"
echo "运行：open \"$APP_DIR\""
