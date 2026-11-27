#!/bin/bash
set -euo pipefail

# 默认构建当前架构；发布时可指定 --universal 同时构建两种架构。
MODE="native"
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUTPUT="$ROOT/dist"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --universal) MODE="universal"; shift ;;
    --output-dir)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "--output-dir requires a directory" >&2; exit 2
      fi
      OUTPUT="$2"; shift 2 ;;
    *) echo "Usage: ./build.sh [--universal] [--output-dir DIRECTORY]" >&2; exit 2 ;;
  esac
done
mkdir -p "$OUTPUT"
OUTPUT="$(cd "$OUTPUT" && pwd)"
APP="$OUTPUT/Hostinger Tunnel.app"
ZIP="$OUTPUT/Hostinger-Tunnel-macOS.zip"
if [[ -e "$APP" || -L "$APP" || -e "$ZIP" || -L "$ZIP" ]]; then
  echo "Output already exists; choose a fresh --output-dir to preserve it." >&2
  exit 1
fi
BUILD="$ROOT/build"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
mkdir -p "$BUILD"
STAGING="$(mktemp -d "$BUILD/app.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
STAGED_APP="$STAGING/Hostinger Tunnel.app"
mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources"

compile_arch() {
  local arch="$1"
  xcrun swiftc -O -parse-as-library -sdk "$SDK" \
    -target "${arch}-apple-macosx13.0" \
    "$ROOT"/Sources/*.swift \
    -framework Cocoa -framework Network \
    -o "$BUILD/HostingerTunnel-$arch"
}

if [[ "$MODE" == "universal" ]]; then
  compile_arch arm64
  compile_arch x86_64
  xcrun lipo -create "$BUILD/HostingerTunnel-arm64" "$BUILD/HostingerTunnel-x86_64" \
    -output "$STAGED_APP/Contents/MacOS/HostingerTunnel"
else
  ARCH="$(uname -m)"
  compile_arch "$ARCH"
  cp "$BUILD/HostingerTunnel-$ARCH" "$STAGED_APP/Contents/MacOS/HostingerTunnel"
fi

cp "$ROOT/Info.plist" "$STAGED_APP/Contents/Info.plist"
if [[ -d "$ROOT/Resources" ]]; then
  ditto "$ROOT/Resources" "$STAGED_APP/Contents/Resources"
fi
plutil -lint "$STAGED_APP/Contents/Info.plist"
codesign --force --sign - "$STAGED_APP"
codesign --verify --strict "$STAGED_APP"
# 保留已有输出；构建前已要求选择尚无同名产物的目录。
mv "$STAGED_APP" "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "App: $APP"
echo "ZIP: $ZIP"
echo "Ad-hoc signed; not notarized."
