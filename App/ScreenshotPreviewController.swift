import Cocoa

/// CleanShot X / 微信截图风格「上方清晰预览图 + 下方极简毛玻璃图标条」：
/// 1. 截完松手瞬间图片已进剪贴板（直接 ⌘V 零打扰），紧贴鼠标松手位置弹出（自动避让屏幕四边）
/// 2. 上方按原图纵横比清晰展示刚截的画面 + 像素尺寸角标，一眼确认截得准不准
/// 3. 下方通透无底框 SF Symbol 图标条（提字 / 翻译 / 全文 / AI 解释 / 钉住贴图 / 保存 / ×）
/// 4. 底部 2px 倒计时微光条 + 实时坐标悬停暂停 + 点击外部立刻退场
final class ScreenshotPreviewController: NSObject {
    static let shared = ScreenshotPreviewController()

    private var panel: NSPanel?
    private var effectContainer: NSVisualEffectView?
    private var previewBox: NSView?
    private var previewImageView: NSImageView?
    private var sizeBadgeLabel: NSTextField?
    private var dividerView: NSView?
    private var buttonRowStack: NSStackView?
    private var tickTimer: Timer?
    private var outsideClickMonitor: Any?
    private var shownAt: Date = .distantPast
    private var anchorMousePoint: NSPoint = .zero

    private var totalDuration: TimeInterval = 4.2
    private var remainingDuration: TimeInterval = 4.2
    private var isFadingOut = false

    private var currentTempFileURL: URL?
    private var currentImage: NSImage?
    private var currentImagePixelSize: NSSize = .zero
    private var recognizedText: String?
    private var recognizedBlocks: [OCRTextBlock] = []

    private var progressTrackView: NSView?
    private var progressFillView: NSView?
    private var cardWidth: CGFloat = 340
    private var cardHeight: CGFloat = 200
    private let toolbarHeight: CGFloat = 46
    private var aiReady: Bool = false
    private var aiVisionEnabled: Bool = false

    private var ocrActionButtons: [PillIconButton] = []
    private var aiExplainButton: PillIconButton?
    private var ocrHintLabel: NSTextField?

    /// 已钉在桌面上的贴图窗口（支持多张并存，双击或按 Esc 关闭）
    private var pinnedPanels: [PinnedScreenshotPanel] = []

    private var onCopyTextHandler: ((String) -> Void)?
    private var onExpandOCRHandler: ((String, URL) -> Void)?
    private var onSaveImageHandler: ((URL) -> Void)?
    private var onFastTranslateHandler: ((NSImage?, [OCRTextBlock], String) -> Void)?
    private var onAIActionHandler: ((AITaskKind, String, NSImage?) -> Void)?
    private var saveDirectory: URL = AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)

    private override init() { super.init() }

    func showSmartPreview(
        image: NSImage,
        tempFileURL: URL,
        saveDirectory: URL,
        onCopyText: @escaping (String) -> Void,
        onExpandOCR: @escaping (String, URL) -> Void,
        onSaveImage: @escaping (URL) -> Void,
        onFastTranslate: @escaping (NSImage?, [OCRTextBlock], String) -> Void,
        onAIAction: @escaping (AITaskKind, String, NSImage?) -> Void
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.presentOnMain(
                image: image,
                tempFileURL: tempFileURL,
                saveDirectory: saveDirectory,
                onCopyText: onCopyText,
                onExpandOCR: onExpandOCR,
                onSaveImage: onSaveImage,
                onFastTranslate: onFastTranslate,
                onAIAction: onAIAction
            )
        }
    }

    /// 后台静默 OCR 完成后动态点亮「提字 / 翻译 / 全文 / (AI 解释)」图标按钮并平滑调整卡片宽度
    func updateOCRResult(for tempFileURL: URL, blocks: [OCRTextBlock]) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  self.currentTempFileURL == tempFileURL,
                  self.panel != nil,
                  !self.isFadingOut else { return }

            let cleaned = blocks.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else {
                self.ocrHintLabel?.stringValue = "已复制图片"
                self.layoutPanel(initialPlacement: false)
                return
            }

            self.recognizedBlocks = blocks
            self.recognizedText = cleaned
            self.ocrHintLabel?.isHidden = true
            for btn in self.ocrActionButtons {
                btn.isHidden = false
            }
            if self.aiReady {
                self.aiExplainButton?.isHidden = false
            }
            self.layoutPanel(initialPlacement: false)

            if self.remainingDuration < 3.8 {
                self.remainingDuration = 3.8
                self.totalDuration = max(self.totalDuration, 4.2)
            }
        }
    }

    private func presentOnMain(
        image: NSImage,
        tempFileURL: URL,
        saveDirectory: URL,
        onCopyText: @escaping (String) -> Void,
        onExpandOCR: @escaping (String, URL) -> Void,
        onSaveImage: @escaping (URL) -> Void,
        onFastTranslate: @escaping (NSImage?, [OCRTextBlock], String) -> Void,
        onAIAction: @escaping (AITaskKind, String, NSImage?) -> Void
    ) {
        dismissImmediately(cleanupOldTemp: true)

        let aiConfig = ExternalToolManager.loadPreferences().effectiveAIConfig
        self.aiReady = aiConfig.isReady
        self.aiVisionEnabled = aiConfig.isReady && aiConfig.mode == .api && aiConfig.visionEnabled

        self.currentTempFileURL = tempFileURL
        self.currentImage = image
        self.currentImagePixelSize = Self.pixelSize(of: image)
        self.saveDirectory = saveDirectory
        self.recognizedText = nil
        self.recognizedBlocks = []
        self.onCopyTextHandler = onCopyText
        self.onExpandOCRHandler = onExpandOCR
        self.onSaveImageHandler = onSaveImage
        self.onFastTranslateHandler = onFastTranslate
        self.onAIActionHandler = onAIAction
        self.isFadingOut = false
        self.totalDuration = 4.2
        self.remainingDuration = 4.2
        self.shownAt = Date()
        self.anchorMousePoint = NSEvent.mouseLocation
        self.ocrActionButtons = []
        self.aiExplainButton = nil

        let container = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 340, height: 200))
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 15
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 0.75
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        self.effectContainer = container

        // 上方清晰大预览图容器
        let pBox = NSView()
        pBox.wantsLayer = true
        pBox.layer?.cornerRadius = 9
        pBox.layer?.masksToBounds = true
        pBox.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.26).cgColor
        pBox.layer?.borderWidth = 0.6
        pBox.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        container.addSubview(pBox)
        self.previewBox = pBox

        let pImgView = NSImageView()
        pImgView.image = image
        pImgView.imageScaling = .scaleProportionallyUpOrDown
        pBox.addSubview(pImgView)
        self.previewImageView = pImgView

        // 右上角极轻像素尺寸角标（如 840 × 420）
        let wInt = Int(round(currentImagePixelSize.width))
        let hInt = Int(round(currentImagePixelSize.height))
        let badge = NSTextField(labelWithString: " \(wInt) × \(hInt) ")
        badge.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        badge.textColor = NSColor.white.withAlphaComponent(0.92)
        badge.drawsBackground = true
        badge.backgroundColor = NSColor.black.withAlphaComponent(0.55)
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 5
        badge.layer?.masksToBounds = true
        badge.sizeToFit()
        pBox.addSubview(badge)
        self.sizeBadgeLabel = badge

        // 上下区极细分割线
        let hDiv = NSView()
        hDiv.wantsLayer = true
        hDiv.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
        container.addSubview(hDiv)
        self.dividerView = hDiv

        // 下方极简通透图标工具条
        let hintLbl = NSTextField(labelWithString: "已复制 · 识字中…")
        hintLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        hintLbl.textColor = .secondaryLabelColor
        hintLbl.setContentHuggingPriority(.required, for: .horizontal)
        self.ocrHintLabel = hintLbl

        let copyTextBtn = PillIconButton(
            symbol: "doc.on.clipboard",
            title: "提字",
            tint: NSColor(calibratedRed: 0.28, green: 0.78, blue: 1.0, alpha: 1),
            tooltip: "复制识别到的全部文字",
            target: self,
            action: #selector(handleCopyText)
        )
        copyTextBtn.isHidden = true

        let translateBtn = PillIconButton(
            symbol: "character.book.closed",
            title: "翻译",
            tint: NSColor(calibratedRed: 0.36, green: 0.64, blue: 1.0, alpha: 1),
            tooltip: L("翻译图中文字（支持原图覆译）", "Translate text in image (overlay supported)"),
            target: self,
            action: #selector(handleFastTranslate)
        )
        translateBtn.isHidden = true

        let editBtn = PillIconButton(
            symbol: "text.viewfinder",
            title: "全文",
            tint: .labelColor,
            tooltip: "在编辑窗口中查看/划选/导出文字",
            target: self,
            action: #selector(handleExpandOCR)
        )
        editBtn.isHidden = true

        self.ocrActionButtons = [copyTextBtn, translateBtn, editBtn]

        var rowViews: [NSView] = [hintLbl, copyTextBtn, translateBtn, editBtn]

        if self.aiReady {
            let explainBtn = PillIconButton(
                symbol: "sparkles",
                title: "解释",
                tint: NSColor(calibratedRed: 0.78, green: 0.54, blue: 1.0, alpha: 1),
                tooltip: "用 AI 解释报错、代码或文档内容",
                target: self,
                action: #selector(handleAIExplain)
            )
            explainBtn.isHidden = !self.aiVisionEnabled
            self.aiExplainButton = explainBtn
            rowViews.append(explainBtn)
        }

        let pinBtn = PillIconButton(
            symbol: "pin",
            title: "钉住",
            tint: NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.24, alpha: 1),
            tooltip: "将截图置顶贴在桌面上对照查看（支持滚轮缩放，双击关闭）",
            target: self,
            action: #selector(handlePinImage)
        )

        let saveTitle = (saveDirectory.lastPathComponent == "Desktop") ? "保存" : "存此处"
        let saveBtn = PillIconButton(
            symbol: "arrow.down.to.line",
            title: saveTitle,
            tint: NSColor(calibratedRed: 0.25, green: 0.87, blue: 0.48, alpha: 1),
            tooltip: "将截图保存为 PNG 文件",
            target: self,
            action: #selector(handleSave)
        )

        let closeBtn = PillIconButton(
            symbol: "xmark",
            title: nil,
            tint: .secondaryLabelColor,
            tooltip: "关闭（点外部也会自动消失）",
            target: self,
            action: #selector(handleClose)
        )

        rowViews.append(contentsOf: [pinBtn, saveBtn, makeVerticalDivider(), closeBtn])

        let stack = NSStackView(views: rowViews)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 3
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 8, bottom: 7, right: 8)
        container.addSubview(stack)
        self.buttonRowStack = stack

        // 底部 2px 极细倒计时微光条
        let barTrack = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 2))
        barTrack.wantsLayer = true
        barTrack.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        container.addSubview(barTrack)
        self.progressTrackView = barTrack

        let barFill = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 2))
        barFill.wantsLayer = true
        barFill.layer?.backgroundColor = NSColor(calibratedRed: 0.25, green: 0.68, blue: 1.0, alpha: 0.9).cgColor
        barTrack.addSubview(barFill)
        self.progressFillView = barFill

        let hudPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = true
        hudPanel.level = .floating
        hudPanel.isMovableByWindowBackground = true
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hudPanel.contentView = container

        self.panel = hudPanel
        layoutPanel(initialPlacement: true)

        hudPanel.alphaValue = 0
        hudPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            hudPanel.animator().alphaValue = 1
        }

        startCountdownAndMonitors()
    }

    private func makeVerticalDivider() -> NSView {
        let sep = NSView()
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.widthAnchor.constraint(equalToConstant: 1).isActive = true
        sep.heightAnchor.constraint(equalToConstant: 18).isActive = true
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        return sep
    }

    private static func pixelSize(of image: NSImage) -> NSSize {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return NSSize(width: cg.width, height: cg.height)
        }
        return image.size
    }

    /// 计算「上方清晰预览图 + 下方工具条」自适应尺寸并贴近鼠标松手处定位
    private func layoutPanel(initialPlacement: Bool) {
        guard let hudPanel = panel,
              let stack = buttonRowStack,
              let container = effectContainer,
              let pBox = previewBox,
              let pImgView = previewImageView else { return }

        stack.layoutSubtreeIfNeeded()
        let barFitWidth = ceil(stack.fittingSize.width)
        let newWidth = max(barFitWidth, 300)

        // 根据截图真实纵横比计算清晰且克制的预览区高度（104 ~ 210 px）
        let imgW = max(currentImagePixelSize.width, 1)
        let imgH = max(currentImagePixelSize.height, 1)
        let innerPreviewW = newWidth - 20
        let naturalH = innerPreviewW * (imgH / imgW)
        let previewH = ceil(min(max(naturalH, 104), 210))

        let topPad: CGFloat = 10
        let midPad: CGFloat = 8
        let newHeight = topPad + previewH + midPad + 1 + toolbarHeight

        self.cardWidth = newWidth
        self.cardHeight = newHeight

        let screen = NSScreen.screens.first(where: { NSMouseInRect(anchorMousePoint, $0.frame, false) }) ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let targetOrigin: NSPoint
        if initialPlacement {
            var x = round(anchorMousePoint.x - newWidth / 2)
            x = min(max(x, vf.minX + 14), vf.maxX - newWidth - 14)

            var y = round(anchorMousePoint.y - newHeight - 14)
            if y < vf.minY + 14 {
                y = round(anchorMousePoint.y + 16)
            }
            y = min(max(y, vf.minY + 14), vf.maxY - newHeight - 14)
            targetOrigin = NSPoint(x: x, y: y)
        } else {
            let currentCenterX = hudPanel.frame.midX
            let currentTopY = hudPanel.frame.maxY
            var x = round(currentCenterX - newWidth / 2)
            x = min(max(x, vf.minX + 14), vf.maxX - newWidth - 14)
            var y = round(currentTopY - newHeight)
            y = min(max(y, vf.minY + 14), vf.maxY - newHeight - 14)
            targetOrigin = NSPoint(x: x, y: y)
        }

        hudPanel.setFrame(NSRect(origin: targetOrigin, size: NSSize(width: newWidth, height: newHeight)), display: true)
        container.frame = NSRect(x: 0, y: 0, width: newWidth, height: newHeight)
        container.maskImage = NSVisualEffectView.roundedMaskImage(
            size: NSSize(width: newWidth, height: newHeight),
            cornerRadius: 15
        )

        // 上方预览图
        pBox.frame = NSRect(x: 10, y: toolbarHeight + 1 + midPad, width: innerPreviewW, height: previewH)
        pImgView.frame = pBox.bounds.insetBy(dx: 4, dy: 4)
        if let badge = sizeBadgeLabel {
            badge.sizeToFit()
            let bw = badge.frame.width + 6
            let bh = badge.frame.height + 2
            badge.frame = NSRect(x: pBox.bounds.width - bw - 6, y: pBox.bounds.height - bh - 6, width: bw, height: bh)
        }

        // 分割线
        dividerView?.frame = NSRect(x: 10, y: toolbarHeight, width: newWidth - 20, height: 1)

        // 下方工具条居中铺开
        let barW = min(barFitWidth, newWidth)
        stack.frame = NSRect(x: round((newWidth - barW) / 2), y: 2, width: barW, height: toolbarHeight - 2)

        // 底部 2px 倒计时微光条
        progressTrackView?.frame = NSRect(x: 0, y: 0, width: newWidth, height: 2)
        let ratio = max(0, min(1, remainingDuration / max(totalDuration, 0.1)))
        progressFillView?.frame = NSRect(x: 0, y: 0, width: newWidth * CGFloat(ratio), height: 2)
    }

    private func startCountdownAndMonitors() {
        stopTimersAndMonitors()

        let dt: TimeInterval = 0.05
        let timer = Timer(timeInterval: dt, repeats: true) { [weak self] _ in
            guard let self = self, let hudPanel = self.panel, !self.isFadingOut else { return }
            let mouse = NSEvent.mouseLocation
            if NSMouseInRect(mouse, hudPanel.frame, false) {
                return
            }
            self.remainingDuration -= dt
            let ratio = max(0, min(1, self.remainingDuration / max(self.totalDuration, 0.1)))
            self.progressFillView?.frame.size.width = self.cardWidth * CGFloat(ratio)

            if self.remainingDuration <= 0 {
                self.fadeOutAndCleanup()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.tickTimer = timer

        self.outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, let hudPanel = self.panel, !self.isFadingOut else { return }
            if Date().timeIntervalSince(self.shownAt) < 0.35 { return }
            let mouse = NSEvent.mouseLocation
            if !NSMouseInRect(mouse, hudPanel.frame, false) {
                DispatchQueue.main.async {
                    self.fadeOutAndCleanup()
                }
            }
        }
    }

    private func stopTimersAndMonitors() {
        tickTimer?.invalidate()
        tickTimer = nil
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private func fadeOutAndCleanup() {
        guard !isFadingOut, let hudPanel = panel else { return }
        isFadingOut = true
        stopTimersAndMonitors()

        let tempToRemove = currentTempFileURL
        currentTempFileURL = nil
        currentImage = nil
        recognizedText = nil
        recognizedBlocks = []
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            hudPanel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            hudPanel.orderOut(nil)
            if self?.panel === hudPanel {
                self?.panel = nil
            }
            self?.isFadingOut = false
            if let url = tempToRemove {
                try? FileManager.default.removeItem(at: url)
            }
        })
    }

    private func dismissImmediately(cleanupOldTemp: Bool) {
        stopTimersAndMonitors()
        isFadingOut = false
        panel?.orderOut(nil)
        panel = nil
        if cleanupOldTemp, let old = currentTempFileURL {
            try? FileManager.default.removeItem(at: old)
        }
        currentTempFileURL = nil
        currentImage = nil
        recognizedText = nil
        recognizedBlocks = []
    }

    // MARK: - Actions

    @objc private func handleCopyText() {
        guard let text = recognizedText, !text.isEmpty else { return }
        let handler = onCopyTextHandler
        dismissImmediately(cleanupOldTemp: true)
        handler?(text)
    }

    @objc private func handleExpandOCR() {
        guard let text = recognizedText, !text.isEmpty else { return }
        let handler = onExpandOCRHandler
        let placeholder = saveDirectory.appendingPathComponent("\(ScreenshotManager.makeTimestampedFileName()).png")
        dismissImmediately(cleanupOldTemp: true)
        handler?(text, placeholder)
    }

    @objc private func handleFastTranslate() {
        let text = recognizedText ?? ""
        guard !text.isEmpty else { return }
        let img = currentImage
        let blocks = recognizedBlocks
        let handler = onFastTranslateHandler
        dismissImmediately(cleanupOldTemp: true)
        handler?(img, blocks, text)
    }

    @objc private func handleAIExplain() {
        let text = recognizedText ?? ""
        let imageToSend = aiVisionEnabled ? currentImage : nil
        guard !text.isEmpty || imageToSend != nil else { return }
        let handler = onAIActionHandler
        dismissImmediately(cleanupOldTemp: true)
        handler?(.explain, text, imageToSend)
    }

    @objc private func handlePinImage() {
        guard let image = currentImage else { return }
        let origin = panel?.frame.origin ?? anchorMousePoint
        dismissImmediately(cleanupOldTemp: true)

        let pinned = PinnedScreenshotPanel(image: image, near: origin) { [weak self] closed in
            self?.pinnedPanels.removeAll { $0 === closed }
        }
        pinnedPanels.append(pinned)
        pinned.orderFrontRegardless()
        ToastHUD.shared.show(
            message: "已钉在桌面最前",
            subtitle: "可拖动 · 滚轮缩放 · 双击或按 Esc 关闭",
            symbol: "pin.fill",
            tint: .systemOrange,
            duration: 1.6
        )
    }

    @objc private func handleSave() {
        guard let url = currentTempFileURL else { return }
        let handler = onSaveImageHandler
        dismissImmediately(cleanupOldTemp: false)
        handler?(url)
    }

    @objc private func handleClose() {
        fadeOutAndCleanup()
    }
}

/// 微信截图同款「置顶桌面贴图」：无边框阴影、可拖动、滚轮平滑缩放、双击或 Esc 关闭
private final class PinnedScreenshotPanel: NSPanel {
    private let onClosed: (PinnedScreenshotPanel) -> Void
    private let imageAspect: CGFloat

    init(image: NSImage, near origin: NSPoint, onClosed: @escaping (PinnedScreenshotPanel) -> Void) {
        self.onClosed = onClosed

        let rawSize: NSSize
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            rawSize = NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale)
        } else {
            rawSize = image.size
        }

        let maxW: CGFloat = 560
        let maxH: CGFloat = 440
        let ratio = min(1.0, min(maxW / max(rawSize.width, 1), maxH / max(rawSize.height, 1)))
        let initW = max(120, round(rawSize.width * ratio))
        let initH = max(80, round(rawSize.height * ratio))
        self.imageAspect = initW / max(initH, 1)

        super.init(
            contentRect: NSRect(x: origin.x, y: origin.y, width: initW, height: initH),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let box = PinnedImageContainerView(image: image) { [weak self] in
            self?.closePin()
        }
        box.frame = NSRect(x: 0, y: 0, width: initW, height: initH)
        box.autoresizingMask = [.width, .height]
        contentView = box
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            closePin()
            return
        }
        super.keyDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        guard abs(delta) > 0.1 else { return }
        let factor: CGFloat = delta > 0 ? 1.04 : 0.96
        let nextW = min(max(frame.width * factor, 120), 1200)
        let nextH = round(nextW / imageAspect)
        let cx = frame.midX
        let cy = frame.midY
        setFrame(NSRect(x: round(cx - nextW / 2), y: round(cy - nextH / 2), width: round(nextW), height: nextH), display: true)
    }

    private func closePin() {
        orderOut(nil)
        onClosed(self)
    }
}

private final class PinnedImageContainerView: NSView {
    private let onClose: () -> Void
    private let closeButton = NSButton()
    private var tracking: NSTrackingArea?

    init(image: NSImage, onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.borderWidth = 1.0
        layer?.borderColor = NSColor(calibratedRed: 0.25, green: 0.68, blue: 1.0, alpha: 0.85).cgColor

        let iv = NSImageView()
        iv.image = image
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iv)

        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "关闭贴图")
        closeButton.contentTintColor = NSColor.white.withAlphaComponent(0.92)
        closeButton.target = self
        closeButton.action = #selector(handleCloseTap)
        closeButton.isHidden = true
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(closeButton)

        NSLayoutConstraint.activate([
            iv.topAnchor.constraint(equalTo: topAnchor),
            iv.leadingAnchor.constraint(equalTo: leadingAnchor),
            iv.trailingAnchor.constraint(equalTo: trailingAnchor),
            iv.bottomAnchor.constraint(equalTo: bottomAnchor),

            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            closeButton.widthAnchor.constraint(equalToConstant: 20),
            closeButton.heightAnchor.constraint(equalToConstant: 20)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { closeButton.isHidden = false }
    override func mouseExited(with event: NSEvent) { closeButton.isHidden = true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onClose()
            return
        }
        super.mouseDown(with: event)
    }

    @objc private func handleCloseTap() { onClose() }
}

/// 现代无底框毛玻璃工具条图标按钮（平时完全通透，Hover 时亮起柔和半透明圆角底块）
private final class PillIconButton: NSView {
    private weak var targetObj: AnyObject?
    private let actionSel: Selector
    private var trackingArea: NSTrackingArea?
    private var isHovering = false
    private var isPressed = false

    init(
        symbol: String,
        title: String?,
        tint: NSColor,
        tooltip: String,
        target: AnyObject,
        action: Selector
    ) {
        self.targetObj = target
        self.actionSel = action
        super.init(frame: .zero)
        self.toolTip = tooltip
        self.translatesAutoresizingMaskIntoConstraints = false
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        self.layer?.masksToBounds = true

        let iconView = NSImageView()
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title ?? tooltip) {
            let cfg = NSImage.SymbolConfiguration(pointSize: title == nil ? 12.5 : 13, weight: .semibold)
            iconView.image = img.withSymbolConfiguration(cfg)
            iconView.contentTintColor = tint
        }
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(iconView)

        if let title = title, !title.isEmpty {
            let lbl = NSTextField(labelWithString: title)
            lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            lbl.textColor = .labelColor
            lbl.setContentHuggingPriority(.required, for: .horizontal)
            stack.addArrangedSubview(lbl)
        }

        addSubview(stack)
        let padH: CGFloat = (title == nil) ? 7 : 8
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padH),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padH),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingArea {
            removeTrackingArea(old)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        updateAppearance()
        NSCursor.pointingHand.push()
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        isPressed = false
        updateAppearance()
        NSCursor.pop()
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        updateAppearance()
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        updateAppearance()
        if inside, let target = targetObj {
            _ = target.perform(actionSel)
        }
    }

    private func updateAppearance() {
        if isPressed {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.22).cgColor
        } else if isHovering {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.13).cgColor
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }
}
