#!/bin/bash
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$DIR/CampusFight.app"
if [ ! -d "$APP" ]; then
  echo "未在当前目录找到 CampusFight.app，请确保与 CampusFight.app 在同一文件夹内运行。"
  exit 1
fi
echo "正在解除 macOS 下载隔离属性 (Gatekeeper quarantine)..."
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
echo "正在启动 Campus Fight..."
open "$APP"
