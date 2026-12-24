#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="SparkDot"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/AppInfo.plist")"
DIST_DIR="$ROOT_DIR/dist"
BUILD_DIR="$ROOT_DIR/build"
if [[ $# -gt 0 ]]; then
    echo "Usage: ./package_release.sh" >&2
    exit 2
fi
STAGE_DIR="$BUILD_DIR/dmg_stage"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
ZIP_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}-universal.zip"
DMG_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}-universal.dmg"

echo "==> [1/4] 编译 Universal Binary (arm64 + x86_64)"
"$ROOT_DIR/build.sh"

echo "==> [2/4] 打包 .zip 分发包"
rm -rf "$DIST_DIR" "$STAGE_DIR"
mkdir -p "$DIST_DIR" "$STAGE_DIR"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "==> [3/4] 制作 .dmg 安装镜像（含 Applications 拖拽快捷方式）"
cp -R "$APP_BUNDLE" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null
rm -rf "$STAGE_DIR"

echo "==> [4/4] 生成 SHA256 校验和"
(
    cd "$DIST_DIR"
    shasum -a 256 "$(basename "$DMG_PATH")" "$(basename "$ZIP_PATH")" > SHA256SUMS.txt
)

echo "==> 发布包已生成："
ls -lh "$DIST_DIR"
cat "$DIST_DIR/SHA256SUMS.txt"
