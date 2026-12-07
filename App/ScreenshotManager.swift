import Cocoa
import os

private let capLogger = Logger(subsystem: AppConfig.appBundleID, category: "Screenshot")

/// 基于 macOS 原生 /usr/sbin/screencapture 的零依赖智能截图管理器
final class ScreenshotManager {
    static let shared = ScreenshotManager()

    private let lock = NSLock()
    private var isCapturing = false

    private init() {}

    static func makeTimestampedFileName(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "截图-\(formatter.string(from: date))"
    }

    private func beginCapture() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if isCapturing { return false }
        isCapturing = true
        return true
    }

    private func endCapture() {
        lock.lock()
        isCapturing = false
        lock.unlock()
    }

    /// 1. 智能截图：截完瞬间图片入剪贴板 + 后台静默预跑离线 Vision OCR + 自适应卡片按需一键复制文字/编辑/保存
    func smartCapture(
        saveDirectory: URL,
        onCopyText: @escaping (String) -> Void,
        onExpandOCR: @escaping (String, URL) -> Void,
        onSavedImage: @escaping (URL) -> Void,
        onFastTranslate: @escaping (NSImage?, [OCRTextBlock], String) -> Void,
        onAIAction: @escaping (AITaskKind, String, NSImage?) -> Void
    ) {
        guard beginCapture() else { return }
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sparkdot_cap_\(UUID().uuidString).png")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer {
                CaptureGuideOverlay.shared.hide()
                self?.endCapture()
            }
            CaptureGuideOverlay.shared.show(modeText: "智能截图")
            let ok = self?.runScreencapture(["-i", "-x", tempURL.path]) ?? false
            CaptureGuideOverlay.shared.hide()
            guard ok, FileManager.default.fileExists(atPath: tempURL.path),
                  let image = NSImage(contentsOf: tempURL) else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }

            // 立刻把图片写进剪贴板并弹出智能预览卡片
            DispatchQueue.main.async {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([image])

                ScreenshotPreviewController.shared.showSmartPreview(
                    image: image,
                    tempFileURL: tempURL,
                    saveDirectory: saveDirectory,
                    onCopyText: onCopyText,
                    onExpandOCR: onExpandOCR,
                    onSaveImage: { fileURL in
                        let dest = FileCreationHelper.uniqueURL(
                            in: saveDirectory,
                            baseName: Self.makeTimestampedFileName(),
                            ext: "png"
                        )
                        do {
                            try FileManager.default.moveItem(at: fileURL, to: dest)
                            onSavedImage(dest)
                        } catch {
                            try? FileManager.default.removeItem(at: fileURL)
                            ToastHUD.shared.show(
                                message: "保存截图失败",
                                subtitle: error.localizedDescription,
                                symbol: "exclamationmark.triangle.fill",
                                tint: .systemOrange
                            )
                        }
                    },
                    onFastTranslate: onFastTranslate,
                    onAIAction: onAIAction
                )
            }

            // 后台同步静默预跑本地离线 Vision OCR（带坐标块），供一键复制与微信同款原图覆译使用
            LocalOCR.recognizeBlocks(from: tempURL) { result in
                switch result {
                case .success(let blocks):
                    ScreenshotPreviewController.shared.updateOCRResult(for: tempURL, blocks: blocks)
                case .failure:
                    ScreenshotPreviewController.shared.updateOCRResult(for: tempURL, blocks: [])
                }
            }
        }
    }

    /// 2. 明确只为提字：框选后直接复制文字并弹出可编辑全文浮窗
    func captureAndOCR(onResult: @escaping (String, URL) -> Void) {
        guard beginCapture() else { return }
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sparkdot_ocr_\(UUID().uuidString).png")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer {
                CaptureGuideOverlay.shared.hide()
                self?.endCapture()
            }
            CaptureGuideOverlay.shared.show(modeText: L("识别图片文字", "Extract Text"))
            let ok = self?.runScreencapture(["-i", "-x", tempURL.path]) ?? false
            CaptureGuideOverlay.shared.hide()
            guard ok, FileManager.default.fileExists(atPath: tempURL.path) else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }

            LocalOCR.recognizeText(from: [tempURL]) { result in
                defer { try? FileManager.default.removeItem(at: tempURL) }
                switch result {
                case .success(let text):
                    let desktopPlaceholder = AppConfig.realHomeDirectoryURL
                        .appendingPathComponent("Desktop", isDirectory: true)
                        .appendingPathComponent("\(Self.makeTimestampedFileName()).png")
                    onResult(text, desktopPlaceholder)
                case .failure(let err):
                    ToastHUD.shared.show(
                        message: "未识别到截图文字",
                        subtitle: err.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        duration: 1.8
                    )
                }
            }
        }
    }

    private func runScreencapture(_ args: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = args
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            capLogger.error("screencapture failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
