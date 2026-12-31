#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SDK_PATH="$(xcrun --show-sdk-path)"
TMP_BIN="/tmp/sparkdot_unit_tests_$$"
E2E_DIR="/tmp/sparkdot e2e 中文目录 $$"
TPL_FILE="/tmp/sparkdot_tpl_$$.py"
OCR_IMG="/tmp/sparkdot_ocr_$$.png"
ORIG_CLIP=""
RESTORE_CLIP=0

cleanup() {
    if [[ "$RESTORE_CLIP" == 1 ]]; then printf '%s' "$ORIG_CLIP" | pbcopy 2>/dev/null || true; fi
    rm -f "$TMP_BIN" "$TPL_FILE" "$OCR_IMG"
    rm -rf "$E2E_DIR"
}
trap cleanup EXIT

echo "=== [1/6] 编译并运行 Swift 单元测试 ==="
swiftc \
    -swift-version 5 \
    -sdk "$SDK_PATH" \
    -framework Cocoa \
    -framework ImageIO \
    -framework CryptoKit \
    -framework NaturalLanguage \
    -framework SwiftUI \
    -framework Security \
    -framework Vision \
    -framework PDFKit \
    -Xlinker -weak_framework -Xlinker Translation \
    -Xlinker -weak_framework -Xlinker ScreenCaptureKit \
    "$ROOT_DIR/Shared/Constants.swift" \
    "$ROOT_DIR/Shared/Localization.swift" \
    "$ROOT_DIR/Shared/Style.swift" \
    "$ROOT_DIR/Shared/AIContextPacker.swift" \
    "$ROOT_DIR/Shared/Hotkeys.swift" \
    "$ROOT_DIR/Shared/ExternalTools.swift" \
    "$ROOT_DIR/Shared/MenuBarOrganizerConfig.swift" \
    "$ROOT_DIR/Shared/WindowLayoutEngine.swift" \
    "$ROOT_DIR/App/MSWindowController.swift" \
    "$ROOT_DIR/App/ToastHUD.swift" \
    "$ROOT_DIR/App/ClipboardHistory.swift" \
    "$ROOT_DIR/App/MenuBarScanner.swift" \
    "$ROOT_DIR/App/MenuBarCapsulePanel.swift" \
    "$ROOT_DIR/App/MenuBarMove.swift" \
    "$ROOT_DIR/App/ClipboardFileSaver.swift" \
    "$ROOT_DIR/App/UpdateChecker.swift" \
    "$ROOT_DIR/App/Feedback.swift" \
    "$ROOT_DIR/App/FastTranslator.swift" \
    "$ROOT_DIR/App/LocalOCR.swift" \
    "$ROOT_DIR/App/DocumentExtractor.swift" \
    "$ROOT_DIR/App/CaptureGuideOverlay.swift" \
    "$ROOT_DIR/App/ScreenshotManager.swift" \
    "$ROOT_DIR/App/AISecretStore.swift" \
    "$ROOT_DIR/App/AIClient.swift" \
    "$ROOT_DIR/App/AIResultWindowController.swift" \
    "$ROOT_DIR/App/FileInspectorWindowController.swift" \
    "$ROOT_DIR"/App/ProPreview/*.swift \
    "$ROOT_DIR/tests/UnitTests.swift" \
    -o "$TMP_BIN"
"$TMP_BIN"

echo "=== [1b/6] 编译并运行桌面高级工具专项检查 ==="
"$ROOT_DIR/tests/run_preview_tests.sh"

if [[ "${1:-}" == "--unit-only" ]]; then exit 0; fi

echo "=== [2/6] 校验安装包签名、Universal Binary 架构与扩展状态 ==="
DEST="/Applications/SparkDot.app"
codesign --verify --deep --strict "$DEST"

ARCH_INFO="$(lipo -info "$DEST/Contents/MacOS/SparkDot")"
echo "$ARCH_INFO"
if [[ "${1:-}" != "--native" ]]; then
    echo "$ARCH_INFO" | grep -q 'arm64' || { echo "FAIL: missing arm64 slice" >&2; exit 1; }
    echo "$ARCH_INFO" | grep -q 'x86_64' || { echo "FAIL: missing x86_64 slice" >&2; exit 1; }
fi

PK_OUT="$(pluginkit -m -v -i io.github.leeue14.SparkDot.FinderSync)"
echo "$PK_OUT"
echo "$PK_OUT" | grep -q '^[[:space:]]*+' || { echo "FAIL: FinderSync extension not enabled" >&2; exit 1; }
pgrep -x SparkDot >/dev/null || { echo "FAIL: SparkDot host app not running" >&2; exit 1; }

echo "=== [3/6] 端到端测试安全鉴权与 copy-path（中文、空格、特殊字符、多行） ==="
ORIG_CLIP="$(pbpaste || true)"
RESTORE_CLIP=1
IPC_TOKEN_FILE="$HOME/Library/Application Support/SparkDot/.ipc_token"
test -s "$IPC_TOKEN_FILE" || { echo "FAIL: .ipc_token missing" >&2; exit 1; }
IPC_TOKEN="$(tr -d '\r\n' < "$IPC_TOKEN_FILE")"

# 3a. 安全验收：未带合法 token 的外部调用必须被静默拒绝，不能污染剪贴板
printf '%s' "SAFE_CLIPBOARD_GUARD" | pbcopy
open "sparkdot://copy-path?text=test&path=/tmp/evil"
sleep 0.7
if [ "$(pbpaste)" != "SAFE_CLIPBOARD_GUARD" ]; then
    echo "FAIL: Unauthorized sparkdot:// URL mutated clipboard!" >&2
    exit 1
fi
echo "PASS: Unauthorized sparkdot:// URL rejected cleanly"

# 3b. 合法 token 路径复制 E2E（主程序根据 path 参数自行拼接）
TEST_PATH_1="/Users/test/中文 目录/file+1&2#3%20?x=1.txt"
TEST_PATH_2="/Users/test/second path/a'b.md"
TEST_CLIP="${TEST_PATH_1}"$'\n'"${TEST_PATH_2}"
python3 - "$IPC_TOKEN" "$TEST_PATH_1" "$TEST_PATH_2" <<'PY'
import sys, urllib.parse, subprocess
tok, p1, p2 = sys.argv[1], sys.argv[2], sys.argv[3]
url = "sparkdot://copy-path?" + urllib.parse.urlencode([("mode", "path"), ("path", p1), ("path", p2), ("token", tok)], quote_via=urllib.parse.quote)
subprocess.check_call(["open", url])
PY
sleep 0.8
ACTUAL_CLIP="$(pbpaste)"
if [ "$ACTUAL_CLIP" != "$TEST_CLIP" ]; then
    echo "FAIL: Clipboard mismatch!" >&2
    exit 1
fi
echo "PASS: copy-path E2E exact match"

echo "=== [4/6] 端到端测试 quick-create、template-create 与 paste-file ==="
mkdir -p "$E2E_DIR"
printf '# custom template\nprint("hello")\n' > "$TPL_FILE"

printf '{"sparkdot": true, "version": 1}' | pbcopy
python3 - "$IPC_TOKEN" "$E2E_DIR" "$TPL_FILE" <<'PY'
import sys, time, urllib.parse, subprocess
tok, e2e_dir, tpl_file = sys.argv[1], sys.argv[2], sys.argv[3]
def trigger(action, params):
    params = dict(params)
    params["token"] = tok
    url = f"sparkdot://{action}?" + urllib.parse.urlencode(params, quote_via=urllib.parse.quote)
    subprocess.check_call(["open", url])
    time.sleep(0.55)

trigger("quick-create", {"dir": e2e_dir, "ext": "txt"})
trigger("quick-create", {"dir": e2e_dir, "ext": "txt"})
trigger("quick-create", {"dir": e2e_dir, "ext": "md"})
trigger("quick-create", {"dir": e2e_dir, "ext": "json"})
trigger("quick-create", {"dir": e2e_dir, "ext": "sh"})
trigger("template-create", {"dir": e2e_dir, "template": tpl_file})
trigger("paste-file", {"dir": e2e_dir})
PY

test -f "$E2E_DIR/未命名.txt"
test -f "$E2E_DIR/未命名 2.txt"
test -f "$E2E_DIR/未命名.md"
test -f "$E2E_DIR/未命名.json"
test -x "$E2E_DIR/未命名.sh"
test -f "$E2E_DIR/剪贴板数据.json"
grep -q '"sparkdot": true' "$E2E_DIR/剪贴板数据.json"
TPL_BASE="$(basename "$TPL_FILE" .py)"
diff -u "$TPL_FILE" "$E2E_DIR/${TPL_BASE}.py"
echo "PASS: quick-create, template-create & paste-file E2E"

echo "=== [5/6] 端到端测试 pack-ai（含密钥屏蔽）、copy-tree 与工具缓存 ==="
mkdir -p "$E2E_DIR/sub" "$E2E_DIR/node_modules"
printf 'package main\nfunc main() {}\n' > "$E2E_DIR/sub/app.go"
printf 'SECRET_TOKEN=do_not_leak_999\n' > "$E2E_DIR/.env"
printf 'should ignore\n' > "$E2E_DIR/node_modules/x.js"

python3 - "$IPC_TOKEN" "$E2E_DIR" <<'PY'
import sys, time, urllib.parse, subprocess
tok, e2e_dir = sys.argv[1], sys.argv[2]
subprocess.check_call(["open", "sparkdot://pack-ai?" + urllib.parse.urlencode({"path": e2e_dir, "token": tok}, quote_via=urllib.parse.quote)])
time.sleep(0.9)
PY
PACK_CLIP="$(pbpaste)"
echo "$PACK_CLIP" | grep -q '```go' || { echo "FAIL: pack-ai missing go code block" >&2; exit 1; }
echo "$PACK_CLIP" | grep -q 'do_not_leak_999' && { echo "FAIL: pack-ai leaked .env!" >&2; exit 1; }
echo "$PACK_CLIP" | grep -q 'node_modules' && { echo "FAIL: pack-ai leaked node_modules!" >&2; exit 1; }

python3 - "$IPC_TOKEN" "$E2E_DIR" <<'PY'
import sys, time, urllib.parse, subprocess
tok, e2e_dir = sys.argv[1], sys.argv[2]
subprocess.check_call(["open", "sparkdot://copy-tree?" + urllib.parse.urlencode({"dir": e2e_dir, "token": tok}, quote_via=urllib.parse.quote)])
time.sleep(0.9)
PY
TREE_CLIP="$(pbpaste)"
echo "$TREE_CLIP" | grep -q 'app.go' || { echo "FAIL: copy-tree missing app.go" >&2; exit 1; }

TOOLS_CACHE="$HOME/Library/Application Support/SparkDot/tools.json"
for _ in 1 2 3 4 5; do
    [ -s "$TOOLS_CACHE" ] && break
    sleep 0.5
done
test -s "$TOOLS_CACHE" || { echo "FAIL: tools.json cache missing" >&2; exit 1; }
ICONS_DIR="$HOME/Library/Application Support/SparkDot/icons"
test -s "$ICONS_DIR/terminal.png" || { echo "FAIL: terminal.png icon cache missing" >&2; exit 1; }
echo "Cached app icons: $(ls -1 "$ICONS_DIR" | tr '\n' ' ')"
echo "Detected tools: $(cat "$TOOLS_CACHE")"
echo "PASS: pack-ai (secret protected), copy-tree, tools.json & app icon cache E2E"

echo "=== [6/6] 端到端测试本地离线 Vision OCR 提取图片文字 ==="
swift - "$OCR_IMG" <<'SWIFT'
import Cocoa
let outPath = CommandLine.arguments[1]
let size = NSSize(width: 640, height: 180)
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill()
NSRect(origin: .zero, size: size).fill()
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.boldSystemFont(ofSize: 44),
    .foregroundColor: NSColor.black
]
("SparkDot OCR 2026" as NSString).draw(at: NSPoint(x: 40, y: 65), withAttributes: attrs)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
SWIFT

python3 - "$IPC_TOKEN" "$OCR_IMG" <<'PY'
import sys, time, urllib.parse, subprocess
tok, img_path = sys.argv[1], sys.argv[2]
url = "sparkdot://ocr-image?" + urllib.parse.urlencode({"path": img_path, "silent": "1", "token": tok}, quote_via=urllib.parse.quote)
subprocess.check_call(["open", url])
time.sleep(2.0)
PY
OCR_OUT="$(pbpaste)"
echo "OCR recognized: $OCR_OUT"
echo "$OCR_OUT" | grep -qi 'SparkDot' || { echo "FAIL: OCR did not recognize SparkDot" >&2; exit 1; }
echo "PASS: Local Vision OCR E2E"

echo "=== ALL 6 TEST STAGES PASSED ==="
