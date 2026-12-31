import Cocoa
import SwiftUI
import ScreenCaptureKit
import os

enum ScrollDirection: Int {
    case up = -1, down = 1
}

// Only explicit recovery may move against the requested direction.
struct ScrollDriver {
    enum Action: Equatable { case wait, wheel(Int), manual, finish }
    enum Mode { case manual, automatic, seeking, filling }
    private(set) var mode: Mode = .manual
    private let distance: Int
    private(set) var direction: ScrollDirection = .down
    private var stride: Int { distance * direction.rawValue }
    private var remaining = 0
    private var idle = 0
    var automatic: Bool { mode != .manual }
    init(height: CGFloat) { distance = max(8, Int(height * 0.18)) }
    mutating func start(repair: Bool, direction: ScrollDirection = .down) -> Action {
        self.direction = direction
        mode = repair ? .seeking : .automatic
        remaining = repair ? 1 : 0
        idle = 0
        return .wheel(repair ? -stride : stride)
    }
    mutating func stop() { mode = .manual }
    mutating func observe(_ step: ScrollJoin.Step) -> Action {
        guard automatic else { return .wait }
        if step == .limit { stop(); return .finish }
        if mode == .seeking {
            if step == .mismatch {
                guard remaining < 10 else { stop(); return .manual }
                remaining += 1
                return .wheel(-stride)
            }
            mode = .filling
        } else if step == .mismatch {
            stop()
            return .manual
        } else if step == .same {
            idle += 1
            if idle < 3 { return .wait }
            stop()
            return .finish
        }
        idle = 0
        if mode == .filling {
            guard remaining > 0 else { stop(); return .finish }
            remaining -= 1
        }
        return .wheel(stride)
    }
}

struct ScrollTarget: Equatable {
    enum Presence: Equatable {
        case clear     // 目标窗口位于最前且未被遮挡
        case occluded  // 目标窗口仍在原地，但上方有通知/浮层/菜单暂时遮挡
        case gone      // 目标窗口已关闭、最小化或移出选区
    }

    static let scrollMarker: Int64 = 0x5350444F54
    let pid: pid_t
    let window: CGWindowID
    let point: CGPoint

    static func at(_ point: CGPoint) -> Self? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for item in list {
            guard let pid = item[kCGWindowOwnerPID as String] as? Int32,
                  let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  CGRect(dictionaryRepresentation: bounds)?.contains(point) == true,
                  let window = item[kCGWindowNumber as String] as? UInt32 else { continue }
            if let alpha = item[kCGWindowAlpha as String] as? Double, alpha <= 0.01 { continue }
            if pid == getpid() && (item[kCGWindowLayer as String] as? Int) != 0 { continue }
            guard pid != getpid(), (item[kCGWindowLayer as String] as? Int) == 0 else { return nil }
            return Self(pid: pid, window: window, point: point)
        }
        return nil
    }

    /// 评估当前窗口在屏幕 Z 序中的真实状态：区分短暂悬浮遮挡（通知/Tooltip）与目标窗口真正关闭/移走。
    func presence(in windowList: [[String: Any]]? = nil) -> Presence {
        let list: [[String: Any]]
        if let provided = windowList {
            list = provided
        } else {
            guard let fetched = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
                return .clear
            }
            list = fetched
        }
        let ownPID = getpid()
        var coveredByOther = false
        for item in list {
            guard let itemPID = item[kCGWindowOwnerPID as String] as? Int32,
                  let boundsDict = item[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict),
                  rect.contains(point),
                  let winID = item[kCGWindowNumber as String] as? UInt32 else { continue }
            if let alpha = item[kCGWindowAlpha as String] as? Double, alpha <= 0.01 { continue }
            let layer = (item[kCGWindowLayer as String] as? Int) ?? 0
            // 忽略闪点自身的悬浮边框与预览小窗
            if itemPID == ownPID && layer != 0 { continue }
            if itemPID == pid && winID == window {
                return coveredByOther ? .occluded : .clear
            }
            coveredByOther = true
        }
        return .gone
    }

    static func cgPoint(fromCocoa point: CGPoint) -> CGPoint? {
        if let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(point) }),
           let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value {
            let bounds = CGDisplayBounds(id)
            return CGPoint(
                x: bounds.minX + (point.x - screen.frame.minX),
                y: bounds.minY + (screen.frame.maxY - point.y)
            )
        }
        guard let top = NSScreen.screens.first?.frame.maxY else { return nil }
        return CGPoint(x: point.x, y: top - point.y)
    }

    func scroll(_ amount: Int) -> Bool {
        guard AXIsProcessTrusted(), presence() == .clear else { return false }
        // Chrome / Electron / 微信大多只响应当前真实鼠标指针所在区域的滚轮，
        // 点击小窗“自动滚动 / 补上这段”后把指针轻轻移入选区中心再投递连续像素滚轮事件。
        if let cur = Self.cgPoint(fromCocoa: NSEvent.mouseLocation),
           hypot(cur.x - point.x, cur.y - point.y) > 48 {
            CGWarpMouseCursorPosition(point)
        }
        let src = CGEventSource(stateID: .combinedSessionState)
        guard let event = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 1,
                                  wheel1: Int32(-amount), wheel2: 0, wheel3: 0) else { return false }
        event.setIntegerValueField(.eventSourceUserData, value: Self.scrollMarker)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.location = point
        event.flags = []
        event.post(tap: .cgSessionEventTap)
        return true
    }
}

final class ScrollSession: ObservableObject {
    static let shared = ScrollSession()
    @Published var message = ""
    @Published var preview: CGImage?
    @Published var viewport: Range<CGFloat> = 0..<1
    @Published var previewRange: Range<CGFloat> = 0..<1
    @Published var capturedHeight = 0
    @Published var viewportHeight = 1
    @Published var direction: ScrollDirection = .down
    @Published var gap = false
    @Published var occluded = false
    @Published var canUndo = false
    @Published var canDrive = false
    @Published var automatic = false
    @Published var finishing = false

    private var panel: ScrollPanel?
    private var edges: [NSPanel] = []
    private var displayObserver: NSObjectProtocol?
    private var inputObserver: Any?
    private var escapeObserver: Any?
    private var globalKeyObserver: Any?
    private var keyEventTap: CFMachPort?
    private var keyEventTapSource: CFRunLoopSource?
    private var rect = CGRect.zero
    private var screen: NSScreen?
    private var backdrop: CGImage?
    private var target: ScrollTarget?
    private var history: ScrollHistory?
    private var task: Task<Void, Never>?
    private var timer: Timer?
    private var session = UUID()
    private var generation = 0
    private var driver = ScrollDriver(height: 600)
    private var nextStep = 0.0
    private var observed: ScrollJoin.Step = .same
    private var accepting = false
    /// 撤回后等待新的画面实质变化或滚动输入，避免迟到静止帧重拼，也不阻塞滚条/键盘翻页
    private var awaitingMotionAfterUndo = false
    private var undoAt = -Double.infinity
    private var undoBaseline: [UInt8]?
    private var goneStreak = 0
    private var gapDirection: ScrollDirection = .down
    private var moved = false
    private var mismatchSince: Double?
    private var requestFrame: (() -> Void)?
    private var received = 0, wheels = 0, joined = 0, rejected = 0
    private let log = Logger(subsystem: "io.github.leeue14.SparkDot", category: "ScrollPreview")
    private var started = false
    private var processing = false
    private var pendingFinish: Bool?
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var running: Bool { panel != nil }
    /// 供测试注入自定义目标窗口存在性检查；生产环境走真实 CGWindowList 检测
    var targetPresenceOverride: (() -> ScrollTarget.Presence)?

    func start(image: NSImage, rect: CGRect, backdrop: CGImage?) {
        guard !running else { return }
        guard #available(macOS 14.0, *) else {
            ToastHUD.shared.show(message: L("长截图需要 macOS 14 或更高版本", "Requires macOS 14"), symbol: "info.circle")
            return
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(rect) }),
              let first = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              first.width >= 100, first.height >= 160, first.width * first.height <= 20_000_000 else {
            ToastHUD.shared.show(message: L("请重新框选合适大小的滚动区域", "Resize the capture area"), symbol: "info.circle")
            return
        }
        self.screen = screen
        self.backdrop = backdrop
        let badge = ScrollPanel(frame: ScrollLayout.panel(for: rect, in: screen.visibleFrame))
        panel = badge
        badge.shortcut = { [weak self] event in
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if flags.isEmpty && event.keyCode == 53 { self?.cancel(); return true }
            if (flags.isEmpty && [36, 76].contains(event.keyCode)) ||
                (flags == .command && event.charactersIgnoringModifiers?.lowercased() == "c") {
                if !event.isARepeat { self?.finish(review: false) }
                return true
            }
            if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "z" {
                if !event.isARepeat { self?.undo() }
                return true
            }
            return false
        }
        escapeObserver = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak badge] event in
            guard self != nil, let badge, event.keyCode == 53,
                  event.window === badge || badge.isKeyWindow,
                  badge.shortcut?(event) == true else { return event }
            return nil
        }
        installSessionKeyInterceptor()
        badge.contentView = NSHostingView(rootView: ScrollBadge(session: self))
        for side in [CGRectEdge.minXEdge, .maxXEdge, .minYEdge, .maxYEdge] {
            let line = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            line.isReleasedWhenClosed = false
            line.level = .floating
            line.isOpaque = false
            line.hidesOnDeactivate = false
            line.backgroundColor = .clear
            line.hasShadow = false
            line.collectionBehavior = badge.collectionBehavior
            line.animationBehavior = .none
            let edge = ScrollEdge(side: side) { [weak self] side, delta, ended in
                self?.resize(side, delta, ended)
            }
            line.contentView = edge
            edge.place(rect)
            line.orderFrontRegardless()
            edges.append(line)
        }
        badge.makeKeyAndOrderFront(nil)
        displayObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
                self?.interrupt(L("屏幕变化，已停止", "Display changed"))
            }
        inputObserver = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]) { [weak self] event in
            self?.input(event)
        }
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.tick() }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        configure(first, rect: rect)
    }

    @available(macOS 14.0, *)
    private func resize(_ side: CGRectEdge, _ delta: CGPoint, _ ended: Bool) {
        guard !moved, !finishing, let screen, let backdrop else { return }
        let r = ScrollLayout.resize(rect, edge: side, delta: delta, screen: screen.frame, scale: screen.backingScaleFactor)
        for line in edges { (line.contentView as? ScrollEdge)?.place(r) }
        panel?.setFrame(ScrollLayout.panel(for: r, in: screen.visibleFrame), display: true)
        guard ended, r != rect else { return }
        let source = ScrollLayout.source(r, screen: screen.frame)
        let scale = screen.backingScaleFactor
        let px = CGRect(x: round(source.minX * scale), y: round(source.minY * scale),
                        width: round(r.width * scale), height: round(r.height * scale))
        guard let image = backdrop.cropping(to: px) else { return }
        configure(image, rect: r)
    }

    // Capture is driven by delivered frames. Scroll events are optional hints:
    // keyboard scrolling and the inertial tail may have no wheel events at all.
    func prepare(_ first: CGImage, rect: CGRect) {
        self.rect = rect
        started = false
        accepting = true
        awaitingMotionAfterUndo = false
        undoAt = -Double.infinity
        undoBaseline = nil
        goneStreak = 0
        occluded = false
        processing = false
        moved = false
        direction = .down
        viewport = 0..<1
        previewRange = 0..<1
        finishing = false
        pendingFinish = nil
        canUndo = false
        gap = false
        automatic = false
        canDrive = false
        mismatchSince = nil
        received = 0; wheels = 0; joined = 0; rejected = 0
        observed = .same
        driver = ScrollDriver(height: rect.height)
        history = ScrollHistory(first)
        capturedHeight = history?.image.height ?? first.height
        viewportHeight = max(1, history?.image.rows ?? first.height)
        if let vp = history?.image.viewportPreview(maxWidth: 360) {
            preview = vp.image
            previewRange = vp.range
        } else {
            preview = history?.image.finish(maxWidth: 360)
            previewRange = 0..<1
        }
        message = L("上下滚动 · 回车复制", "Scroll either way · Return to copy")
    }

    @available(macOS 14.0, *)
    private func configure(_ first: CGImage, rect: CGRect) {
        task?.cancel()
        let token = UUID()
        session = token
        prepare(first, rect: rect)
        guard let screen, let panel,
              let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
            interrupt(L("无法识别屏幕", "Display unavailable")); return
        }
        let source = ScrollLayout.source(rect, screen: screen.frame)
        let bounds = CGDisplayBounds(id)
        target = ScrollTarget.at(CGPoint(x: bounds.minX + source.midX, y: bounds.minY + source.midY))
        let overlays = Set((edges + [panel]).map { CGWindowID($0.windowNumber) })
        let width = first.width, height = first.height
        task = Task { @MainActor [weak self] in
            let feed = ScrollFrames(width: width, height: height)
            defer { feed.stop() }
            do {
                try await feed.start(displayID: id, rect: source, overlays: overlays)
                guard let self, self.session == token else { return }
                self.requestFrame = { [weak feed] in feed?.hintMotion() }
                for try await frame in feed.frames {
                    guard self.session == token, !Task.isCancelled else { return }
                    await self.receive(frame)
                }
            } catch {
                guard let self, self.session == token, !Task.isCancelled else { return }
                self.interrupt(L("已停止，保留已截图像", "Stopped · Capture kept"))
            }
        }
    }

    private func currentTargetPresence() -> ScrollTarget.Presence {
        if let override = targetPresenceOverride { return override() }
        guard let target else { return .clear }
        return target.presence()
    }

    private func handleTargetPresence() -> Bool {
        switch currentTargetPresence() {
        case .clear:
            goneStreak = 0
            if occluded {
                occluded = false
                if gap {
                    markGap()
                } else if moved {
                    showHeight()
                } else {
                    message = L("上下滚动 · 回车复制", "Scroll either way · Return to copy")
                }
            }
            return true
        case .occluded:
            goneStreak = 0
            if !occluded {
                occluded = true
                if automatic { stopMotion() }
                message = L("画面被遮挡，移开后自动继续", "Covered · Will resume when clear")
            }
            return false
        case .gone:
            goneStreak += 1
            if goneStreak >= 2 {
                interrupt(L("目标窗口已关闭或移走，已保留已截图像", "Window closed · Capture kept"))
            }
            return false
        }
    }

    @available(macOS 14.0, *)
    @MainActor func receive(_ frame: ScrollFrames.Frame) async {
        if !started {
            started = true
            canDrive = target != nil && AXIsProcessTrusted()
        }
        received += 1
        guard !finishing || frame.time <= nextStep, let prior = history else { return }
        guard handleTargetPresence() else { return }

        var precomputedSamples: [UInt8]? = nil
        if !accepting {
            guard awaitingMotionAfterUndo else { return }
            // 丢弃早于撤回时刻的在途旧帧
            guard frame.time >= undoAt else { return }
            let revision = generation, token = session
            let sampled = await Task.detached(priority: .userInitiated) {
                ScrollJoin.sampleBytes(frame.pixels)
            }.value
            guard session == token, generation == revision, awaitingMotionAfterUndo else { return }
            guard !sampled.isEmpty else { return }
            guard let baseline = undoBaseline else {
                // 记录撤回后屏幕上当前静止的画面基准，防止把刚撤回的那段立刻又拼回去
                undoBaseline = sampled
                return
            }
            // 短暂防抖期内只同步基准，避免惯性尾帧误触恢复
            if frame.time < undoAt + 0.22 {
                undoBaseline = sampled
                return
            }
            // 一旦画面相对撤回后的静止基准发生实质变化（滚条拖拽/键盘翻页/触控板滑动），自动恢复接收
            guard ScrollJoin.hasMeaningfulChange(
                from: baseline,
                to: sampled,
                rows: frame.pixels.height,
                width: frame.pixels.width
            ) else { return }
            awaitingMotionAfterUndo = false
            undoBaseline = nil
            accepting = true
            precomputedSamples = sampled
        }

        let revision = generation, token = session
        processing = true
        let priorSamples = precomputedSamples
        let (next, step, previewPack) = await Task.detached(priority: .userInitiated) {
            var next = prior
            let result = next.append(frame.pixels, at: frame.time, precomputedSamples: priorSamples)
            let needsPreviewUpdate: Bool = {
                switch result {
                case .extra: return true
                case .revisit: return next.image.height > next.image.rows * 2
                default: return false
                }
            }()
            let pack = needsPreviewUpdate ? next.image.viewportPreview(maxWidth: 360) : nil
            return (next, result, pack)
        }.value
        guard session == token else { return }
        processing = false
        guard generation == revision, accepting else { return }
        guard handleTargetPresence() else { return }
        accept(next, step, previewPack)
    }

    private func accept(_ next: ScrollHistory, _ step: ScrollJoin.Step, _ previewPack: (image: CGImage, range: Range<CGFloat>)?) {
        if step != .mismatch { mismatchSince = nil }
        switch step {
        case .extra(let delta):
            joined += 1
            lockEdges()
            history = next
            viewport = next.image.viewport
            capturedHeight = next.image.height
            viewportHeight = max(1, next.image.rows)
            if !automatic { direction = delta < 0 ? .up : .down }
            canUndo = true
            if let pack = previewPack {
                preview = pack.image
                previewRange = pack.range
            }
            observed = step
            gap = false
            if !automatic { showHeight() }
        case .revisit:
            if !automatic, let old = history?.image.offset {
                direction = next.image.offset < old ? .up : .down
            }
            history = next
            viewport = next.image.viewport
            if let pack = previewPack {
                preview = pack.image
                previewRange = pack.range
            }
            observed = .revisit
            gap = false
            if !automatic { message = L("回看中 · 已截过", "Already captured") }
        case .same:
            if case .mismatch = observed { observed = .same }
            if gap { gap = false; showHeight() }
        case .mismatch:
            rejected += 1
            if mismatchSince == nil { mismatchSince = now }
            observed = step
        case .limit:
            interrupt(L("已达长图上限", "Image limit reached"))
        }
    }

    private func showHeight() {
        if let img = history?.image {
            let arrow = direction == .up ? "↑" : "↓"
            let screens = Double(img.height) / Double(max(1, img.rows))
            if screens >= 1.15 {
                let ratio = String(format: "%.1f", screens)
                message = "\(arrow) " + L("已截 \(img.height) 像素 · \(ratio) 屏", "\(img.height) px · \(ratio)×")
            } else {
                message = arrow + L(" 已截 \(img.height) 像素", " \(img.height) px captured")
            }
        }
    }

    private func lockEdges() {
        guard !moved else { return }
        moved = true
        backdrop = nil
        for line in edges { line.ignoresMouseEvents = true }
    }

    private func resumeFromUserScrollInput() {
        if awaitingMotionAfterUndo {
            awaitingMotionAfterUndo = false
            undoBaseline = nil
            accepting = true
        }
    }

    private func input(_ event: NSEvent) {
        guard running, !finishing else { return }
        if event.type == .leftMouseDragged || event.type == .leftMouseUp {
            // 拖动原生滚动条时唤醒抓帧，避免静态节流丢掉滚条松手后的最终画面
            requestFrame?()
            return
        }
        guard event.type == .scrollWheel else {
            stopMotion()
            // A click may begin a native scrollbar drag. The target identity
            // check, rather than the click itself, prevents changing windows.
            generation += 1
            return
        }
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == ScrollTarget.scrollMarker { return }
        guard event.scrollingDeltaY != 0 else { return }
        if automatic { stopMotion(); showHeight() }
        guard task != nil else { return }
        let location = NSEvent.mouseLocation
        if !rect.contains(location) {
            guard let target, let cgLoc = ScrollTarget.cgPoint(fromCocoa: location),
                  let hovered = ScrollTarget.at(cgLoc),
                  hovered.pid == target.pid, hovered.window == target.window else { return }
        }
        wheels += 1
        requestFrame?()
        // Direction is only a hint for recovery. Inertia and event delivery
        // can cross a reversal, so use image alignment for every actual join.
        let hint: ScrollDirection = event.scrollingDeltaY > 0 ? .up : .down
        if direction != hint { direction = hint }
        resumeFromUserScrollInput()
        accepting = true
    }

    private func noteNavigationKey(_ keyCode: Int64) {
        guard running, !finishing else { return }
        // 方向键上下 / PageUp / PageDown / Home / End / Space
        let navKeys: Set<Int64> = [125, 126, 116, 121, 115, 119, 49]
        guard navKeys.contains(keyCode) else { return }
        if automatic { stopMotion(); showHeight() }
        if keyCode == 126 || keyCode == 116 || keyCode == 115 {
            direction = .up
        } else if keyCode == 125 || keyCode == 121 || keyCode == 119 || keyCode == 49 {
            direction = .down
        }
        resumeFromUserScrollInput()
        requestFrame?()
    }

    private func tick() {
        if let review = pendingFinish {
            guard !processing, now >= nextStep else { return }
            if !review && !gap && observed == .mismatch {
                // A Return immediately after a missed frame must not silently
                // export a partial image. Let the user repair or keep it.
                pendingFinish = nil
                finishing = false
                markGap()
            } else { complete(review: review) }
            return
        }
        guard running, !finishing else { return }
        // 若正处于被遮挡状态，轮询检查遮挡是否已经移开以便第一时间恢复
        if occluded {
            if handleTargetPresence() {
                requestFrame?()
            }
            return
        }
        if !automatic {
            if accepting, !gap, observed == .mismatch, let since = mismatchSince, now - since > 0.28 {
                markGap()
            }
            return
        }
        guard now >= nextStep, !processing else { return }
        let step = observed
        observed = .same
        run(driver.observe(step))
    }

    private func markGap() {
        if !gap { gapDirection = direction }
        gap = true
        message = gapDirection == .up
            ? L("往下滚一点补齐", "Scroll down to reconnect")
            : L("往上滚一点补齐", "Scroll up to reconnect")
    }

    func toggleAuto() {
        if automatic { stopMotion(); showHeight(); return }
        guard canDrive, !gap, !occluded else { return }
        beginMotion(repair: false)
    }

    func repair() {
        guard gap, canDrive, !automatic, !occluded else { return }
        beginMotion(repair: true)
    }

    private func beginMotion(repair: Bool) {
        lockEdges()
        resumeFromUserScrollInput()
        accepting = true
        automatic = true
        observed = .same
        if repair { direction = gapDirection }
        message = repair ? L("正在补截", "Recovering…") : direction == .up
            ? L("正在向上滚动", "Scrolling up") : L("正在向下滚动", "Scrolling down")
        run(driver.start(repair: repair, direction: direction))
    }

    private func run(_ action: ScrollDriver.Action) {
        nextStep = now + 0.34
        switch action {
        case .wheel(let amount):
            requestFrame?()
            guard target?.scroll(amount) == true else {
                stopMotion()
                if currentTargetPresence() == .occluded {
                    _ = handleTargetPresence()
                } else {
                    canDrive = false
                    message = L("请手动滚动", "Scroll manually")
                }
                return
            }
            if driver.mode == .seeking { observed = .mismatch }
        case .finish:
            stopMotion()
            showHeight()
        case .manual:
            stopMotion()
            markGap()
        case .wait: break
        }
    }

    private func stopMotion() {
        automatic = false
        driver.stop()
    }

    func undo() {
        guard !finishing, canUndo else { return }
        stopMotion()
        generation += 1
        accepting = false
        awaitingMotionAfterUndo = true
        undoAt = now
        undoBaseline = nil
        observed = .same
        gap = false
        mismatchSince = nil
        history?.undo()
        viewport = history?.image.viewport ?? 0..<1
        capturedHeight = history?.image.height ?? 0
        viewportHeight = max(1, history?.image.rows ?? 1)
        canUndo = history?.canUndo == true
        if let vp = history?.image.viewportPreview(maxWidth: 360) {
            preview = vp.image
            previewRange = vp.range
        } else {
            preview = history?.image.finish(maxWidth: 360)
            previewRange = 0..<1
        }
        message = L("已撤回 · 继续滚或回车复制", "Undone · Scroll or Return")
    }

    private func interrupt(_ reason: String) {
        session = UUID()
        task?.cancel()
        requestFrame = nil
        task = nil
        processing = false
        accepting = false
        awaitingMotionAfterUndo = false
        undoBaseline = nil
        occluded = false
        canDrive = false
        stopMotion()
        lockEdges()
        message = reason
    }

    func finish(review: Bool) {
        guard running, !finishing else { return }
        stopMotion()
        finishing = true
        // Allow the final display update through when Return follows a flick.
        nextStep = now + (accepting ? (started ? 0.16 : 0.6) : 0)
        pendingFinish = review
    }

    private func complete(review: Bool) {
        guard let image = history?.image else { cancel(); return }
        pendingFinish = nil
        cancel()
        Task { @MainActor in
            let encoded: (cg: CGImage, png: Data?)? = await Task.detached(priority: .userInitiated) {
                guard let output = image.finish() else { return nil }
                let png = review ? nil : (try? BatchRecipe.encode(output, jpeg: false))
                return (output, png)
            }.value
            guard let encoded else {
                ToastHUD.shared.show(message: L("无法合成长截图", "Could not assemble image"), symbol: "exclamationmark.circle")
                return
            }
            if !review, let png = encoded.png, Self.copyPNG(png, to: .general) {
                ToastHUD.shared.show(message: L("已复制长截图", "Screenshot copied"), symbol: "checkmark.circle.fill")
                return
            }
            let result = NSImage(cgImage: encoded.cg, size: .zero)
            if review || !Self.copy(result, to: .general) {
                PreviewTools.shared.review(result, redact: false)
            } else {
                ToastHUD.shared.show(message: L("已复制长截图", "Screenshot copied"), symbol: "checkmark.circle.fill")
            }
        }
    }

    static func copyPNG(_ data: Data, to board: NSPasteboard) -> Bool {
        board.clearContents()
        return board.setData(data, forType: .png)
    }

    static func copy(_ image: NSImage, to board: NSPasteboard) -> Bool {
        board.clearContents()
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let png = try? BatchRecipe.encode(cg, jpeg: false) {
            return board.setData(png, forType: .png)
        }
        return board.writeObjects([image])
    }

    /// 在目标应用内滚动时也能可靠响应 Esc / 回车 / ⌘C / ⌘Z，避免焦点离开小窗导致热键失灵或误发聊天消息；
    /// 同时监听方向键/PageUp/PageDown/空格等翻页按键（不吞事件），用于撤回后自动恢复接图。
    private func installSessionKeyInterceptor() {
        removeSessionKeyInterceptor()
        if AXIsProcessTrusted() {
            let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            if let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let session = Unmanaged<ScrollSession>.fromOpaque(userInfo).takeUnretainedValue()
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        if let activeTap = session.keyEventTap {
                            CGEvent.tapEnable(tap: activeTap, enable: true)
                        }
                        return Unmanaged.passUnretained(event)
                    }
                    guard type == .keyDown, session.running, !session.finishing else {
                        return Unmanaged.passUnretained(event)
                    }
                    let kc = event.getIntegerValueField(.keyboardEventKeycode)
                    let relevant: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
                    let mods = event.flags.intersection(relevant)
                    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                    if mods.isEmpty && kc == 53 { // Esc
                        DispatchQueue.main.async { session.cancel() }
                        return nil
                    }
                    if mods.isEmpty && (kc == 36 || kc == 76) { // Return / Enter
                        if !isRepeat { DispatchQueue.main.async { session.finish(review: false) } }
                        return nil
                    }
                    if mods == .maskCommand && kc == 8 { // ⌘C
                        if !isRepeat { DispatchQueue.main.async { session.finish(review: false) } }
                        return nil
                    }
                    if mods == .maskCommand && kc == 6 { // ⌘Z
                        if !isRepeat { DispatchQueue.main.async { session.undo() } }
                        return nil
                    }
                    if mods.isEmpty || mods == .maskShift {
                        DispatchQueue.main.async { session.noteNavigationKey(kc) }
                    }
                    return Unmanaged.passUnretained(event)
                },
                userInfo: refcon
            ) {
                let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
                CGEvent.tapEnable(tap: tap, enable: true)
                keyEventTap = tap
                keyEventTapSource = source
                return
            }
        }
        // 未授权辅助功能时用全局监听器兜底（不吞事件，但仍可响应 Esc / 回车 / ⌘C / ⌘Z 及翻页键）
        globalKeyObserver = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.running, !self.finishing else { return }
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if flags.isEmpty && event.keyCode == 53 {
                DispatchQueue.main.async { self.cancel() }
            } else if (flags.isEmpty && [36, 76].contains(event.keyCode))
                        || (flags == .command && event.charactersIgnoringModifiers?.lowercased() == "c") {
                if !event.isARepeat { DispatchQueue.main.async { self.finish(review: false) } }
            } else if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "z" {
                if !event.isARepeat { DispatchQueue.main.async { self.undo() } }
            } else if flags.isEmpty || flags == .shift {
                let kc = Int64(event.keyCode)
                DispatchQueue.main.async { self.noteNavigationKey(kc) }
            }
        }
    }

    private func removeSessionKeyInterceptor() {
        if let tap = keyEventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = keyEventTapSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
            keyEventTap = nil
            keyEventTapSource = nil
        }
        if let globalKeyObserver {
            NSEvent.removeMonitor(globalKeyObserver)
            self.globalKeyObserver = nil
        }
    }

    func cancel() {
        // Only counters, never screen pixels, window titles or clipboard contents.
        log.info("frames=\(self.received, privacy: .public) wheels=\(self.wheels, privacy: .public) joins=\(self.joined, privacy: .public) misses=\(self.rejected, privacy: .public)")
        removeSessionKeyInterceptor()
        session = UUID()
        task?.cancel()
        requestFrame = nil
        task = nil
        timer?.invalidate()
        timer = nil
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        if let inputObserver { NSEvent.removeMonitor(inputObserver) }
        displayObserver = nil
        inputObserver = nil
        if let escapeObserver { NSEvent.removeMonitor(escapeObserver) }
        escapeObserver = nil
        for line in edges { line.orderOut(nil); line.contentView = nil }
        edges.removeAll()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        screen = nil
        target = nil
        pendingFinish = nil
        history = nil
        backdrop = nil
        preview = nil
        awaitingMotionAfterUndo = false
        undoBaseline = nil
        occluded = false
        goneStreak = 0
    }
}
