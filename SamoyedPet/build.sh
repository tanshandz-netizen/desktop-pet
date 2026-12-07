#!/bin/bash
# 编译 SamoyedPet.app（需要 Xcode Command Line Tools：xcode-select --install）
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$DIR/SamoyedPet.app"
BUILD="$DIR/.build"

command -v swiftc >/dev/null 2>&1 || { echo "找不到 swiftc，请先运行：xcode-select --install"; exit 1; }

rm -rf "$APP"
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -parse-as-library \
  -target "$(uname -m)-apple-macos13.0" \
  -framework AppKit -framework ApplicationServices -framework ServiceManagement -framework Vision -framework CoreImage \
  -o "$BUILD/SamoyedPet" "$DIR/main.swift" "$DIR/MuseStatus.swift" "$DIR/DogActionProps.swift" "$DIR/PetPack.swift" "$DIR/ScreenOff.swift"

cp "$BUILD/SamoyedPet" "$APP/Contents/MacOS/SamoyedPet"
cp "$DIR/Info.plist" "$APP/Contents/Info.plist"
cp "$DIR/Resources/samoyed.png" "$DIR/Resources/samoyed-seated.png" \
  "$DIR/Resources/samoyed-lying.png" "$DIR/Resources/samoyed-at-computer.png" \
  "$DIR/Resources/status.json" "$APP/Contents/Resources/"

# App 图标（启动台里显示萨摩耶头像）
ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
for s in 16 32 64 128 256 512; do
  sips -z $s $s "$DIR/Resources/samoyed.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$DIR/Resources/samoyed.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || echo "（图标生成失败，不影响使用）"

# 固定签名要求（只认 Bundle ID）：以后重新编译安装，系统“辅助功能”授权不会再失效
codesign --force --deep -s - -r="designated => identifier \"com.muse.samoyedpet\"" "$APP" >/dev/null 2>&1 || true
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
echo "已生成：$APP"
