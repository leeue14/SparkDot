#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
    -Xlinker -weak_framework -Xlinker ScreenCaptureKit \
    Shared/*.swift App/{ClipboardHistory,MSWindowController,ToastHUD,LocalOCR,CaptureGuideOverlay,ScreenshotManager}.swift \
    App/ProPreview/*.swift tests/PreviewTests.swift -o "$temp/PreviewTests"
"$temp/PreviewTests"
