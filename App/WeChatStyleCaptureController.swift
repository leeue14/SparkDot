import Cocoa

/// 微信截图同款「全屏原位冻结框选」截图引擎：
/// - 1:1 Retina 原画定格不动，四周微暗，选框内高清透亮
/// - 支持双屏、8 手柄微调大小、整体拖动选框、矩形框 / 箭头 / 马赛克标注 + ⌘Z 撤销
/// - 选框正下方紧贴极简毛玻璃图标条（提字 / 翻译 / AI 解释 / 钉住原地贴图 / 保存 / × / ✓）
/// - 回车 / 双击 / ✓ 复制图片退出，Esc / 右键秒退，无倒计时压迫感
final class WeChatStyleCaptureController: NSObject {
    static let shared = WeChatStyleCaptureController()

    enum StartMode {
        case standard
        case instantTranslate
    }

    struct Callbacks {
        let saveDirectory: URL
        let onCopiedImage: (NSImage) -> Void
        let onSavedImage: (URL) -> Void
        let onCopyOCRText: (String) -> Void
        let onExpandOCR: (String, URL) -> Void
        let onFastTranslate: (NSImage, [OCRTextBlock], String, NSRect) -> Void
        let onAIExplain: (String, NSImage?) -> Void
    }

    var overlayWindows: [CaptureFreezeWindow] = []
    var pinnedPanels: [WeChatPinnedPanel] = []
    var callbacks: Callbacks?
    var currentStartMode: StartMode = .standard
    var isActive = false

    override init() { super.init() }

    /// 启动微信同款全屏原位冻结截图（支持 .instantTranslate 松手自动原位覆译模式）
    func startCapture(mode: StartMode = .standard, callbacks: Callbacks) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.isActive else { return }
            self.isActive = true
            self.currentStartMode = mode
            self.callbacks = callbacks
            self.captureAllScreensAndPresent()
        }
    }

    func captureAllScreensAndPresent() {
        let screens = NSScreen.screens
        guard let primaryScreen = screens.first else {
            isActive = false
            return
        }
        let primaryHeight = primaryScreen.frame.height
        // 预先抓取当前屏幕上的可见窗口矩形（Cocoa 坐标），用于未拖动时悬停自动识别窗口
        let visibleWindowRects = Self.captureVisibleWindowRects(primaryHeight: primaryHeight)

        struct ScreenSnap {
            let screen: NSScreen
            let image: NSImage
        }

        let group = DispatchGroup()
        let lock = NSLock()
        var snaps: [ScreenSnap] = []

        for (idx, screen) in screens.enumerated() {
            group.enter()
            let frame = screen.frame
            let cgX = Int(round(frame.minX))
            let cgY = Int(round(primaryHeight - frame.maxY))
            let cgW = Int(round(frame.width))
            let cgH = Int(round(frame.height))
            let tmpPath = NSTemporaryDirectory() + "sparkdot_freeze_\(UUID().uuidString)_\(idx).png"

            DispatchQueue.global(qos: .userInitiated).async {
                defer {
                    try? FileManager.default.removeItem(atPath: tmpPath)
                    group.leave()
                }
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                proc.arguments = ["-x", "-R", "\(cgX),\(cgY),\(cgW),\(cgH)", tmpPath]
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                if (try? proc.run()) != nil {
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0, let img = NSImage(contentsOfFile: tmpPath) {
                        lock.lock()
                        snaps.append(ScreenSnap(screen: screen, image: img))
                        lock.unlock()
                    }
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            guard !snaps.isEmpty else {
                self.isActive = false
                ToastHUD.shared.show(
                    message: L("未能捕获屏幕画面", "Failed to Capture Screen"),
                    subtitle: L("请在「系统设置 → 隐私与安全性 → 录屏与系统录音」开启 \(L10n.brandEnglishName)", "Grant Screen Recording permission to \(L10n.brandEnglishName) in System Settings"),
                    symbol: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    duration: 2.4
                )
                return
            }

            self.overlayWindows.forEach { $0.orderOut(nil) }
            self.overlayWindows.removeAll()

            let aiCfg = ExternalToolManager.loadPreferences().effectiveAIConfig
            let aiReady = aiCfg.isReady
            let saveTitle = (self.callbacks?.saveDirectory.lastPathComponent == "Desktop")
                ? L("保存", "Save")
                : L("存此处", "Save")

            let mouseLoc = NSEvent.mouseLocation
            var activeMouseWin: CaptureFreezeWindow?

            for snap in snaps {
                let win = CaptureFreezeWindow(
                    screen: snap.screen,
                    screenshot: snap.image,
                    windowRects: visibleWindowRects,
                    aiReady: aiReady,
                    saveTitle: saveTitle,
                    startMode: self.currentStartMode,
                    onSelectionStarted: { [weak self] activeWin in
                        self?.clearOtherScreenSelections(except: activeWin)
                    },
                    onAction: { [weak self] action, croppedImage, screenRect in
                        self?.handleCaptureAction(action, image: croppedImage, screenRect: screenRect)
                    },
                    onCancel: { [weak self] in
                        self?.dismissOverlays()
                    }
                )
                self.overlayWindows.append(win)
                win.orderFrontRegardless()
                if NSMouseInRect(mouseLoc, snap.screen.frame, false) {
                    activeMouseWin = win
                }
            }

            NSApp.activate(ignoringOtherApps: true)
            (activeMouseWin ?? self.overlayWindows.first)?.makeKeyAndOrderFront(nil)
            NSCursor.crosshair.set()
        }
    }

    func clearOtherScreenSelections(except activeWin: CaptureFreezeWindow) {
        for win in overlayWindows where win !== activeWin {
            win.clearSelection()
        }
    }

    func dismissOverlays() {
        for win in overlayWindows {
            win.orderOut(nil)
        }
        overlayWindows.removeAll()
        NSCursor.arrow.set()
        isActive = false
    }

    func handleCaptureAction(_ action: CaptureFinishAction, image: NSImage, screenRect: NSRect) {
        let cb = self.callbacks
        dismissOverlays()

        switch action {
        case .copyImage:
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([image])
            cb?.onCopiedImage(image)

        case .saveImage:
            guard let dir = cb?.saveDirectory else { return }
            let dest = FileCreationHelper.uniqueURL(
                in: dir,
                baseName: ScreenshotManager.makeTimestampedFileName(),
                ext: "png"
            )
            if let pngData = Self.pngData(from: image) {
                do {
                    try pngData.write(to: dest, options: .atomic)
                    cb?.onSavedImage(dest)
                } catch {
                    ToastHUD.shared.show(
                        message: L("保存截图失败", "Failed to Save Screenshot"),
                        subtitle: error.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange
                    )
                }
            }

        case .pinImage:
            // 原地变成置顶桌面贴图，且右键贴图仍可随时复制、提字、翻译、保存
            let pinned = WeChatPinnedPanel(
                image: image,
                screenRect: screenRect,
                onAction: { [weak self] pinAct, img in
                    self?.handleCaptureAction(pinAct, image: img, screenRect: screenRect)
                },
                onClosed: { [weak self] closed in
                    self?.pinnedPanels.removeAll { $0 === closed }
                }
            )
            pinnedPanels.append(pinned)
            pinned.orderFrontRegardless()
            ToastHUD.shared.show(
                message: L("已钉在桌面最前", "Pinned on Screen"),
                subtitle: L("拖动 · 滚轮缩放 · 右键提字/翻译/保存 · 双击关闭", "Drag · Scroll to Zoom · Right-Click for Actions · Double-Click to Close"),
                symbol: "pin.fill",
                tint: .systemOrange,
                duration: 1.8
            )

        case .extractOCR:
            runOCROnImage(image) { result in
                switch result {
                case .success(let blocks):
                    let text = blocks.map(\.text).joined(separator: "\n")
                    cb?.onCopyOCRText(text)
                case .failure(let err):
                    ToastHUD.shared.show(
                        message: L("未识别到文字", "No Text Found"),
                        subtitle: err.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange
                    )
                }
            }

        case .expandOCR:
            runOCROnImage(image) { result in
                switch result {
                case .success(let blocks):
                    let text = blocks.map(\.text).joined(separator: "\n")
                    let saveDir = cb?.saveDirectory ?? AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
                    let placeholder = saveDir.appendingPathComponent("\(ScreenshotManager.makeTimestampedFileName()).png")
                    cb?.onExpandOCR(text, placeholder)
                case .failure(let err):
                    ToastHUD.shared.show(
                        message: L("未识别到文字", "No Text Found"),
                        subtitle: err.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange
                    )
                }
            }

        case .fastTranslate:
            runOCROnImage(image) { result in
                switch result {
                case .success(let blocks):
                    let text = blocks.map(\.text).joined(separator: "\n")
                    cb?.onFastTranslate(image, blocks, text, screenRect)
                case .failure(let err):
                    ToastHUD.shared.show(
                        message: L("未识别到可翻译文字", "No Translatable Text Found"),
                        subtitle: err.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange
                    )
                }
            }

        case .aiExplain:
            let aiCfg = ExternalToolManager.loadPreferences().effectiveAIConfig
            let sendImg: NSImage? = (aiCfg.mode == .api && aiCfg.visionEnabled) ? image : nil
            runOCROnImage(image) { result in
                let text: String
                switch result {
                case .success(let blocks):
                    text = blocks.map(\.text).joined(separator: "\n")
                case .failure:
                    text = ""
                }
                if text.isEmpty && sendImg == nil {
                    ToastHUD.shared.show(
                        message: L("未识别到文字", "No Text Found"),
                        subtitle: L("纯图片要先在「设置 → AI」里打开「允许识图」", "Turn on Enable Vision Input in Settings → AI first"),
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange
                    )
                    return
                }
                cb?.onAIExplain(text, sendImg)
            }
        }
    }

    func runOCROnImage(_ image: NSImage, completion: @escaping (Result<[OCRTextBlock], Error>) -> Void) {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sparkdot_ocr_crop_\(UUID().uuidString).png")
        guard let data = Self.pngData(from: image), (try? data.write(to: tmp)) != nil else {
            completion(.failure(LocalOCRError.unreadableImage))
            return
        }
        LocalOCR.recognizeBlocks(from: tmp) { result in
            try? FileManager.default.removeItem(at: tmp)
            completion(result)
        }
    }

    static func pngData(from image: NSImage) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        return rep.representation(using: .png, properties: [:])
    }

    /// 采集当前屏幕上所有常规应用窗口矩形（转为 Cocoa 坐标系，按前后顺序排列）
    static func captureVisibleWindowRects(primaryHeight: CGFloat) -> [NSRect] {
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let myPID = ProcessInfo.processInfo.processIdentifier
        var rects: [NSRect] = []
        for info in infoList {
            let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0 else { continue }
            let pid = (info[kCGWindowOwnerPID as String] as? Int32) ?? 0
            if pid == myPID { continue }
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            if alpha <= 0.05 { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  cgRect.width >= 60, cgRect.height >= 40 else { continue }
            // CG（左上原点）转 Cocoa（左下原点）
            let cocoaY = primaryHeight - cgRect.maxY
            rects.append(NSRect(x: cgRect.minX, y: cocoaY, width: cgRect.width, height: cgRect.height))
        }
        return rects
    }
}

// MARK: - Types

enum CaptureFinishAction {
    case copyImage
    case saveImage
    case pinImage
    case extractOCR
    case expandOCR
    case fastTranslate
    case aiExplain
}

enum CaptureAnnotationTool: Equatable {
    case none
    case rect
    case ellipse
    case arrow
    case mosaic
}

enum CaptureAnnotation {
    case rect(NSRect, NSColor)
    case ellipse(NSRect, NSColor)
    case arrow(NSPoint, NSPoint, NSColor)
    case mosaicRect(NSRect)
    case mosaic([NSPoint], CGFloat)
}

// MARK: - Per-Screen Freeze Overlay Window

final class CaptureFreezeWindow: NSWindow {
    let canvasView: CaptureFreezeCanvasView
    let onCancel: () -> Void

    init(
        screen: NSScreen,
        screenshot: NSImage,
        windowRects: [NSRect],
        aiReady: Bool,
        saveTitle: String,
        startMode: WeChatStyleCaptureController.StartMode,
        onSelectionStarted: @escaping (CaptureFreezeWindow) -> Void,
        onAction: @escaping (CaptureFinishAction, NSImage, NSRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onCancel = onCancel
        self.canvasView = CaptureFreezeCanvasView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            screenshot: screenshot,
            screenFrame: screen.frame,
            windowRects: windowRects,
            aiReady: aiReady,
            saveTitle: saveTitle,
            startMode: startMode,
            onAction: onAction,
            onCancel: onCancel
        )

        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        level = .screenSaver
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        acceptsMouseMovedEvents = true
        contentView = canvasView

        canvasView.onSelectionStarted = { [weak self] in
            guard let self = self else { return }
            onSelectionStarted(self)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func clearSelection() {
        canvasView.clearSelection()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onCancel()
            return
        }
        if event.keyCode == 36 || event.keyCode == 76 { // Enter / Return
            canvasView.commitCopyIfReady()
            return
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "c" {
            canvasView.commitCopyIfReady()
            return
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" {
            canvasView.undoAnnotation()
            return
        }
        if !event.modifierFlags.contains(.command),
           !event.modifierFlags.contains(.control),
           !event.modifierFlags.contains(.option),
           event.charactersIgnoringModifiers?.lowercased() == "t" {
            canvasView.commitFastTranslateIfReady()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - Interactive Selection + Annotation Canvas + Floating Toolbar

final class CaptureFreezeCanvasView: NSView {
    enum DragMode {
        case none
        case creating(anchor: NSPoint)
        case movingSelection(startMouse: NSPoint, origRect: NSRect)
        case resizing(handle: Int, origRect: NSRect)
        case drawingRect(anchor: NSPoint)
        case drawingEllipse(anchor: NSPoint)
        case drawingArrow(start: NSPoint)
        case drawingMosaicRect(anchor: NSPoint)
        case drawingMosaic
    }

    let screenshot: NSImage
    let screenshotCG: CGImage?
    let screenFrame: NSRect
    let localWindowRects: [NSRect]
    let aiReady: Bool
    let saveTitle: String
    let startMode: WeChatStyleCaptureController.StartMode
    let onAction: (CaptureFinishAction, NSImage, NSRect) -> Void
    let onCancel: () -> Void
    var onSelectionStarted: (() -> Void)?

    var hoveredWindowRect: NSRect = .zero
    var selectionRect: NSRect = .zero
    var dragMode: DragMode = .none
    var activeTool: CaptureAnnotationTool = .none
    var annotations: [CaptureAnnotation] = []
    var draftAnnotation: CaptureAnnotation?

    let toolbarView = NSVisualEffectView()
    let hoverTipContainer = NSView()
    let hoverTipLabel = NSTextField(labelWithString: "")
    var toolButtons: [CaptureAnnotationTool: ToolbarIconButton] = [:]
    var undoButton: ToolbarIconButton?

    let drawRed = NSColor(calibratedRed: 0.96, green: 0.24, blue: 0.24, alpha: 1.0)

    init(
        frame: NSRect,
        screenshot: NSImage,
        screenFrame: NSRect,
        windowRects: [NSRect],
        aiReady: Bool,
        saveTitle: String,
        startMode: WeChatStyleCaptureController.StartMode,
        onAction: @escaping (CaptureFinishAction, NSImage, NSRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.screenshot = screenshot
        self.screenshotCG = screenshot.cgImage(forProposedRect: nil, context: nil, hints: nil)
        self.screenFrame = screenFrame
        // 将全局窗口矩形裁剪并转换为本屏本地坐标
        self.localWindowRects = windowRects.compactMap { globalRect in
            let inter = globalRect.intersection(screenFrame)
            guard !inter.isNull, inter.width >= 40, inter.height >= 40 else { return nil }
            return NSRect(
                x: inter.minX - screenFrame.minX,
                y: inter.minY - screenFrame.minY,
                width: inter.width,
                height: inter.height
            )
        }
        self.aiReady = aiReady
        self.saveTitle = saveTitle
        self.startMode = startMode
        self.onAction = onAction
        self.onCancel = onCancel
        super.init(frame: frame)
        setupToolbar()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }


    // MARK: - Mouse Handling

    override func mouseMoved(with event: NSEvent) {
        guard selectionRect.width < 4, case .none = dragMode else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let hit = localWindowRects.first(where: { $0.contains(pt) }) ?? .zero
        if hit != hoveredWindowRect {
            hoveredWindowRect = hit
            needsDisplay = true
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        // 若正在标注模式，右键先退出标注防误丢画稿；再次右键再取消截图
        if activeTool != .none {
            toggleTool(activeTool)
            return
        }
        onCancel()
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)

        // 点击在悬浮工具条上时交给子按钮处理
        if !toolbarView.isHidden && toolbarView.frame.contains(pt) {
            return
        }

        // 双击选框内直接完成复制（微信同款肌肉记忆）
        if event.clickCount == 2 && activeTool == .none && selectionRect.width >= 4 && selectionRect.contains(pt) {
            finish(with: .copyImage)
            return
        }

        if selectionRect.width >= 4 && selectionRect.height >= 4 {
            // 1. 优先检查 8 个缩放手柄
            if let handleIdx = hitTestHandle(at: pt) {
                dragMode = .resizing(handle: handleIdx, origRect: selectionRect)
                toolbarView.isHidden = true
                return
            }

            // 2. 在选框内且开启了标注工具 → 画标注
            if selectionRect.contains(pt) && activeTool != .none {
                hoverTipContainer.isHidden = true
                switch activeTool {
                case .rect:
                    dragMode = .drawingRect(anchor: pt)
                    draftAnnotation = .rect(NSRect(origin: pt, size: .zero), drawRed)
                case .ellipse:
                    dragMode = .drawingEllipse(anchor: pt)
                    draftAnnotation = .ellipse(NSRect(origin: pt, size: .zero), drawRed)
                case .arrow:
                    dragMode = .drawingArrow(start: pt)
                    draftAnnotation = .arrow(pt, pt, drawRed)
                case .mosaic:
                    if event.modifierFlags.contains(.shift) {
                        dragMode = .drawingMosaic
                        draftAnnotation = .mosaic([pt], 22)
                    } else {
                        dragMode = .drawingMosaicRect(anchor: pt)
                        draftAnnotation = .mosaicRect(NSRect(origin: pt, size: .zero))
                    }
                case .none:
                    break
                }
                needsDisplay = true
                return
            }

            // 3. 在选框内且未选标注工具 → 平移选框
            if selectionRect.contains(pt) {
                dragMode = .movingSelection(startMouse: pt, origRect: selectionRect)
                toolbarView.isHidden = true
                return
            }
        }

        // 4. 在空白处按下 → 重新框选
        onSelectionStarted?()
        annotations.removeAll()
        draftAnnotation = nil
        activeTool = .none
        for (_, btn) in toolButtons { btn.setSelected(false) }
        selectionRect = NSRect(origin: pt, size: .zero)
        dragMode = .creating(anchor: pt)
        toolbarView.isHidden = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = clampToBounds(convert(event.locationInWindow, from: nil))

        switch dragMode {
        case .creating(let anchor):
            selectionRect = normalizedRect(from: anchor, to: pt)
            needsDisplay = true

        case .movingSelection(let startMouse, let origRect):
            let dx = pt.x - startMouse.x
            let dy = pt.y - startMouse.y
            var next = origRect.offsetBy(dx: dx, dy: dy)
            next.origin.x = min(max(next.origin.x, 0), bounds.width - next.width)
            next.origin.y = min(max(next.origin.y, 0), bounds.height - next.height)
            selectionRect = next
            needsDisplay = true

        case .resizing(let handle, let origRect):
            selectionRect = resizedRect(from: origRect, handle: handle, to: pt)
            needsDisplay = true

        case .drawingRect(let anchor):
            let clamped = clampToRect(pt, inside: selectionRect)
            draftAnnotation = .rect(normalizedRect(from: anchor, to: clamped), drawRed)
            needsDisplay = true

        case .drawingEllipse(let anchor):
            let clamped = clampToRect(pt, inside: selectionRect)
            draftAnnotation = .ellipse(normalizedRect(from: anchor, to: clamped), drawRed)
            needsDisplay = true

        case .drawingArrow(let start):
            let clamped = clampToRect(pt, inside: selectionRect)
            draftAnnotation = .arrow(start, clamped, drawRed)
            needsDisplay = true

        case .drawingMosaicRect(let anchor):
            let clamped = clampToRect(pt, inside: selectionRect)
            draftAnnotation = .mosaicRect(normalizedRect(from: anchor, to: clamped))
            needsDisplay = true

        case .drawingMosaic:
            let clamped = clampToRect(pt, inside: selectionRect)
            if case .mosaic(var pts, let w) = draftAnnotation {
                if let last = pts.last {
                    let dist = hypot(clamped.x - last.x, clamped.y - last.y)
                    if dist >= 2 {
                        // 相邻采样点间按 3pt 步长密集插值，手刷再快也绝不留缝隙
                        let steps = max(1, Int(ceil(dist / 3.0)))
                        for s in 1...steps {
                            let t = CGFloat(s) / CGFloat(steps)
                            pts.append(NSPoint(
                                x: last.x + (clamped.x - last.x) * t,
                                y: last.y + (clamped.y - last.y) * t
                            ))
                        }
                        draftAnnotation = .mosaic(pts, w)
                        needsDisplay = true
                    }
                }
            }

        case .none:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragMode = .none }
        switch dragMode {
        case .creating:
            if selectionRect.width >= 4 && selectionRect.height >= 4 {
                hoveredWindowRect = .zero
                if startMode == .instantTranslate {
                    finish(with: .fastTranslate)
                    return
                }
                positionToolbar()
            } else if hoveredWindowRect.width >= 20 && hoveredWindowRect.height >= 20 {
                // 单击未拖动：自动选中鼠标悬停的整个应用窗口（微信同款一键选窗）
                selectionRect = hoveredWindowRect
                hoveredWindowRect = .zero
                if startMode == .instantTranslate {
                    finish(with: .fastTranslate)
                    return
                }
                positionToolbar()
            } else {
                selectionRect = .zero
                toolbarView.isHidden = true
            }
            needsDisplay = true

        case .movingSelection, .resizing:
            if selectionRect.width >= 4 && selectionRect.height >= 4 {
                positionToolbar()
            } else {
                selectionRect = .zero
                toolbarView.isHidden = true
            }
            needsDisplay = true

        case .drawingRect(let anchor):
            let endPt = clampToRect(convert(event.locationInWindow, from: nil), inside: selectionRect)
            let finalRect = normalizedRect(from: anchor, to: endPt)
            if finalRect.width >= 2 || finalRect.height >= 2 {
                annotations.append(.rect(finalRect, drawRed))
            }
            draftAnnotation = nil
            needsDisplay = true

        case .drawingEllipse(let anchor):
            let endPt = clampToRect(convert(event.locationInWindow, from: nil), inside: selectionRect)
            let finalRect = normalizedRect(from: anchor, to: endPt)
            if finalRect.width >= 2 || finalRect.height >= 2 {
                annotations.append(.ellipse(finalRect, drawRed))
            }
            draftAnnotation = nil
            needsDisplay = true

        case .drawingArrow(let start):
            let endPt = clampToRect(convert(event.locationInWindow, from: nil), inside: selectionRect)
            if hypot(endPt.x - start.x, endPt.y - start.y) >= 3 {
                annotations.append(.arrow(start, endPt, drawRed))
            }
            draftAnnotation = nil
            needsDisplay = true

        case .drawingMosaicRect(let anchor):
            // 松手瞬间用当前实时鼠标坐标重算最终马赛克框，绝不因拖动丢帧而画小
            let endPt = clampToRect(convert(event.locationInWindow, from: nil), inside: selectionRect)
            let finalRect = normalizedRect(from: anchor, to: endPt)
            if finalRect.width < 4 && finalRect.height < 4 {
                let pad: CGFloat = 13
                let box = NSRect(x: endPt.x - pad, y: endPt.y - pad, width: pad * 2, height: pad * 2).intersection(selectionRect)
                if !box.isNull {
                    annotations.append(.mosaicRect(box))
                }
            } else {
                annotations.append(.mosaicRect(finalRect))
            }
            draftAnnotation = nil
            needsDisplay = true

        case .drawingMosaic:
            let endPt = clampToRect(convert(event.locationInWindow, from: nil), inside: selectionRect)
            if case .mosaic(var pts, let w) = draftAnnotation {
                if let last = pts.last {
                    let dist = hypot(endPt.x - last.x, endPt.y - last.y)
                    if dist >= 2 {
                        let steps = max(1, Int(ceil(dist / 3.0)))
                        for s in 1...steps {
                            let t = CGFloat(s) / CGFloat(steps)
                            pts.append(NSPoint(x: last.x + (endPt.x - last.x) * t, y: last.y + (endPt.y - last.y) * t))
                        }
                    }
                } else {
                    pts.append(endPt)
                }
                annotations.append(.mosaic(pts, w))
            }
            draftAnnotation = nil
            needsDisplay = true

        case .none:
            break
        }
    }


    override func draw(_ dirtyRect: NSRect) {
        renderFreezeCanvas(dirtyRect)
    }
}
