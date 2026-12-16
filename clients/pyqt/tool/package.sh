#!/usr/bin/env bash
# Package the PyQt client with PyInstaller on the host OS.
#   macOS   -> dist/np4chat.app
#   Windows -> dist/np4chat/np4chat.exe
#   Linux   -> dist/np4chat/np4chat
#
# Usage: tool/package.sh [windowed|console]
# Prereqs: .venv with PyQt6 + pyinstaller; native lib built by
# ../flutter/tool/build_native.sh for the host platform.
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-windowed}"
FLAGS=(--windowed)
[ "$MODE" = "console" ] && FLAGS=()

case "$(uname -s)" in
  Darwin)
    OS=macos
    LIB="../flutter/native/macos/libnp4bridge.dylib"
    ICON=(--icon assets/icon.icns)
    ;;
  Linux)
    OS=linux
    LIB="../flutter/native/linux/libnp4bridge.so"
    ICON=()
    ;;
  MINGW*|MSYS*|CYGWIN*)
    OS=windows
    LIB="../flutter/native/windows/np4bridge.dll"
    ICON=(--icon ../flutter/windows/runner/resources/app_icon.ico)
    ;;
  *)
    echo "unsupported host: $(uname -s)" >&2
    exit 2
    ;;
esac

if [ ! -f "$LIB" ]; then
  echo "missing native bridge: $LIB (run clients/flutter/tool/build_native.sh first)" >&2
  exit 1
fi

PY=".venv/bin/python"
[ -x "$PY" ] || PY=".venv/Scripts/python.exe"
if [ ! -x "$PY" ]; then
  echo "missing .venv Python (create .venv and install requirements + pyinstaller)" >&2
  exit 1
fi
SEP="$("$PY" -c 'import os; print(os.pathsep)')"

"$PY" -m PyInstaller -y --noconfirm "${FLAGS[@]}" \
  --name np4chat "${ICON[@]}" \
  --add-binary "${LIB}${SEP}np4bridge" \
  --hidden-import np4_bridge \
  --hidden-import np4_worker \
  --hidden-import np4_controller \
  --hidden-import np4_aliases \
  main.py

echo
case "$OS" in
  macos) echo "打包完成：dist/np4chat.app（${MODE}）";;
  windows) echo "打包完成：dist/np4chat/np4chat.exe（${MODE}）";;
  linux) echo "打包完成：dist/np4chat/np4chat（${MODE}）";;
esac
