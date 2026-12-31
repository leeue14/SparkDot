#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_NAME="SparkDot"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
EXT_BUNDLE="$APP_BUNDLE/Contents/PlugIns/${APP_NAME}FinderSync.appex"
SDK_PATH="$(xcrun --show-sdk-path)"

MODE="universal"
for flag in "$@"; do
    case "$flag" in
        --native) MODE="native" ;;
        --preview) echo "==> 提示：免费功能与 PRO 功能已统一为单安装包构建，直接编译默认包" ;;
        *) echo "Unknown option: $flag" >&2; exit 2 ;;
    esac
done

echo "==> 清理旧构建目录 (mode: $MODE)"
rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
mkdir -p "$EXT_BUNDLE/Contents/MacOS"

echo "==> 从 Resources/AppIcon.png 与 AppIcon_small.png 生成 AppIcon.icns"
ICON_SRC="$ROOT_DIR/Resources/AppIcon.png"
ICON_SMALL_SRC="$ROOT_DIR/Resources/AppIcon_small.png"
if [[ ! -f "$ICON_SMALL_SRC" ]]; then
    ICON_SMALL_SRC="$ICON_SRC"
fi
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
sips -z 16 16     "$ICON_SMALL_SRC" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32     "$ICON_SMALL_SRC" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "$ICON_SMALL_SRC" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64     "$ICON_SRC" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "$ICON_SRC" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256   "$ICON_SRC" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$ICON_SRC" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512   "$ICON_SRC" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$ICON_SRC" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$ICON_SRC" --out "$ICONSET_DIR/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

APP_SOURCES=(
    "$ROOT_DIR/Shared/Constants.swift"
    "$ROOT_DIR/Shared/ProGate.swift"
    "$ROOT_DIR/Shared/Localization.swift"
    "$ROOT_DIR/Shared/Style.swift"
    "$ROOT_DIR/Shared/AIContextPacker.swift"
    "$ROOT_DIR/Shared/Hotkeys.swift"
    "$ROOT_DIR/Shared/ExternalTools.swift"
    "$ROOT_DIR/Shared/MenuBarOrganizerConfig.swift"
    "$ROOT_DIR/Shared/WindowLayoutEngine.swift"
    "$ROOT_DIR/App/MSWindowController.swift"
    "$ROOT_DIR/App/ToastHUD.swift"
    "$ROOT_DIR/App/ClipboardHistory.swift"
    "$ROOT_DIR/App/LocalOCR.swift"
    "$ROOT_DIR/App/FastTranslator.swift"
    "$ROOT_DIR/App/TranslateOverlayWindowController.swift"
    "$ROOT_DIR/App/OCRResultWindowController.swift"
    "$ROOT_DIR/App/CaptureGuideOverlay.swift"
    "$ROOT_DIR/App/WeChatStyleCaptureController.swift"
    "$ROOT_DIR/App/CaptureToolbarView.swift"
    "$ROOT_DIR/App/CaptureAnnotationRenderer.swift"
    "$ROOT_DIR/App/PinnedImagePanel.swift"
    "$ROOT_DIR/App/ScreenshotManager.swift"
    "$ROOT_DIR/App/ClipboardFileSaver.swift"
    "$ROOT_DIR/App/TerminalLauncher.swift"
    "$ROOT_DIR/App/WindowManager.swift"
    "$ROOT_DIR/App/HotkeyRecorderView.swift"
    "$ROOT_DIR/App/UpdateChecker.swift"
    "$ROOT_DIR/App/AISecretStore.swift"
    "$ROOT_DIR/App/AIClient.swift"
    "$ROOT_DIR/App/DocumentExtractor.swift"
    "$ROOT_DIR/App/AIResultWindowController.swift"
    "$ROOT_DIR/App/AIRenameWindowController.swift"
    "$ROOT_DIR/App/FileInspectorWindowController.swift"
    "$ROOT_DIR/App/PreferencesWindowController.swift"
    "$ROOT_DIR/App/AboutSettingsTab.swift"
    "$ROOT_DIR/App/NewFileWindowController.swift"
    "$ROOT_DIR/App/AppURLRouter.swift"
    "$ROOT_DIR/App/MenuBarScanner.swift"
    "$ROOT_DIR/App/MenuBarMove.swift"
    "$ROOT_DIR/App/MenuBarSettingsTab.swift"
    "$ROOT_DIR/App/MenuBarCapsulePanel.swift"
    "$ROOT_DIR/App/MenuBarOrganizerController.swift"
    "$ROOT_DIR/App/StatusBarMenuController.swift"
    "$ROOT_DIR/App/AppSystemHelpers.swift"
    "$ROOT_DIR/App/main.swift"
    "$ROOT_DIR"/App/ProPreview/*.swift
)

EXT_SOURCES=(
    "$ROOT_DIR/Shared/Constants.swift"
    "$ROOT_DIR/Shared/ProGate.swift"
    "$ROOT_DIR/Shared/Localization.swift"
    "$ROOT_DIR/Shared/AIContextPacker.swift"
    "$ROOT_DIR/Shared/Hotkeys.swift"
    "$ROOT_DIR/Shared/ExternalTools.swift"
    "$ROOT_DIR/Shared/MenuBarOrganizerConfig.swift"
    "$ROOT_DIR/FinderSyncExt/FinderSync.swift"
)

compile_app_arch() {
    local target="$1"
    local out="$2"
    swiftc \
        -swift-version 5 \
        -O \
        -sdk "$SDK_PATH" \
        -target "$target" \
        -framework Cocoa \
        -framework Vision \
        -framework PDFKit \
        -framework ImageIO \
        -framework CryptoKit \
        -framework NaturalLanguage \
        -framework SwiftUI \
        -Xlinker -weak_framework -Xlinker Translation \
        -Xlinker -weak_framework -Xlinker ScreenCaptureKit \
        -framework Carbon \
        -framework ApplicationServices \
        -framework FinderSync \
        -framework Security \
        -o "$out" \
        "${APP_SOURCES[@]}"
}

compile_ext_arch() {
    local target="$1"
    local out="$2"
    swiftc \
        -swift-version 5 \
        -O \
        -parse-as-library \
        -sdk "$SDK_PATH" \
        -target "$target" \
        -framework Cocoa \
        -framework CryptoKit \
        -framework FinderSync \
        -framework Security \
        -Xlinker -e -Xlinker _NSExtensionMain \
        -o "$out" \
        "${EXT_SOURCES[@]}"
}

if [[ "$MODE" == "universal" ]]; then
    echo "==> 编译宿主应用 Universal Binary (arm64 + x86_64)"
    compile_app_arch "arm64-apple-macos13.0"  "$BUILD_DIR/${APP_NAME}_arm64"
    compile_app_arch "x86_64-apple-macos13.0" "$BUILD_DIR/${APP_NAME}_x86_64"
    lipo -create "$BUILD_DIR/${APP_NAME}_arm64" "$BUILD_DIR/${APP_NAME}_x86_64" \
        -output "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

    echo "==> 编译 Finder Sync 扩展 Universal Binary (arm64 + x86_64)"
    compile_ext_arch "arm64-apple-macos13.0"  "$BUILD_DIR/${APP_NAME}FinderSync_arm64"
    compile_ext_arch "x86_64-apple-macos13.0" "$BUILD_DIR/${APP_NAME}FinderSync_x86_64"
    lipo -create "$BUILD_DIR/${APP_NAME}FinderSync_arm64" "$BUILD_DIR/${APP_NAME}FinderSync_x86_64" \
        -output "$EXT_BUNDLE/Contents/MacOS/${APP_NAME}FinderSync"
else
    HOST_ARCH="$(uname -m)"
    echo "==> 编译宿主应用 ($HOST_ARCH)"
    compile_app_arch "${HOST_ARCH}-apple-macos13.0" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

    echo "==> 编译 Finder Sync 扩展 ($HOST_ARCH)"
    compile_ext_arch "${HOST_ARCH}-apple-macos13.0" "$EXT_BUNDLE/Contents/MacOS/${APP_NAME}FinderSync"
fi

echo "==> 写入 Info.plist、本地化显示名与资源文件"
cp "$ROOT_DIR/Resources/AppInfo.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/Resources/ExtInfo.plist" "$EXT_BUNDLE/Contents/Info.plist"

# 分层图标（Resources/AppIcon.icon）要 Xcode 26 自带的 actool 才能编译。
# 有就编进 Assets.car，系统会用它显示深色、透明、染色几种外观；没有就只用上面的 AppIcon.icns。
ICON_DOC="$ROOT_DIR/Resources/AppIcon.icon"
if [[ -d "$ICON_DOC" ]] && ACTOOL="$(xcrun --find actool 2>/dev/null)"; then
    echo "==> 用 actool 编译分层图标 AppIcon.icon"
    ACTOOL_OUT="$BUILD_DIR/actool"
    mkdir -p "$ACTOOL_OUT"
    if "$ACTOOL" "$ICON_DOC" \
        --compile "$ACTOOL_OUT" \
        --platform macosx \
        --minimum-deployment-target 13.0 \
        --app-icon AppIcon \
        --output-partial-info-plist "$ACTOOL_OUT/partial.plist" >/dev/null 2>&1 \
        && [[ -f "$ACTOOL_OUT/Assets.car" ]]; then
        cp "$ACTOOL_OUT/Assets.car" "$APP_BUNDLE/Contents/Resources/Assets.car"
        /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$APP_BUNDLE/Contents/Info.plist" >/dev/null 2>&1 || true
        /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP_BUNDLE/Contents/Info.plist"
    else
        echo "    actool 编译失败，继续只用 AppIcon.icns"
    fi
else
    echo "==> 没有 Xcode 的 actool，分层图标跳过，只用 AppIcon.icns"
fi
mkdir -p "$EXT_BUNDLE/Contents/Resources"
for lproj in zh-Hans.lproj en.lproj; do
    if [[ -d "$ROOT_DIR/Resources/$lproj" ]]; then
        cp -R "$ROOT_DIR/Resources/$lproj" "$APP_BUNDLE/Contents/Resources/"
        cp -R "$ROOT_DIR/Resources/$lproj" "$EXT_BUNDLE/Contents/Resources/"
    fi
done
if [[ -f "$ROOT_DIR/Resources/SponsorQR.jpg" ]]; then
    cp "$ROOT_DIR/Resources/SponsorQR.jpg" "$APP_BUNDLE/Contents/Resources/SponsorQR.jpg"
fi
if [[ -d "$ROOT_DIR/Resources/OfficeTemplates" ]]; then
    cp -R "$ROOT_DIR/Resources/OfficeTemplates" "$APP_BUNDLE/Contents/Resources/"
fi

# 优先使用持久自签名代码签名证书（固定证书哈希，后续版本升级不丢录屏与辅助功能权限）；
# 外部用户本地编译若无该证书则自动回退到 ad-hoc 签名
DEFAULT_SIGN_NAME="SparkDot Code Signing"
SIGN_ID="${SPARKDOT_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
    if security find-identity -p codesigning 2>/dev/null | grep -Fq "\"$DEFAULT_SIGN_NAME\""; then
        SIGN_ID="$DEFAULT_SIGN_NAME"
    else
        SIGN_ID="-"
    fi
fi

if [[ "$SIGN_ID" == "-" ]]; then
    echo "==> 执行代码签名 (ad-hoc + FinderSync Sandbox)"
else
    echo "==> 执行代码签名 (固定证书: $SIGN_ID + FinderSync Sandbox)"
fi
codesign --force --sign "$SIGN_ID" --entitlements "$ROOT_DIR/Resources/Ext.entitlements" "$EXT_BUNDLE"
codesign --force --sign "$SIGN_ID" "$APP_BUNDLE"

echo "==> 校验签名与架构"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
codesign -dr - "$APP_BUNDLE" 2>&1 || true
lipo -info "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
lipo -info "$EXT_BUNDLE/Contents/MacOS/${APP_NAME}FinderSync"

echo "==> 构建完成：$APP_BUNDLE"
