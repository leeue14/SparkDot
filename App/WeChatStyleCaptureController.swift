import Cocoa
import ScreenCaptureKit
import os

private let capturePerfLogger = Logger(subsystem: AppConfig.appBundleID, category: "CapturePerf")

/// macOS 14+ ScreenCaptureKit 内存零写盘极速抓屏器：
/// - 启动后仅在已授予录屏权限时静默预热缓存 SCDisplay，绝不创建常驻 SCStream（不常亮紫色录屏指示灯）
/// - 监听显示器热插拔自动刷新缓存，按下快捷键时直接内存零拷贝出 CGImage（~30-45ms）
@available(macOS 14.0, *)
private final class FastScreenGrabber {
    private let lock = NSLock()
    private var cachedDisplays: [CGDirectDisplayID: SCDisplay] = [:]
    private var isWarming = false
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.invalidateCache()
            self?.prewarmIfAuthorized()
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.invalidateCache()
            self?.prewarmIfAuthorized()
        }
    }

    deinit {
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func invalidateCache() {
        lock.withLock {
            cachedDisplays.removeAll()
        }
    }

    func prewarmIfAuthorized() {
        guard CGPreflightScreenCaptureAccess() else { return }
        let shouldStart: Bool = lock.withLock {
            if isWarming { return false }
            isWarming = true
            return true
        }
        guard shouldStart else { return }

        Task.detached(priority: .utility) { [weak self] in
            defer {
                self?.lock.withLock {
                    self?.isWarming = false
                }
            }
            if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) {
                var map: [CGDirectDisplayID: SCDisplay] = [:]
                for d in content.displays {
                    map[d.displayID] = d
                }
                self?.lock.withLock {
                    self?.cachedDisplays = map
                }
            }
        }
    }

    func captureAll(
        targets: [(screen: NSScreen, displayID: CGDirectDisplayID, widthPx: Int, heightPx: Int)]
    ) async -> (images: [CGDirectDisplayID: CGImage], usedWarmCache: Bool) {
        var displays = lock.withLock { cachedDisplays }

        var usedWarm = !displays.isEmpty && targets.allSatisfy { displays[$0.displayID] != nil }
        if !usedWarm {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
                return ([:], false)
            }
            displays.removeAll()
            for d in content.displays {
                displays[d.displayID] = d
            }
            lock.withLock {
                cachedDisplays = displays
            }
        }

        let firstTry = await captureWithDisplays(targets: targets, displays: displays)
        if firstTry.count == targets.count {
            return (firstTry, usedWarm)
        }

        // 若外接屏刚变更导致缓存 SCDisplay 失效，自动刷新一次再重试
        if usedWarm,
           let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) {
            var refreshed: [CGDirectDisplayID: CGImage] = firstTry
            var newMap: [CGDirectDisplayID: SCDisplay] = [:]
            for d in content.displays {
                newMap[d.displayID] = d
            }
            lock.withLock {
                cachedDisplays = newMap
            }

            let missing = targets.filter { refreshed[$0.displayID] == nil }
            let retry = await captureWithDisplays(targets: missing, displays: newMap)
            for (k, v) in retry { refreshed[k] = v }
            usedWarm = false
            return (refreshed, usedWarm)
        }

        return (firstTry, usedWarm)
    }

    private func captureWithDisplays(
        targets: [(screen: NSScreen, displayID: CGDirectDisplayID, widthPx: Int, heightPx: Int)],
        displays: [CGDirectDisplayID: SCDisplay]
    ) async -> [CGDirectDisplayID: CGImage] {
        // 1.2 秒硬超时兜底：防止极少数系统睡眠唤醒或驱动卡顿时 ScreenCaptureKit 挂起导致截图永久锁死
        await withTaskGroup(of: [CGDirectDisplayID: CGImage]?.self) { outer in
            outer.addTask {
                await withTaskGroup(of: (CGDirectDisplayID, CGImage?).self) { group in
                    for target in targets {
                        guard let display = displays[target.displayID] else { continue }
                        group.addTask {
                            let filter = SCContentFilter(display: display, excludingWindows: [])
                            let cfg = SCStreamConfiguration()
                            cfg.width = max(1, target.widthPx)
                            cfg.height = max(1, target.heightPx)
                            cfg.colorSpaceName = CGColorSpace.sRGB
                            cfg.showsCursor = false
                            cfg.capturesAudio = false
                            cfg.scalesToFit = true
                            let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                            return (target.displayID, cg)
                        }
                    }
                    var result: [CGDirectDisplayID: CGImage] = [:]
                    for await (id, cg) in group {
                        if let cg = cg {
                            result[id] = cg
                        }
                    }
                    return result
                }
            }
            outer.addTask {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                return nil
            }
            let first = await outer.next() ?? nil
            outer.cancelAll()
            return first ?? [:]
        }
    }
}

/// 微信截图同款「全屏原位冻结框选」截图引擎：
/// - macOS 14+ 走预热 ScreenCaptureKit 内存直抓（~40ms 瞬开），macOS 13 自动回退 screencapture
/// - 1:1 Retina 原画直接挂底层 GPU CALayer，拖动选框与悬停选窗 0 次全屏重绘，稳锁 120Hz
/// - 支持双屏、8 手柄微调大小、整体拖动选框、矩形框 / 箭头 / 马赛克标注 + ⌘Z 撤销
/// - 选框正下方紧贴极简毛玻璃图标条（懒加载：首次出选框时才创建，首帧 0 按钮构建开销）
/// - 回车 / 双击 / ✓ 复制图片退出，Esc / 右键秒退，无倒计时压迫感
final class WeChatStyleCaptureController: NSObject {
    static let shared = WeChatStyleCaptureController()

    enum StartMode {
        case standard
        case instantTranslate
        case instantOCR
        case scrolling
    }

    struct Callbacks {
        let saveDirectory: URL
        let onCopiedImage: (NSImage) -> Void
        let onSavedImage: (URL) -> Void
        let onCopyOCRText: (String) -> Void
        let onExpandOCR: (String, URL, [String]) -> Void
        let onFastTranslate: (NSImage, [OCRTextBlock], String, NSRect) -> Void
        let onAIExplain: (String, NSImage?) -> Void
    }

    var overlayWindows: [CaptureFreezeWindow] = []
    var pinnedPanels: [WeChatPinnedPanel] = []
    var callbacks: Callbacks?
    var currentStartMode: StartMode = .standard
    /// 本次是提字模式且用户开了“松手直接复制”：识别完只复制并提示，不弹编辑窗
    private(set) var instantOCRCopyOnly = false
    /// 当前提字快捷键（工具条“提字”按钮的悬停提示里用，关闭时为空）
    private(set) var ocrShortcutBadge = ""
    var isActive = false
    /// 双屏全天候鼠标追踪监听器（确保主副屏任意移动都 120Hz 实时跟手，不依赖焦点窗口）
    private var localMouseMonitor: Any?
    private var escapeMonitor: Any?
    private var captureID = UUID()
    private var globalMouseMonitor: Any?
    /// 抓屏异步耗时期间（第 0ms 到窗口弹出之间）捕获提前按下/快速滑动手势，彻底消除“滑得快没出现”
    private var prePresentGlobalMonitor: Any?
    private var prePresentLocalMonitor: Any?
    private var earlyDragStartGlobal: NSPoint?
    private var earlyDragLastGlobal: NSPoint?
    private var earlyDragReleased = false
    /// 接管“抓屏前已按下鼠标”或“快速甩出屏幕边界”的拖动兜底监听器
    private var externalDragMonitor: Any?
    private var externalDragLocalMonitor: Any?
    private weak var externalDragWindow: CaptureFreezeWindow?
    /// 存储 FastScreenGrabber（使用 AnyObject 以兼容 macOS 13 部署目标）
    private var fastGrabberStorage: AnyObject?

    override init() {
        super.init()
        if #available(macOS 14.0, *) {
            self.fastGrabberStorage = FastScreenGrabber()
        }
    }

    /// 应用启动后后台静默预热 ScreenCaptureKit 显示器缓存（仅在已授权录屏权限时执行，绝不弹窗）
    func prewarmIfAuthorized() {
        if #available(macOS 14.0, *) {
            (fastGrabberStorage as? FastScreenGrabber)?.prewarmIfAuthorized()
        }
    }

    /// 启动微信同款全屏原位冻结截图（支持 .instantTranslate 松手原位覆译 / .instantOCR 松手直接提字）
    func startCapture(mode: StartMode = .standard, callbacks: Callbacks) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.isActive else { return }
            guard !ScrollSession.shared.running else { return }
            ToastHUD.shared.dismissImmediately()
            self.isActive = true
            self.captureID = UUID()
            // Escape can arrive while the screenshots are in flight or before
            // AppKit hands key focus to the freeze window on a second display.
            self.escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isActive, event.keyCode == 53,
                      !self.overlayWindows.contains(where: { $0.canvasView.isEditingText }) else { return event }
                self.dismissOverlays()
                return nil
            }
            self.currentStartMode = mode
            self.callbacks = callbacks
            let prefs = ExternalToolManager.loadPreferences()
            self.instantOCRCopyOnly = mode == .instantOCR && prefs.effectiveOCRCopyOnly
            self.ocrShortcutBadge = prefs.effectiveHotkey(.ocr)?.displayString ?? ""
            // 第 0 ms 立刻切换十字准星，并监听抓屏期间的提前按下/快滑手势
            NSCursor.crosshair.set()
            self.installPrePresentMouseMonitors()
            self.captureAllScreensAndPresent()
        }
    }

    func captureAllScreensAndPresent() {
        let request = captureID
        let tStart = CFAbsoluteTimeGetCurrent()
        let screens = NSScreen.screens
        guard let primaryScreen = screens.first else {
            dismissOverlays()
            return
        }
        let primaryHeight = primaryScreen.frame.height
        // 预先抓取当前屏幕上的可见窗口矩形（Cocoa 坐标），用于未拖动时悬停自动识别窗口（< 1ms）
        let visibleWindowRects = Self.captureVisibleWindowRects(primaryHeight: primaryHeight)

        struct ScreenSnap {
            let screen: NSScreen
            let cgImage: CGImage
        }

        let targets: [(screen: NSScreen, displayID: CGDirectDisplayID, widthPx: Int, heightPx: Int)] = screens.compactMap { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let scale = screen.backingScaleFactor
            return (
                screen: screen,
                displayID: CGDirectDisplayID(num.uint32Value),
                widthPx: Int(round(screen.frame.width * scale)),
                heightPx: Int(round(screen.frame.height * scale))
            )
        }

        let presentSnaps: ([ScreenSnap], Bool, String) -> Void = { [weak self] snaps, aiReady, backendName in
            let tGrabDone = CFAbsoluteTimeGetCurrent()
            guard let self, self.isActive, self.captureID == request else { return }
            guard !snaps.isEmpty else {
                self.dismissOverlays()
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

            let saveTitle = (self.callbacks?.saveDirectory.lastPathComponent == "Desktop")
                ? L("保存", "Save")
                : L("存此处", "Save")

            let mouseLoc = NSEvent.mouseLocation
            var activeMouseWin: CaptureFreezeWindow?

            for snap in snaps {
                let win = CaptureFreezeWindow(
                    screen: snap.screen,
                    screenshotCG: snap.cgImage,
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
                    let localPt = NSPoint(
                        x: mouseLoc.x - snap.screen.frame.minX,
                        y: mouseLoc.y - snap.screen.frame.minY
                    )
                    win.canvasView.setInitialMagnifierPoint(localPt)
                }
            }

            NSApp.activate(ignoringOtherApps: true)
            (activeMouseWin ?? self.overlayWindows.first)?.makeKeyAndOrderFront(nil)
            NSCursor.crosshair.set()
            self.installMouseMonitors()
            self.replayEarlyDragIfNeeded()

            let tPresented = CFAbsoluteTimeGetCurrent()
            let totalMs = (tPresented - tStart) * 1000.0
            let grabMs = (tGrabDone - tStart) * 1000.0
            let presentMs = (tPresented - tGrabDone) * 1000.0
            capturePerfLogger.notice(
                "Capture ready in \(totalMs, format: .fixed(precision: 1))ms (grab=\(grabMs, format: .fixed(precision: 1))ms, ui=\(presentMs, format: .fixed(precision: 1))ms, backend=\(backendName, privacy: .public), screens=\(snaps.count))"
            )
        }

        // macOS 14+ 且已授予录屏权限：走 ScreenCaptureKit 内存零写盘并发直抓
        if #available(macOS 14.0, *),
           CGPreflightScreenCaptureAccess(),
           let grabber = fastGrabberStorage as? FastScreenGrabber,
           !targets.isEmpty {
            Task.detached(priority: .userInitiated) {
                async let aiReadyTask = ExternalToolManager.loadPreferences().effectiveAIConfig.isReady
                let (imagesByID, usedWarm) = await grabber.captureAll(targets: targets)
                let aiReady = await aiReadyTask
                let snaps: [ScreenSnap] = targets.compactMap { t in
                    guard let cg = imagesByID[t.displayID] else { return nil }
                    return ScreenSnap(screen: t.screen, cgImage: cg)
                }
                if snaps.count == targets.count {
                    let backend = usedWarm ? "sck-warm" : "sck-cold"
                    await MainActor.run {
                        presentSnaps(snaps, aiReady, backend)
                    }
                    return
                }
                // 部分或全部失败时无缝回退 screencapture 兜底
                Self.captureWithScreencaptureFallback(screens: screens, primaryHeight: primaryHeight) { fallbackSnaps in
                    presentSnaps(fallbackSnaps.map { ScreenSnap(screen: $0.0, cgImage: $0.1) }, aiReady, "screencapture-fallback")
                }
            }
            return
        }

        // macOS 13 或尚未授予录屏权限时的兼容回退路径
        DispatchQueue.global(qos: .userInitiated).async {
            let aiReady = ExternalToolManager.loadPreferences().effectiveAIConfig.isReady
            Self.captureWithScreencaptureFallback(screens: screens, primaryHeight: primaryHeight) { fallbackSnaps in
                presentSnaps(fallbackSnaps.map { ScreenSnap(screen: $0.0, cgImage: $0.1) }, aiReady, "screencapture")
            }
        }
    }

    private static func captureWithScreencaptureFallback(
        screens: [NSScreen],
        primaryHeight: CGFloat,
        completion: @escaping ([(NSScreen, CGImage)]) -> Void
    ) {
        let group = DispatchGroup()
        let lock = NSLock()
        var snaps: [(NSScreen, CGImage)] = []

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
                    if proc.terminationStatus == 0,
                       let img = NSImage(contentsOfFile: tmpPath),
                       let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        lock.withLock {
                            snaps.append((screen, cg))
                        }
                    }
                }
            }
        }

        group.notify(queue: .main) {
            completion(snaps)
        }
    }

    func clearOtherScreenSelections(except activeWin: CaptureFreezeWindow) {
        for win in overlayWindows where win !== activeWin {
            win.clearSelection()
        }
    }

    private func installMouseMonitors() {
        removeMouseMonitors()
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.handleOverlayMouseMoved()
            return event
        }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.handleOverlayMouseMoved()
            }
        }
    }

    private func removeMouseMonitors() {
        if let m = localMouseMonitor {
            NSEvent.removeMonitor(m)
            localMouseMonitor = nil
        }
        if let m = globalMouseMonitor {
            NSEvent.removeMonitor(m)
            globalMouseMonitor = nil
        }
    }

    private func handleOverlayMouseMoved() {
        guard isActive, !overlayWindows.isEmpty else { return }
        let mouseLoc = NSEvent.mouseLocation
        let hasActiveSelection = overlayWindows.contains { $0.canvasView.selectionRect.width >= 4 && $0.canvasView.selectionRect.height >= 4 }
        for win in overlayWindows {
            let canvas = win.canvasView
            if NSMouseInRect(mouseLoc, canvas.screenFrame, false) {
                if !win.isKeyWindow && !hasActiveSelection && !overlayWindows.contains(where: { $0.canvasView.isEditingText }) {
                    win.makeKey()
                }
                let localPt = NSPoint(
                    x: mouseLoc.x - canvas.screenFrame.minX,
                    y: mouseLoc.y - canvas.screenFrame.minY
                )
                canvas.updateHover(at: localPt)
            } else {
                canvas.hideMagnifierIfIdle()
            }
        }
    }

    private func installPrePresentMouseMonitors() {
        removePrePresentMouseMonitors()
        earlyDragStartGlobal = nil
        earlyDragLastGlobal = nil
        earlyDragReleased = false

        let handleEvent: (NSEvent) -> Void = { [weak self] event in
            guard let self, self.isActive, self.overlayWindows.isEmpty else { return }
            let loc = NSEvent.mouseLocation
            switch event.type {
            case .leftMouseDown:
                self.earlyDragStartGlobal = loc
                self.earlyDragLastGlobal = loc
                self.earlyDragReleased = false
            case .leftMouseDragged:
                if self.earlyDragStartGlobal == nil {
                    self.earlyDragStartGlobal = loc
                }
                self.earlyDragLastGlobal = loc
            case .leftMouseUp:
                if self.earlyDragStartGlobal != nil {
                    self.earlyDragLastGlobal = loc
                    self.earlyDragReleased = true
                }
            default:
                break
            }
        }
        prePresentGlobalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { event in
            DispatchQueue.main.async { handleEvent(event) }
        }
        prePresentLocalMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { event in
            handleEvent(event)
            return event
        }
    }

    private func removePrePresentMouseMonitors() {
        if let m = prePresentGlobalMonitor { NSEvent.removeMonitor(m); prePresentGlobalMonitor = nil }
        if let m = prePresentLocalMonitor { NSEvent.removeMonitor(m); prePresentLocalMonitor = nil }
    }

    private func removeExternalDragMonitor() {
        if let m = externalDragMonitor { NSEvent.removeMonitor(m); externalDragMonitor = nil }
        if let m = externalDragLocalMonitor { NSEvent.removeMonitor(m); externalDragLocalMonitor = nil }
        externalDragWindow = nil
    }

    /// 如果用户在抓屏异步完成的几十毫秒内已经按下左键开拖（甚至极快划完松手），无缝续接本次选框
    private func replayEarlyDragIfNeeded() {
        let start = earlyDragStartGlobal
        let last = earlyDragLastGlobal ?? NSEvent.mouseLocation
        let released = earlyDragReleased
        removePrePresentMouseMonitors()
        earlyDragStartGlobal = nil
        earlyDragLastGlobal = nil
        earlyDragReleased = false

        guard let start else { return }
        guard let win = overlayWindows.first(where: { NSMouseInRect(start, $0.canvasView.screenFrame, false) })
                ?? overlayWindows.first else { return }
        let localStart = NSPoint(x: start.x - win.canvasView.screenFrame.minX, y: start.y - win.canvasView.screenFrame.minY)
        let localCurrent = NSPoint(x: last.x - win.canvasView.screenFrame.minX, y: last.y - win.canvasView.screenFrame.minY)

        if released || (NSEvent.pressedMouseButtons & 1) == 0 {
            if abs(localCurrent.x - localStart.x) >= 6 && abs(localCurrent.y - localStart.y) >= 6 {
                win.makeKeyAndOrderFront(nil)
                win.canvasView.completeExternalSelection(from: localStart, to: localCurrent)
            }
            return
        }

        // 左键仍然按着：让对应屏幕立即进入框选态，并用全局拖动监听接管直到松手
        win.makeKeyAndOrderFront(nil)
        win.canvasView.beginExternalSelection(from: localStart, current: localCurrent)
        externalDragWindow = win
        externalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            DispatchQueue.main.async {
                guard let self, self.isActive, let targetWin = self.externalDragWindow else { return }
                let loc = NSEvent.mouseLocation
                let pt = NSPoint(x: loc.x - targetWin.canvasView.screenFrame.minX, y: loc.y - targetWin.canvasView.screenFrame.minY)
                if event.type == .leftMouseUp {
                    self.removeExternalDragMonitor()
                    targetWin.canvasView.finishExternalSelection(at: pt)
                } else {
                    targetWin.canvasView.updateExternalSelection(to: pt)
                }
            }
        }
        externalDragLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            if let self, self.isActive, let targetWin = self.externalDragWindow {
                let loc = NSEvent.mouseLocation
                let pt = NSPoint(x: loc.x - targetWin.canvasView.screenFrame.minX, y: loc.y - targetWin.canvasView.screenFrame.minY)
                if event.type == .leftMouseUp {
                    self.removeExternalDragMonitor()
                    targetWin.canvasView.finishExternalSelection(at: pt)
                    return nil
                } else {
                    targetWin.canvasView.updateExternalSelection(to: pt)
                    return nil
                }
            }
            return event
        }
    }

    func dismissOverlays() {
        captureID = UUID()
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        removePrePresentMouseMonitors()
        removeExternalDragMonitor()
        removeMouseMonitors()
        for win in overlayWindows {
            win.releaseBackdrop()
            win.orderOut(nil)
        }
        overlayWindows.removeAll()
        NSCursor.arrow.set()
        isActive = false
    }

    func handleCaptureAction(_ action: CaptureFinishAction, image: NSImage, screenRect: NSRect) {
        let cb = self.callbacks
        let scrollBackdrop: CGImage?
        if case .scrollImage = action {
            // 允许 1pt 浮点容差，避免副屏或贴边窗口因 1e-13 精度误差导致找不到底图
            scrollBackdrop = overlayWindows.first { $0.frame.insetBy(dx: -1, dy: -1).contains(screenRect) }?.canvasView.screenshotCG
        } else {
            scrollBackdrop = nil
        }
        dismissOverlays()

        switch action {
        case .privateImage:
            PreviewTools.shared.review(image, redact: true)
        case .scrollImage:
            guard ProGate.scrollCaptureVisible,
                  ProGate.canUse(.scrollCapture, onUnlocked: {
                      ScrollSession.shared.start(image: image, rect: screenRect, backdrop: scrollBackdrop)
                  }) else { return }
            ScrollSession.shared.start(image: image, rect: screenRect, backdrop: scrollBackdrop)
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
            runDetailedOCROnImage(image) { result in
                switch result {
                case .success(let detail):
                    let saveDir = cb?.saveDirectory ?? AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
                    let placeholder = saveDir.appendingPathComponent("\(ScreenshotManager.makeTimestampedFileName()).png")
                    cb?.onExpandOCR(detail.primaryText, placeholder, detail.barcodePayloads)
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
            runOCROnImage(image, includeBarcodes: false) { result in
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

    func runOCROnImage(_ image: NSImage, includeBarcodes: Bool = true, completion: @escaping (Result<[OCRTextBlock], Error>) -> Void) {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            LocalOCR.recognizeBlocks(from: cgImage, includeBarcodes: includeBarcodes, completion: completion)
            return
        }
        completion(.failure(LocalOCRError.unreadableImage))
    }

    func runDetailedOCROnImage(_ image: NSImage, includeBarcodes: Bool = true, completion: @escaping (Result<OCRDetailedResult, Error>) -> Void) {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            LocalOCR.recognizeDetailed(from: cgImage, includeBarcodes: includeBarcodes, completion: completion)
            return
        }
        completion(.failure(LocalOCRError.unreadableImage))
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
    case privateImage, scrollImage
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
    case stepNumber
    case text
    case mosaic

    var supportsColor: Bool {
        switch self {
        case .rect, .ellipse, .arrow, .stepNumber, .text: return true
        case .none, .mosaic: return false
        }
    }
}

enum CaptureAnnotation {
    case rect(NSRect, NSColor)
    case ellipse(NSRect, NSColor)
    case arrow(NSPoint, NSPoint, NSColor)
    case stepNumber(NSPoint, Int, NSColor)
    case text(NSRect, String, NSColor, CGFloat)
    case mosaicRect(NSRect)
    case mosaic([NSPoint], CGFloat)
}

/// 截图选框内原地打字标注编辑器（完整支持中文输入法 IME 组词、回车落笔、⇧↩︎ 换行、Esc 取消）
final class CaptureInlineTextView: NSTextView {
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?
    var onContentChanged: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        // 正在中文/日文输入法选词组字时，把按键完全交给系统输入法，不误触提交或退出
        if hasMarkedText() {
            super.keyDown(with: event)
            onContentChanged?()
            return
        }
        if event.keyCode == 53 { // Esc：仅取消当前文字输入，不关闭截图
            onCancel?()
            return
        }
        if (event.keyCode == 36 || event.keyCode == 76) && !event.modifierFlags.contains(.shift) {
            onCommit?()
            return
        }
        super.keyDown(with: event)
        onContentChanged?()
    }

    override func didChangeText() {
        super.didChangeText()
        onContentChanged?()
    }
}

// MARK: - Per-Screen Freeze Overlay Window

/// 底层纯 GPU 纹理视图：将冻结全屏 CGImage 挂入 CALayer.contents，零 CPU 重绘
private final class CaptureFreezeBackdropView: NSView {
    init(frame: NSRect, cgImage: CGImage, scale: CGFloat) {
        super.init(frame: frame)
        wantsLayer = true
        if let layer = self.layer {
            layer.contents = cgImage
            layer.contentsGravity = .resize
            layer.contentsScale = scale
            layer.isOpaque = true
            layer.actions = [
                "contents": NSNull(),
                "bounds": NSNull(),
                "position": NSNull()
            ]
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { true }

    func releaseImage() {
        layer?.contents = nil
    }
}

final class CaptureFreezeWindow: NSWindow {
    private let backdropView: CaptureFreezeBackdropView
    let canvasView: CaptureFreezeCanvasView
    let onCancel: () -> Void

    init(
        screen: NSScreen,
        screenshotCG: CGImage,
        windowRects: [NSRect],
        aiReady: Bool,
        saveTitle: String,
        startMode: WeChatStyleCaptureController.StartMode,
        onSelectionStarted: @escaping (CaptureFreezeWindow) -> Void,
        onAction: @escaping (CaptureFinishAction, NSImage, NSRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onCancel = onCancel
        let localBounds = NSRect(origin: .zero, size: screen.frame.size)
        self.backdropView = CaptureFreezeBackdropView(
            frame: localBounds,
            cgImage: screenshotCG,
            scale: screen.backingScaleFactor
        )
        self.canvasView = CaptureFreezeCanvasView(
            frame: localBounds,
            screenshotCG: screenshotCG,
            screenFrame: screen.frame,
            windowRects: windowRects,
            aiReady: aiReady,
            saveTitle: saveTitle,
            startMode: startMode,
            onAction: onAction,
            onCancel: onCancel
        )
        self.backdropView.addSubview(self.canvasView)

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
        animationBehavior = .none
        displaysWhenScreenProfileChanges = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        acceptsMouseMovedEvents = true
        contentView = backdropView

        canvasView.onSelectionStarted = { [weak self] in
            guard let self = self else { return }
            onSelectionStarted(self)
        }
    }

    func releaseBackdrop() {
        backdropView.releaseImage()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // “关于闪点”等对话框运行时，截图层仍需接收框选和按键事件。
    override var worksWhenModal: Bool { true }

    func clearSelection() {
        canvasView.clearSelection()
    }

    override func keyDown(with event: NSEvent) {
        if canvasView.isEditingText {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 { // Esc
            onCancel()
            return
        }
        if event.keyCode == 36 || event.keyCode == 76 { // Enter / Return
            canvasView.commitCopyIfReady()
            return
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "c" {
            // 已有选框时 ⌘C 复制截图；未框选（放大镜悬停态）时 ⌘C 直接复制当前像素色值
            if canvasView.selectionRect.width >= 4 && canvasView.selectionRect.height >= 4 {
                canvasView.commitCopyIfReady()
            } else {
                _ = canvasView.copyMagnifierColorIfReady()
            }
            return
        }
        if !event.modifierFlags.contains(.command),
           !event.modifierFlags.contains(.control),
           !event.modifierFlags.contains(.option),
           event.charactersIgnoringModifiers?.lowercased() == "c",
           canvasView.copyMagnifierColorIfReady() {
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

    override func flagsChanged(with event: NSEvent) {
        if !canvasView.isEditingText,
           canvasView.magnifierPoint != nil,
           event.keyCode == 56 || event.keyCode == 60, // 左/右 Shift
           event.modifierFlags.contains(.shift) {
            canvasView.toggleMagnifierColorFormat()
        }
        super.flagsChanged(with: event)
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
    var magnifierPoint: NSPoint?
    var magnifierPixelSample: (color: NSColor, hex: String, r: Int, g: Int, b: Int)?
    var magnifierShowRGB = false
    var selectionRect: NSRect = .zero
    var dragMode: DragMode = .none
    var activeTool: CaptureAnnotationTool = .none
    var annotations: [CaptureAnnotation] = []
    var draftAnnotation: CaptureAnnotation?

    let toolbarView = NSVisualEffectView()
    let colorBarView = NSVisualEffectView()
    let hoverTipContainer = NSView()
    let hoverTipLabel = NSTextField(labelWithString: "")
    let magnifierView: CapturePixelMagnifierView
    var toolButtons: [CaptureAnnotationTool: ToolbarIconButton] = [:]
    var colorButtons: [CaptureColorDotButton] = []
    var undoButton: ToolbarIconButton?
    var isToolbarBuilt = false

    let drawRed = NSColor(calibratedRed: 0.96, green: 0.24, blue: 0.24, alpha: 1.0)
    var activeAnnotationColor: NSColor = NSColor(calibratedRed: 0.96, green: 0.24, blue: 0.24, alpha: 1.0)
    let textAnnotationFontSize: CGFloat = 17.0
    var activeTextContainer: NSView?
    var activeTextView: CaptureInlineTextView?
    var isEditingText: Bool { activeTextContainer != nil }

    init(
        frame: NSRect,
        screenshotCG: CGImage,
        screenFrame: NSRect,
        windowRects: [NSRect],
        aiReady: Bool,
        saveTitle: String,
        startMode: WeChatStyleCaptureController.StartMode,
        onAction: @escaping (CaptureFinishAction, NSImage, NSRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.screenshotCG = screenshotCG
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
        self.magnifierView = CapturePixelMagnifierView(screenshotCG: screenshotCG, canvasSize: frame.size)
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        toolbarView.isHidden = true
        colorBarView.isHidden = true
        hoverTipContainer.isHidden = true
        magnifierView.isHidden = true
        addSubview(magnifierView)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }

    // 跨屏直接按下时，鼠标移动事件可能还没来得及激活这块屏幕。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Mouse Handling

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        updateHover(at: pt)
    }

    override func mouseExited(with event: NSEvent) {
        hideMagnifierIfIdle()
    }

    func updateHover(at pt: NSPoint) {
        guard selectionRect.width < 4, case .none = dragMode else { return }
        let clamped = clampToBounds(pt)
        let hit = localWindowRects.first(where: { $0.contains(clamped) }) ?? .zero
        if hit != hoveredWindowRect {
            hoveredWindowRect = hit
            needsDisplay = true
        }
        if startMode == .standard {
            updateMagnifierView(at: clamped)
        }
    }

    func hideMagnifierIfIdle() {
        guard selectionRect.width < 4, case .none = dragMode else { return }
        if hoveredWindowRect != .zero {
            hoveredWindowRect = .zero
            needsDisplay = true
        }
        hideMagnifier()
    }

    func updateMagnifierView(at pt: NSPoint) {
        guard startMode == .standard else { return }
        let clamped = clampToBounds(pt)
        magnifierPoint = clamped
        let sample = sampleExactPixelColor(at: clamped)
        magnifierPixelSample = sample
        magnifierView.update(
            at: clamped,
            in: bounds,
            selectionRect: selectionRect,
            sample: sample,
            showRGB: magnifierShowRGB
        )
    }

    func hideMagnifier() {
        magnifierPoint = nil
        if !magnifierView.isHidden {
            magnifierView.isHidden = true
        }
    }

    func setInitialMagnifierPoint(_ pt: NSPoint) {
        guard startMode == .standard else { return }
        updateMagnifierView(at: pt)
    }

    func toggleMagnifierColorFormat() {
        magnifierShowRGB.toggle()
        if let pt = magnifierPoint {
            updateMagnifierView(at: pt)
        }
    }

    func copyMagnifierColorIfReady() -> Bool {
        guard startMode == .standard,
              selectionRect.width < 4,
              let sample = magnifierPixelSample else {
            return false
        }
        let value = magnifierShowRGB
            ? "rgb(\(sample.r), \(sample.g), \(sample.b))"
            : sample.hex
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(value, forType: .string)
        onCancel()
        ToastHUD.shared.show(
            message: L("已复制色值 \(value)", "Copied Color \(value)"),
            symbol: "eyedropper.halffull",
            tint: sample.color,
            duration: 0.95
        )
        return true
    }

    func nextStepNumber() -> Int {
        var maxNum = 0
        for item in annotations {
            if case .stepNumber(_, let n, _) = item, n > maxNum {
                maxNum = n
            }
        }
        return maxNum + 1
    }

    override func rightMouseDown(with event: NSEvent) {
        if isEditingText {
            commitActiveTextAnnotation()
            return
        }
        // 若正在标注模式，右键先退出标注防误丢画稿；再次右键再取消截图
        if activeTool != .none {
            toggleTool(activeTool)
            return
        }
        onCancel()
    }

    /// 供提前按下手势无缝续接框选（避免抓屏窗口弹出前按下左键导致整个拖动丢失）
    func beginExternalSelection(from anchor: NSPoint, current: NSPoint) {
        let a = clampToBounds(anchor)
        let b = clampToBounds(current)
        onSelectionStarted?()
        cancelActiveTextAnnotation()
        annotations.removeAll()
        draftAnnotation = nil
        activeTool = .none
        for (_, btn) in toolButtons { btn.setSelected(false) }
        selectionRect = normalizedRect(from: a, to: b)
        dragMode = .creating(anchor: a)
        toolbarView.isHidden = true
        colorBarView.isHidden = true
        if startMode == .standard { updateMagnifierView(at: b) }
        needsDisplay = true
    }

    func updateExternalSelection(to current: NSPoint) {
        guard case .creating(let anchor) = dragMode else { return }
        let b = clampToBounds(current)
        selectionRect = normalizedRect(from: anchor, to: b)
        if startMode == .standard { updateMagnifierView(at: b) }
        needsDisplay = true
    }

    func finishExternalSelection(at end: NSPoint) {
        guard case .creating(let anchor) = dragMode else { return }
        dragMode = .none
        completeExternalSelection(from: anchor, to: end)
    }

    func completeExternalSelection(from anchor: NSPoint, to end: NSPoint) {
        let a = clampToBounds(anchor)
        let b = clampToBounds(end)
        selectionRect = normalizedRect(from: a, to: b)
        hideMagnifier()
        if selectionRect.width >= 4 && selectionRect.height >= 4 {
            hoveredWindowRect = .zero
            if startMode == .scrolling {
                finish(with: .scrollImage)
                return
            }
            if startMode == .instantTranslate {
                finish(with: .fastTranslate)
                return
            }
            if startMode == .instantOCR {
                finish(with: WeChatStyleCaptureController.shared.instantOCRCopyOnly ? .extractOCR : .expandOCR)
                return
            }
            positionToolbar()
        } else {
            selectionRect = .zero
            toolbarView.isHidden = true
        }
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)

        // 点击在悬浮工具条或迷你选色条上时交给子按钮处理
        if !toolbarView.isHidden && toolbarView.frame.contains(pt) {
            return
        }
        if !colorBarView.isHidden && colorBarView.frame.contains(pt) {
            return
        }

        // 若正在原地输入文字，点到输入框外时先自动落笔提交
        if let container = activeTextContainer {
            if container.frame.contains(pt) {
                return
            }
            commitActiveTextAnnotation()
            if activeTool == .text && selectionRect.contains(pt) {
                beginTextAnnotation(at: pt)
                return
            }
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
                colorBarView.isHidden = true
                return
            }

            // 2. 在选框内且开启了标注工具 → 画标注 / 原地打字
            if selectionRect.contains(pt) && activeTool != .none {
                hoverTipContainer.isHidden = true
                switch activeTool {
                case .rect:
                    dragMode = .drawingRect(anchor: pt)
                    draftAnnotation = .rect(NSRect(origin: pt, size: .zero), activeAnnotationColor)
                case .ellipse:
                    dragMode = .drawingEllipse(anchor: pt)
                    draftAnnotation = .ellipse(NSRect(origin: pt, size: .zero), activeAnnotationColor)
                case .arrow:
                    dragMode = .drawingArrow(start: pt)
                    draftAnnotation = .arrow(pt, pt, activeAnnotationColor)
                case .stepNumber:
                    annotations.append(.stepNumber(pt, nextStepNumber(), activeAnnotationColor))
                    needsDisplay = true
                    return
                case .text:
                    beginTextAnnotation(at: pt)
                    return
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
                colorBarView.isHidden = true
                return
            }
        }

        // 4. 在空白处按下 → 重新框选
        onSelectionStarted?()
        cancelActiveTextAnnotation()
        annotations.removeAll()
        draftAnnotation = nil
        activeTool = .none
        for (_, btn) in toolButtons { btn.setSelected(false) }
        selectionRect = NSRect(origin: pt, size: .zero)
        dragMode = .creating(anchor: pt)
        toolbarView.isHidden = true
        colorBarView.isHidden = true
        needsDisplay = true
    }

    // MARK: - Inline Text Annotation

    func beginTextAnnotation(at pt: NSPoint) {
        commitActiveTextAnnotation()
        let font = NSFont.systemFont(ofSize: textAnnotationFontSize, weight: .semibold)
        let minW: CGFloat = 110
        let minH: CGFloat = 30
        let maxAvailW = max(60, selectionRect.maxX - pt.x - 4)
        let initW = min(minW, maxAvailW)
        let x = min(max(pt.x, selectionRect.minX + 4), max(selectionRect.minX + 4, selectionRect.maxX - initW - 4))
        let y = min(max(pt.y - minH / 2, selectionRect.minY + 4), max(selectionRect.minY + 4, selectionRect.maxY - minH - 4))

        let container = NSView(frame: NSRect(x: round(x), y: round(y), width: round(initW), height: minH))
        container.wantsLayer = true
        container.layer?.cornerRadius = 4
        container.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
        container.layer?.borderWidth = 1.0
        container.layer?.borderColor = activeAnnotationColor.withAlphaComponent(0.9).cgColor

        let tv = CaptureInlineTextView(frame: container.bounds.insetBy(dx: 4, dy: 2))
        tv.drawsBackground = false
        tv.isRichText = false
        tv.allowsUndo = true
        tv.font = font
        tv.textColor = activeAnnotationColor
        tv.insertionPointColor = activeAnnotationColor
        tv.textContainerInset = NSSize(width: 2, height: 2)
        tv.textContainer?.lineFragmentPadding = 2
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: max(80, selectionRect.maxX - x - 14), height: .greatestFiniteMagnitude)
        tv.isHorizontallyResizable = true
        tv.isVerticallyResizable = true

        tv.onCommit = { [weak self] in self?.commitActiveTextAnnotation() }
        tv.onCancel = { [weak self] in self?.cancelActiveTextAnnotation() }
        tv.onContentChanged = { [weak self] in self?.relayoutActiveTextBox() }

        container.addSubview(tv)
        addSubview(container, positioned: .below, relativeTo: toolbarView.superview === self ? toolbarView : nil)
        activeTextContainer = container
        activeTextView = tv

        window?.makeFirstResponder(tv)
    }

    func relayoutActiveTextBox() {
        guard let container = activeTextContainer,
              let tv = activeTextView,
              let lm = tv.layoutManager,
              let tc = tv.textContainer else { return }
        let maxW = max(80, selectionRect.maxX - container.frame.minX - 6)
        tc.containerSize = NSSize(width: maxW - 12, height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc)
        let newW = min(maxW, max(110, ceil(used.width) + 24))
        let newH = max(30, ceil(used.height) + 12)
        // 保持顶部锚点稳定，向下扩展（符合人眼打字习惯）
        let oldTop = container.frame.maxY
        let newY = max(selectionRect.minY + 4, oldTop - newH)
        let clampedH = min(newH, max(30, oldTop - selectionRect.minY - 4))
        container.frame = NSRect(x: container.frame.minX, y: round(newY), width: round(newW), height: round(clampedH))
        tv.frame = container.bounds.insetBy(dx: 4, dy: 2)
    }

    func commitActiveTextAnnotation() {
        guard let container = activeTextContainer, let tv = activeTextView else { return }
        relayoutActiveTextBox()
        let text = tv.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let textRect = NSRect(
            x: container.frame.minX + 6,
            y: container.frame.minY + 4,
            width: max(20, container.frame.width - 10),
            height: max(20, container.frame.height - 8)
        )
        let color = tv.textColor ?? activeAnnotationColor
        container.removeFromSuperview()
        activeTextContainer = nil
        activeTextView = nil
        window?.makeFirstResponder(self)

        if !text.isEmpty {
            annotations.append(.text(textRect, text, color, textAnnotationFontSize))
            needsDisplay = true
        }
    }

    func cancelActiveTextAnnotation() {
        guard let container = activeTextContainer else { return }
        container.removeFromSuperview()
        activeTextContainer = nil
        activeTextView = nil
        window?.makeFirstResponder(self)
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = clampToBounds(convert(event.locationInWindow, from: nil))

        switch dragMode {
        case .creating(let anchor):
            selectionRect = normalizedRect(from: anchor, to: pt)
            if startMode == .standard {
                updateMagnifierView(at: pt)
            }
            needsDisplay = true

        case .movingSelection(let startMouse, let origRect):
            let dx = pt.x - startMouse.x
            let dy = pt.y - startMouse.y
            var next = origRect.offsetBy(dx: dx, dy: dy)
            next.origin.x = min(max(next.origin.x, 0), bounds.width - next.width)
            next.origin.y = min(max(next.origin.y, 0), bounds.height - next.height)
            selectionRect = next
            hideMagnifier()
            needsDisplay = true

        case .resizing(let handle, let origRect):
            selectionRect = resizedRect(from: origRect, handle: handle, to: pt)
            if startMode == .standard {
                updateMagnifierView(at: pt)
            }
            needsDisplay = true

        case .drawingRect(let anchor):
            let clamped = clampToRect(pt, inside: selectionRect)
            draftAnnotation = .rect(normalizedRect(from: anchor, to: clamped), activeAnnotationColor)
            needsDisplay = true

        case .drawingEllipse(let anchor):
            let clamped = clampToRect(pt, inside: selectionRect)
            draftAnnotation = .ellipse(normalizedRect(from: anchor, to: clamped), activeAnnotationColor)
            needsDisplay = true

        case .drawingArrow(let start):
            let clamped = clampToRect(pt, inside: selectionRect)
            draftAnnotation = .arrow(start, clamped, activeAnnotationColor)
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
        case .creating(let anchor):
            // A fast drag may have no intermediate mouseDragged event. Always
            // include the actual release point, also on mixed-scale displays.
            let end = clampToBounds(convert(event.locationInWindow, from: nil))
            selectionRect = normalizedRect(from: anchor, to: end)
            hideMagnifier()
            if selectionRect.width >= 4 && selectionRect.height >= 4 {
                hoveredWindowRect = .zero
                if startMode == .scrolling {
                    finish(with: .scrollImage)
                    return
                }
                if startMode == .instantTranslate {
                    finish(with: .fastTranslate)
                    return
                }
                if startMode == .instantOCR {
                    finish(with: WeChatStyleCaptureController.shared.instantOCRCopyOnly ? .extractOCR : .expandOCR)
                    return
                }
                positionToolbar()
            } else if hoveredWindowRect.width >= 20 && hoveredWindowRect.height >= 20 {
                // 单击未拖动：自动选中鼠标悬停的整个应用窗口（微信同款一键选窗）
                selectionRect = hoveredWindowRect
                hoveredWindowRect = .zero
                if startMode == .scrolling {
                    finish(with: .scrollImage)
                    return
                }
                if startMode == .instantTranslate {
                    finish(with: .fastTranslate)
                    return
                }
                if startMode == .instantOCR {
                    finish(with: WeChatStyleCaptureController.shared.instantOCRCopyOnly ? .extractOCR : .expandOCR)
                    return
                }
                positionToolbar()
            } else {
                selectionRect = .zero
                toolbarView.isHidden = true
            }
            needsDisplay = true

        case .movingSelection, .resizing:
            hideMagnifier()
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
                annotations.append(.rect(finalRect, activeAnnotationColor))
            }
            draftAnnotation = nil
            needsDisplay = true

        case .drawingEllipse(let anchor):
            let endPt = clampToRect(convert(event.locationInWindow, from: nil), inside: selectionRect)
            let finalRect = normalizedRect(from: anchor, to: endPt)
            if finalRect.width >= 2 || finalRect.height >= 2 {
                annotations.append(.ellipse(finalRect, activeAnnotationColor))
            }
            draftAnnotation = nil
            needsDisplay = true

        case .drawingArrow(let start):
            let endPt = clampToRect(convert(event.locationInWindow, from: nil), inside: selectionRect)
            if hypot(endPt.x - start.x, endPt.y - start.y) >= 3 {
                annotations.append(.arrow(start, endPt, activeAnnotationColor))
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
