#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
"$ROOT_DIR/build.sh" "$@"

SRC="$ROOT_DIR/build/SparkDot.app"
DEST="/Applications/SparkDot.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
APPEX_PATH="$DEST/Contents/PlugIns/SparkDotFinderSync.appex"
EXT_ID="io.github.leeue14.SparkDot.FinderSync"

# 若存在早期原型 RightClickPlus，自动清理避免右键菜单重复
if [ -d "/Applications/RightClickPlus.app" ]; then
    echo "==> 清理旧版原型 RightClickPlus.app"
    pkill -x RightClickPlus 2>/dev/null || true
    pkill -x RightClickPlusFinderSync 2>/dev/null || true
    pluginkit -e ignore -i com.local.RightClickPlus.FinderSync 2>/dev/null || true
    pluginkit -r "/Applications/RightClickPlus.app/Contents/PlugIns/RightClickPlusFinderSync.appex" 2>/dev/null || true
    rm -rf "/Applications/RightClickPlus.app"
    rm -f "$HOME/Library/LaunchAgents/com.local.RightClickPlus.plist"
fi

# 若存在更名前的旧版 MenuSpark.app，停用其扩展并清理避免右键菜单重复（保留用户配置供 SparkDot 首次启动自动迁移）
if [ -d "/Applications/MenuSpark.app" ]; then
    echo "==> 停用并清理旧版 MenuSpark.app（原设置与 API Key 会自动迁移）"
    osascript -e 'tell application "MenuSpark" to quit' >/dev/null 2>&1 || true
    sleep 0.4
    pkill -x MenuSpark 2>/dev/null || true
    pkill -x MenuSparkFinderSync 2>/dev/null || true
    pluginkit -e ignore -i io.github.menuspark.MenuSpark.FinderSync 2>/dev/null || true
    pluginkit -r "/Applications/MenuSpark.app/Contents/PlugIns/MenuSparkFinderSync.appex" 2>/dev/null || true
    rm -rf "/Applications/MenuSpark.app"
fi

echo "==> 安装到 $DEST"
pkill -x SparkDot 2>/dev/null || true
for _ in 1 2 3 4 5 6; do
    pgrep -x SparkDot >/dev/null 2>&1 || break
    sleep 0.2
done
# 直接结束扩展进程时，访达可能重新加载旧扩展，覆盖安装后会出现两组菜单。
if [[ -d "$APPEX_PATH" ]]; then
    pluginkit -e ignore -i "$EXT_ID" 2>/dev/null || true
    sleep 0.7
    pluginkit -r "$APPEX_PATH" 2>/dev/null || true
    "$LSREG" -u "$DEST" 2>/dev/null || true
    sleep 0.7
fi
rm -rf "$DEST"
cp -R "$SRC" "$DEST"
xattr -cr "$DEST" 2>/dev/null || true

"$LSREG" -f "$DEST"
sleep 0.4
if ! pluginkit -m -v -i "$EXT_ID" | grep -Fq "$APPEX_PATH"; then
    pluginkit -a "$APPEX_PATH"
fi
pluginkit -e use -i "$EXT_ID"

sleep 0.4
open -a "$DEST" || { sleep 0.8; open -a "$DEST"; }
sleep 1.2
echo "==> 扩展状态："
pluginkit -m -v -i "$EXT_ID"
