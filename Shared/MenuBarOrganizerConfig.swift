import Cocoa
import Foundation

/// 记录按下时的图标和按键。扫描重排、拖动或移出图标后松手都不应触发菜单。
struct CapsuleClick {
    let itemID: String
    let rightButton: Bool
    let controlDown: Bool
    let optionDown: Bool

    init(itemID: String, rightButton: Bool, controlDown: Bool, optionDown: Bool = false) {
        self.itemID = itemID
        self.rightButton = rightButton
        self.controlDown = controlDown
        self.optionDown = optionDown
    }

    func resolve(itemID: String, rightButton: Bool, inside: Bool, dragged: Bool) -> Bool? {
        guard inside, !dragged, self.itemID == itemID, self.rightButton == rightButton else { return nil }
        return rightButton || controlDown
    }
}

/// 顶部菜单栏触发图标样式（支持原生细箭头、极简圆点、透明隐形）
enum MenuBarToggleIconStyle: String, Codable, CaseIterable {
    case chevron
    case dot
    case invisible

    var title: String {
        switch self {
        case .chevron:   return L("细箭头", "Chevron")
        case .dot:       return L("圆点", "Dot")
        case .invisible: return L("隐形", "Invisible")
        }
    }
}

/// 菜单栏胶囊自动收起时长选项
enum MenuBarAutoHideDelay: Double, Codable, CaseIterable {
    case manual = 0
    case fast = 1.2
    case normal = 2.0
    case slow = 4.0

    var title: String {
        switch self {
        case .manual: return L("仅手动收起", "Manual Only")
        case .fast:   return L("1.2 秒（灵敏）", "1.2s (Fast)")
        case .normal: return L("2 秒（推荐）", "2s (Recommended)")
        case .slow:   return L("4 秒（从容）", "4s (Relaxed)")
        }
    }
}

enum MenuBarRowMode: String, Codable, CaseIterable {
    case automatic, single, double
    var title: String {
        switch self {
        case .automatic: return L("自动", "Auto")
        case .single: return L("单排", "Single")
        case .double: return L("双排", "Double")
        }
    }

    // 两侧边距、齿轮和图标间距合计预留 80 点。自动模式按行数均分，避免末尾单独一项。
    func columns(count: Int, availableWidth: CGFloat) -> Int {
        let fit = max(1, Int((availableWidth - 80) / 40))
        let limit = self == .automatic ? min(8, fit) : fit
        let minimumRows = self == .double && count > 1 ? 2 : 1
        let rows = max(minimumRows, (count + limit - 1) / limit)
        if (self == .automatic && rows > 3) || self == .single { return max(1, min(count, limit)) }
        return max(1, (count + rows - 1) / rows)
    }

    func visibleRows(_ rows: Int) -> Int {
        self == .automatic ? min(3, rows) : rows
    }
}

/// 菜单栏刘海屏第二排毛玻璃胶囊收纳配置（持久化在 UserPreferences 中，向后兼容旧版）
struct MenuBarOrganizerConfig: Codable, Equatable {
    /// 总开关：默认关闭，老用户升级不打扰；打开后顶部出现极简 ‹ 触发位与隐藏隔离条
    var enabled: Bool
    /// 是否支持鼠标悬停在 ‹ 触发位上自动展开第二排胶囊（默认开启，对齐 iBar 顺手直觉）
    var hoverToExpand: Bool
    var rowMode: MenuBarRowMode
    /// 顶部菜单栏触发位图标样式
    var iconStyle: MenuBarToggleIconStyle
    /// 鼠标移开后的自动收起延迟（秒），0 表示仅手动收起
    var autoHideDelaySeconds: Double
    /// 胶囊内用户手动调整过的排序（存储 itemKey）
    var customOrderKeys: [String]
    /// 设置页常驻栏的显示顺序。旧版没有此字段，首次仍按系统菜单栏顺序展示。
    var mainBarOrderKeys: [String]?
    /// 彻底隐藏的菜单栏项（连第二排胶囊里也不显示，存储 itemKey 或 bundleID）
    var alwaysHiddenKeys: [String]
    /// 已经进过收纳区的已知应用标识（用于仅在全新软件首次被收进收纳区时轻提示一次）
    var knownCapsuleBundleIDs: [String]

    init(
        enabled: Bool = false,
        hoverToExpand: Bool = true,
        rowMode: MenuBarRowMode = .automatic,
        iconStyle: MenuBarToggleIconStyle = .chevron,
        autoHideDelaySeconds: Double = MenuBarAutoHideDelay.normal.rawValue,
        customOrderKeys: [String] = [],
        mainBarOrderKeys: [String]? = nil,
        alwaysHiddenKeys: [String] = [],
        knownCapsuleBundleIDs: [String] = []
    ) {
        self.enabled = enabled
        self.rowMode = rowMode
        self.iconStyle = iconStyle
        self.hoverToExpand = hoverToExpand
        self.autoHideDelaySeconds = autoHideDelaySeconds
        self.customOrderKeys = customOrderKeys
        self.mainBarOrderKeys = mainBarOrderKeys
        self.alwaysHiddenKeys = alwaysHiddenKeys
        self.knownCapsuleBundleIDs = knownCapsuleBundleIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        hoverToExpand = try c.decodeIfPresent(Bool.self, forKey: .hoverToExpand) ?? true
        rowMode = (try? c.decode(MenuBarRowMode.self, forKey: .rowMode)) ?? .automatic
        iconStyle = (try? c.decode(MenuBarToggleIconStyle.self, forKey: .iconStyle)) ?? .chevron
        autoHideDelaySeconds = try c.decodeIfPresent(Double.self, forKey: .autoHideDelaySeconds) ?? MenuBarAutoHideDelay.normal.rawValue
        customOrderKeys = try c.decodeIfPresent([String].self, forKey: .customOrderKeys) ?? []
        mainBarOrderKeys = try c.decodeIfPresent([String].self, forKey: .mainBarOrderKeys)
        alwaysHiddenKeys = try c.decodeIfPresent([String].self, forKey: .alwaysHiddenKeys) ?? []
        knownCapsuleBundleIDs = try c.decodeIfPresent([String].self, forKey: .knownCapsuleBundleIDs) ?? []
    }

    var effectiveAutoHideDelay: MenuBarAutoHideDelay {
        if autoHideDelaySeconds <= 0.05 { return .manual }
        if autoHideDelaySeconds <= 1.6 { return .fast }
        if autoHideDelaySeconds <= 3.0 { return .normal }
        return .slow
    }

    func isAlwaysHidden(itemKey: String, bundleID: String) -> Bool {
        alwaysHiddenKeys.contains(itemKey) || alwaysHiddenKeys.contains(bundleID)
    }

    static let `default` = MenuBarOrganizerConfig()
}

/// 只识别状态项明确提供的提示，不把任意数字（如 CPU 占用率）当成未读数。
enum StatusIndicator: Equatable {
    case unread(String?)
    case connected, disconnected, syncing, paused

    var isUnread: Bool {
        if case .unread = self { return true }
        return false
    }

    var label: String {
        switch self {
        case .unread(let number): return number.map { L("\($0) 条未读", "\($0) unread") } ?? L("有未读消息", "Unread messages")
        case .connected: return L("已连接", "Connected")
        case .disconnected: return L("未连接", "Disconnected")
        case .syncing: return L("同步中", "Syncing")
        case .paused: return L("已暂停", "Paused")
        }
    }

    private static let chats: Set<String> = [
        "com.tencent.qq", "com.tencent.xinwechat", "com.bytedance.macos.feishu",
        "com.bytedance.macos.lark", "com.tencent.wework", "com.tinyspeck.slackmacgap",
        "com.alibaba.dingtalkmac", "ru.keepcoder.telegram", "org.telegram.desktop",
        "com.hnc.discord", "net.whatsapp.whatsapp", "com.microsoft.teams",
        "com.microsoft.teams2", "com.apple.mail", "com.readdle.smartemail-mac",
        "com.tencent.foxmail", "com.netease.mailmaster"
    ]

    static func parse(bundleID: String, appName: String, values: [String]) -> StatusIndicator? {
        let chat = chats.contains(bundleID.lowercased())
        var other: StatusIndicator?
        for value in values where !value.isEmpty && value.count < 96 {
            var text = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if !appName.isEmpty && text.hasPrefix(appName.lowercased()) {
                text.removeFirst(appName.lowercased().count)
            }
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n·:：()（）[]-–—,，"))
            guard !text.isEmpty else { continue }
            switch text {
            case "已连接", "connected", "系统代理已开启", "system proxy enabled": other = .connected
            case "未连接", "已断开", "disconnected", "系统代理已关闭", "system proxy disabled": other = .disconnected
            case "同步中", "正在同步", "syncing", "syncing…": other = .syncing
            case "已暂停", "暂停同步", "paused", "sync paused": other = .paused
            case "有新消息", "未读消息", "有未读消息", "new message", "unread messages": other = .unread(nil)
            default:
                let compact = text.replacingOccurrences(of: " ", with: "")
                let suffixes = ["条未读消息", "条未读", "条新消息", "未读消息", "未读", "unreadmessages", "unreadmessage", "unread"]
                let suffix = suffixes.first { compact.hasSuffix($0) }
                var number = String(compact.dropLast(suffix?.count ?? 0))
                if !chat && suffix == nil { continue }
                if number.hasSuffix("+") { number.removeLast() }
                guard !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isNumber }),
                      let count = Int(number) else { continue }
                guard count > 0 else { continue }
                return .unread(count > 99 ? "99+" : "\(count)" + (compact.contains("+") ? "+" : ""))
            }
        }
        return other
    }
}

/// 扫描到的单个菜单栏图标项（用于第二排胶囊展示、设置页分组管理与点击转发）
struct MenuBarAppItem: Identifiable, Equatable {
    enum Section: String, Equatable {
        case mainBar
        case capsule
    }

    /// 稳定标识：同应用仅一个状态项时为 bundleID，有多个时附加 #index
    let id: String
    let pid: pid_t
    let bundleID: String
    let appName: String
    var detailTitle: String
    var indicator: StatusIndicator?
    let indexInApp: Int
    /// CG 全局坐标系（原点左上角）下的当前图标矩形
    let cgFrame: CGRect
    let section: Section
    let hasAXPress: Bool
    /// 对应的宿主 .app 路径（用于被刘海挡住无法弹出顶部下拉菜单时，直接平滑打开对应软件主窗口）
    let hostAppURL: URL?

    init(
        id: String,
        pid: pid_t,
        bundleID: String,
        appName: String,
        detailTitle: String,
        indexInApp: Int,
        cgFrame: CGRect,
        section: Section,
        hasAXPress: Bool,
        hostAppURL: URL? = nil
    ) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.detailTitle = detailTitle
        self.indicator = StatusIndicator.parse(bundleID: bundleID, appName: appName, values: [detailTitle])
        self.indexInApp = indexInApp
        self.cgFrame = cgFrame
        self.section = section
        self.hasAXPress = hasAXPress
        self.hostAppURL = hostAppURL
    }

    var statusSubtitle: String? {
        if let indicator { return indicator.label }
        var trimmed = detailTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !appName.isEmpty, trimmed.lowercased().hasPrefix(appName.lowercased()) {
            trimmed = String(trimmed.dropFirst(appName.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: " \t\n·:：-–—,，"))
        }
        // 状态栏辅助功能文本可能包含多行。名称另占一行，状态只保留一行。
        trimmed = trimmed.split(whereSeparator: { $0.isNewline })
            .map { $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let looksInternalID = trimmed.contains(".") && !trimmed.contains(" ") && !trimmed.contains("%") && !trimmed.contains("/")
        guard !trimmed.isEmpty, !looksInternalID, trimmed.lowercased() != appName.lowercased() else {
            return nil
        }
        if trimmed.count > 42 {
            return String(trimmed.prefix(41)) + "…"
        }
        return trimmed
    }

    var tooltipTitle: String {
        appName.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    var displayLabel: String {
        if let sub = statusSubtitle {
            return "\(appName) · \(sub)"
        }
        return appName
    }
}

/// 菜单栏收纳纯算法工具（无 UI/系统状态副作用，便于单元测试完整覆盖）
enum MenuBarOrganizerLogic {
    static func isAnchoredPanel(_ panel: CGRect, at icon: CGRect) -> Bool {
        !panel.isEmpty && !icon.isEmpty && panel.minY >= icon.minY - 5 &&
            panel.minY <= icon.maxY + 32 && panel.minX - 16 <= icon.midX && icon.midX <= panel.maxX + 16
    }

    static func canClick(frame: CGRect, previous: CGRect, track: CGRect) -> Bool {
        guard !frame.isEmpty, frame == previous, frame.width < 1500 else { return false }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return frame.minX >= track.minX && frame.maxX <= track.maxX &&
            track.contains(center) && center.y >= track.minY + 4
    }

    static func canRestorePointer(current: CGPoint, target: CGPoint, idle: TimeInterval) -> Bool {
        hypot(current.x - target.x, current.y - target.y) <= 1 && idle >= 0.04
    }

    // 用占位条的实际宽度算出临时展开的范围，不依赖屏幕相对主屏的位置。
    static func revealRange(items: [MenuBarAppItem], spacer: CGRect, dividerX: CGFloat, offsetX: CGFloat = 0) -> ClosedRange<CGFloat>? {
        guard !spacer.isEmpty, let first = items.filter({ $0.section == .capsule }).map({ $0.cgFrame.minX }).min()
        else { return nil }
        let left = first + offsetX + spacer.width - 12
        return left < dividerX ? left...dividerX : nil
    }

    struct MenuLifetime {
        private var misses = 0
        mutating func shouldClose(visible: Bool) -> Bool {
            misses = visible ? 0 : misses + 1
            return misses >= 2
        }
    }

    /// 始终保留在系统右侧、不纳入第三方收纳列表的系统核心进程标识
    static let excludedSystemBundleIDs: Set<String> = [
        "com.apple.controlcenter",
        "com.apple.Spotlight",
        "com.apple.TextInputMenuAgent",
        "com.apple.Siri",
        "com.apple.systemuiserver",
        "com.apple.notificationcenterui"
    ]

    /// 判断是否应排除在收纳列表之外（自身、系统固定右侧组件、零尺寸幽灵项、超宽占位条）
    static func shouldExclude(
        bundleID: String,
        size: CGSize,
        ownBundleID: String = AppConfig.appBundleID
    ) -> Bool {
        if bundleID == ownBundleID || bundleID == AppConfig.legacyAppBundleID {
            return true
        }
        if excludedSystemBundleIDs.contains(bundleID) {
            return true
        }
        if size.width < 4 || size.height < 4 {
            return true
        }
        // 宽于 400pt 的菜单栏项通常是其他工具创建的透明隐藏占位条
        if size.width >= 400 {
            return true
        }
        return false
    }

    // 系统记录的是从屏幕右边起算的位置。原先允许相差 90 点，足以插入多个图标。
    static func spacerPosition(nextTo toggle: Double, saved: Double) -> Double {
        let distance = saved - toggle
        return (1...27).contains(distance) ? saved : toggle + 24
    }

    // 收起时以宽占位条中线分组，不把箭头和占位条之间仍可见的图标算作收纳。
    // 占位条还在变宽时沿用目标宽度，防止动画或切屏期间短暂重复。
    static func sectionBoundary(toggleX: CGFloat, spacer: CGRect?, hiddenWidth: CGFloat) -> CGFloat {
        if hiddenWidth > 0 {
            if let spacer, spacer.width >= hiddenWidth - 8, spacer.maxX <= toggleX + 8 {
                return spacer.midX
            }
            return toggleX - hiddenWidth / 2
        }
        guard let spacer, !spacer.isEmpty, spacer.width < 40, spacer.maxX <= toggleX + 8 else { return toggleX }
        return spacer.midX
    }

    // 两个窗口可能分帧切换显示器。只在同一行、占位条已完全展开时检查间隙。
    static func spacerGap(toggle: CGRect, spacer: CGRect, hiddenWidth: CGFloat) -> CGFloat? {
        guard !toggle.isEmpty, !spacer.isEmpty, abs(toggle.midY - spacer.midY) <= 4,
              abs(spacer.width - hiddenWidth) <= 8 else { return nil }
        let gap = toggle.minX - spacer.maxX
        // AppKit 刚创建状态项时会把两个窗口暂放在屏幕右边界，甚至持续多帧。
        // 此时它们互相覆盖，不能当成两个图标之间的间隙。
        return gap >= -8 ? gap : nil
    }

    static func canExtendSpacer(toggle: CGRect, spacer: CGRect) -> Bool {
        !toggle.isEmpty && !spacer.isEmpty && abs(toggle.midY - spacer.midY) <= 4
            && spacer.maxX <= toggle.minX + 2
    }

    /// 根据主栏分界线 X 坐标（CG 坐标）判定某个图标位于主栏还是胶囊收纳区
    static func classifySection(itemMinX: CGFloat, dividerMinX: CGFloat, tolerance: CGFloat = 6.0) -> MenuBarAppItem.Section {
        return itemMinX < (dividerMinX - tolerance) ? .capsule : .mainBar
    }

    // 以当前屏幕顶部为原点，只允许在该屏的状态栏区域内拖动，排除刘海和屏幕边缘。
    static func menuBarTrack(screen: CGRect, rightInsetX: CGFloat?) -> CGRect {
        let left = max(screen.minX, rightInsetX ?? screen.minX)
        return CGRect(x: left + 2, y: screen.minY, width: max(0, screen.maxX - left - 4), height: 48)
    }

    static func stableMenuPoint(_ point: CGPoint, previous: CGPoint?, track: CGRect) -> Bool {
        guard let previous, track.contains(previous), track.contains(point),
              point.y >= track.minY + 6 else { return false }
        return abs(point.x - previous.x) <= 1 && abs(point.y - previous.y) <= 1
    }

    static func isOnMenuBar(_ rect: CGRect, screen: CGRect) -> Bool {
        !rect.isEmpty && rect.midX >= screen.minX && rect.midX < screen.maxX
            && rect.midY >= screen.minY && rect.midY < screen.minY + 48
    }

    // 使用 AppKit 屏幕坐标。真图标没有露出时，浮窗的右上角比隐藏的箭头可靠。
    static func menuOrigin(icon: CGPoint?, divider: CGRect, capsule: CGRect?,
                           visible: CGRect, rightInsetX: CGFloat?) -> CGPoint {
        let preferred = icon ?? capsule.map { CGPoint(x: $0.maxX - 44, y: $0.maxY) }
            ?? CGPoint(x: divider.minX - 6, y: divider.minY)
        let left = max(visible.minX, rightInsetX ?? visible.minX) + 6
        return CGPoint(x: min(visible.maxX - 6, max(left, preferred.x)),
                       y: min(visible.maxY - 2, max(visible.minY + 2, preferred.y - 2)))
    }

    // 以分隔按钮所在屏为准。自动隐藏时优先在操作所在屏唤出菜单栏。
    static func displayIndex(for divider: CGRect, screens: [CGRect], pointer: CGPoint?) -> Int? {
        if let active = screens.firstIndex(where: { isOnMenuBar(divider, screen: $0) }) { return active }
        if let pointer, let current = screens.firstIndex(where: { $0.contains(pointer) }) { return current }
        return screens.indices.first
    }

    // 系统切屏、自动收起时会短暂返回上一个位置。连续两次相同，才能作为拖动依据。
    struct DividerTracker {
        private var last: CGRect?

        mutating func observe(_ frame: CGRect, screen: CGRect) -> Bool {
            guard MenuBarOrganizerLogic.isOnMenuBar(frame, screen: screen) else {
                last = nil
                return false
            }
            defer { last = frame }
            return last == frame
        }
    }

    static func otherSectionsUnchanged(_ original: [MenuBarAppItem], _ current: [MenuBarAppItem], moving id: String) -> Bool {
        original.allSatisfy { old in
            old.id == id || current.contains { $0.id == old.id && $0.section == old.section }
        }
    }

    // 移动前后都核对进程和状态项。菜单栏重排时坐标相同不代表是同一个应用。
    static func sameItem(_ a: MenuBarAppItem, _ b: MenuBarAppItem) -> Bool {
        a.id == b.id && a.pid == b.pid && a.indexInApp == b.indexInApp
    }

    static func moveConfirmed(before: [MenuBarAppItem], current: [MenuBarAppItem], moving item: MenuBarAppItem,
                              to section: MenuBarAppItem.Section, neighbor: MenuBarAppItem?, after: Bool) -> Bool {
        guard !mixedPinnedRows(current),
              before.contains(where: { sameItem($0, item) && $0.section == item.section }),
              current.contains(where: { sameItem($0, item) }),
              otherSectionsUnchanged(before, current, moving: item.id),
              matchesPlacement(current, id: item.id, section: section, adjacentTo: neighbor?.id, after: after)
        else { return false }
        if let neighbor, !current.contains(where: { sameItem($0, neighbor) }) { return false }
        // 忽略新启动的程序，但原有常驻图标不能被挤乱。
        let pinned = before.filter { $0.section == .mainBar && $0.id != item.id }
        let ids = Set(pinned.map(\.id))
        return pinned.sorted { $0.cgFrame.minX < $1.cgFrame.minX }.map(\.id)
            == current.filter { ids.contains($0.id) }.sorted { $0.cgFrame.minX < $1.cgFrame.minX }.map(\.id)
    }

    static func uniqueDragSource(_ item: MenuBarAppItem, at point: CGPoint, items: [MenuBarAppItem]) -> Bool {
        let hits = items.filter { $0.cgFrame.contains(point) }
        guard hits.count == 1, let hit = hits.first, sameItem(hit, item), hit.section == item.section else { return false }
        return abs(hit.cgFrame.midX - point.x) <= 1 && abs(hit.cgFrame.midY - point.y) <= 1
    }

    // 切换显示器时，各应用的辅助功能坐标不会同时更新。不能把两行图标按横坐标混排。
    static func mixedPinnedRows(_ items: [MenuBarAppItem]) -> Bool {
        let centers = items.filter { $0.section == .mainBar }.map { $0.cgFrame.midY }
        guard let low = centers.min(), let high = centers.max() else { return false }
        return high - low > 12
    }

    static func pinnedOrderChanged(_ previous: [MenuBarAppItem], _ current: [MenuBarAppItem]) -> Bool {
        func pinned(_ items: [MenuBarAppItem]) -> [String] {
            items.filter { $0.section == .mainBar }.sorted { $0.cgFrame.minX < $1.cgFrame.minX }.map(\.id)
        }
        let before = pinned(previous), after = pinned(current)
        let shared = Set(before).intersection(after)
        return before.filter(shared.contains) != after.filter(shared.contains)
    }

    // 带进程身份比较，退出或重启的应用不需要保留。只用于后台刷新，不拦截已验证的主动换组。
    struct ScanLoss: Equatable {
        var missing = Set<String>()
        var reclassified = Set<String>()
        var unreadable = Set<String>()
        var readFailed: Bool { !unreadable.isEmpty }
        var requiresConfirmation: Bool { readFailed || !reclassified.isEmpty || missing.count >= 2 }

        func canPublish(after last: ScanLoss?) -> Bool {
            !requiresConfirmation || (!readFailed && self == last)
        }

        // 单个应用持续超时时，只保留它自己的旧图标。其他应用仍可正常加入或退出。
        func retainedIcons(previous: [MenuBarAppItem], scanned: [MenuBarAppItem]) -> [MenuBarAppItem] {
            previous.filter { old in
                unreadable.contains(old.id) && !scanned.contains { $0.pid == old.pid || $0.id == old.id }
            }
        }
    }

    static func scanLoss(previous: [MenuBarAppItem], scanned: [MenuBarAppItem],
                         runningPIDs: Set<pid_t>, unreadablePIDs: Set<pid_t>) -> ScanLoss {
        var loss = ScanLoss()
        for old in previous where runningPIDs.contains(old.pid) {
            if let live = scanned.first(where: { sameItem(old, $0) }) {
                if old.section == .capsule && live.section == .mainBar { loss.reclassified.insert(old.id) }
            } else {
                loss.missing.insert(old.id)
                if unreadablePIDs.contains(old.pid) { loss.unreadable.insert(old.id) }
            }
        }
        return loss
    }

    // 临时展开时辅助功能会把收纳项全部报在主栏。收起后再读，不能直接用这一帧。
    static func needsLayoutRecheck(previous: [MenuBarAppItem], scanned: [MenuBarAppItem],
                                   collapsed: Bool, spacerWidth: CGFloat, hiddenWidth: CGFloat) -> Bool {
        guard collapsed else { return false }
        if spacerWidth < hiddenWidth - 8 || pinnedOrderChanged(previous, scanned) { return true }
        guard !scanned.contains(where: { $0.section == .capsule }) else { return false }
        return previous.contains { old in
            old.section == .capsule && scanned.contains { sameItem(old, $0) }
        }
    }

    static func matchesPlacement(_ items: [MenuBarAppItem], id: String,
                                 section: MenuBarAppItem.Section, adjacentTo neighbor: String?, after: Bool) -> Bool {
        guard let item = items.first(where: { $0.id == id }), item.section == section else { return false }
        guard section == .mainBar, let neighbor else { return true }
        let sorted = items.filter { $0.section == section }.sorted { $0.cgFrame.minX < $1.cgFrame.minX }
        guard let index = sorted.firstIndex(where: { $0.id == id }),
              let other = sorted.firstIndex(where: { $0.id == neighbor }) else { return false }
        return index == other + (after ? 1 : -1)
    }

    // 箭头靠近刘海时，缩短向左拖动的距离。没有可用落点时保留原位置。
    static func tuckTargetX(dividerMinX: CGFloat, visibleMinX: CGFloat, sourceWidth: CGFloat = 0) -> CGFloat? {
        // 主栏腾出一个位置时，分隔按钮还会向右移动一个图标宽度。窄屏尽量贴近占位条，
        // 避免图标跨过多项落在刘海下面，下一次无法直接拖回。
        let room = dividerMinX - visibleMinX
        let inset: CGFloat = sourceWidth > 0 && room < 3 * sourceWidth + 32 ? 8 : 28
        let target = max(dividerMinX - inset, visibleMinX + 3)
        return target <= dividerMinX - 3 ? target : nil
    }

    /// 按用户自定义顺序与彻底隐藏规则整理最终要在第二排胶囊中显示的项
    static func visibleCapsuleItems(
        from allItems: [MenuBarAppItem],
        config: MenuBarOrganizerConfig
    ) -> [MenuBarAppItem] {
        let capsuleOnly = allItems.filter { item in
            item.section == .capsule && !config.isAlwaysHidden(itemKey: item.id, bundleID: item.bundleID)
        }
        return sortCapsuleItems(capsuleOnly, customOrderKeys: config.customOrderKeys)
    }

    /// 整理设置页中所有被收纳到胶囊区的项（包含已勾“彻底隐藏”的项，便于用户随时恢复）
    static func allCapsuleItemsForSettings(
        from allItems: [MenuBarAppItem],
        customOrderKeys: [String]
    ) -> [MenuBarAppItem] {
        let capsuleOnly = allItems.filter { $0.section == .capsule }
        return sortCapsuleItems(capsuleOnly, customOrderKeys: customOrderKeys)
    }

    static func mainItemsForSettings(from items: [MenuBarAppItem], order: [String]?) -> [MenuBarAppItem] {
        let pinned = items.filter { $0.section == .mainBar }
        guard let order, !order.isEmpty else {
            return pinned.sorted { $0.cgFrame.minX < $1.cgFrame.minX }
        }
        return orderedItems(pinned, customOrderKeys: order)
    }

    /// 返回当前真实顶部菜单栏最右侧的一枚常驻图标，用于将新移到顶部的图标稳稳放到常驻区最右末尾
    static func rightmostPinnedItem(in items: [MenuBarAppItem], excluding movingID: String? = nil) -> MenuBarAppItem? {
        items
            .filter { $0.section == .mainBar && $0.id != movingID && !$0.cgFrame.isEmpty }
            .max(by: { $0.cgFrame.minX < $1.cgFrame.minX })
    }

    /// 计算顶栏触发图标及其紧邻左侧空白菜单栏的安全唤醒热区（避开刘海黑槽与左侧前台应用主菜单，告别瞄准 20pt 小针眼）
    static func safeBlankHotZone(
        toggleFrame: NSRect,
        screenFrame: NSRect,
        auxiliaryTopRight: NSRect?,
        maxReachLeft: CGFloat = 130
    ) -> NSRect {
        guard !toggleFrame.isEmpty, !screenFrame.isEmpty else { return toggleFrame }
        let hardLeftBound: CGFloat
        if let auxRight = auxiliaryTopRight, auxRight.width > 80 {
            hardLeftBound = auxRight.minX + 6
        } else {
            hardLeftBound = screenFrame.minX + min(440, round(screenFrame.width * 0.34))
        }
        let leftX = min(toggleFrame.minX, max(toggleFrame.minX - maxReachLeft, hardLeftBound))
        return NSRect(
            x: leftX,
            y: toggleFrame.minY,
            width: max(toggleFrame.width, toggleFrame.maxX - leftX),
            height: toggleFrame.height
        )
    }

    static func sortCapsuleItems(_ items: [MenuBarAppItem], customOrderKeys: [String]) -> [MenuBarAppItem] {
        orderedItems(items, customOrderKeys: customOrderKeys)
    }

    private static func orderedItems(_ items: [MenuBarAppItem], customOrderKeys: [String]) -> [MenuBarAppItem] {
        var rankMap: [String: Int] = [:]
        for (idx, key) in customOrderKeys.enumerated() where rankMap[key] == nil {
            rankMap[key] = idx
        }
        let fallbackBase = customOrderKeys.count + 1
        return items.sorted { lhs, rhs in
            let lr = rankMap[lhs.id] ?? fallbackBase
            let rr = rankMap[rhs.id] ?? fallbackBase
            if lr != rr { return lr < rr }
            // 没排过序的图标放在已保存项之后，不能拿正在滑动的系统窗口坐标排序。
            let nameOrder = lhs.appName.localizedStandardCompare(rhs.appName)
            return nameOrder == .orderedSame ? lhs.id < rhs.id : nameOrder == .orderedAscending
        }
    }

    // 拖入另一组后，系统重扫可能把新图标临时放在任意位置。先取出它再找落点。
    static func dropIndex(_ ids: [String], moving id: String, anchor: String?, after: Bool) -> Int? {
        guard ids.contains(id) else { return nil }
        let others = ids.filter { $0 != id }
        guard let anchor else { return others.count }
        guard let index = others.firstIndex(of: anchor) else { return nil }
        return index + (after ? 1 : 0)
    }

    // 只替换本次显示的槽位，暂时退出和已隐藏的应用保留原有位置。
    static func reordered(_ ids: [String], moving id: String, to target: Int, stored: [String]) -> [String] {
        guard let source = ids.firstIndex(of: id), ids.indices.contains(target) else { return stored }
        var live = ids
        live.insert(live.remove(at: source), at: target)
        var queue = live.makeIterator()
        let visible = Set(ids)
        var seen = Set<String>()
        var order = stored.filter { seen.insert($0).inserted }.compactMap { visible.contains($0) ? queue.next() : $0 }
        order.append(contentsOf: queue)
        return order
    }

    // 只移除本次点击的旧位置。隐藏、离线项保留位置，新发现的项排在本次点击之前。
    static func appendingToEnd(existingVisibleIDs: [String], moving id: String, stored: [String]) -> [String] {
        var seen: Set<String> = [id]
        let visible = existingVisibleIDs.filter { seen.insert($0).inserted }
        let visibleSet = Set(visible)
        var queue = visible.makeIterator()
        seen = [id]
        var order = stored.filter { seen.insert($0).inserted }.compactMap {
            visibleSet.contains($0) ? queue.next() : $0
        }
        order.append(contentsOf: queue)
        order.append(id)
        return order
    }

    /// 在胶囊自定义顺序中移动某一项（offset = -1 前移，+1 后移）
    static func moveItem(id: String, offset: Int, currentItems: [MenuBarAppItem], customOrderKeys: inout [String]) -> Bool {
        let ordered = sortCapsuleItems(currentItems, customOrderKeys: customOrderKeys).map(\.id)
        guard let idx = ordered.firstIndex(of: id) else { return false }
        let target = idx + offset
        guard target >= 0 && target < ordered.count && target != idx else { return false }
        customOrderKeys = reordered(ordered, moving: id, to: target, stored: customOrderKeys)
        return true
    }

    // 菜单栏自动隐藏后，箭头可能位于屏幕上沿的外侧，恰好落在上方显示器底部。
    static func toggleScreenIndex(anchor: CGRect, screens: [CGRect]) -> Int? {
        guard !anchor.isEmpty else { return nil }
        return screens.indices.filter { i in
            let screen = screens[i]
            return anchor.midX >= screen.minX && anchor.midX < screen.maxX &&
                abs(screen.maxY - anchor.midY) <= max(48, anchor.height)
        }.min { abs(screens[$0].maxY - anchor.midY) < abs(screens[$1].maxY - anchor.midY) }
    }

    // 系统按逻辑点安排菜单栏，超宽屏在原始缩放下可能超过 5000 点。
    static func foldedWidth(screens: [CGRect]) -> CGFloat {
        max(5000, ceil(screens.map(\.width).max() ?? 0) + 64)
    }

    static func computeCapsuleFrame(
        capsuleSize: NSSize,
        anchorRectInCocoa: NSRect,
        screenFrame: NSRect,
        screenVisibleFrame: NSRect,
        safeTopInset: CGFloat,
        horizontalMargin: CGFloat = 10,
        verticalGap: CGFloat = 6
    ) -> NSRect {
        let menuBarBottomY: CGFloat
        if safeTopInset > 0 {
            menuBarBottomY = min(screenFrame.maxY - safeTopInset, screenVisibleFrame.maxY)
        } else if toggleScreenIndex(anchor: anchorRectInCocoa, screens: [screenFrame]) != nil {
            menuBarBottomY = min(anchorRectInCocoa.minY, screenVisibleFrame.maxY)
        } else {
            menuBarBottomY = screenVisibleFrame.maxY
        }

        // 胶囊顶部紧贴菜单栏下方 verticalGap 处
        // 给下方的应用名留出 24 点和间距。图标过多时由浮窗内部滚动。
        let minAllowedY = screenVisibleFrame.minY + 36
        let height = min(ceil(capsuleSize.height), max(1, floor(menuBarBottomY - verticalGap - minAllowedY)))
        let width = min(ceil(capsuleSize.width), max(1, floor(screenVisibleFrame.width - 2 * horizontalMargin)))
        var originY = menuBarBottomY - verticalGap - height
        if originY < minAllowedY {
            originY = minAllowedY
        }

        // 水平方向优先让胶囊右侧略微对齐触发按钮右侧，更贴近人眼注视点
        let preferredX = anchorRectInCocoa.maxX - width + 18
        let minAllowedX = screenVisibleFrame.minX + horizontalMargin
        let maxAllowedX = screenVisibleFrame.maxX - horizontalMargin - width
        let originX: CGFloat
        if maxAllowedX < minAllowedX {
            originX = screenVisibleFrame.midX - width / 2
        } else {
            originX = min(max(preferredX, minAllowedX), maxAllowedX)
        }

        return NSRect(x: round(originX), y: round(originY), width: width, height: height)
    }

    /// 识别是否存在其他菜单栏隐藏工具的超宽透明占位条（纯行为判断，不硬编码竞品商标）
    static func detectConflictingSpacerWidth(
        windows: [(bundleOrOwner: String, layer: Int, width: CGFloat)],
        ownProcessName: String = AppConfig.appName
    ) -> Bool {
        for w in windows {
            guard w.layer == 25, w.width >= 1500 else { continue }
            if w.bundleOrOwner == ownProcessName || w.bundleOrOwner == AppConfig.legacyAppName {
                continue
            }
            return true
        }
        return false
    }
}
