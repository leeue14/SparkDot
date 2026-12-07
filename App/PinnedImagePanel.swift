import Cocoa

// MARK: - In-Place Pinned Screenshot Panel（丝滑任意拖动 · 稳定居中缩放 · 双指捏合 · 右键全功能）

final class WeChatPinnedPanel: NSPanel {
    let onClosed: (WeChatPinnedPanel) -> Void
    let originalSize: NSSize
    let imageAspect: CGFloat
    var preciseCenter: NSPoint
    var preciseWidth: CGFloat

    init(
        image: NSImage,
        screenRect: NSRect,
        onAction: @escaping (CaptureFinishAction, NSImage) -> Void,
        onClosed: @escaping (WeChatPinnedPanel) -> Void
    ) {
        self.onClosed = onClosed
        let initW = max(screenRect.width, 64)
        let initH = max(screenRect.height, 48)
        self.originalSize = NSSize(width: initW, height: initH)
        self.imageAspect = max(screenRect.width, 1) / max(screenRect.height, 1)
        let initRect = NSRect(
            x: round(screenRect.midX - initW / 2),
            y: round(screenRect.midY - initH / 2),
            width: round(initW),
            height: round(initH)
        )
        self.preciseCenter = NSPoint(x: initRect.midX, y: initRect.midY)
        self.preciseWidth = initRect.width

        super.init(
            contentRect: initRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        isReleasedWhenClosed = false
        isMovable = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let box = WeChatPinnedContentView(
            image: image,
            onAction: onAction,
            onResetSize: { [weak self] in
                self?.resetToOriginalSize()
            },
            onClose: { [weak self] in
                self?.closePin()
            }
        )
        box.frame = NSRect(origin: .zero, size: initRect.size)
        box.autoresizingMask = [.width, .height]
        contentView = box
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            closePin()
            return
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "0" {
            resetToOriginalSize()
            return
        }
        super.keyDown(with: event)
    }

    /// 拖动结束后同步真实中心坐标，确保缩放永远围绕当前拖动后的位置原地展开
    func syncGeometryAfterDrag() {
        preciseCenter = NSPoint(x: frame.midX, y: frame.midY)
        preciseWidth = frame.width
    }

    /// 按增量比例原地平稳缩放（彻底消除触控板惯性乱窜与取整坐标漂移）
    func applyZoom(scaleMultiplier: CGFloat) {
        guard scaleMultiplier.isFinite, abs(scaleMultiplier - 1.0) > 0.0005 else { return }

        let activeScreen = screen ?? NSScreen.main
        let maxAllowedW = min((activeScreen?.visibleFrame.width ?? 1440) * 0.92, 1600)
        let maxAllowedH = (activeScreen?.visibleFrame.height ?? 900) * 0.90
        let maxW = max(min(maxAllowedW, maxAllowedH * imageAspect), 120)
        let minW: CGFloat = max(80, 60 * imageAspect)

        // 若用户刚拖动过窗口，同步当前中心点
        if abs(frame.midX - preciseCenter.x) > 1.5 || abs(frame.midY - preciseCenter.y) > 1.5 {
            preciseCenter = NSPoint(x: frame.midX, y: frame.midY)
            preciseWidth = frame.width
        }

        let targetW = min(max(preciseWidth * scaleMultiplier, minW), maxW)
        // 已抵边界时直接返回，绝不在边界处抖动或位移
        guard abs(targetW - preciseWidth) >= 0.5 else { return }

        preciseWidth = targetW
        let targetH = targetW / imageAspect
        let newW = round(targetW)
        let newH = round(targetH)
        let newX = round(preciseCenter.x - newW / 2)
        let newY = round(preciseCenter.y - newH / 2)

        setFrame(NSRect(x: newX, y: newY, width: newW, height: newH), display: true)
    }

    func resetToOriginalSize() {
        preciseCenter = NSPoint(x: frame.midX, y: frame.midY)
        preciseWidth = originalSize.width
        let newW = round(originalSize.width)
        let newH = round(originalSize.height)
        let newX = round(preciseCenter.x - newW / 2)
        let newY = round(preciseCenter.y - newH / 2)
        setFrame(NSRect(x: newX, y: newY, width: newW, height: newH), display: true)
    }

    override func scrollWheel(with event: NSEvent) {
        // 过滤触控板抬手后的惯性滑行事件，手指停缩放立刻停，绝不乱跑
        if !event.momentumPhase.isEmpty { return }
        let delta = event.scrollingDeltaY
        guard abs(delta) > 0.05 else { return }

        let step: CGFloat
        if event.hasPreciseScrollingDeltas {
            // 触控板连续细粒度缩放
            step = max(min(delta * 0.0045, 0.08), -0.08)
        } else {
            // 物理鼠标滚轮逐格缩放
            step = max(min(delta * 0.035, 0.12), -0.12)
        }
        applyZoom(scaleMultiplier: 1.0 + step)
    }

    override func magnify(with event: NSEvent) {
        let factor = max(min(1.0 + event.magnification, 1.25), 0.75)
        applyZoom(scaleMultiplier: factor)
    }

    func closePin() {
        orderOut(nil)
        onClosed(self)
    }
}

/// 不拦截鼠标事件的纯展示图片视图，确保整张贴图任意位置都能丝滑拖动与双击关闭
final class NonInteractivePinImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class WeChatPinnedContentView: NSView {
    let image: NSImage
    let onAction: (CaptureFinishAction, NSImage) -> Void
    let onResetSize: () -> Void
    let onClose: () -> Void
    let closeContainer = NSView()
    let closeButton = NSButton()
    var tracking: NSTrackingArea?

    init(
        image: NSImage,
        onAction: @escaping (CaptureFinishAction, NSImage) -> Void,
        onResetSize: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.image = image
        self.onAction = onAction
        self.onResetSize = onResetSize
        self.onClose = onClose
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.borderWidth = 1.25
        layer?.borderColor = NSColor(calibratedRed: 0.16, green: 0.80, blue: 0.42, alpha: 0.92).cgColor

        let iv = NonInteractivePinImageView()
        iv.image = image
        iv.imageScaling = .scaleAxesIndependently
        iv.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iv)

        // 深色半透明圆形底垫 + 高对比度白色 ×，在纯白截图上也清晰可见
        closeContainer.wantsLayer = true
        closeContainer.layer?.cornerRadius = 11
        closeContainer.layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.72).cgColor
        closeContainer.layer?.borderWidth = 0.6
        closeContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        closeContainer.isHidden = true
        closeContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(closeContainer)

        closeButton.isBordered = false
        if let sym = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("关闭贴图", "Close Pin")) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .bold)
            let colorCfg = NSImage.SymbolConfiguration(paletteColors: [.white])
            closeButton.image = sym.withSymbolConfiguration(cfg.applying(colorCfg)) ?? sym
        }
        closeButton.target = self
        closeButton.action = #selector(handleCloseTap)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeContainer.addSubview(closeButton)

        NSLayoutConstraint.activate([
            iv.topAnchor.constraint(equalTo: topAnchor),
            iv.leadingAnchor.constraint(equalTo: leadingAnchor),
            iv.trailingAnchor.constraint(equalTo: trailingAnchor),
            iv.bottomAnchor.constraint(equalTo: bottomAnchor),

            closeContainer.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            closeContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            closeContainer.widthAnchor.constraint(equalToConstant: 22),
            closeContainer.heightAnchor.constraint(equalToConstant: 22),

            closeButton.topAnchor.constraint(equalTo: closeContainer.topAnchor),
            closeButton.leadingAnchor.constraint(equalTo: closeContainer.leadingAnchor),
            closeButton.trailingAnchor.constraint(equalTo: closeContainer.trailingAnchor),
            closeButton.bottomAnchor.constraint(equalTo: closeContainer.bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { closeContainer.isHidden = false }
    override func mouseExited(with event: NSEvent) { closeContainer.isHidden = true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onClose()
            return
        }
        // 激活键盘焦点（让 Esc / ⌘0 立即可用）并交由系统原生窗口拖动引擎丝滑移动
        window?.makeKey()
        window?.performDrag(with: event)
        (window as? WeChatPinnedPanel)?.syncGeometryAfterDrag()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(title: "")
        let copyImg = NSMenuItem(title: L("复制图片", "Copy Image"), action: #selector(pinCopyImage), keyEquivalent: "")
        copyImg.target = self
        menu.addItem(copyImg)

        let ocrItem = NSMenuItem(title: L("提取文字（复制）", "Extract Text (Copy)"), action: #selector(pinExtractOCR), keyEquivalent: "")
        ocrItem.target = self
        menu.addItem(ocrItem)

        let expandItem = NSMenuItem(title: L("打开全文编辑窗…", "Open OCR Editor…"), action: #selector(pinExpandOCR), keyEquivalent: "")
        expandItem.target = self
        menu.addItem(expandItem)

        let transItem = NSMenuItem(title: L("翻译", "Translate"), action: #selector(pinTranslate), keyEquivalent: "")
        transItem.target = self
        menu.addItem(transItem)

        if ExternalToolManager.loadPreferences().effectiveAIConfig.isReady {
            let aiItem = NSMenuItem(title: L("AI 解释", "AI Explain"), action: #selector(pinAIExplain), keyEquivalent: "")
            aiItem.target = self
            menu.addItem(aiItem)
        }

        let saveItem = NSMenuItem(title: L("保存为 PNG…", "Save as PNG…"), action: #selector(pinSaveImage), keyEquivalent: "")
        saveItem.target = self
        menu.addItem(saveItem)

        menu.addItem(.separator())

        let resetItem = NSMenuItem(title: L("还原 100% 大小 (⌘0)", "Reset to 100% (⌘0)"), action: #selector(pinResetSize), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        let closeItem = NSMenuItem(title: L("关闭贴图", "Close Pin"), action: #selector(handleCloseTap), keyEquivalent: "")
        closeItem.target = self
        menu.addItem(closeItem)
        return menu
    }

    @objc func pinCopyImage() { onAction(.copyImage, image) }
    @objc func pinExtractOCR() { onAction(.extractOCR, image) }
    @objc func pinExpandOCR() { onAction(.expandOCR, image) }
    @objc func pinTranslate() { onAction(.fastTranslate, image) }
    @objc func pinAIExplain() { onAction(.aiExplain, image) }
    @objc func pinSaveImage() { onAction(.saveImage, image) }
    @objc func pinResetSize() { onResetSize() }
    @objc func handleCloseTap() { onClose() }
}
