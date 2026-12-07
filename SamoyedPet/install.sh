#!/bin/bash
# SamoyedPet 一键安装（只用跑一次，以后不用再解压/手动双击）。
#   ./install.sh
# 做的事：
#   1. 调用同目录的 build.sh 编出 SamoyedPet.app
#   2. 用 ditto 把它装到 ~/Applications/SamoyedPet.app（保留 Bundle ID 不变）
#   3. 去掉隔离属性，避免 Gatekeeper 拦截
#   4. 打开它（如果旧版还在跑，先退出旧版再打开新版）
# 开机自启默认不开：想开的话，在宠物卡片里勾“开机自动启动”，
# 或在系统设置 → 通用 → 登录项里手动添加 ~/Applications/SamoyedPet.app。
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/Applications/SamoyedPet.app"

"$DIR/build.sh"

# 退出正在跑的旧版（如果有），避免新旧两个宠物同时占着屏幕
pkill -x SamoyedPet 2>/dev/null || true
sleep 1

mkdir -p "$HOME/Applications"
rm -rf "$DEST"
ditto "$DIR/SamoyedPet.app" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
open "$DEST"
echo "已安装到：$DEST"
echo "已打开。下次直接在启动台 / 聚焦搜索里打开 SamoyedPet 即可，不用再解压。"
echo "想开机自动启动：在宠物卡片里勾“开机自动启动”，或系统设置 → 通用 → 登录项里添加它。"
