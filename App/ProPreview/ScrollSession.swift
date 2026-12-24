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
    init(height: CGFloat) { distance = max(8,Int(height * 0.18)) }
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

private struct ScrollTarget: Equatable {
    static let scrollMarker: Int64 = 0x5350444F54
    let pid: pid_t
    let window: CGWindowID
    let point: CGPoint

    static func at(_ point: CGPoint) -> Self? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] else { return nil }
        for item in list {
            guard let pid = item[kCGWindowOwnerPID as String] as? Int32,
                  let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  CGRect(dictionaryRepresentation: bounds)?.contains(point) == true,
                  let window = item[kCGWindowNumber as String] as? UInt32 else { continue }
            if pid == getpid() && (item[kCGWindowLayer as String] as? Int) != 0 { continue }
            guard pid != getpid(), (item[kCGWindowLayer as String] as? Int) == 0 else { return nil }
            return Self(pid: pid, window: window, point: point)
        }
        return nil
    }

    func scroll(_ amount: Int) -> Bool {
        guard AXIsProcessTrusted(), Self.at(point) == self,
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                  wheel1: Int32(-amount), wheel2: 0, wheel3: 0) else { return false }
        event.setIntegerValueField(.eventSourceUserData, value: Self.scrollMarker)
        event.location = point
        event.flags = []
        event.postToPid(pid)
        return true
    }
}

final class ScrollSession: ObservableObject {
    static let shared = ScrollSession()
    @Published var message = ""
    @Published var preview: CGImage?
    @Published var viewport: Range<CGFloat> = 0..<1
    @Published var direction: ScrollDirection = .down
    @Published var gap = false
    @Published var canUndo = false
    @Published var canDrive = false
    @Published var automatic = false
    @Published var finishing = false

    private var panel: ScrollPanel?
    private var edges: [NSPanel] = []
    private var displayObserver: NSObjectProtocol?
    private var inputObserver: Any?
    private var escapeObserver: Any?
    private var rect = CGRect.zero
    private var screen: NSScreen?
    private var backdrop: CGImage?
    private var target: ScrollTarget?
    private var history: ScrollHistory?
    private var task: Task<Void,Never>?
    private var timer: Timer?
    private var session = UUID()
    private var generation = 0
    private var driver = ScrollDriver(height:600)
    private var nextStep = 0.0
    private var observed: ScrollJoin.Step = .same
    private var accepting = false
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

    func start(image: NSImage, rect: CGRect, backdrop: CGImage?) {
        guard !running else { return }
        guard #available(macOS 14.0, *) else {
            ToastHUD.shared.show(message: L("长截图需要 macOS 14 或更高版本", "Requires macOS 14"), symbol: "info.circle")
            return
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(rect) }),
              let first = image.cgImage(forProposedRect:nil,context:nil,hints:nil),
              first.width >= 100, first.height >= 160, first.width*first.height <= 20_000_000 else {
            ToastHUD.shared.show(message:L("请重新框选合适大小的滚动区域","Resize the capture area"),symbol:"info.circle")
            return
        }
        self.screen = screen
        self.backdrop = backdrop
        let badge = ScrollPanel(frame:ScrollLayout.panel(for:rect,in:screen.visibleFrame))
        panel = badge
        badge.shortcut = { [weak self] event in
            let flags = event.modifierFlags.intersection([.command,.control,.option,.shift])
            if flags.isEmpty && event.keyCode == 53 { self?.cancel(); return true }
            if (flags.isEmpty && [36,76].contains(event.keyCode)) ||
                (flags == .command && event.charactersIgnoringModifiers?.lowercased() == "c") {
                if !event.isARepeat { self?.finish(review:false) }
                return true
            }
            if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "z" {
                if !event.isARepeat { self?.undo() }
                return true
            }
            return false
        }
        escapeObserver = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self, weak badge] event in
            guard self != nil, let badge, event.keyCode == 53,
                  event.window === badge || badge.isKeyWindow,
                  badge.shortcut?(event) == true else { return event }
            return nil
        }
        badge.contentView = NSHostingView(rootView: ScrollBadge(session:self))
        for side in [CGRectEdge.minXEdge,.maxXEdge,.minYEdge,.maxYEdge] {
            let line = NSPanel(contentRect:.zero,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
            line.isReleasedWhenClosed = false
            line.level = .floating
            line.isOpaque = false
            line.hidesOnDeactivate = false
            line.backgroundColor = .clear
            line.hasShadow = false
            line.collectionBehavior = badge.collectionBehavior
            line.animationBehavior = .none
            let edge = ScrollEdge(side:side) { [weak self] side,delta,ended in
                self?.resize(side,delta,ended)
            }
            line.contentView = edge
            edge.place(rect)
            line.orderFrontRegardless()
            edges.append(line)
        }
        badge.makeKeyAndOrderFront(nil)
        displayObserver = NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,
            object:nil,queue:.main) { [weak self] _ in
                self?.interrupt(L("屏幕变化，已停止","Display changed"))
            }
        inputObserver = NSEvent.addGlobalMonitorForEvents(matching:[.scrollWheel,.leftMouseDown,.rightMouseDown]) { [weak self] event in
            self?.input(event)
        }
        let timer = Timer(timeInterval:0.08,repeats:true) { [weak self] _ in self?.tick() }
        self.timer = timer
        RunLoop.main.add(timer,forMode:.common)
        configure(first,rect:rect)
    }

    @available(macOS 14.0, *)
    private func resize(_ side: CGRectEdge, _ delta: CGPoint, _ ended: Bool) {
        guard !moved, !finishing, let screen, let backdrop else { return }
        let r = ScrollLayout.resize(rect,edge:side,delta:delta,screen:screen.frame,scale:screen.backingScaleFactor)
        for line in edges { (line.contentView as? ScrollEdge)?.place(r) }
        panel?.setFrame(ScrollLayout.panel(for:r,in:screen.visibleFrame),display:true)
        guard ended, r != rect else { return }
        let source = ScrollLayout.source(r,screen:screen.frame)
        let scale = screen.backingScaleFactor
        let px = CGRect(x:round(source.minX*scale),y:round(source.minY*scale),
                        width:round(r.width*scale),height:round(r.height*scale))
        guard let image = backdrop.cropping(to:px) else { return }
        configure(image,rect:r)
    }

    // Capture is driven by delivered frames. Scroll events are optional hints:
    // keyboard scrolling and the inertial tail may have no wheel events at all.
    func prepare(_ first: CGImage, rect: CGRect) {
        self.rect = rect
        started = false
        accepting = true
        processing = false
        moved = false
        direction = .down
        viewport = 0..<1
        finishing = false
        pendingFinish = nil
        canUndo = false
        gap = false
        automatic = false
        canDrive = false
        mismatchSince = nil
        received = 0; wheels = 0; joined = 0; rejected = 0
        observed = .same
        driver = ScrollDriver(height:rect.height)
        history = ScrollHistory(first)
        preview = history?.image.finish(maxWidth:328)
        message = L("上下滚动 · 回车复制","Scroll either way · Return to copy")
    }

    @available(macOS 14.0, *)
    private func configure(_ first: CGImage, rect: CGRect) {
        task?.cancel()
        let token = UUID()
        session = token
        prepare(first,rect:rect)
        guard let screen, let panel,
              let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
            interrupt(L("无法识别屏幕","Display unavailable")); return
        }
        let source = ScrollLayout.source(rect,screen:screen.frame)
        let bounds = CGDisplayBounds(id)
        target = ScrollTarget.at(CGPoint(x:bounds.minX+source.midX,y:bounds.minY+source.midY))
        let overlays = Set((edges + [panel]).map { CGWindowID($0.windowNumber) })
        let width = first.width, height = first.height
        task = Task { @MainActor [weak self] in
            let feed = ScrollFrames(width:width,height:height)
            defer { feed.stop() }
            do {
                try await feed.start(displayID:id,rect:source,overlays:overlays)
                guard let self, self.session == token else { return }
                self.requestFrame = { [weak feed] in feed?.hintMotion() }
                for try await frame in feed.frames {
                    guard self.session == token, !Task.isCancelled else { return }
                    await self.receive(frame)
                }
            } catch {
                guard let self, self.session == token, !Task.isCancelled else { return }
                self.interrupt(L("已停止，保留已截图像","Stopped · Capture kept"))
            }
        }
    }

    @available(macOS 14.0, *)
    @MainActor func receive(_ frame: ScrollFrames.Frame) async {
        if !started {
            started = true
            canDrive = target != nil && AXIsProcessTrusted()
        }
        received += 1
        guard accepting, !finishing || frame.time <= nextStep, let prior = history else { return }
        guard sameTarget else { interrupt(L("窗口已切换","Window changed")); return }
        let revision = generation, token = session
        processing = true
        let (next,step,mini) = await Task.detached(priority:.userInitiated) {
            var next = prior
            let result = next.append(frame.pixels,at:frame.time)
            let mini = next.image.height > prior.image.height ? next.image.finish(maxWidth:328) : nil
            return (next,result,mini)
        }.value
        guard session == token else { return }
        processing = false
        guard generation == revision, accepting else { return }
        guard sameTarget else { interrupt(L("窗口已切换","Window changed")); return }
        accept(next,step,mini)
    }

    private var sameTarget: Bool {
        guard let target else { return true }
        return ScrollTarget.at(target.point) == target
    }

    private func accept(_ next: ScrollHistory, _ step: ScrollJoin.Step, _ mini: CGImage?) {
        if step != .mismatch { mismatchSince = nil }
        switch step {
        case .extra(let delta):
            joined += 1
            lockEdges()
            history = next
            viewport = next.image.viewport
            if !automatic { direction = delta < 0 ? .up : .down }
            canUndo = true
            if let mini { preview = mini }
            observed = step
            gap = false
            if !automatic { showHeight() }
        case .revisit:
            if !automatic, let old = history?.image.offset {
                direction = next.image.offset < old ? .up : .down
            }
            history = next
            viewport = next.image.viewport
            observed = .revisit
            gap = false
            if !automatic { message = L("回看中 · 已截过","Already captured") }
        case .same:
            if case .mismatch = observed { observed = .same }
            if gap { gap = false; showHeight() }
        case .mismatch:
            rejected += 1
            if mismatchSince == nil { mismatchSince = now }
            observed = step
        case .limit:
            interrupt(L("已达长图上限","Image limit reached"))
        }
    }

    private func showHeight() {
        if let h = history?.image.height {
            let arrow = direction == .up ? "↑" : "↓"
            message = arrow + L(" 已截 \(h) 像素"," \(h) px captured")
        }
    }

    private func lockEdges() {
        guard !moved else { return }
        moved = true
        backdrop = nil
        for line in edges { line.ignoresMouseEvents = true }
    }

    private func input(_ event: NSEvent) {
        guard running, !finishing else { return }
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
            guard let target, let top = NSScreen.screens.first?.frame.maxY,
                  let hovered = ScrollTarget.at(CGPoint(x:location.x, y:top-location.y)),
                  hovered.pid == target.pid, hovered.window == target.window else { return }
        }
        if panel?.isKeyWindow == false { panel?.makeKey() }
        wheels += 1
        requestFrame?()
        // Direction is only a hint for recovery. Inertia and event delivery
        // can cross a reversal, so use image alignment for every actual join.
        let hint: ScrollDirection = event.scrollingDeltaY > 0 ? .up : .down
        if direction != hint { direction = hint }
        accepting = true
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
            } else { complete(review:review) }
            return
        }
        guard running, !finishing else { return }
        if !automatic {
            if accepting, !gap, observed == .mismatch, let since = mismatchSince, now-since > 0.28 {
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
            ? L("往下滚一点补齐","Scroll down to reconnect")
            : L("往上滚一点补齐","Scroll up to reconnect")
    }

    func toggleAuto() {
        if automatic { stopMotion(); showHeight(); return }
        guard canDrive, !gap else { return }
        beginMotion(repair:false)
    }

    func repair() {
        guard gap, canDrive, !automatic else { return }
        beginMotion(repair:true)
    }

    private func beginMotion(repair: Bool) {
        lockEdges()
        accepting = true
        automatic = true
        observed = .same
        if repair { direction = gapDirection }
        message = repair ? L("正在补截","Recovering…") : direction == .up
            ? L("正在向上滚动","Scrolling up") : L("正在向下滚动","Scrolling down")
        run(driver.start(repair:repair,direction:direction))
    }

    private func run(_ action: ScrollDriver.Action) {
        nextStep = now + 0.34
        switch action {
        case .wheel(let amount):
            requestFrame?()
            guard target?.scroll(amount) == true else {
                stopMotion()
                canDrive = false
                message = L("请手动滚动","Scroll manually")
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
        observed = .same
        gap = false
        mismatchSince = nil
        history?.undo()
        viewport = history?.image.viewport ?? 0..<1
        canUndo = history?.canUndo == true
        preview = history?.image.finish(maxWidth:328)
        message = L("已撤回，回车复制","Undone · Return to copy")
    }

    private func interrupt(_ reason: String) {
        session = UUID()
        task?.cancel()
        requestFrame = nil
        task = nil
        processing = false
        accepting = false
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
                ProShelf.shared.ignoreCurrentChange()
                ToastHUD.shared.show(message: L("已复制长截图", "Screenshot copied"), symbol: "checkmark.circle.fill")
                return
            }
            let result = NSImage(cgImage: encoded.cg, size: .zero)
            if review || !Self.copy(result, to: .general) {
                PreviewTools.shared.review(result, redact: false)
            } else {
                ProShelf.shared.ignoreCurrentChange()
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

    func cancel() {
        // Only counters, never screen pixels, window titles or clipboard contents.
        log.info("frames=\(self.received,privacy:.public) wheels=\(self.wheels,privacy:.public) joins=\(self.joined,privacy:.public) misses=\(self.rejected,privacy:.public)")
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
    }
}
