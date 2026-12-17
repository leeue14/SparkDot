import Cocoa
import Carbon.HIToolbox
import ApplicationServices
import os

private let winLogger = Logger(subsystem: AppConfig.appBundleID, category: "WindowManager")

private struct ScreenWindowCandidate {
    let pid: pid_t
    let appName: String
    let cgBounds: CGRect
    let axWindow: AXUIElement
}

/// 基于 macOS Accessibility API 与 Carbon 全局热键的轻量窗口整理器（懒申请权限，热键可一键开关）
final class WindowManager {
    static let shared = WindowManager()

    private var windowHotKeyRefs: [EventHotKeyRef] = []
    /// 截图 / 提字 / 翻译三个可自定义快捷键，各管各的，关掉一个不影响另外两个
    private var captureHotKeyRefs: [HotkeyAction: EventHotKeyRef] = [:]
    private var alwaysOnHotKeyRefs: [EventHotKeyRef] = []
    private var hotKeyHandlerRef: EventHandlerRef?
    private var actionByHotKeyID: [UInt32: WindowAction] = [:]
    private var customHotKeyHandlers: [UInt32: () -> Void] = [:]
    /// 快捷键被别的软件占了（或选了微信同款 ⌃⌘A）且已授辅助功能权限时，用头部 CGEventTap 抢先拦截
    private var priorityEventTap: CFMachPort?
    private var priorityEventTapSource: CFRunLoopSource?
    private var priorityTapBindings: [(keyCode: Int64, flags: CGEventFlags, action: HotkeyAction)] = []

    enum CaptureShortcutStatus: Equatable {
        case disabled
        case registered
        case interceptedViaAccessibility
        case conflictNeedsAccessibility
    }

    private var hotkeyStatuses: [HotkeyAction: CaptureShortcutStatus] = [:]
    /// 最近一次生效的组合，录新快捷键时临时停用、录完照此恢复
    private var appliedCaptureHotkeys: [HotkeyAction: HotkeyCombo] = [:]
    private var isSuspendedForRecording = false
    private var appliedWithAccessibility = false
    private var lastUndoSnapshot: [(pid: pid_t, axWindow: AXUIElement, originalFrame: CGRect)] = []
    private(set) var hotkeysEnabled: Bool = false

    var onCaptureShortcut: (() -> Void)?
    var onCaptureOCRShortcut: (() -> Void)?
    var onCaptureTranslateShortcut: (() -> Void)?
    var onOpenPreferencesShortcut: (() -> Void)?

    private init() {}

    // MARK: - Accessibility Permission

    static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityPermissionIfNeeded() -> Bool {
        if AXIsProcessTrusted() { return true }
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = L("需要授予「辅助功能」权限", "Accessibility Permission Required")
            alert.informativeText = L("""
            整理其他应用的窗口需要先在系统设置里打开辅助功能权限。

            请前往「系统设置 → 隐私与安全性 → 辅助功能」，打开「\(L10n.brandName)」开关即可。
            """, """
            Arranging windows requires macOS Accessibility permission.

            Enable \(L10n.brandName) in System Settings → Privacy & Security → Accessibility.
            """)
            alert.addButton(withTitle: L("打开辅助功能设置", "Open Accessibility Settings"))
            alert.addButton(withTitle: L("稍后再说", "Later"))
            if alert.runModal() == .alertFirstButtonReturn {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        return false
    }

    // MARK: - Always-On Global Shortcuts（无需辅助功能权限，防止刘海屏找不到菜单栏图标时无法进设置）

    func registerAlwaysOnGlobalShortcuts() {
        for ref in alwaysOnHotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        alwaysOnHotKeyRefs.removeAll()
        installEventHandlerIfNeeded()

        let sig: OSType = 0x4D53504B // 'MSPK'
        // 201: ⌃⌥, 全局打开设置窗口
        let hotKeyID = EventHotKeyID(signature: sig, id: 201)
        var ref: EventHotKeyRef?
        if RegisterEventHotKey(UInt32(kVK_ANSI_Comma), UInt32(controlKey | optionKey), hotKeyID, GetApplicationEventTarget(), 0, &ref) == noErr,
           let unwrapped = ref {
            alwaysOnHotKeyRefs.append(unwrapped)
            customHotKeyHandlers[201] = { WindowManager.shared.onOpenPreferencesShortcut?() }
        }
    }

    // MARK: - 截图 / 提字 / 翻译快捷键（用户可自定义，无需辅助功能权限；被占用时有权限就抢先拦截）

    func status(for action: HotkeyAction) -> CaptureShortcutStatus {
        hotkeyStatuses[action] ?? .disabled
    }

    var captureShortcutStatus: CaptureShortcutStatus { status(for: .capture) }

    func applyCaptureHotkeys(_ combos: [HotkeyAction: HotkeyCombo]) {
        appliedCaptureHotkeys = combos
        unregisterCaptureHotkeys()
        hotkeyStatuses.removeAll()
        guard !isSuspendedForRecording else { return }
        let hasAx = Self.hasAccessibilityPermission
        appliedWithAccessibility = hasAx
        installEventHandlerIfNeeded()

        let sig: OSType = 0x4D53504B // 'MSPK'
        var needTap: [(HotkeyAction, HotkeyCombo)] = []
        for action in HotkeyAction.allCases {
            guard let combo = combos[action] else {
                hotkeyStatuses[action] = .disabled
                continue
            }
            // 已授辅助功能权限时，截图 / 提字 / 翻译三个键统一走头部拦截，避免被其他软件静默抢占
            if hasAx {
                needTap.append((action, combo))
                continue
            }
            if registerCarbonHotkey(action, combo, signature: sig) {
                hotkeyStatuses[action] = .registered
            } else {
                hotkeyStatuses[action] = .conflictNeedsAccessibility
            }
        }

        if !needTap.isEmpty {
            priorityTapBindings = needTap.map { (Int64($0.1.keyCode), Self.cgFlags($0.1), $0.0) }
            if installPriorityEventTap() {
                for (action, _) in needTap { hotkeyStatuses[action] = .interceptedViaAccessibility }
            } else {
                // 拦截装不上（权限状态过期、重签名后没重新授权等），退回普通注册，至少别让这个键完全失灵
                priorityTapBindings.removeAll()
                for (action, combo) in needTap {
                    let ok = captureHotKeyRefs[action] == nil && registerCarbonHotkey(action, combo, signature: sig)
                    hotkeyStatuses[action] = ok ? .registered : .conflictNeedsAccessibility
                }
            }
        }
    }

    private func registerCarbonHotkey(_ action: HotkeyAction, _ combo: HotkeyCombo, signature: OSType) -> Bool {
        let hotKeyID = EventHotKeyID(signature: signature, id: action.hotKeyID)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(combo.keyCode), Self.carbonModifiers(combo), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let unwrapped = ref else {
            winLogger.error("register hotkey \(action.rawValue, privacy: .public) failed: \(status)")
            return false
        }
        captureHotKeyRefs[action] = unwrapped
        customHotKeyHandlers[action.hotKeyID] = { [weak self] in self?.fire(action) }
        return true
    }

    /// 上次注册时还没有辅助功能权限、现在有了，就重新注册一遍，让被占用的键和 ⌃⌘A 改走优先拦截。
    /// 只在权限从无到有时重来一次，避免设置页每次刷新都把快捷键注销再注册。
    func retakeHotkeysIfAccessibilityGranted() {
        guard !isSuspendedForRecording, !appliedWithAccessibility, Self.hasAccessibilityPermission else { return }
        applyCaptureHotkeys(appliedCaptureHotkeys)
    }

    /// 录新快捷键时先把闪点自己的全局快捷键都停掉，不然按下去会直接触发截图、整理窗口，录不进来
    func suspendAllHotkeysForRecording() {
        guard !isSuspendedForRecording else { return }
        isSuspendedForRecording = true
        unregisterCaptureHotkeys()
        for ref in alwaysOnHotKeyRefs { UnregisterEventHotKey(ref) }
        alwaysOnHotKeyRefs.removeAll()
        if hotkeysEnabled { unregisterHotkeys() }
    }

    func resumeAllHotkeysAfterRecording() {
        guard isSuspendedForRecording else { return }
        isSuspendedForRecording = false
        registerAlwaysOnGlobalShortcuts()
        if hotkeysEnabled { registerHotkeys() }
        applyCaptureHotkeys(appliedCaptureHotkeys)
    }

    private func unregisterCaptureHotkeys() {
        for (action, ref) in captureHotKeyRefs {
            UnregisterEventHotKey(ref)
            customHotKeyHandlers.removeValue(forKey: action.hotKeyID)
        }
        captureHotKeyRefs.removeAll()
        tearDownPriorityEventTap()
        priorityTapBindings.removeAll()
    }

    private func fire(_ action: HotkeyAction) {
        switch action {
        case .capture:   onCaptureShortcut?()
        case .ocr:       onCaptureOCRShortcut?()
        case .translate: onCaptureTranslateShortcut?()
        }
    }

    private static func carbonModifiers(_ combo: HotkeyCombo) -> UInt32 {
        var mods: UInt32 = 0
        if combo.has(HotkeyCombo.command) { mods |= UInt32(cmdKey) }
        if combo.has(HotkeyCombo.shift) { mods |= UInt32(shiftKey) }
        if combo.has(HotkeyCombo.option) { mods |= UInt32(optionKey) }
        if combo.has(HotkeyCombo.control) { mods |= UInt32(controlKey) }
        return mods
    }

    private static func cgFlags(_ combo: HotkeyCombo) -> CGEventFlags {
        var flags: CGEventFlags = []
        if combo.has(HotkeyCombo.command) { flags.insert(.maskCommand) }
        if combo.has(HotkeyCombo.shift) { flags.insert(.maskShift) }
        if combo.has(HotkeyCombo.option) { flags.insert(.maskAlternate) }
        if combo.has(HotkeyCombo.control) { flags.insert(.maskControl) }
        return flags
    }

    private func installPriorityEventTap() -> Bool {
        tearDownPriorityEventTap()

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo = userInfo else { return Unmanaged.passUnretained(event) }
                let mgr = Unmanaged<WindowManager>.fromOpaque(userInfo).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let activeTap = mgr.priorityEventTap {
                        CGEvent.tapEnable(tap: activeTap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }
                guard type == .keyDown else { return Unmanaged.passUnretained(event) }
                let kc = event.getIntegerValueField(.keyboardEventKeycode)
                let relevantMask: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]
                let activeMods = event.flags.intersection(relevantMask)
                if let hit = mgr.priorityTapBindings.first(where: { $0.keyCode == kc && $0.flags == activeMods }) {
                    if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                        DispatchQueue.main.async {
                            mgr.fire(hit.action)
                        }
                    }
                    // 吞掉事件，防止微信等后序进程同时触发截图
                    return nil
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        priorityEventTap = tap
        priorityEventTapSource = source
        return true
    }

    private func tearDownPriorityEventTap() {
        if let tap = priorityEventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            priorityEventTap = nil
        }
        if let source = priorityEventTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            priorityEventTapSource = nil
        }
    }

    // MARK: - Global Window Hotkeys (Carbon RegisterEventHotKey, Ctrl + Option)

    func setHotkeysEnabled(_ enabled: Bool) {
        if enabled {
            registerHotkeys()
        } else {
            unregisterHotkeys()
        }
        hotkeysEnabled = enabled
    }

    private func registerHotkeys() {
        unregisterHotkeys()
        installEventHandlerIfNeeded()

        let modifiers: UInt32 = UInt32(controlKey | optionKey)
        let bindings: [(UInt32, WindowAction)] = [
            (UInt32(kVK_LeftArrow),  .leftHalf),
            (UInt32(kVK_RightArrow), .rightHalf),
            (UInt32(kVK_UpArrow),    .topHalf),
            (UInt32(kVK_DownArrow),  .bottomHalf),
            (UInt32(kVK_Return),     .maximize),
            (UInt32(kVK_ANSI_C),     .center),
            (UInt32(kVK_ANSI_LeftBracket),  .leftTwoThirds),
            (UInt32(kVK_ANSI_RightBracket), .rightOneThird),
            (UInt32(kVK_ANSI_1),     .topLeft),
            (UInt32(kVK_ANSI_2),     .topRight),
            (UInt32(kVK_ANSI_3),     .bottomLeft),
            (UInt32(kVK_ANSI_4),     .bottomRight),
            (UInt32(kVK_ANSI_H),     .arrangeTwoLeftRight),
            (UInt32(kVK_ANSI_V),     .arrangeTwoTopBottom),
            (UInt32(kVK_ANSI_A),     .arrangeAutoTile),
            (UInt32(kVK_ANSI_N),     .nextScreen),
            (UInt32(kVK_ANSI_Z),     .undoLastArrange)
        ]

        let sig: OSType = 0x4D53504B // 'MSPK'
        for (idx, (keyCode, action)) in bindings.enumerated() {
            let idNum = UInt32(idx + 1)
            let hotKeyID = EventHotKeyID(signature: sig, id: idNum)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let unwrapped = ref {
                windowHotKeyRefs.append(unwrapped)
                actionByHotKeyID[idNum] = action
            } else {
                winLogger.warning("Failed to register hotkey for \(action.rawValue, privacy: .public): \(status)")
            }
        }
    }

    private func unregisterHotkeys() {
        for ref in windowHotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        windowHotKeyRefs.removeAll()
        actionByHotKeyID.removeAll()
    }

    private func installEventHandlerIfNeeded() {
        guard hotKeyHandlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, _ in
            guard let event = event else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            if err == noErr {
                if let action = WindowManager.shared.actionByHotKeyID[hkID.id] {
                    DispatchQueue.main.async {
                        WindowManager.shared.perform(action)
                    }
                    return noErr
                }
                if let custom = WindowManager.shared.customHotKeyHandlers[hkID.id] {
                    DispatchQueue.main.async {
                        custom()
                    }
                    return noErr
                }
            }
            return OSStatus(eventNotHandledErr)
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, nil, &hotKeyHandlerRef)
    }

    // MARK: - Perform Actions

    func perform(_ action: WindowAction) {
        guard Self.requestAccessibilityPermissionIfNeeded() else { return }

        switch action {
        case .arrangeTwoLeftRight, .arrangeTwoTopBottom, .arrangeAutoTile:
            performMultiWindowArrange(action)
        case .nextScreen:
            moveFrontmostWindowToNextScreen()
        case .undoLastArrange:
            performUndoLastArrange()
        default:
            performSingleWindowAction(action)
        }
    }

    private func performUndoLastArrange() {
        guard !lastUndoSnapshot.isEmpty else {
            ToastHUD.shared.show(
                message: L("暂无可撤销的窗口整理记录", "Nothing to Undo"),
                symbol: "arrow.uturn.backward",
                tint: .systemOrange
            )
            return
        }
        let snapshot = lastUndoSnapshot
        lastUndoSnapshot.removeAll()
        for entry in snapshot {
            let screen = screenContaining(axRect: entry.originalFrame) ?? NSScreen.main ?? NSScreen.screens.first
            let bounds = screen.map { axVisibleBounds(of: $0) } ?? entry.originalFrame
            applyFrame(entry.originalFrame, to: entry.axWindow, pid: entry.pid, bounds: bounds, clamp: false)
        }
        ToastHUD.shared.show(
            message: L("已还原 \(snapshot.count) 个窗口原位置", "Restored \(snapshot.count) Window(s)"),
            symbol: "arrow.uturn.backward.circle.fill",
            tint: .systemBlue
        )
    }

    private var currentGap: CGFloat {
        ExternalToolManager.loadPreferences().effectiveWindowGap
    }

    private func performSingleWindowAction(_ action: WindowAction) {
        guard let candidate = frontmostStandardWindow() else {
            ToastHUD.shared.show(
                message: L("未检测到可调整的窗口", "No Resizable Window Found"),
                symbol: "macwindow",
                tint: .systemOrange
            )
            return
        }

        let targetScreen = screenContaining(axRect: candidate.cgBounds) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }
        let axBounds = axVisibleBounds(of: screen)
        let gap = currentGap
        let targetFrame = WindowLayoutEngine.frame(for: action, in: axBounds, gap: gap)

        if let orig = axFrame(of: candidate.axWindow) {
            lastUndoSnapshot = [(candidate.pid, candidate.axWindow, orig)]
        }
        applyFrame(targetFrame, to: candidate.axWindow, pid: candidate.pid, bounds: axBounds, gap: gap)
        ToastHUD.shared.show(
            message: action.title,
            subtitle: candidate.appName,
            symbol: "rectangle.split.2x1.fill",
            tint: .systemBlue,
            duration: 1.0
        )
    }

    private func moveFrontmostWindowToNextScreen() {
        let screens = NSScreen.screens
        guard screens.count > 1 else {
            ToastHUD.shared.show(
                message: L("当前仅连接 1 块显示器", "Only One Display Connected"),
                symbol: "display",
                tint: .systemOrange
            )
            return
        }
        guard let candidate = frontmostStandardWindow() else { return }
        let currentScreen = screenContaining(axRect: candidate.cgBounds) ?? screens[0]
        let currentIdx = screens.firstIndex(of: currentScreen) ?? 0
        let nextScreen = screens[(currentIdx + 1) % screens.count]
        let nextBounds = axVisibleBounds(of: nextScreen)

        // 保持窗口相对比例或不超过新屏幕大小并居中落位
        let newW = min(candidate.cgBounds.width, nextBounds.width)
        let newH = min(candidate.cgBounds.height, nextBounds.height)
        let targetFrame = CGRect(
            x: nextBounds.origin.x + floor((nextBounds.width - newW) / 2.0),
            y: nextBounds.origin.y + floor((nextBounds.height - newH) / 2.0),
            width: newW,
            height: newH
        )
        applyFrame(targetFrame, to: candidate.axWindow, pid: candidate.pid, bounds: nextBounds)
        ToastHUD.shared.show(
            message: L("已移至下一显示器", "Moved to Next Display"),
            subtitle: candidate.appName,
            symbol: "display.2",
            tint: .systemBlue,
            duration: 1.1
        )
    }

    private func performMultiWindowArrange(_ action: WindowAction) {
        let maxCount: Int = (action == .arrangeAutoTile) ? 4 : 2
        let allVisible = visibleStandardWindowsOnActiveScreen(limit: maxCount)
        guard !allVisible.isEmpty else {
            ToastHUD.shared.show(
                message: L("当前屏幕没有可整理的窗口", "No Windows to Arrange"),
                symbol: "macwindow",
                tint: .systemOrange
            )
            return
        }

        let targetScreen = screenContaining(axRect: allVisible[0].cgBounds) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }
        let axBounds = axVisibleBounds(of: screen)

        var selected = Array(allVisible.prefix(maxCount))

        // 按窗口原有空间方位稳定排序，避免原本在左边的窗口突然被甩去右边
        if action == .arrangeTwoLeftRight || (action == .arrangeAutoTile && selected.count == 2) {
            selected.sort { $0.cgBounds.midX < $1.cgBounds.midX }
        } else if action == .arrangeTwoTopBottom {
            selected.sort { $0.cgBounds.midY < $1.cgBounds.midY }
        } else if action == .arrangeAutoTile && selected.count >= 3 {
            // 最靠左的窗口作主窗，其余按从上到下/从左到右稳定排序
            selected.sort { a, b in
                if abs(a.cgBounds.midX - b.cgBounds.midX) > 120 {
                    return a.cgBounds.midX < b.cgBounds.midX
                }
                return a.cgBounds.midY < b.cgBounds.midY
            }
        }

        // 记录整理前的原始位置快照，支持一键撤销
        lastUndoSnapshot = selected.compactMap { cand in
            guard let orig = axFrame(of: cand.axWindow) else { return nil }
            return (cand.pid, cand.axWindow, orig)
        }

        let gap = currentGap
        let frames = WindowLayoutEngine.multiWindowFrames(for: action, count: selected.count, in: axBounds, gap: gap)

        for (candidate, rect) in zip(selected, frames) {
            applyFrame(rect, to: candidate.axWindow, pid: candidate.pid, bounds: axBounds, gap: gap)
        }

        // 阶段二：回读各窗口真实生效尺寸，按布局类型做二维残余空间协商，彻底解决最小宽/高导致的越界与重叠
        let safe = axBounds.insetBy(dx: gap, dy: gap)
        let isLeftRightTwo = (selected.count == 2) && (action == .arrangeTwoLeftRight || action == .arrangeAutoTile)
        let isTopBottomTwo = (selected.count == 2) && (action == .arrangeTwoTopBottom)

        if isLeftRightTwo,
           let actualLeft = axFrame(of: selected[0].axWindow),
           let actualRight = axFrame(of: selected[1].axWindow) {
            let negotiated = WindowLayoutEngine.negotiateLeftRightFrames(
                leftActualWidth: actualLeft.width,
                rightActualWidth: actualRight.width,
                in: axBounds,
                gap: gap
            )
            if abs(negotiated.left.width - frames[0].width) > 2 || abs(negotiated.right.origin.x - frames[1].origin.x) > 2 {
                applyFrame(negotiated.left, to: selected[0].axWindow, pid: selected[0].pid, bounds: axBounds, gap: gap)
                applyFrame(negotiated.right, to: selected[1].axWindow, pid: selected[1].pid, bounds: axBounds, gap: gap)
            }
        } else if isTopBottomTwo,
                  let actualTop = axFrame(of: selected[0].axWindow),
                  let actualBottom = axFrame(of: selected[1].axWindow) {
            let negotiated = WindowLayoutEngine.negotiateTopBottomFrames(
                topActualHeight: actualTop.height,
                bottomActualHeight: actualBottom.height,
                in: safe,
                gap: gap
            )
            applyFrame(negotiated.top, to: selected[0].axWindow, pid: selected[0].pid, bounds: axBounds, gap: gap)
            applyFrame(negotiated.bottom, to: selected[1].axWindow, pid: selected[1].pid, bounds: axBounds, gap: gap)
        } else if action == .arrangeAutoTile && selected.count == 3 {
            // 先检查右侧上下两窗是否因为最小高度产生重叠
            if let fTop = axFrame(of: selected[1].axWindow),
               let fBot = axFrame(of: selected[2].axWindow) {
                let rightColBounds = CGRect(
                    x: frames[1].minX,
                    y: safe.minY,
                    width: frames[1].width,
                    height: safe.height
                )
                let verticalOverflow = (fTop.height + fBot.height + gap) > (safe.height + 4)
                if verticalOverflow {
                    // 探测左窗是否能压矮：若左窗比右侧最难压矮的窗更适合放半高，则自动把难压矮的窗（如微信）换到左侧全高！
                    let halfHeightProbe = floor((safe.height - gap) / 2.0)
                    let probeRect = CGRect(x: frames[0].minX, y: safe.minY, width: frames[0].width, height: halfHeightProbe)
                    applyFrame(probeRect, to: selected[0].axWindow, pid: selected[0].pid, bounds: axBounds, gap: gap)
                    let leftMinH = axFrame(of: selected[0].axWindow)?.height ?? frames[0].height
                    let heights = [leftMinH, fTop.height, fBot.height]
                    let fullIdx = WindowLayoutEngine.preferredFullHeightIndexForThreeWindows(actualHeights: heights)
                    if fullIdx != 0 {
                        selected.swapAt(0, fullIdx)
                    }
                    // 重新按新顺序摆位并做右列垂直协商
                    for (cand, rect) in zip(selected, frames) {
                        applyFrame(rect, to: cand.axWindow, pid: cand.pid, bounds: axBounds, gap: gap)
                    }
                }
                if let newTop = axFrame(of: selected[1].axWindow),
                   let newBot = axFrame(of: selected[2].axWindow) {
                    let negV = WindowLayoutEngine.negotiateTopBottomFrames(
                        topActualHeight: newTop.height,
                        bottomActualHeight: newBot.height,
                        in: rightColBounds,
                        gap: gap
                    )
                    applyFrame(negV.top, to: selected[1].axWindow, pid: selected[1].pid, bounds: axBounds, gap: gap)
                    applyFrame(negV.bottom, to: selected[2].axWindow, pid: selected[2].pid, bounds: axBounds, gap: gap)
                }
                // 同时检查右列实际宽度是否超出，协商左窗宽度
                if let finalL = axFrame(of: selected[0].axWindow),
                   let finalRT = axFrame(of: selected[1].axWindow),
                   let finalRB = axFrame(of: selected[2].axWindow) {
                    let rightMaxW = max(finalRT.width, finalRB.width)
                    let negH = WindowLayoutEngine.negotiateLeftRightFrames(
                        leftActualWidth: finalL.width,
                        rightActualWidth: rightMaxW,
                        in: axBounds,
                        gap: gap
                    )
                    if abs(negH.left.width - frames[0].width) > 2 {
                        applyFrame(negH.left, to: selected[0].axWindow, pid: selected[0].pid, bounds: axBounds, gap: gap)
                    }
                }
            }
        } else if action == .arrangeAutoTile && selected.count == 4 {
            // 4 宫格：分别对左列 (0,2) 和右列 (1,3) 做垂直空间协商，防止上下重叠
            let leftCol = CGRect(x: frames[0].minX, y: safe.minY, width: frames[0].width, height: safe.height)
            let rightCol = CGRect(x: frames[1].minX, y: safe.minY, width: frames[1].width, height: safe.height)
            if let lt = axFrame(of: selected[0].axWindow), let lb = axFrame(of: selected[2].axWindow) {
                let negL = WindowLayoutEngine.negotiateTopBottomFrames(topActualHeight: lt.height, bottomActualHeight: lb.height, in: leftCol, gap: gap)
                applyFrame(negL.top, to: selected[0].axWindow, pid: selected[0].pid, bounds: axBounds, gap: gap)
                applyFrame(negL.bottom, to: selected[2].axWindow, pid: selected[2].pid, bounds: axBounds, gap: gap)
            }
            if let rt = axFrame(of: selected[1].axWindow), let rb = axFrame(of: selected[3].axWindow) {
                let negR = WindowLayoutEngine.negotiateTopBottomFrames(topActualHeight: rt.height, bottomActualHeight: rb.height, in: rightCol, gap: gap)
                applyFrame(negR.top, to: selected[1].axWindow, pid: selected[1].pid, bounds: axBounds, gap: gap)
                applyFrame(negR.bottom, to: selected[3].axWindow, pid: selected[3].pid, bounds: axBounds, gap: gap)
            }
        }

        for candidate in selected {
            AXUIElementPerformAction(candidate.axWindow, kAXRaiseAction as CFString)
        }
        if let firstApp = NSRunningApplication(processIdentifier: allVisible[0].pid) {
            firstApp.activate(options: [])
        }

        let names = selected.map(\.appName).joined(separator: " · ")
        let hudTitle: String
        if selected.count == 1 {
            switch action {
            case .arrangeTwoLeftRight: hudTitle = L("当前仅 1 个窗口，已置左半屏", "Single Window — Snapped Left")
            case .arrangeTwoTopBottom: hudTitle = L("当前仅 1 个窗口，已置上半屏", "Single Window — Snapped Top")
            default:                   hudTitle = L("当前仅 1 个窗口，已居中整理", "Single Window — Centered")
            }
        } else {
            hudTitle = L("已智能整理 \(selected.count) 个应用窗口", "Arranged \(selected.count) Windows")
        }
        ToastHUD.shared.show(
            message: hudTitle,
            subtitle: names,
            symbol: "rectangle.grid.2x2.fill",
            tint: .systemGreen,
            duration: 1.6
        )
    }

    // MARK: - Window Discovery (Z-Order)

    private func frontmostStandardWindow() -> ScreenWindowCandidate? {
        if let frontApp = NSWorkspace.shared.frontmostApplication,
           frontApp.bundleIdentifier != AppConfig.appBundleID,
           let win = focusedAXWindow(for: frontApp.processIdentifier) {
            let bounds = axFrame(of: win) ?? .zero
            return ScreenWindowCandidate(
                pid: frontApp.processIdentifier,
                appName: frontApp.localizedName ?? "窗口",
                cgBounds: bounds,
                axWindow: win
            )
        }
        return visibleStandardWindowsOnActiveScreen(limit: 1).first
    }

    /// 按屏幕 Z-order 收集当前屏幕上最前方的多个可见标准窗口（支持同一应用的多个主窗口，如双访达、双浏览器、双 IDE）
    private func visibleStandardWindowsOnActiveScreen(limit: Int) -> [ScreenWindowCandidate] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        // 优先取当前前台窗口所在屏幕；若不可用则取鼠标所在屏幕
        let targetScreen: NSScreen?
        if let frontApp = NSWorkspace.shared.frontmostApplication,
           frontApp.bundleIdentifier != AppConfig.appBundleID,
           let frontWin = focusedAXWindow(for: frontApp.processIdentifier),
           let frontFrame = axFrame(of: frontWin),
           let s = screenContaining(axRect: frontFrame) {
            targetScreen = s
        } else {
            targetScreen = (NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
        }
        let activeAXBounds = targetScreen.map { axVisibleBounds(of: $0) }

        var results: [ScreenWindowCandidate] = []
        var pickedAXWindows: [AXUIElement] = []

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != myPID,
                  let alpha = info[kCGWindowAlpha as String] as? Double, alpha > 0.01,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }
            // 过滤极小工具条/状态栏浮窗
            guard cgRect.width >= 200, cgRect.height >= 140 else { continue }

            // 仅整理位于当前目标屏幕上的窗口
            if let screenBounds = activeAXBounds {
                let center = CGPoint(x: cgRect.midX, y: cgRect.midY)
                if !screenBounds.insetBy(dx: -40, dy: -60).contains(center) {
                    continue
                }
            }

            let appName = (info[kCGWindowOwnerName as String] as? String)
                ?? NSRunningApplication(processIdentifier: pid)?.localizedName
                ?? "应用"

            if let axWin = matchingAXWindow(for: pid, near: cgRect, excluding: pickedAXWindows) {
                pickedAXWindows.append(axWin)
                results.append(ScreenWindowCandidate(pid: pid, appName: appName, cgBounds: cgRect, axWindow: axWin))
                if results.count >= limit { break }
            }
        }
        return results
    }

    private func focusedAXWindow(for pid: pid_t) -> AXUIElement? {
        let appEl = AXUIElementCreateApplication(pid)
        var focusedObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &focusedObj) == .success,
           let obj = focusedObj,
           CFGetTypeID(obj) == AXUIElementGetTypeID() {
            let win = unsafeBitCast(obj, to: AXUIElement.self)
            if isStandardResizableWindow(win) {
                return win
            }
        }
        var windowsObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsObj) == .success,
           let windows = windowsObj as? [AXUIElement] {
            return windows.first(where: { isStandardResizableWindow($0) })
        }
        return nil
    }

    private func matchingAXWindow(for pid: pid_t, near cgRect: CGRect, excluding excluded: [AXUIElement]) -> AXUIElement? {
        let appEl = AXUIElementCreateApplication(pid)
        var windowsObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsObj) == .success,
              let windows = windowsObj as? [AXUIElement] else {
            return nil
        }

        let candidates = windows.filter { win in
            guard isStandardResizableWindow(win) else { return false }
            return !excluded.contains(where: { CFEqual($0, win) })
        }
        if candidates.isEmpty { return nil }

        // 优先匹配坐标最接近 CGWindow bounds 的 AXWindow
        var best: AXUIElement?
        var bestDist = CGFloat.greatestFiniteMagnitude
        for win in candidates {
            guard let f = axFrame(of: win) else { continue }
            let dist = hypot(f.origin.x - cgRect.origin.x, f.origin.y - cgRect.origin.y)
                + hypot(f.width - cgRect.width, f.height - cgRect.height)
            if dist < bestDist {
                bestDist = dist
                best = win
            }
        }
        return best ?? candidates.first
    }

    private func isStandardResizableWindow(_ win: AXUIElement) -> Bool {
        var subroleObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, kAXSubroleAttribute as CFString, &subroleObj) == .success,
           let subrole = subroleObj as? String,
           subrole != kAXStandardWindowSubrole {
            return false
        }
        var minObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &minObj) == .success,
           let minimized = minObj as? Bool, minimized {
            return false
        }
        var canResize: DarwinBoolean = false
        let err = AXUIElementIsAttributeSettable(win, kAXSizeAttribute as CFString, &canResize)
        return err == .success && canResize.boolValue
    }

    private func axFrame(of win: AXUIElement) -> CGRect? {
        var posVal: CFTypeRef?
        var sizeVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &posVal) == .success,
              AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &sizeVal) == .success,
              let pRef = posVal, let sRef = sizeVal else {
            return nil
        }
        var pos = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(unsafeBitCast(pRef, to: AXValue.self), .cgPoint, &pos)
        AXValueGetValue(unsafeBitCast(sRef, to: AXValue.self), .cgSize, &size)
        return CGRect(origin: pos, size: size)
    }

    private func applyFrame(_ frame: CGRect, to win: AXUIElement, pid: pid_t, bounds: CGRect, gap: CGFloat = WindowLayoutEngine.defaultGap, clamp: Bool = true) {
        let appEl = AXUIElementCreateApplication(pid)
        var enhancedObj: CFTypeRef?
        let wasEnhanced = (AXUIElementCopyAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, &enhancedObj) == .success)
            && ((enhancedObj as? Bool) == true)
        if wasEnhanced {
            AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        }

        var pos = frame.origin
        var size = frame.size
        // 先调尺寸 -> 移位 -> 复校尺寸，避免 Electron / Chrome 跨屏或大窗口被边界截断
        if let sVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sVal)
        }
        if let pVal = AXValueCreate(.cgPoint, &pos) {
            AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, pVal)
        }
        if let sVal2 = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sVal2)
        }

        // 回读真实生效尺寸：若窗口因自身最小宽高限制被系统撑大导致右侧/底部超出屏幕，自动向左/向上贴紧边界
        if clamp, let actual = axFrame(of: win) {
            var clamped = WindowLayoutEngine.clampedOrigin(
                desiredOrigin: frame.origin,
                actualSize: actual.size,
                in: bounds,
                gap: gap
            )
            if abs(clamped.x - actual.origin.x) > 1.0 || abs(clamped.y - actual.origin.y) > 1.0 {
                if let clampedVal = AXValueCreate(.cgPoint, &clamped) {
                    AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, clampedVal)
                }
            }
        }

        if wasEnhanced {
            AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    // MARK: - Screen Coordinate Helpers

    private func primaryScreenMaxY() -> CGFloat {
        // NSScreen.screens[0] 恒为包含菜单栏原点 (0,0) 的主显示器
        return NSScreen.screens.first?.frame.maxY ?? NSScreen.main?.frame.maxY ?? 0
    }

    private func axVisibleBounds(of screen: NSScreen) -> CGRect {
        WindowLayoutEngine.cocoaVisibleFrameToAXRect(screen.visibleFrame, primaryScreenMaxY: primaryScreenMaxY())
    }

    private func screenContaining(axRect: CGRect) -> NSScreen? {
        let center = CGPoint(x: axRect.midX, y: axRect.midY)
        let pMaxY = primaryScreenMaxY()
        for screen in NSScreen.screens {
            let fullAX = WindowLayoutEngine.cocoaVisibleFrameToAXRect(screen.frame, primaryScreenMaxY: pMaxY)
            if fullAX.contains(center) {
                return screen
            }
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
}
