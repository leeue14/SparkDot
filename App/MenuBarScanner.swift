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

    /// 已知存在菜单栏状态项的 PID 缓存（日常展开/切屏只并发查这十几个进程，耗时从 3.7s 降至 <30ms）
    private let pidCacheLock = NSLock()
    private var knownMenuBarPIDs = Set<pid_t>()
    private var scannedPIDs = Set<pid_t>()

    /// 跳过 WebKit 渲染器、XPC 视图服务、Electron 渲染/插件子进程等不可能拥有菜单栏图标的辅助进程
    static func shouldSkipProcessForScan(bundleID: String, localizedName: String?) -> Bool {
        if MenuBarOrganizerLogic.excludedSystemBundleIDs.contains(bundleID) { return true }
        if bundleID == AppConfig.appBundleID || bundleID == AppConfig.legacyAppBundleID { return true }
        let lower = bundleID.lowercased()
        if lower.hasPrefix("com.apple.webkit.")
            || lower.contains(".viewservice")
            || lower.contains(".xpc.")
            || lower.contains("quicklook")
            || lower.hasPrefix("com.apple.corelocation")
            || lower.hasPrefix("com.apple.spotlight")
            || lower.hasSuffix(".helper.renderer")
            || lower.hasSuffix(".helper.gpu")
            || lower.hasSuffix(".helper.plugin") {
            return true
        }
        if let name = localizedName {
            if name.contains("Helper (Renderer)")
                || name.contains("Helper (GPU)")
                || name.contains("Helper (Plugin)")
                || name.contains("Web Content")
                || name.contains("网页内容") {
                return true
            }
        }
        return false
    }

    func markProcessLaunched(_ pid: pid_t) {
        pidCacheLock.withLock {
            _ = scannedPIDs.remove(pid)
        }
    }

    func markProcessTerminated(_ pid: pid_t) {
        pidCacheLock.withLock {
            knownMenuBarPIDs.remove(pid)
            scannedPIDs.remove(pid)
        }
    }

    func resetKnownProcessCache() {
        pidCacheLock.withLock {
            knownMenuBarPIDs.removeAll()
            scannedPIDs.removeAll()
        }
    }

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
        var items: [MenuBarAppItem]
        let hasConflictingHider: Bool
        var statusElements: [String: AXUIElement] = [:]
        var runningPIDs: Set<pid_t> = []
        var unreadablePIDs: Set<pid_t> = []
    }

    /// 扫描当前所有运行中应用的菜单栏扩展项（建议在后台队列调用，避免阻塞主线程动画）
    /// - Parameter fullScan: `false` 时仅并发扫描已知有图标的进程与新启动进程（~20ms）；`true` 时全量并发扫描所有候选进程
    func scan(dividerCGMinX: CGFloat, ownSpacerActive: Bool, fullScan: Bool = true) -> ScanResult {
        guard AXIsProcessTrusted() else {
            return ScanResult(items: [], hasConflictingHider: detectConflictViaCGWindows(ownSpacerActive: ownSpacerActive))
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let runningApps = NSWorkspace.shared.runningApplications
        let alivePIDs = Set(runningApps.map(\.processIdentifier))

        let (knownSnapshot, scannedSnapshot): (Set<pid_t>, Set<pid_t>) = pidCacheLock.withLock {
            knownMenuBarPIDs = knownMenuBarPIDs.intersection(alivePIDs)
            scannedPIDs = scannedPIDs.intersection(alivePIDs)
            return (knownMenuBarPIDs, scannedPIDs)
        }

        // 无已知缓存时自动升级为全量扫描
        let effectiveFull = fullScan || knownSnapshot.isEmpty
        let candidates: [NSRunningApplication] = runningApps.filter { app in
            let pid = app.processIdentifier
            if pid == ownPID || app.isTerminated { return false }
            guard let bundleID = app.bundleIdentifier, !bundleID.isEmpty else { return false }
            if Self.shouldSkipProcessForScan(bundleID: bundleID, localizedName: app.localizedName) { return false }
            if effectiveFull { return true }
            // 增量快扫：已知有图标的进程 + 尚未探查过的新启动进程
            return knownSnapshot.contains(pid) || !scannedSnapshot.contains(pid)
        }

        let collectorLock = NSLock()
        var collected: [(MenuBarAppItem, AXUIElement)] = []
        var foundConflict = false
        var hitPIDs = Set<pid_t>()
        var checkedPIDs = Set<pid_t>()
        var unreadablePIDs = Set<pid_t>()

        // 并发扫描候选进程，保留 80ms 稳妥超时确保慢响应应用（如 VPN / 网盘 / 远控）绝不偶发漏检
        let timeoutSec: Float = 0.08
        DispatchQueue.concurrentPerform(iterations: candidates.count) { idx in
            let app = candidates[idx]
            let pid = app.processIdentifier
            guard let bundleID = app.bundleIdentifier, !bundleID.isEmpty, !app.isTerminated else { return }

            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, timeoutSec)

            var extrasRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef)
            var unreadable = err == .cannotComplete || err == .invalidUIElement
            defer {
                collectorLock.withLock {
                    if unreadable { unreadablePIDs.insert(pid) }
                    checkedPIDs.insert(pid)
                }
            }
            guard err == .success, let extrasRaw = extrasRef,
                  CFGetTypeID(extrasRaw) == AXUIElementGetTypeID() else { return }
            let extras = unsafeBitCast(extrasRaw, to: AXUIElement.self)
            AXUIElementSetMessagingTimeout(extras, timeoutSec)

            var childrenRef: CFTypeRef?
            let childErr = AXUIElementCopyAttributeValue(extras, kAXChildrenAttribute as CFString, &childrenRef)
            unreadable = childErr == .cannotComplete || childErr == .invalidUIElement
            guard childErr == .success, let children = childrenRef as? [AXUIElement], !children.isEmpty else { return }

            let resolvedInfo = self.resolveDisplayNameAndIcon(for: app)
            var localConflict = false
            let validChildren = children.enumerated().compactMap { (cIdx, child) -> (Int, CGRect, [String], Bool)? in
                AXUIElementSetMessagingTimeout(child, timeoutSec)
                let frame = self.readAXFrame(child)
                if frame.isEmpty { unreadable = true }
                if frame.width >= 1500 {
                    localConflict = true
                    return nil
                }
                if MenuBarOrganizerLogic.shouldExclude(bundleID: bundleID, size: frame.size) {
                    return nil
                }
                let desc = self.statusValues(child) ?? [self.readAXLabel(child)]
                let hasPress = self.supportsAXPress(child)
                return (cIdx, frame, desc, hasPress)
            }

            let multiCount = validChildren.count
            var localPairs: [(MenuBarAppItem, AXUIElement)] = []
            for (cIdx, frame, labels, hasPress) in validChildren {
                let itemID = multiCount > 1 ? "\(bundleID)#\(cIdx)" : bundleID
                let section = MenuBarOrganizerLogic.classifySection(itemMinX: frame.minX, dividerMinX: dividerCGMinX)
                var item = MenuBarAppItem(
                    id: itemID,
                    pid: pid,
                    bundleID: bundleID,
                    appName: resolvedInfo.name,
                    detailTitle: labels.first ?? "",
                    indexInApp: cIdx,
                    cgFrame: frame,
                    section: section,
                    hasAXPress: hasPress,
                    hostAppURL: resolvedInfo.appURL
                )
                item.indicator = StatusIndicator.parse(bundleID: bundleID, appName: item.appName, values: labels)
                localPairs.append((item, children[cIdx]))
            }

            collectorLock.withLock {
                if localConflict { foundConflict = true }
                if !localPairs.isEmpty {
                    hitPIDs.insert(pid)
                    collected.append(contentsOf: localPairs)
                }
            }
        }

        pidCacheLock.withLock {
            scannedPIDs.formUnion(checkedPIDs)
            // 全扫也可能超时。进程退出才清掉曾经命中的图标，漏读的进程下次继续查。
            scannedPIDs.subtract(unreadablePIDs)
            knownMenuBarPIDs.formUnion(hitPIDs)
        }

        // 固定确定性排序，避免并发执行顺序抖动引起列表闪烁
        collected.sort { lhs, rhs in
            if lhs.0.bundleID != rhs.0.bundleID { return lhs.0.bundleID < rhs.0.bundleID }
            if lhs.0.pid != rhs.0.pid { return lhs.0.pid < rhs.0.pid }
            return lhs.0.indexInApp < rhs.0.indexInApp
        }

        // 去重（个别应用多进程同 bundleID 时防止 SwiftUI Identifiable 冲突）
        var seen = Set<String>()
        var deduped: [MenuBarAppItem] = []
        var statusElements: [String: AXUIElement] = [:]
        for (item, element) in collected {
            let finalID: String
            if seen.insert(item.id).inserted {
                finalID = item.id
            } else {
                finalID = "\(item.id)@\(item.pid)"
                seen.insert(finalID)
            }
            let finalItem: MenuBarAppItem
            if finalID == item.id {
                finalItem = item
            } else {
                var copy = MenuBarAppItem(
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
                )
                copy.indicator = item.indicator
                finalItem = copy
            }
            deduped.append(finalItem)
            if finalItem.section == .capsule {
                statusElements[finalItem.id] = element
            }
        }

        return ScanResult(items: deduped, hasConflictingHider: foundConflict, statusElements: statusElements,
                          runningPIDs: alivePIDs, unreadablePIDs: unreadablePIDs)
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
            NSBezierPath(roundedRect: rect, xRadius: 8.8, yRadius: 8.8).addClip()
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
    func readMenu(for item: MenuBarAppItem, completion: @escaping ([MenuCommand]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var entries: [MenuCommand] = []
            if let app = NSRunningApplication(processIdentifier: item.pid),
               app.bundleIdentifier == item.bundleID, !app.isTerminated,
               let live = self.findLiveAXElement(for: item) {
                if let root = MenuCommand.menuChild(of: live.element) {
                    let deadline = ProcessInfo.processInfo.systemUptime + 0.35
                    entries = MenuCommand.read(root, depth: 0, deadline: deadline) ?? []
                }
            }
            DispatchQueue.main.async { [entries] in
                completion(entries)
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
        let owners: Set<pid_t>
        let anchor: CGRect
    }

    enum TriggerResult {
        case menu(Popup)
        case handled
        case exposedNoMenu(CGRect)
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
        return !visiblePopupWindowIDs(owners: popup.owners, anchor: popup.anchor).isSubset(of: popup.before) || hasOpenAXMenu(popup.element)
    }

    func triggerItem(_ item: MenuBarAppItem, rightClick: Bool, track: CGRect, input: MenuBarInputStamp,
                     active: @escaping () -> Bool, completion: @escaping (TriggerResult) -> Void) {
        let host = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first?.processIdentifier
        DispatchQueue.global(qos: .userInteractive).async {
            let result = self.sendAction(item, rightClick: rightClick, track: track, host: host, input: input, active: active)
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// 已知 AXPress 返回成功但实际不会弹出原生状态栏面板、需要直接走合成点击的自绘聊天项
    private static let syntheticClickPreferredBundleIDs: Set<String> = [
        "com.tencent.qq", "com.tencent.xinwechat", "com.bytedance.macos.feishu",
        "com.bytedance.macos.lark", "cn.wps.wpscloudsvr"
    ]

    private func sendAction(_ item: MenuBarAppItem, rightClick: Bool, track: CGRect, host: pid_t?,
                            input: MenuBarInputStamp, active: () -> Bool) -> TriggerResult {
        guard let app = NSRunningApplication(processIdentifier: item.pid),
              app.bundleIdentifier == item.bundleID, !app.isTerminated,
              var live = findLiveAXElement(for: item) else { return .failed }
        var owners: Set<pid_t> = [item.pid]
        // 有的应用由菜单栏助手响应，实际面板却由主程序创建。
        if let hostURL = item.hostAppURL {
            for running in NSWorkspace.shared.runningApplications where running.bundleURL == hostURL {
                owners.insert(running.processIdentifier)
            }
        }
        let before = visiblePopupWindowIDs(owners: owners, anchor: nil)
        var settledFrame: CGRect?
        var settledSlot: MenuBarSlot?

        // 图标刚被移入顶栏可见区，用短步长轻轮询代替原先 140ms 硬睡，到位立即触发
        usleep(26_000)
        for _ in 0..<15 {
            guard active(), input == .current() else { return .handled }
            let oldFrame = live.frame
            usleep(12_000)
            guard let current = findLiveAXElement(for: item),
                  CFEqual(live.element, current.element) else { return .failed }
            live = current
            let point = CGPoint(x: live.frame.midX, y: live.frame.midY)
            guard MenuBarOrganizerLogic.canClick(frame: live.frame, previous: oldFrame, track: track),
                  isPointVisibleInMenuBar(point),
                  let slot = MenuBarSlot.match(live.frame, pid: item.pid, host: host,
                                               in: MenuBarSlot.snapshot(onScreenOnly: true)),
                  ownsMenuBarPoint(point, pid: item.pid, element: live.element) else { continue }
            settledFrame = live.frame
            settledSlot = slot
            break
        }

        guard let anchor = settledFrame, let slot = settledSlot else { return .failed }
        let popup = Popup(pid: item.pid, element: live.element, before: before, owners: owners, anchor: anchor)
        let lowerBundle = item.bundleID.lowercased()

        // 1. 图标已在顶栏真实露出：优先尝试零抢鼠标的 AX 原位触发（完全不移动用户光标，手随便动也不打断）
        let canTryHeadless: Bool
        let headlessAction: CFString
        if rightClick {
            canTryHeadless = supportsAXAction(live.element, kAXShowMenuAction as String)
            headlessAction = kAXShowMenuAction as CFString
        } else {
            canTryHeadless = !Self.syntheticClickPreferredBundleIDs.contains(lowerBundle)
                && supportsAXPress(live.element)
            headlessAction = kAXPressAction as CFString
        }

        if canTryHeadless, active(), input == .current(), !app.isTerminated {
            AXUIElementSetMessagingTimeout(live.element, 0.12)
            let axRes = AXUIElementPerformAction(live.element, headlessAction)
            if axRes == .success {
                for delay in [18_000, 26_000, 40_000] {
                    usleep(useconds_t(delay))
                    guard active() else { return .handled }
                    if popupIsOpen(popup) { return .menu(popup) }
                }
                if !rightClick && app.isActive {
                    return .handled
                }
            }
        }

        // 2. 无感动作未唤出弹窗（如微信/QQ/WPS 自绘视图或区分左右键的托盘项）：执行隐藏光标的极速精准点击兜底
        guard active(), input == .current(), !app.isTerminated else { return .handled }
        let point = CGPoint(x: anchor.midX, y: anchor.midY)
        let posted = postSyntheticClick(at: point, rightClick: rightClick) {
            guard active(), input == .current(), !app.isTerminated,
                  let final = self.findLiveAXElement(for: item), CFEqual(live.element, final.element),
                  abs(final.frame.midX - anchor.midX) <= 2,
                  abs(final.frame.midY - anchor.midY) <= 2 else { return false }
            return MenuBarSlot.match(final.frame, pid: item.pid, host: host,
                                     in: MenuBarSlot.snapshot(onScreenOnly: true)) == slot &&
                self.ownsMenuBarPoint(point, pid: item.pid, element: final.element)
        }
        guard posted else {
            return input == .current() ? .failed : .handled
        }

        for delay in [15_000, 25_000, 45_000, 65_000, 110_000] {
            usleep(useconds_t(delay))
            guard active() else { return .handled }
            if popupIsOpen(popup) { return .menu(popup) }
        }
        if app.isActive || input != .current() { return .handled }
        return rightClick ? .exposedNoMenu(anchor) : .handled
    }

    private func ownsMenuBarPoint(_ point: CGPoint, pid: pid_t, element: AXUIElement) -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var hit: AXUIElement?
        var owner: pid_t = 0
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit, AXUIElementGetPid(hit, &owner) == .success else { return false }
        if owner == pid {
            // 同一应用也可能有多个状态项：沿父链或按实时坐标核对是否属于目标图标（兼容 Electron 自定义视图断父链）
            var node = hit
            for _ in 0..<4 {
                if CFEqual(node, element) { return true }
                var parent: CFTypeRef?
                guard AXUIElementCopyAttributeValue(node, kAXParentAttribute as CFString, &parent) == .success,
                      let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
                node = parent as! AXUIElement
            }
            let elemFrame = readAXFrame(element)
            let hitFrame = readAXFrame(hit)
            if !elemFrame.isEmpty && elemFrame.insetBy(dx: -4, dy: -4).contains(point) {
                if hitFrame.isEmpty || elemFrame.insetBy(dx: -6, dy: -6).intersects(hitFrame) {
                    return true
                }
            }
            return false
        }
        // 部分 Electron / 自定义 Tray 图标在 macOS 上会穿透全局 hit-test，直接返回底层空白 AXMenuBar 或 ControlCenter 容器；
        // 只要命中的不是其他应用的具体菜单项（AXMenuBarItem / AXButton），且目标图标自身坐标已稳稳落在可见区域内，就不误判为遮挡。
        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(hit, kAXRoleAttribute as CFString, &roleRef)
        let role = (roleRef as? String) ?? ""
        if role == kAXMenuBarRole as String || role == kAXApplicationRole as String {
            let elemFrame = readAXFrame(element)
            return !elemFrame.isEmpty && elemFrame.insetBy(dx: -2, dy: -2).contains(point)
        }
        return false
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
    private func visiblePopupWindowIDs(owners: Set<pid_t>, anchor: CGRect?) -> Set<UInt32> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let snap = screenSnapshot()
        var ids = Set<UInt32>()
        for w in list {
            let ownerPID = pid_t(w[kCGWindowOwnerPID as String] as? Int32 ?? 0)
            guard owners.contains(ownerPID) else { continue }
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            // 排除菜单栏图标自身（layer == 25 且高度 <= 36）
            let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
            let x = b["X"] as? CGFloat ?? -9999
            let y = b["Y"] as? CGFloat ?? -9999
            let width = b["Width"] as? CGFloat ?? 0
            let height = b["Height"] as? CGFloat ?? 0
            // WPS 等自绘面板可能在普通窗口层，只有靠近这次点击位置的才算弹窗。
            if layer < 0 || (layer == 25 && height <= 40) { continue }
            if layer == 0, let anchor, !MenuBarOrganizerLogic.isAnchoredPanel(
                CGRect(x: x, y: y, width: width, height: height), at: anchor) { continue }
            guard width >= 40, height >= 24 else { continue }
            // 确认窗口中心点落在任一块屏幕的可见矩形内（排除弹到 -4000 屏幕外的幽灵弹窗）
            let centerCocoa = NSPoint(x: x + width / 2, y: snap.primaryHeight - (y + height / 2))
            let onSomeScreen = snap.screens.contains {
                $0.frame.contains(centerCocoa) && (layer != 0 || width < $0.frame.width * 0.9)
            }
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
        guard children.indices.contains(item.indexInApp) else { return nil }
        let target = children[item.indexInApp]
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

    private func postSyntheticClick(at targetCG: CGPoint, rightClick: Bool, ready: () -> Bool) -> Bool {
        func buttonsUp() -> Bool {
            !CGEventSource.buttonState(.combinedSessionState, button: .left) &&
                !CGEventSource.buttonState(.combinedSessionState, button: .right)
        }
        guard buttonsUp(), let src = CGEventSource(stateID: .hidSystemState),
              let move = CGEvent(mouseEventSource: src, mouseType: .mouseMoved,
                                 mouseCursorPosition: targetCG, mouseButton: .left) else { return false }
        let button: CGMouseButton = rightClick ? .right : .left
        guard let down = CGEvent(mouseEventSource: src, mouseType: rightClick ? .rightMouseDown : .leftMouseDown,
                                 mouseCursorPosition: targetCG, mouseButton: button),
              let up = CGEvent(mouseEventSource: src, mouseType: rightClick ? .rightMouseUp : .leftMouseUp,
                               mouseCursorPosition: targetCG, mouseButton: button) else { return false }
        let saved = CGEvent(source: nil)?.location
        let display = CGMainDisplayID()
        let cursorHidden = CGDisplayHideCursor(display) == .success
        defer {
            restorePointerAfterFastClick(saved, at: targetCG)
            if cursorHidden { CGDisplayShowCursor(display) }
        }
        down.flags = []
        up.flags = []
        down.setIntegerValueField(.mouseEventClickState, value: 1)
        up.setIntegerValueField(.mouseEventClickState, value: 1)
        move.post(tap: .cghidEventTap)
        usleep(12_000)
        guard ready(), buttonsUp() else { return false }
        // 若用户在 12ms 内正移动鼠标使光标稍偏离中心，重对齐一次确保点击落稳在状态项内，点完立即送回
        if let point = CGEvent(source: nil)?.location, hypot(point.x - targetCG.x, point.y - targetCG.y) > 2 {
            CGWarpMouseCursorPosition(targetCG)
            usleep(4_000)
        }
        down.post(tap: .cghidEventTap)
        usleep(32_000)
        up.post(tap: .cghidEventTap)
        return true
    }

    private func restorePointerAfterFastClick(_ saved: CGPoint?, at target: CGPoint) {
        guard let saved else { return }
        usleep(10_000)
        guard let current = CGEvent(source: nil)?.location,
              hypot(current.x - target.x, current.y - target.y) <= 28,
              !CGEventSource.buttonState(.combinedSessionState, button: .left),
              !CGEventSource.buttonState(.combinedSessionState, button: .right) else { return }
        CGWarpMouseCursorPosition(saved)
    }

    // MARK: - 编程模拟 ⌘ + 拖拽（一键在「主栏」与「第二排胶囊」间互移）

    enum MoveResult {
        case dragSent
        case moved
        case notPermitted
        case layoutChanged
        case interrupted
        case failed
    }

    /// 保持占位条折叠。屏幕自动隐藏时，菜单栏本身也可能在屏幕边界外。
    func moveItemAcrossDivider(_ item: MenuBarAppItem, to section: MenuBarAppItem.Section,
                               adjacentTo neighbor: MenuBarAppItem?, after: Bool,
                               divider: CGRect, spacer: CGRect, screens: [CGRect],
                               pointer: CGPoint, purpose: MenuBarTransfer.Purpose = .placement,
                               active: @escaping () -> Bool,
                               completion: @escaping (MoveResult) -> Void) {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let host = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first?.processIdentifier
        DispatchQueue.global(qos: .userInitiated).async {
            func finish(_ result: MoveResult) { DispatchQueue.main.async { completion(result) } }
            guard AXIsProcessTrusted() else { finish(.notPermitted); return }
            let current = self.scan(dividerCGMinX: spacer.midX, ownSpacerActive: true, fullScan: false)
            guard !current.hasConflictingHider, !MenuBarOrganizerLogic.mixedPinnedRows(current.items)
            else { finish(.layoutChanged); return }
            let slots = MenuBarSlot.snapshot()
            func locate(_ candidate: MenuBarAppItem) -> MenuBarSlot? {
                guard let live = self.findLiveAXElement(for: candidate),
                      MenuBarOrganizerLogic.uniqueDragSource(candidate,
                        at: CGPoint(x: live.frame.midX, y: live.frame.midY), items: current.items) else { return nil }
                return MenuBarSlot.match(live.frame, pid: candidate.pid, host: host, in: slots)
            }
            // 收回前重读身份和实际分区。临时位置在占位条右边，扫描时会被归到主栏。
            guard let liveItem = current.items.first(where: { MenuBarOrganizerLogic.sameItem($0, item) }),
                  let source = locate(liveItem),
                  let boundary = MenuBarSlot.match(divider, pid: ownPID, host: host, in: slots),
                  let folded = MenuBarSlot.match(spacer, pid: ownPID, host: host, in: slots),
                  folded.frame.width >= 4900, folded.frame.maxX <= boundary.frame.minX + 5,
                  abs(source.frame.midY - folded.frame.midY) < 6 else {
                barScanLogger.notice("Menu bar layout changed before move")
                finish(.layoutChanged)
                return
            }
            let transfer: MenuBarTransfer
            switch purpose {
            case .placement:
                guard liveItem.section == item.section else { finish(.layoutChanged); return }
                if let neighbor {
                    guard section == .mainBar, neighbor.section == .mainBar,
                          let slot = locate(neighbor) else { finish(.layoutChanged); return }
                    transfer = MenuBarTransfer(source: source, destination: slot, after: after)
                } else {
                    transfer = MenuBarTransfer(source: source, destination: section == .mainBar ? boundary : folded,
                                               after: section == .mainBar)
                }
            case .showIcon, .hideIcon:
                guard item.section == .capsule,
                      let temporary = purpose.temporaryMove(source: source, spacer: folded, arrow: boundary)
                else { finish(.layoutChanged); return }
                transfer = temporary
            }
            guard transfer.isStable(in: MenuBarSlot.snapshot()),
                  DispatchQueue.main.sync(execute: active) else { finish(.layoutChanged); return }
            let sent = transfer.perform(pointer: pointer, screens: screens)
            finish(sent ? .dragSent : .interrupted)
        }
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
        supportsAXAction(element, kAXPressAction as String)
    }

    private func supportsAXAction(_ element: AXUIElement, _ action: String) -> Bool {
        AXUIElementSetMessagingTimeout(element, 0.08)
        var actionsRef: CFArray?
        guard AXUIElementCopyActionNames(element, &actionsRef) == .success,
              let actions = actionsRef as? [String] else {
            return false
        }
        return actions.contains(action)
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
