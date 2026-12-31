#!/usr/bin/env bash
set -euo pipefail

REPO="leeue14/SparkDot"
APP_NAME="SparkDot"
EXT_ID="io.github.leeue14.SparkDot.FinderSync"
INSTALL_DIR="/Applications"
DEST_APP="${INSTALL_DIR}/${APP_NAME}.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
APPEX_PATH="${DEST_APP}/Contents/PlugIns/${APP_NAME}FinderSync.appex"

info()  { printf "\033[1;34m==>\033[0m %s\n" "$*"; }
ok()    { printf "\033[1;32m✓\033[0m %s\n" "$*"; }
warn()  { printf "\033[1;33m!\033[0m %s\n" "$*"; }
error() { printf "\033[1;31m✗\033[0m %s\n" "$*" >&2; exit 1; }

if [[ "$(uname -s)" != "Darwin" ]]; then
    error "闪点 · SparkDot 仅支持 macOS（当前系统：$(uname -s)）"
fi

MACOS_MAJOR="$(sw_vers -productVersion | awk -F. '{print $1}')"
if [[ "${MACOS_MAJOR:-0}" -lt 13 ]]; then
    error "闪点 · SparkDot 需要 macOS 13.0 或更高版本（当前：$(sw_vers -productVersion)）"
fi

TMP_DIR="$(mktemp -d /tmp/sparkdot-install.XXXXXX)"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

VERSION="${SPARKDOT_VERSION:-}"
if [[ -z "$VERSION" ]]; then
    info "正在查询 ${REPO} 最新版本..."
    API_JSON="$(curl -fsSL -H "Accept: application/vnd.github+json" "https://api.github.com/repos/${REPO}/releases/latest")" \
        || error "无法访问 GitHub Releases API，请检查网络或代理设置"
    VERSION="$(printf '%s' "$API_JSON" | python3 -c 'import sys, json; print(json.load(sys.stdin).get("tag_name", ""))')"
    [[ -n "$VERSION" ]] || error "未能解析最新版本号"
fi

ZIP_NAME="${APP_NAME}-${VERSION}-universal.zip"
BASE_URL="https://github.com/${REPO}/releases/download/${VERSION}"
ZIP_URL="${BASE_URL}/${ZIP_NAME}"
SUMS_URL="${BASE_URL}/SHA256SUMS.txt"

info "正在下载 闪点 · ${APP_NAME} ${VERSION} (Universal Binary)..."
curl -fL --progress-bar "$ZIP_URL" -o "${TMP_DIR}/${ZIP_NAME}" \
    || error "下载失败：${ZIP_URL}"

if curl -fsSL "$SUMS_URL" -o "${TMP_DIR}/SHA256SUMS.txt" 2>/dev/null; then
    EXPECTED_SHA="$(awk -v f="$ZIP_NAME" '$2 == f {print $1}' "${TMP_DIR}/SHA256SUMS.txt")"
    if [[ -n "$EXPECTED_SHA" ]]; then
        ACTUAL_SHA="$(shasum -a 256 "${TMP_DIR}/${ZIP_NAME}" | awk '{print $1}')"
        if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
            error "SHA-256 校验失败！期望 ${EXPECTED_SHA}，实际 ${ACTUAL_SHA}"
        fi
        ok "SHA-256 完整性校验通过"
    fi
else
    warn "未获取到 SHA256SUMS.txt，跳过哈希校验"
fi

info "正在解压安装包..."
mkdir -p "${TMP_DIR}/extract"
ditto -x -k "${TMP_DIR}/${ZIP_NAME}" "${TMP_DIR}/extract"
SRC_APP="${TMP_DIR}/extract/${APP_NAME}.app"
[[ -d "$SRC_APP" ]] || error "解压结果中未找到 ${APP_NAME}.app"

# 停用并清理更名前的旧版 MenuSpark.app（保留用户配置供 SparkDot 首次启动自动迁移）
LEGACY_APP="${INSTALL_DIR}/MenuSpark.app"
if [[ -d "$LEGACY_APP" ]]; then
    info "正在停用并清理旧版 MenuSpark.app（原设置与 API Key 将自动迁移）..."
    osascript -e 'tell application "MenuSpark" to quit' >/dev/null 2>&1 || true
    sleep 0.4
    pkill -x MenuSpark >/dev/null 2>&1 || true
    pkill -x MenuSparkFinderSync >/dev/null 2>&1 || true
    pluginkit -e ignore -i io.github.menuspark.MenuSpark.FinderSync >/dev/null 2>&1 || true
    pluginkit -r "${LEGACY_APP}/Contents/PlugIns/MenuSparkFinderSync.appex" >/dev/null 2>&1 || true
    if [[ -w "$INSTALL_DIR" ]]; then
        rm -rf "$LEGACY_APP"
    else
        sudo rm -rf "$LEGACY_APP"
    fi
fi

# 优雅停止旧版本进程
if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    info "正在退出旧版本 ${APP_NAME}..."
    osascript -e "tell application \"${APP_NAME}\" to quit" >/dev/null 2>&1 || true
    sleep 0.6
    pkill -x "$APP_NAME" >/dev/null 2>&1 || true
fi

info "正在安装到 ${DEST_APP}..."
# 覆盖前注销旧扩展，防止访达同时显示新旧两组菜单。
if [[ -d "$APPEX_PATH" ]]; then
    pluginkit -e ignore -i "$EXT_ID" >/dev/null 2>&1 || true
    sleep 0.7
    pluginkit -r "$APPEX_PATH" >/dev/null 2>&1 || true
    [[ -x "$LSREG" ]] && "$LSREG" -u "$DEST_APP" >/dev/null 2>&1 || true
    sleep 0.7
fi
if [[ -w "$INSTALL_DIR" ]]; then
    rm -rf "$DEST_APP"
    ditto "$SRC_APP" "$DEST_APP"
    xattr -cr "$DEST_APP" 2>/dev/null || true
else
    warn "${INSTALL_DIR} 需要管理员权限，即将请求 sudo..."
    sudo rm -rf "$DEST_APP"
    sudo ditto "$SRC_APP" "$DEST_APP"
    sudo xattr -cr "$DEST_APP" 2>/dev/null || true
fi

info "正在注册并启用 Finder 右键扩展..."
[[ -x "$LSREG" ]] && "$LSREG" -f "$DEST_APP" >/dev/null 2>&1 || true
if [[ -d "$APPEX_PATH" ]]; then
    sleep 0.4
    if ! pluginkit -m -v -i "$EXT_ID" | grep -Fq "$APPEX_PATH"; then
        pluginkit -a "$APPEX_PATH" >/dev/null 2>&1 || true
    fi
    pluginkit -e use -i "$EXT_ID" >/dev/null 2>&1 || true
fi

info "正在启动 闪点 · ${APP_NAME}..."
open -a "$DEST_APP"

echo ""
ok "闪点 · ${APP_NAME} ${VERSION} 安装完成！"
echo "   • 顶部菜单栏会出现「闪点」徽章图标，按 ⌥S 冻结截图、按 ⌃⌥T 原位覆译"
echo "   • 若访达右键菜单暂未生效，请在「系统设置 → 通用 → 登录项与扩展 → 访达扩展」勾选 SparkDot"
echo "   • 项目主页：https://github.com/${REPO}"
