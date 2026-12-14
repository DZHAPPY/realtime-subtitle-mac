#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SOURCE="$ROOT/dist/Realtime Subtitle Mac.app"
DEST="$HOME/Applications/Realtime Subtitle Mac.app"

if [ ! -d "$SOURCE" ]; then
  echo "找不到构建产物：$SOURCE" >&2
  echo "请先运行 ./build.sh" >&2
  exit 1
fi

mkdir -p "$HOME/Applications"
rm -rf "$DEST"
ditto "$SOURCE" "$DEST"
echo "已安装到：$DEST"
open "$DEST"
