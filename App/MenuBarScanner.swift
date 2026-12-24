import Cocoa
import ApplicationServices
import os

private let barScanLogger = Logger(subsystem: AppConfig.appBundleID, category: "MenuBarScanner")

/// 基于 100% 苹果公开 API（AXUIElement + NSWorkspace + CGWindowList + CGEvent）的菜单栏图标发现、图标解析与点击转发器
/// - 兼容 macOS 13 – 26（含 macOS 26 Tahoe 将窗口归属统一到 ControlCenter 后的场景）
/// - 为单个进程设置 80ms AX 通信超时，避免卡死的第三方进程拖慢胶囊展开
/// - 针对 Helper 进程自动回溯宿主 .app 的高清图标与本地化名称，消除灰色齿轮与英文 Helper 名
final class MenuBarScanner {
    static let shared = MenuBarScanner()

    private let iconCacheLock = NSLock()
    private var iconCache: [String: NSImage] = [:]
    private var hostAppInfoCache: [String: (name: String, icon: NSImage?, appURL: URL?)] = [:]

    /// 线程安全的屏幕快照，主线程维护，供后台扫描/点击转发无竞态读取
    struct ScreenMetric {
        let frame: NSRect
        let auxiliaryTopLeft: NSRect?
        let auxiliaryTopRight: NSRect?
    }

    private let screenLock = NSLock()
    private var cachedScreens: [ScreenMetric] = []
    private var cachedPrimaryHeight: CGFloat = 900
    private var screenObserver: NSObjectProtocol?

    private init() {
        refreshScreenMetrics()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshScreenMetrics()
        }
    }

    func refreshScreenMetrics() {
        let snapshot: () -> Void = {
            let screens = NSScreen.screens
            let metrics = screens.map {
                ScreenMetric(frame: $0.frame, auxiliaryTopLeft: $0.auxiliaryTopLeftArea, auxiliaryTopRight: $0.auxiliaryTopRightArea)
            }
            let primaryH = screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 900
            self.screenLock.withLock {
                self.cachedScreens = metrics
                self.cachedPrimaryHeight = primaryH
            }
        }
        if Thread.isMainThread {
            snapshot()
        } else {
            DispatchQueue.main.async(execute: snapshot)
        }
    }

    private func screenSnapshot() -> (screens: [ScreenMetric], primaryHeight: CGFloat) {
        let current = screenLock.withLock { (cachedScreens, cachedPrimaryHeight) }
        if !current.0.isEmpty { return current }
        if Thread.isMainThread {
            refreshScreenMetrics()
            return screenLock.withLock { (cachedScreens, cachedPrimaryHeight) }
        }
        return current
    }

    // MARK: - 坐标转换（Cocoa 原点左下角 ↔ CG 原点主屏左上角）

    static var primaryScreenHeight: CGFloat {
        if Thread.isMainThread {
            return NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 900
        }
        return shared.screenSnapshot().primaryHeight
    }

    static func cocoaRectToCG(_ rect: NSRect) -> CGRect {
        let h = primaryScreenHeight
        return CGRect(x: rect.minX, y: h - rect.maxY, width: rect.width, height: rect.height)
    }

    static func cgPointToCocoa(_ pt: CGPoint) -> NSPoint {
        NSPoint(x: pt.x, y: primaryScreenHeight - pt.y)
    }

    static func cocoaPointToCG(_ pt: NSPoint) -> CGPoint {
        CGPoint(x: pt.x, y: primaryScreenHeight - pt.y)
    }

    // MARK: - 扫描所有第三方菜单栏图标

    struct ScanResult {
        let items: [MenuBarAppItem]
        let hasConflictingHider: Bool
        var statusElements: [String: AXUIElement] = [:]
    }

    /// 扫描当前所有运行中应用的菜单栏扩展项（建议在后台队列调用，避免阻塞主线程动画）
    func scan(dividerCGMinX: CGFloat, ownSpacerActive: Bool) -> ScanResult {
        guard AXIsProcessTrusted() else {
            return ScanResult(items: [], hasConflictingHider: detectConflictViaCGWindows(ownSpacerActive: ownSpacerActive))
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications
        var result: [MenuBarAppItem] = []
        var elements: [AXUIElement] = []
        var foundConflict = false

        for app in apps {
            let pid = app.processIdentifier
            if pid == ownPID || app.isTerminated { continue }
            guard let bundleID = app.bundleIdentifier, !bundleID.isEmpty else { continue }
            if MenuBarOrganizerLogic.excludedSystemBundleIDs.contains(bundleID) { continue }
            if bundleID == AppConfig.appBundleID || bundleID == AppConfig.legacyAppBundleID { continue }

            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, 0.08)

            var extrasRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef)
            guard err == .success, let extrasRaw = extrasRef,
                  CFGetTypeID(extrasRaw) == AXUIElementGetTypeID() else { continue }
            let extras = unsafeBitCast(extrasRaw, to: AXUIElement.self)
            AXUIElementSetMessagingTimeout(extras, 0.08)

            var childrenRef: CFTypeRef?
            let childErr = AXUIElementCopyAttributeValue(extras, kAXChildrenAttribute as CFString, &childrenRef)
            guard childErr == .success, let children = childrenRef as? [AXUIElement], !children.isEmpty else { continue }

            let resolvedInfo = resolveDisplayNameAndIcon(for: app)
            let validChildren = children.enumerated().compactMap { (idx, child) -> (Int, CGRect, [String], Bool)? in
                AXUIElementSetMessagingTimeout(child, 0.08)
                let frame = readAXFrame(child)
                if frame.width >= 1500 {
                    foundConflict = true
                    return nil
                }
                if MenuBarOrganizerLogic.shouldExclude(bundleID: bundleID, size: frame.size) {
                    return nil
                }
                let desc = statusValues(child) ?? [readAXLabel(child)]
                let hasPress = supportsAXPress(child)
                return (idx, frame, desc, hasPress)
            }

            let multiCount = validChildren.count
            for (idx, frame, labels, hasPress) in validChildren {
                let itemID = multiCount > 1 ? "\(bundleID)#\(idx)" : bundleID
                let section = MenuBarOrganizerLogic.classifySection(itemMinX: frame.minX, dividerMinX: dividerCGMinX)
                var item = MenuBarAppItem(
                    id: itemID,
                    pid: pid,
                    bundleID: bundleID,
                    appName: resolvedInfo.name,
                    detailTitle: labels.first ?? "",
                    indexInApp: idx,
                    cgFrame: frame,
                    section: section,
                    hasAXPress: hasPress,
                    hostAppURL: resolvedInfo.appURL
                )
                item.indicator = StatusIndicator.parse(bundleID: bundleID, appName: item.appName, values: labels)
                elements.append(children[idx])
                result.append(item)
            }
        }

        // 去重（个别应用多进程同 bundleID 时防止 SwiftUI Identifiable 冲突）
        var seen = Set<String>()
        var deduped: [MenuBarAppItem] = []
        for item in result {
            let finalID: String
            if seen.insert(item.id).inserted {
                finalID = item.id
            } else {
                finalID = "\(item.id)@\(item.pid)"
                seen.insert(finalID)
            }
            if finalID == item.id {
                deduped.append(item)
            } else {
                deduped.append(MenuBarAppItem(
                    id: finalID,
                    pid: item.pid,
                    bundleID: item.bundleID,
                    appName: item.appName,
                    detailTitle: item.detailTitle,
                    indexInApp: item.indexInApp,
                    cgFrame: item.cgFrame,
                    section: item.section,
                    hasAXPress: item.hasAXPress,
                    hostAppURL: item.hostAppURL
                ))
                deduped[deduped.count - 1].indicator = item.indicator
            }
        }

        var statusElements: [String: AXUIElement] = [:]
        for (item, element) in zip(deduped, elements) where item.section == .capsule {
            statusElements[item.id] = element
        }
        return ScanResult(items: deduped, hasConflictingHider: foundConflict, statusElements: statusElements)
    }

    // 只读取状态项的公开属性，不遍历消息窗口，也不读通知中心。
    private func statusValues(_ element: AXUIElement) -> [String]? {
        AXUIElementSetMessagingTimeout(element, 0.08)
        let keys = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute, kAXValueAttribute]
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &values) == .success,
              let raw = values as? [Any] else { return nil }
        return raw.compactMap { value in
            if let text = value as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
            return nil
        }
    }

    func refreshedStatus(_ item: MenuBarAppItem, element: AXUIElement) -> MenuBarAppItem? {
        guard let values = statusValues(element) else { return nil }
        var result = item
        result.detailTitle = values.first ?? ""
        result.indicator = StatusIndicator.parse(bundleID: item.bundleID, appName: item.appName, values: values)
        return result
    }

    // MARK: - 高清应用图标解析（自动从 Helper 回溯宿主 .app）

    func icon(for item: MenuBarAppItem) -> NSImage {
        if let cached = iconCacheLock.withLock({ iconCache[item.bundleID] }) {
            return cached
        }
        if let app = NSRunningApplication(processIdentifier: item.pid) {
            let info = resolveDisplayNameAndIcon(for: app)
            if let img = info.icon {
                return img
            }
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) {
            let img = Self.prerenderCapsuleIcon(NSWorkspace.shared.icon(forFile: url.path))
            iconCacheLock.withLock { iconCache[item.bundleID] = img }
            return img
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: item.appName) ?? NSImage()
    }

    private func resolveDisplayNameAndIcon(for app: NSRunningApplication) -> (name: String, icon: NSImage?, appURL: URL?) {
        let bundleID = app.bundleIdentifier ?? "\(app.processIdentifier)"
        if let cached = iconCacheLock.withLock({ hostAppInfoCache[bundleID] }) {
            return cached
        }

        var chosenName = app.localizedName ?? bundleID
        var chosenIcon = app.icon
        var chosenAppURL = app.bundleURL

        // 若当前进程是宿主 .app 内部的 Helper / LoginItem（如 Lark Helper、WPS Service），回溯最外层宿主 .app
        if let bundleURL = app.bundleURL {
            if let outerAppURL = outermostAppBundleURL(containing: bundleURL) {
                chosenAppURL = outerAppURL
                if outerAppURL.standardizedFileURL != bundleURL.standardizedFileURL {
                    let outerIcon = NSWorkspace.shared.icon(forFile: outerAppURL.path)
                    chosenIcon = outerIcon
                    let display = FileManager.default.displayName(atPath: outerAppURL.path)
                    let cleaned = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
                    if !cleaned.isEmpty {
                        chosenName = cleaned
                    }
                }
            }
        }

        // 在后台直接降采样并预烘焙为 40pt @2x (80x80px) 轻圆角 Retina 位图，避免主线程解码 1024px 大图与离屏阴影卡顿
        let finalIcon: NSImage? = chosenIcon.map { Self.prerenderCapsuleIcon($0) }

        iconCacheLock.withLock {
            hostAppInfoCache[bundleID] = (chosenName, finalIcon, chosenAppURL)
            if let img = finalIcon {
                iconCache[bundleID] = img
            }
        }
        return (chosenName, finalIcon, chosenAppURL)
    }

    /// 预渲染 40×40pt (@2x 80×80px) 圆角高清图标，彻底消除 SwiftUI 首帧大图标解码与动态阴影掉帧
    private static func prerenderCapsuleIcon(_ source: NSImage) -> NSImage {
        let ptSize: CGFloat = 40
        let scale: CGFloat = 2
        let px = Int(ptSize * scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: px,
            pixelsHigh: px,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            let fallback = (source.copy() as? NSImage) ?? source
            fallback.size = NSSize(width: ptSize, height: ptSize)
            return fallback
        }
        rep.size = NSSize(width: ptSize, height: ptSize)

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            let rect = NSRect(x: 0, y: 0, width: ptSize, height: ptSize)
            NSBezierPath(roundedRect: rect, xRadius: 5.5, yRadius: 5.5).addClip()
            source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: NSSize(width: ptSize, height: ptSize))
        out.addRepresentation(rep)
        return out
    }

    /// 查找包含给定路径的最外层 `.app` 目录
    private func outermostAppBundleURL(containing url: URL) -> URL? {
        let parts = url.standardizedFileURL.pathComponents
        guard let firstAppIdx = parts.firstIndex(where: { $0.hasSuffix(".app") }) else {
            return nil
        }
        let prefix = parts[0...firstAppIdx]
        var built = URL(fileURLWithPath: "/")
        for comp in prefix where comp != "/" {
            built.appendPathComponent(comp, isDirectory: true)
        }
        return FileManager.default.fileExists(atPath: built.path) ? built : nil
    }

    // MARK: - 点击转发（智能预判刘海遮挡 + 真实菜单检测 + 宿主 App 秒开兜底）

    // 部分应用把原生菜单直接挂在状态项下。即使图标在刘海后面，也能从这里取得命令。
    func readMenu(for item: MenuBarAppItem, completion: @escaping ([MenuCommand], CGRect?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var entries: [MenuCommand] = []
            var liveFrame: CGRect?
            if let app = NSRunningApplication(processIdentifier: item.pid),
               app.bundleIdentifier == item.bundleID, !app.isTerminated,
               let live = self.findLiveAXElement(for: item) {
                liveFrame = live.frame
                if let root = MenuCommand.menuChild(of: live.element) {
                    let deadline = ProcessInfo.processInfo.systemUptime + 0.35
                    entries = MenuCommand.read(root, depth: 0, deadline: deadline) ?? []
                }
            }
            DispatchQueue.main.async { [entries, liveFrame] in
                completion(entries, liveFrame)
            }
        }
    }

    final class MenuCommand: NSObject {
        let node: AXUIElement
        let title: String
        let enabled: Bool
        let checked: Bool
        let children: [MenuCommand]?

        init(node: AXUIElement, title: String, enabled: Bool, checked: Bool, children: [MenuCommand]?) {
            self.node = node
            self.title = title
            self.enabled = enabled
            self.checked = checked
            self.children = children
        }

        private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
            AXUIElementSetMessagingTimeout(element, 0.08)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
            return value as? T
        }

        static func menuChild(of node: AXUIElement) -> AXUIElement? {
            let children: [AXUIElement] = attribute(node, kAXChildrenAttribute) ?? []
            return children.first { attribute($0, kAXRoleAttribute) as String? == kAXMenuRole }
        }

        static func read(_ menu: AXUIElement, depth: Int, deadline: TimeInterval) -> [MenuCommand]? {
            AXUIElementSetMessagingTimeout(menu, 0.08)
            guard depth < 6, let rows: [AXUIElement] = attribute(menu, kAXChildrenAttribute), rows.count <= 250 else { return nil }
            var items: [MenuCommand] = []
            for row in rows {
                guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                AXUIElementSetMessagingTimeout(row, 0.08)
                guard attribute(row, kAXRoleAttribute) as String? == kAXMenuItemRole else { continue }
                let title: String = attribute(row, kAXTitleAttribute) ?? ""
                let enabled: Bool = attribute(row, kAXEnabledAttribute) ?? false
                let mark: String = attribute(row, kAXMenuItemMarkCharAttribute) ?? ""
                var submenu: [MenuCommand]?
                if let child = menuChild(of: row) {
                    guard let entries = read(child, depth: depth + 1, deadline: deadline) else { return nil }
                    submenu = entries
                }
                items.append(MenuCommand(node: row, title: title, enabled: enabled, checked: !mark.isEmpty, children: submenu))
            }
            return items
        }

        static func makeMenu(_ entries: [MenuCommand]) -> NSMenu {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for entry in entries {
                if entry.title.isEmpty {
                    if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
                    continue
                }
                let row = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                if let children = entry.children {
                    let submenu = makeMenu(children)
                    row.submenu = submenu
                    row.isEnabled = entry.enabled && !submenu.items.isEmpty
                } else {
                    row.target = entry
                    row.representedObject = entry
                    row.action = #selector(performCommand)
                    row.isEnabled = entry.enabled
                }
                row.state = entry.checked ? .on : .off
                menu.addItem(row)
            }
            if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
            return menu
        }

        @objc private func performCommand() {
            // 只响应用户刚选中的原控件，不按可能已经变化的序号重新查找，也不重复发送。
            DispatchQueue.global(qos: .userInitiated).async {
                AXUIElementSetMessagingTimeout(self.node, 0.15)
                guard Self.attribute(self.node, kAXTitleAttribute) as String? == self.title,
                      Self.attribute(self.node, kAXEnabledAttribute) as Bool? == true else {
                    DispatchQueue.main.async {
                        ToastHUD.shared.show(message: L("菜单项已变化或不可用，请重新打开菜单", "Menu item unavailable. Reopen the menu."),
                                            symbol: "exclamationmark.circle", tint: .systemOrange)
                    }
                    return
                }
                let res = AXUIElementPerformAction(self.node, kAXPressAction as CFString)
                guard res == .success || res == .cannotComplete else {
                    DispatchQueue.main.async {
                        ToastHUD.shared.show(message: L("菜单项已变化或不可用，请重新打开菜单", "Menu item unavailable. Reopen the menu."),
                                            symbol: "exclamationmark.circle", tint: .systemOrange)
                    }
                    return
                }
            }
        }
    }

    // 只跟踪本次点击后出现的菜单或弹窗，已有的聊天窗口不算。
    struct Popup {
        let pid: pid_t
        let element: AXUIElement
        let before: Set<UInt32>
        let anchor: CGRect?
    }

    enum TriggerResult {
        case menu(Popup)
        case handled
        case failed
    }

    func checkPopup(_ popup: Popup, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let open = self.popupIsOpen(popup)
            DispatchQueue.main.async { completion(open) }
        }
    }

    private func popupIsOpen(_ popup: Popup) -> Bool {
        guard NSRunningApplication(processIdentifier: popup.pid)?.isTerminated == false else { return false }
        return !visiblePopupWindowIDs(forPID: popup.pid).isSubset(of: popup.before) || hasOpenAXMenu(popup.element)
    }

    func triggerItem(_ item: MenuBarAppItem, rightClick: Bool, track: CGRect?,
                     active: @escaping () -> Bool, completion: @escaping (TriggerResult) -> Void) {
        DispatchQueue.global(qos: .userInteractive).async {
            let result = self.sendAction(item, rightClick: rightClick, track: track, active: active)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func sendAction(_ item: MenuBarAppItem, rightClick: Bool, track: CGRect?,
                            active: () -> Bool) -> TriggerResult {
        guard let app = NSRunningApplication(processIdentifier: item.pid),
              app.bundleIdentifier == item.bundleID, !app.isTerminated,
              var live = findLiveAXElement(for: item) else { return .failed }
        let before = visiblePopupWindowIDs(forPID: item.pid)
        var anchor: CGRect?
        // 左右键都核对前后两次位置、所在屏幕、进程和真正命中的状态项。
        if let track {
            for _ in 0..<18 {
                guard active() else { return .handled }
                let oldFrame = live.frame
                usleep(14_000)
                guard let current = findLiveAXElement(for: item),
                      CFEqual(live.element, current.element) else { return .failed }
                live = current
                let point = CGPoint(x: live.frame.midX, y: live.frame.midY)
                guard MenuBarOrganizerLogic.canClick(frame: live.frame, previous: oldFrame, track: track),
                      isPointVisibleInMenuBar(point),
                      ownsMenuBarPoint(point, pid: item.pid, element: live.element) else { continue }
                guard active(), !app.isTerminated,
                      !CGEventSource.buttonState(.combinedSessionState, button: .left),
                      !CGEventSource.buttonState(.combinedSessionState, button: .right),
                      postSyntheticClick(at: point, rightClick: rightClick) else { return .handled }
                anchor = live.frame
                break
            }
        }
        if anchor == nil {
            // 没有可靠落点时仅向目标控件请求对应动作，右键绝不补发左键。
            let action = rightClick ? kAXShowMenuAction : kAXPressAction
            var actions: CFArray?
            guard AXUIElementCopyActionNames(live.element, &actions) == .success,
                  (actions as? [String])?.contains(action as String) == true,
                  active(), !app.isTerminated else { return .failed }
            let result = AXUIElementPerformAction(live.element, action as CFString)
            guard result == .success || result == .cannotComplete else { return .failed }
        }
        let popup = Popup(pid: item.pid, element: live.element, before: before, anchor: anchor)
        for delay in [20_000, 40_000, 75_000, 120_000, 160_000] {
            usleep(useconds_t(delay))
            guard active() else { return .handled }
            if popupIsOpen(popup) { return .menu(popup) }
        }
        return .handled
    }

    private func ownsMenuBarPoint(_ point: CGPoint, pid: pid_t, element: AXUIElement) -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var hit: AXUIElement?
        var owner: pid_t = 0
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit, AXUIElementGetPid(hit, &owner) == .success, owner == pid else { return false }
        // 同一应用也可能有多个状态项。命中子视图时，检查它是否属于目标图标。
        var node = hit
        for _ in 0..<4 {
            if CFEqual(node, element) { return true }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(node, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            node = parent as! AXUIElement
        }
        return false
    }

    func hasHostWindow(_ item: MenuBarAppItem) -> Bool {
        if let app = NSRunningApplication(processIdentifier: item.pid), app.activationPolicy == .regular { return true }
        guard let url = item.hostAppURL else { return false }
        return NSWorkspace.shared.runningApplications.contains {
            $0.activationPolicy == .regular && $0.bundleURL == url
        }
    }

    func openHostApplication(for item: MenuBarAppItem, completion: @escaping (Bool) -> Void) {
        let resolvedURL: URL? = item.hostAppURL
            ?? NSRunningApplication(processIdentifier: item.pid)?.bundleURL.flatMap { outermostAppBundleURL(containing: $0) ?? $0 }
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID)

        if let appURL = resolvedURL {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: cfg) { _, err in
                DispatchQueue.main.async {
                    if err == nil {
                        completion(true)
                    } else if let app = NSRunningApplication(processIdentifier: item.pid), !app.isTerminated {
                        app.activate()
                        completion(true)
                    } else {
                        completion(false)
                    }
                }
            }
            return
        }

        DispatchQueue.main.async {
            if let app = NSRunningApplication(processIdentifier: item.pid), !app.isTerminated {
                app.activate()
                completion(true)
            } else {
                completion(false)
            }
        }
    }

    /// 收集指定进程当前落在屏幕可见区内的弹出菜单/面板窗口 ID（用于判断 AXPress 是否真的在用户眼前弹出了菜单）
    private func visiblePopupWindowIDs(forPID pid: pid_t) -> Set<UInt32> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var ids = Set<UInt32>()
        for w in list {
            let ownerPID = pid_t(w[kCGWindowOwnerPID as String] as? Int32 ?? 0)
            guard ownerPID == pid else { continue }
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            // 排除菜单栏图标自身（layer == 25 且高度 <= 36）
            let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
            let x = b["X"] as? CGFloat ?? -9999
            let y = b["Y"] as? CGFloat ?? -9999
            let width = b["Width"] as? CGFloat ?? 0
            let height = b["Height"] as? CGFloat ?? 0
            if layer < 1 || (layer == 25 && height <= 40) { continue }
            guard width >= 40, height >= 24 else { continue }
            // 确认窗口中心点落在任一块屏幕的可见矩形内（排除弹到 -4000 屏幕外的幽灵弹窗）
            let snap = screenSnapshot()
            let centerCocoa = NSPoint(x: x + width / 2, y: snap.primaryHeight - (y + height / 2))
            let onSomeScreen = snap.screens.contains { $0.frame.contains(centerCocoa) }
            if onSomeScreen, let num = w[kCGWindowNumber as String] as? UInt32 {
                ids.insert(num)
            }
        }
        return ids
    }

    /// 检查 AXExtrasMenuBar 子项当前是否挂载了可见的 AXMenu 子树
    private func hasOpenAXMenu(_ element: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(element, 0.08)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement],
              !children.isEmpty else {
            return false
        }
        let snap = screenSnapshot()
        for child in children {
            AXUIElementSetMessagingTimeout(child, 0.08)
            var roleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef) == .success,
               let role = roleRef as? String,
               role == kAXMenuRole as String {
                let frame = readAXFrame(child)
                if frame.width >= 30 && frame.height >= 20 {
                    let center = NSPoint(x: frame.midX, y: snap.primaryHeight - frame.midY)
                    if snap.screens.contains(where: { $0.frame.contains(center) }) {
                        return true
                    }
                }
            }
        }
        return false
    }

    private func findLiveAXElement(for item: MenuBarAppItem) -> (element: AXUIElement, frame: CGRect)? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(item.pid)
        AXUIElementSetMessagingTimeout(appElement, 0.10)
        var extrasRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef) == .success,
              let extrasRaw = extrasRef,
              CFGetTypeID(extrasRaw) == AXUIElementGetTypeID() else {
            return nil
        }
        let extras = unsafeBitCast(extrasRaw, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(extras, 0.10)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(extras, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement],
              !children.isEmpty else {
            return nil
        }

        // 多图标软件的状态文案（网速/温度/未读数）随时会变，不再拿严格字符串相等拒绝点击或拖拽
        let idx = children.indices.contains(item.indexInApp) ? item.indexInApp : 0
        let target = children[idx]
        AXUIElementSetMessagingTimeout(target, 0.10)
        let frame = readAXFrame(target)
        return (target, frame)
    }

    /// 检查 CG 坐标系中的一点是否落在任一块显示器的顶部菜单栏可见区域内，且不在刘海遮挡区
    private func isPointVisibleInMenuBar(_ cgPoint: CGPoint) -> Bool {
        let snap = screenSnapshot()
        let cocoaPt = NSPoint(x: cgPoint.x, y: snap.primaryHeight - cgPoint.y)
        for screen in snap.screens {
            let f = screen.frame
            guard cocoaPt.x >= f.minX + 2, cocoaPt.x <= f.maxX - 2 else { continue }
            guard cocoaPt.y >= f.maxY - 48, cocoaPt.y <= f.maxY + 4 else { continue }
            // 刘海屏排除中间刘海区域
            if let left = screen.auxiliaryTopLeft, let right = screen.auxiliaryTopRight {
                let inLeft = cocoaPt.x >= left.minX && cocoaPt.x <= left.maxX
                let inRight = cocoaPt.x >= right.minX && cocoaPt.x <= right.maxX
                if !inLeft && !inRight {
                    return false
                }
            }
            return true
        }
        return false
    }

    /// 不将鼠标移到菜单栏，也不在用户开始移动后把指针拉回旧位置。
    private func postSyntheticClick(at targetCG: CGPoint, rightClick: Bool) -> Bool {
        guard let src = CGEventSource(stateID: .hidSystemState) else { return false }
        let button: CGMouseButton = rightClick ? .right : .left
        guard let down = CGEvent(mouseEventSource: src, mouseType: rightClick ? .rightMouseDown : .leftMouseDown,
                                 mouseCursorPosition: targetCG, mouseButton: button),
              let up = CGEvent(mouseEventSource: src, mouseType: rightClick ? .rightMouseUp : .leftMouseUp,
                               mouseCursorPosition: targetCG, mouseButton: button) else { return false }
        let saved = CGEvent(source: nil)?.location
        down.flags = []
        up.flags = []
        down.post(tap: .cghidEventTap)
        usleep(14_000)
        up.post(tap: .cghidEventTap)
        restorePointerIfIdle(saved, at: targetCG)
        return true
    }

    private func restorePointerIfIdle(_ saved: CGPoint?, at target: CGPoint) {
        guard let saved else { return }
        usleep(18_000)
        guard let current = CGEvent(source: nil)?.location,
              MenuBarOrganizerLogic.canRestorePointer(current: current, target: target,
                idle: CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved)),
              !CGEventSource.buttonState(.combinedSessionState, button: .left),
              !CGEventSource.buttonState(.combinedSessionState, button: .right) else { return }
        CGWarpMouseCursorPosition(saved)
    }

    // MARK: - 编程模拟 ⌘ + 拖拽（一键在「主栏」与「第二排胶囊」间互移）

    enum MoveResult {
        case dragSent
        case moved
        case itemNotVisible
        case notPermitted
        case failed
    }

    /// 通过公开 CGEvent 平滑模拟原生 ⌘+鼠标拖拽，将指定图标移到分界 ‹ 的左侧（胶囊）或右侧（主栏）
    /// 调用前需由调用方先将隐藏占位条缩回 0 并等待布局稳定
    func moveItemAcrossDivider(
        _ item: MenuBarAppItem,
        to targetSection: MenuBarAppItem.Section,
        adjacentTo neighbor: MenuBarAppItem?, after: Bool,
        dividerCGFrame: CGRect,
        track: CGRect, leftTrack: CGRect?,
        completion: @escaping (MoveResult) -> Void
    ) {
        guard AXIsProcessTrusted() else {
            DispatchQueue.main.async { completion(.notPermitted) }
            return
        }

        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self = self else { return }
            // 收起占位条后的几帧里，辅助功能有时仍返回旧的屏外坐标。
            // 只重读位置，不重发鼠标事件。
            var startPt = CGPoint.zero
            var previous: CGPoint?
            var found = false
            for attempt in 0..<8 {
                if attempt > 0 { usleep(55_000) }
                guard let live = self.findLiveAXElement(for: item), !live.frame.isEmpty else {
                    previous = nil
                    continue
                }
                startPt = CGPoint(x: live.frame.midX, y: live.frame.midY)
                // 刘海左边也可能有状态项。核对真正命中的图标，避免拖到同位置的应用菜单。
                let sourceTrack = leftTrack.flatMap { $0.contains(startPt) ? $0 : nil } ?? track
                if MenuBarOrganizerLogic.stableMenuPoint(startPt, previous: previous, track: sourceTrack),
                   self.ownsMenuBarPoint(startPt, pid: item.pid, element: live.element) {
                    found = true
                    break
                }
                previous = startPt
            }
            guard found else {
                barScanLogger.notice("Menu bar source unavailable x=\(Int(startPt.x)) y=\(Int(startPt.y)) divider=\(Int(dividerCGFrame.minX))")
                DispatchQueue.main.async { completion(.itemNotVisible) }
                return
            }

            var targetX = dividerCGFrame.maxX + 12
            if targetSection == .capsule {
                let visibleMinX = track.minX - 2
                guard let x = MenuBarOrganizerLogic.tuckTargetX(dividerMinX: dividerCGFrame.minX, visibleMinX: visibleMinX, sourceWidth: item.cgFrame.width) else {
                    DispatchQueue.main.async { completion(.itemNotVisible) }
                    return
                }
                targetX = x
            }
            if let neighbor {
                guard let slot = self.findLiveAXElement(for: neighbor),
                      track.contains(CGPoint(x: slot.frame.midX, y: slot.frame.midY)),
                      abs(slot.frame.midY - startPt.y) < 10 else {
                    DispatchQueue.main.async { completion(.failed) }
                    return
                }
                targetX = after ? slot.frame.maxX - 2 : slot.frame.minX + 2
            }
            // 状态项窗口和辅助功能坐标的垂直中心在全屏动画中不同。沿图标所在行水平拖动。
            let endPt = CGPoint(x: targetX, y: startPt.y)
            guard track.contains(endPt) else {
                barScanLogger.notice("Menu bar destination unavailable x=\(Int(endPt.x)) y=\(Int(endPt.y))")
                DispatchQueue.main.async { completion(.itemNotVisible) }
                return
            }

            barScanLogger.debug("Move source \(Int(startPt.x)),\(Int(startPt.y)) to \(Int(endPt.x)),\(Int(endPt.y)) divider \(Int(dividerCGFrame.minX)) width \(Int(dividerCGFrame.width))")
            guard !CGEventSource.buttonState(.combinedSessionState, button: .left),
                  self.postSmoothCommandDrag(from: startPt, to: endPt) else {
                DispatchQueue.main.async { completion(.failed) }
                return
            }

            // 在占位条恢复后由控制器重新扫描确认，避免使用拖动前的分界坐标。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { completion(.dragSent) }
        }
    }

    /// 平滑分步模拟 ⌘ + 左键拖动菜单栏图标，并在结束后立即将指针还原回原位
    private func postSmoothCommandDrag(from startCG: CGPoint, to endCG: CGPoint) -> Bool {
        guard let src = CGEventSource(stateID: .hidSystemState) else { return false }
        let savedCG = CGEvent(source: nil)?.location

        guard let cmdDown = CGEvent(keyboardEventSource: src, virtualKey: 55, keyDown: true),
              let cmdUp = CGEvent(keyboardEventSource: src, virtualKey: 55, keyDown: false),
              let moveStart = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: startCG, mouseButton: .left),
              let mouseDown = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: startCG, mouseButton: .left),
              let mouseUp = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: endCG, mouseButton: .left) else {
            return false
        }

        cmdDown.flags = .maskCommand
        moveStart.flags = .maskCommand
        mouseDown.flags = .maskCommand
        mouseUp.flags = .maskCommand

        moveStart.post(tap: .cghidEventTap)
        usleep(15_000)
        cmdDown.post(tap: .cghidEventTap)
        usleep(20_000)
        mouseDown.post(tap: .cghidEventTap)
        usleep(88_000)

        let steps = 16
        var lastX = startCG.x
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let x = startCG.x + (endCG.x - startCG.x) * t
            let y = startCG.y + (endCG.y - startCG.y) * t
            if let drag = CGEvent(mouseEventSource: src, mouseType: .leftMouseDragged, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left) {
                drag.setIntegerValueField(.mouseEventDeltaX, value: Int64(x.rounded() - lastX.rounded()))
                lastX = x
                drag.flags = .maskCommand
                drag.post(tap: .cghidEventTap)
            }
            usleep(12_000)
        }

        usleep(80_000)
        mouseUp.post(tap: .cghidEventTap)
        usleep(20_000)
        cmdUp.flags = []
        cmdUp.post(tap: .cghidEventTap)

        restorePointerIfIdle(savedCG, at: endCG)
        return true
    }

    // MARK: - 私有 AX 属性读取与无权限冲突探测

    private func readAXFrame(_ element: AXUIElement) -> CGRect {
        AXUIElementSetMessagingTimeout(element, 0.08)
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef)
        AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef)
        var pt = CGPoint.zero
        var sz = CGSize.zero
        if let p = posRef, CFGetTypeID(p) == AXValueGetTypeID() {
            AXValueGetValue(unsafeBitCast(p, to: AXValue.self), .cgPoint, &pt)
        }
        if let s = sizeRef, CFGetTypeID(s) == AXValueGetTypeID() {
            AXValueGetValue(unsafeBitCast(s, to: AXValue.self), .cgSize, &sz)
        }
        return CGRect(origin: pt, size: sz)
    }

    private func readAXLabel(_ element: AXUIElement) -> String {
        AXUIElementSetMessagingTimeout(element, 0.08)
        for attr in [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute] {
            var ref: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success,
               let str = ref as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return ""
    }

    private func supportsAXPress(_ element: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(element, 0.08)
        var actionsRef: CFArray?
        guard AXUIElementCopyActionNames(element, &actionsRef) == .success,
              let actions = actionsRef as? [String] else {
            return false
        }
        return actions.contains(kAXPressAction as String)
    }

    private func detectConflictViaCGWindows(ownSpacerActive: Bool) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        var wideCount = 0
        for w in list {
            let layer = w[kCGWindowLayer as String] as? Int ?? -1
            guard layer == 25 else { continue }
            let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
            let width = bounds["Width"] as? CGFloat ?? 0
            if width >= 1500 {
                wideCount += 1
            }
        }
        // 多屏时每个屏幕会镜像 1 条占位条；仅当自身未开启超宽占位却发现超宽项，或数量显著超出屏幕数时判为冲突
        let screenCount = max(screenSnapshot().screens.count, 1)
        return ownSpacerActive ? (wideCount > screenCount) : (wideCount > 0)
    }
}
