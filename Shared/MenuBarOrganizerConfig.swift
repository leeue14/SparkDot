import Cocoa
import Foundation

/// 记录按下时的图标和按键。扫描重排、拖动或移出图标后松手都不应触发菜单。
struct CapsuleClick {
    let itemID: String
    let rightButton: Bool
    let controlDown: Bool

    func resolve(itemID: String, rightButton: Bool, inside: Bool, dragged: Bool) -> Bool? {
        guard inside, !dragged, self.itemID == itemID, self.rightButton == rightButton else { return nil }
        return rightButton || controlDown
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

    // 给两侧留白和齿轮预留空间。单排也要在超出屏幕时换行。
    func columns(count: Int, availableWidth: CGFloat) -> Int {
        let fit = max(1, Int((availableWidth - 80) / 40))
        let limit = self == .automatic ? min(16, fit) : fit
        if self == .automatic { return max(1, min(limit, count)) }
        let rows = max(self == .double && count > 1 ? 2 : 1, (count + limit - 1) / limit)
        return max(1, (count + rows - 1) / rows)
    }
}

/// 菜单栏刘海屏第二排毛玻璃胶囊收纳配置（持久化在 UserPreferences 中，向后兼容旧版）
struct MenuBarOrganizerConfig: Codable, Equatable {
    /// 总开关：默认关闭，老用户升级不打扰；打开后顶部出现极简 ‹ 触发位与隐藏隔离条
    var enabled: Bool
    /// 是否支持鼠标悬停在 ‹ 触发位上自动展开第二排胶囊
    var hoverToExpand: Bool
    var rowMode: MenuBarRowMode
    /// 鼠标移开后的自动收起延迟（秒），0 表示仅手动收起
    var autoHideDelaySeconds: Double
    /// 胶囊内用户手动调整过的排序（存储 itemKey）
    var customOrderKeys: [String]
    /// 彻底隐藏的菜单栏项（连第二排胶囊里也不显示，存储 itemKey 或 bundleID）
    var alwaysHiddenKeys: [String]

    init(
        enabled: Bool = false,
        hoverToExpand: Bool = false,
        rowMode: MenuBarRowMode = .automatic,
        autoHideDelaySeconds: Double = MenuBarAutoHideDelay.normal.rawValue,
        customOrderKeys: [String] = [],
        alwaysHiddenKeys: [String] = []
    ) {
        self.enabled = enabled
        self.rowMode = rowMode
        self.hoverToExpand = hoverToExpand
        self.autoHideDelaySeconds = autoHideDelaySeconds
        self.customOrderKeys = customOrderKeys
        self.alwaysHiddenKeys = alwaysHiddenKeys
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        hoverToExpand = try c.decodeIfPresent(Bool.self, forKey: .hoverToExpand) ?? false
        rowMode = (try? c.decode(MenuBarRowMode.self, forKey: .rowMode)) ?? .automatic
        autoHideDelaySeconds = try c.decodeIfPresent(Double.self, forKey: .autoHideDelaySeconds) ?? MenuBarAutoHideDelay.normal.rawValue
        customOrderKeys = try c.decodeIfPresent([String].self, forKey: .customOrderKeys) ?? []
        alwaysHiddenKeys = try c.decodeIfPresent([String].self, forKey: .alwaysHiddenKeys) ?? []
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
        "com.bytedance.macos.lark", "com.tencent.wework", "com.tinyspeck.slackmacgap"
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

    var displayLabel: String {
        if let indicator { return "\(appName) · \(indicator.label)" }
        let trimmed = detailTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        // 过滤掉类似 apple.passwords、com.xxx.yyy 的内部标识符，只保留人类可读副标题
        let looksInternalID = trimmed.contains(".") && !trimmed.contains(" ")
        if !trimmed.isEmpty,
           !looksInternalID,
           trimmed.lowercased() != appName.lowercased(),
           trimmed.count <= 16 {
            return "\(appName) · \(trimmed)"
        }
        return appName
    }
}

/// 菜单栏收纳纯算法工具（无 UI/系统状态副作用，便于单元测试完整覆盖）
enum MenuBarOrganizerLogic {
    static func canReveal(live: CGRect, spacerWidth: CGFloat, track: CGRect) -> Bool {
        guard !live.isEmpty, spacerWidth > 0 else { return false }
        // 收起占位条时系统还会重新分配图标间距，边缘图标要等真实落点再决定是否点击。
        return track.intersects(live.offsetBy(dx: spacerWidth, dy: 0))
    }

    static func canClick(frame: CGRect, previous: CGRect, track: CGRect) -> Bool {
        guard !frame.isEmpty, frame == previous, frame.width < 1500 else { return false }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return track.contains(center) && center.y >= track.minY + 4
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

    static func sortCapsuleItems(_ items: [MenuBarAppItem], customOrderKeys: [String]) -> [MenuBarAppItem] {
        guard !customOrderKeys.isEmpty else {
            return items.sorted {
                if abs($0.cgFrame.minX - $1.cgFrame.minX) > 1 {
                    return $0.cgFrame.minX > $1.cgFrame.minX
                }
                return $0.appName.localizedStandardCompare($1.appName) == .orderedAscending
            }
        }
        var rankMap: [String: Int] = [:]
        for (idx, key) in customOrderKeys.enumerated() where rankMap[key] == nil {
            rankMap[key] = idx
        }
        let fallbackBase = customOrderKeys.count + 1
        return items.sorted { lhs, rhs in
            let lr = rankMap[lhs.id] ?? fallbackBase
            let rr = rankMap[rhs.id] ?? fallbackBase
            if lr != rr { return lr < rr }
            if abs(lhs.cgFrame.minX - rhs.cgFrame.minX) > 1 {
                return lhs.cgFrame.minX > rhs.cgFrame.minX
            }
            return lhs.appName.localizedStandardCompare(rhs.appName) == .orderedAscending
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

    /// 在胶囊自定义顺序中移动某一项（offset = -1 前移，+1 后移）
    static func moveItem(id: String, offset: Int, currentItems: [MenuBarAppItem], customOrderKeys: inout [String]) -> Bool {
        var ordered = sortCapsuleItems(currentItems, customOrderKeys: customOrderKeys).map(\.id)
        guard let idx = ordered.firstIndex(of: id) else { return false }
        let target = idx + offset
        guard target >= 0 && target < ordered.count && target != idx else { return false }
        let moved = ordered.remove(at: idx)
        ordered.insert(moved, at: target)
        customOrderKeys = ordered
        return true
    }

    /// 计算第二排毛玻璃胶囊在 Cocoa 屏幕坐标系（原点左下角）下的安全展示矩形：
    /// - 紧贴触发按钮下方，自动避开刘海/顶部安全区
    /// - 左右严格钳位在屏幕可见安全区内，不溢出双屏边界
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
        } else if anchorRectInCocoa.height > 0 && anchorRectInCocoa.minY > screenFrame.minY {
            menuBarBottomY = min(anchorRectInCocoa.minY, screenVisibleFrame.maxY)
        } else {
            menuBarBottomY = screenVisibleFrame.maxY
        }

        // 胶囊顶部紧贴菜单栏下方 verticalGap 处
        var originY = menuBarBottomY - verticalGap - capsuleSize.height
        let minAllowedY = screenVisibleFrame.minY + 12
        if originY < minAllowedY {
            originY = minAllowedY
        }

        // 水平方向优先让胶囊右侧略微对齐触发按钮右侧，更贴近人眼注视点
        let preferredX = anchorRectInCocoa.maxX - capsuleSize.width + 18
        let minAllowedX = screenVisibleFrame.minX + horizontalMargin
        let maxAllowedX = screenVisibleFrame.maxX - horizontalMargin - capsuleSize.width
        let originX: CGFloat
        if maxAllowedX < minAllowedX {
            originX = screenFrame.midX - capsuleSize.width / 2
        } else {
            originX = min(max(preferredX, minAllowedX), maxAllowedX)
        }

        return NSRect(x: round(originX), y: round(originY), width: ceil(capsuleSize.width), height: ceil(capsuleSize.height))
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
