import Cocoa
import SwiftUI
import ApplicationServices

// 18pt 原生菜单栏画布，采用 1.45pt 纤细圆头笔画匹配 macOS 系统状态栏图标质感。
enum OrganizerGlyph {
    static let expand = icon(style: .chevron, expanded: false)
    static let collapse = icon(style: .chevron, expanded: true)
    static let sidebar = makeSidebarIcon()

    static func icon(style: MenuBarToggleIconStyle, expanded: Bool) -> NSImage {
        switch style {
        case .chevron:
            let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
                NSColor.black.setStroke()
                let path = NSBezierPath()
                path.lineWidth = 1.5
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                if expanded {
                    // 展开时轻盈向下 ⌄
                    path.move(to: NSPoint(x: 4.8, y: 7.0))
                    path.line(to: NSPoint(x: 9.0, y: 11.2))
                    path.line(to: NSPoint(x: 13.2, y: 7.0))
                } else {
                    // 收起时纤细向左 ‹
                    path.move(to: NSPoint(x: 10.8, y: 4.8))
                    path.line(to: NSPoint(x: 6.6, y: 9.0))
                    path.line(to: NSPoint(x: 10.8, y: 13.2))
                }
                path.stroke()
                return true
            }
            image.isTemplate = true
            return image

        case .dot:
            let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
                NSColor.black.set()
                if expanded {
                    let ring = NSBezierPath(ovalIn: NSRect(x: 5.7, y: 5.7, width: 6.6, height: 6.6))
                    ring.lineWidth = 1.35
                    ring.stroke()
                } else {
                    NSBezierPath(ovalIn: NSRect(x: 6.7, y: 6.7, width: 4.6, height: 4.6)).fill()
                }
                return true
            }
            image.isTemplate = true
            return image

        case .invisible:
            let image = NSImage(size: NSSize(width: 16, height: 18), flipped: true) { _ in true }
            image.isTemplate = true
            return image
        }
    }

    private static func makeSidebarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let capsule = NSBezierPath(roundedRect: NSRect(x: 2.2, y: 4.5, width: 13.6, height: 9.0), xRadius: 3.2, yRadius: 3.2)
            capsule.lineWidth = 1.4
            capsule.stroke()
            for x: CGFloat in [6.0, 9.0, 12.0] {
                NSBezierPath(ovalIn: NSRect(x: x - 1.0, y: 8.0, width: 2.0, height: 2.0)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// 刘海屏第二排毛玻璃胶囊菜单栏收纳总控：
/// - 主栏放极简触发位 ‹ 与紧邻其左侧的可伸缩隐藏占位条（spacerItem）
/// - 有辅助功能权限：点击 / 悬停 ‹ 在菜单栏正下方展开第二排毛玻璃胶囊，点击图标左/右键触发原软件菜单
/// - 无辅助功能权限：自动降级为 100% 公开 API 的单排推拉折叠，不瘫痪、不报错
final class MenuBarOrganizerController: NSObject {
    static let shared = MenuBarOrganizerController()

    private static let toggleAutosaveName = "sparkdot.menubar.toggle"
    private static let spacerAutosaveName = "sparkdot.menubar.spacer"
    private var hiddenSpacerWidth: CGFloat = 5000
    private var displayGeneration = 0
    private var waitingForStableScan = false

    weak var mainStatusItem: NSStatusItem?
    private var toggleItem: NSStatusItem?
    private var spacerItem: NSStatusItem?
    private var toggleHoverView: StatusToggleTrackingView?
    private var spacerHotZoneView: SpacerBlankHotZoneView?

    private let capsulePanel = MenuBarCapsulePanelController()

    private var config: MenuBarOrganizerConfig = .default
    private var moveInProgress = false
    private var isHidingLeftItems: Bool = true
    // 从开始临时移出到收回完成，扫描和自动校准都不能把临时位置当成常驻位置。
    private var temporarySession: SingleMenuSession?
    private var isTemporarilyRevealed: Bool { temporarySession != nil }
    private var isPointerOverToggle: Bool = false
    private var isPointerOverSpacerHotZone: Bool = false
    private var isPointerOverTopTrigger: Bool { isPointerOverToggle || isPointerOverSpacerHotZone }

    private var hoverExpandWorkItem: DispatchWorkItem?
    private var autoHideWorkItem: DispatchWorkItem?
    private var tempRevealRestoreWorkItem: DispatchWorkItem?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var menuSession: SingleMenuSession?
    private var statusTimer: Timer?
    private var statusPollInFlight = false
    private var screenOrSessionSleeping = false
    private var statusElements: [String: AXUIElement] = [:]

    private var alignmentWork: DispatchWorkItem?
    private var lastSpacerRepair: TimeInterval = -.infinity
    private var workspaceObservers: [NSObjectProtocol] = []
    private var didShowFallbackTipThisSession: Bool = false
    private var scanGeneration: Int = 0
    private var openedByHover = false
    private var pendingScans: [([MenuBarAppItem], Bool) -> Void] = []
    private var hasEstablishedBaselineThisRun = false
    private var recentlyLaunchedPIDs: [pid_t: TimeInterval] = [:]
    var onOrderChanged: (([String]) -> Void)?
    var onEnabledChanged: ((Bool) -> Void)?
    var onConfigMutatedFromCapsule: (() -> Void)?

    /// 供设置页展示的最新完整扫描快照（包含主栏和胶囊区）
    private(set) var latestScannedItems: [MenuBarAppItem] = []
    private(set) var hasConflictingHider: Bool = false
    var onOpenSettingsRequested: (() -> Void)?
    var onScanUpdated: (([MenuBarAppItem], Bool) -> Void)?

    private override init() {
        super.init()
        capsulePanel.viewModel.onTriggerItem = { [weak self] item, rightClick in
            self?.handleCapsuleItemTriggered(item, rightClick: rightClick)
        }
        capsulePanel.viewModel.onPinToMainBar = { [weak self] item in
            self?.pinItemToMainBarFromCapsule(item)
        }
        capsulePanel.viewModel.onHideItem = { [weak self] item in
            self?.hideItemFromCapsule(item)
        }
        capsulePanel.viewModel.onReorder = { [weak self] id, target in
            guard let self else { return }
            let ids = self.capsulePanel.viewModel.items.map(\.id)
            let order = MenuBarOrganizerLogic.reordered(ids, moving: id, to: target, stored: self.config.customOrderKeys)
            guard order != self.config.customOrderKeys else { return }
            self.config.customOrderKeys = order
            var prefs = ExternalToolManager.loadPreferences()
            prefs.menuBarOrganizer = self.config
            ExternalToolManager.savePreferences(prefs)
            self.updateCapsuleItemsFromLatestScan()
            self.onOrderChanged?(order)
            self.onConfigMutatedFromCapsule?()
        }
        capsulePanel.viewModel.onOpenSettings = { [weak self] in
            self?.hideCapsule(animated: true)
            self?.onOpenSettingsRequested?()
        }
        capsulePanel.viewModel.onHoverChanged = { [weak self] inside in
            guard let self = self else { return }
            if inside {
                self.cancelAutoHideTimer()
            } else {
                self.scheduleAutoHideIfNeeded()
            }
        }
    }

    // MARK: - 生命周期与配置应用

    func applyCurrentPreferences() {
        let prefs = ExternalToolManager.loadPreferences()
        apply(config: prefs.effectiveMenuBarOrganizer)
    }

    func apply(config newConfig: MenuBarOrganizerConfig, showCapsulePreview: Bool = false) {
        var effectiveConfig = newConfig
        if effectiveConfig.enabled && !ProGate.isAvailable(.menuBarOrganizer) {
            effectiveConfig.enabled = false
        }
        let wasEnabled = config.enabled
        let iconStyleChanged = config.iconStyle != effectiveConfig.iconStyle
        if config.hoverToExpand != effectiveConfig.hoverToExpand { cancelHoverExpandTimer(); hideCapsule(animated: false) }
        config = effectiveConfig
        capsulePanel.rowMode = config.rowMode
        if wasEnabled != effectiveConfig.enabled { onEnabledChanged?(effectiveConfig.enabled) }

        if !effectiveConfig.enabled {
            teardownStatusItems()
            return
        }

        if !wasEnabled || toggleItem == nil || spacerItem == nil {
            calibratePreferredPositionsBeforeSetup(forceReset: false)
            setupStatusItems()
            settleNewSpacer(showPreview: showCapsulePreview)
        } else {
            if iconStyleChanged {
                toggleItem?.length = config.iconStyle == .invisible ? 16 : 20
                updateToggleIconAppearance()
            }
            updateCapsuleItemsFromLatestScan()
            if capsulePanel.isVisible, let (anchor, screen) = currentToggleAnchorAndScreen() {
                capsulePanel.updateLayoutIfVisible(anchorRectInCocoa: anchor, on: screen)
            }
        }
    }

    /// 一键复位顶部 ‹ 与隐藏占位条位置到主栏可见安全区（紧贴闪点主图标左侧、避开刘海）
    func resetDividerPosition(showCapsulePreview: Bool = true) {
        guard config.enabled else { return }
        teardownStatusItems()
        calibratePreferredPositionsBeforeSetup(forceReset: true)
        setupStatusItems()
        settleNewSpacer(showPreview: showCapsulePreview)
    }

    /// 一次操作只发送一次拖动。分组变化只通过重新扫描确认。
    func moveItem(
        _ item: MenuBarAppItem,
        to targetSection: MenuBarAppItem.Section,
        adjacentTo neighbor: MenuBarAppItem? = nil, after: Bool = false,
        completion: @escaping (MenuBarScanner.MoveResult) -> Void
    ) {
        guard AXIsProcessTrusted() else { completion(.notPermitted); return }
        guard config.enabled, let toggle = toggleItem, let spacer = spacerItem, !moveInProgress, !isTemporarilyRevealed,
              let pointer = CGEvent(source: nil)?.location else { completion(.failed); return }
        let before = latestScannedItems
        guard before.contains(where: { MenuBarOrganizerLogic.sameItem($0, item) && $0.section == item.section })
        else { completion(.layoutChanged); return }
        let display = displayGeneration
        let input = MenuBarInputStamp.current()
        moveInProgress = true
        scanGeneration &+= 1
        hideCapsule(animated: false)
        cancelAllTimers()
        endMenuSession()

        alignmentWork?.cancel()
        if !isHidingLeftItems { ensureSpacerOnLeftAndHide() }
        func finish(_ result: MenuBarScanner.MoveResult) {
            func confirmed(_ items: [MenuBarAppItem]) -> Bool {
                MenuBarOrganizerLogic.moveConfirmed(before: before, current: items, moving: item,
                    to: targetSection, neighbor: neighbor, after: after)
            }
            func done(_ outcome: MenuBarScanner.MoveResult, verified: MenuBarScanner.ScanResult? = nil) {
                self.moveInProgress = false
                guard self.config.enabled, self.toggleItem === toggle else { completion(.failed); return }
                self.scheduleAlignmentCheck()
                if let verified {
                    // 先让设置页用已确认的分组保存顺序，再让浮窗和刷新回调看到它。
                    self.latestScannedItems = verified.items
                    completion(.moved)
                    self.publishScan(verified, showCapsuleAfter: false)
                    return
                }
                self.refreshScanAsync(showCapsuleAfter: false, fullScan: false) { items, _ in
                    if result == .dragSent && !MenuBarOrganizerLogic.otherSectionsUnchanged(before, items, moving: item.id) {
                        completion(.layoutChanged)
                    } else {
                        completion(result == .dragSent && confirmed(items) ? .moved : outcome)
                    }
                }
            }
            func verify(_ remaining: Int) {
                guard self.config.enabled, self.toggleItem === toggle else { done(.failed); return }
                guard result == .dragSent else { done(result); return }
                guard self.isHidingLeftItems else {
                    if remaining == 0 { done(.failed) }
                    else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { verify(remaining - 1) } }
                    return
                }
                let generation = self.displayGeneration
                let boundary = MenuBarOrganizerLogic.sectionBoundary(toggleX: self.currentDividerCGMinX(),
                    spacer: self.spacerItem?.button?.window?.frame,
                    hiddenWidth: self.hiddenSpacerWidth)
                DispatchQueue.global(qos: .userInitiated).async {
                    let scan = MenuBarScanner.shared.scan(dividerCGMinX: boundary, ownSpacerActive: true, fullScan: false)
                    DispatchQueue.main.async {
                        if self.displayGeneration == generation, self.isHidingLeftItems,
                           self.spacerItem === spacer, !scan.hasConflictingHider, confirmed(scan.items) {
                            done(.moved, verified: scan)
                        }
                        else if remaining == 0 { done(.failed) }
                        else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { verify(remaining - 1) } }
                    }
                }
            }
            verify(10)
        }

        // 收到消息时，图标和箭头的位置会在两次读取之间变化。只重试尚未发出事件的定位。
        let deadline = ProcessInfo.processInfo.systemUptime + 0.32
        func prepare(_ remaining: Int) {
            guard self.config.enabled, self.toggleItem === toggle, self.spacerItem === spacer,
                  self.displayGeneration == display, !self.screenOrSessionSleeping else { finish(.layoutChanged); return }
            guard input == .current() else { finish(.interrupted); return }
            let screens = NSScreen.screens.map { MenuBarScanner.cocoaRectToCG($0.frame) }
            let divider = self.currentDividerCGFrame()
            guard self.isHidingLeftItems, !divider.isEmpty, let frame = spacer.button?.window?.frame,
                  frame.width >= self.hiddenSpacerWidth - 8 else {
                if remaining == 0 { finish(.layoutChanged); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { prepare(remaining - 1) }
                return
            }
            MenuBarScanner.shared.moveItemAcrossDivider(item, to: targetSection, adjacentTo: neighbor,
                after: after, divider: divider, spacer: MenuBarScanner.cocoaRectToCG(frame),
                screens: screens, pointer: pointer, active: {
                    self.moveInProgress && self.config.enabled && self.toggleItem === toggle &&
                        self.displayGeneration == display && input == .current() &&
                        self.spacerItem === spacer && self.isHidingLeftItems && !self.screenOrSessionSleeping &&
                        self.currentDividerCGFrame() == divider && spacer.button?.window?.frame == frame
                }, completion: { result in
                    if result == .layoutChanged, input != .current() {
                        finish(.interrupted)
                    } else if result == .layoutChanged, remaining > 0, ProcessInfo.processInfo.systemUptime < deadline {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { prepare(remaining - 1) }
                    } else {
                        finish(result)
                    }
                })
        }
        prepare(8)
    }

    func shutdown() {
        teardownStatusItems()
    }

    /// 供设置页点击「刷新列表」或打开设置页时异步扫描最新主栏 / 胶囊分组
    func refreshScanForSettings(completion: (([MenuBarAppItem], Bool) -> Void)? = nil) {
        guard config.enabled, toggleItem != nil else {
            // 即便功能尚未开启，也允许在设置页预览当前已有的第三方菜单栏应用
            let fallbackDividerX = (NSScreen.main?.frame.maxX ?? 1440) - 200
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let res = MenuBarScanner.shared.scan(dividerCGMinX: fallbackDividerX, ownSpacerActive: false)
                DispatchQueue.main.async {
                    self?.latestScannedItems = res.items
                    self?.hasConflictingHider = res.hasConflictingHider
                    completion?(res.items, res.hasConflictingHider)
                }
            }
            return
        }
        refreshScanAsync(showCapsuleAfter: false, fullScan: true, completion: completion)
    }

    // MARK: - 主栏 NSStatusItem 创建与销毁

    /// 在创建顶部状态项之前，自动校准 ‹ 和隐藏占位条的 Preferred Position，避免被 macOS 默认塞进刘海后面或推空气
    private func calibratePreferredPositionsBeforeSetup(forceReset: Bool) {
        let defaults = UserDefaults.standard
        let toggleKey = "NSStatusItem Preferred Position \(Self.toggleAutosaveName)"
        let spacerKey = "NSStatusItem Preferred Position \(Self.spacerAutosaveName)"
        let mainSparkKey = "NSStatusItem Preferred Position Item-0"

        // 优先取所有屏幕中有刘海屏幕的最小安全右宽，防止外接大屏为主屏时把箭头放太左，切回内建刘海屏后掉进刘海
        let notchRightWidths = NSScreen.screens.compactMap { $0.auxiliaryTopRightArea?.width }.filter { $0 > 120 }
        let primaryScreen = NSScreen.screens.first ?? NSScreen.main
        let notchSafeRightWidth: CGFloat
        if let minNotchRight = notchRightWidths.min() {
            notchSafeRightWidth = minNotchRight
        } else {
            notchSafeRightWidth = min((primaryScreen?.frame.width ?? 1440) * 0.45, 720)
        }

        // 保存的位置是从屏幕右边算起的；尊重用户主动拖到屏幕偏右或闪点主图标右侧的自定义位置
        let maxVisibleTogglePos = max(260, Double(notchSafeRightWidth - 6))
        let existingToggle = defaults.double(forKey: toggleKey)
        let existingSpacer = defaults.double(forKey: spacerKey)
        let mainPos = defaults.double(forKey: mainSparkKey)
        let validPosition = (40...maxVisibleTogglePos).contains(existingToggle)

        let idealToggle: Double
        if !forceReset && validPosition {
            idealToggle = existingToggle
        } else if mainPos >= 120 {
            idealToggle = min(mainPos + 26, maxVisibleTogglePos)
        } else {
            idealToggle = min(480, maxVisibleTogglePos)
        }
        let position = MenuBarOrganizerLogic.spacerPosition(
            nextTo: idealToggle, saved: forceReset || !validPosition ? 0 : existingSpacer)
        guard existingToggle != idealToggle || existingSpacer != position else { return }
        defaults.set(idealToggle, forKey: toggleKey)
        defaults.set(position, forKey: spacerKey)
        defaults.synchronize()
    }

    private func currentDividerCGFrame() -> CGRect {
        if let frame = toggleItem?.button?.window?.frame, frame.width > 0 {
            return MenuBarScanner.cocoaRectToCG(frame)
        }
        return .zero
    }

    private func setupStatusItems() {
        teardownStatusItems()

        // 先创建右侧触发位 ‹，再创建左侧隐藏占位条 spacerItem（macOS 新建项默认排在已有项左侧）
        let toggleLen: CGFloat = config.iconStyle == .invisible ? 16 : 20
        let toggle = NSStatusBar.system.statusItem(withLength: toggleLen)
        toggle.autosaveName = Self.toggleAutosaveName
        if let btn = toggle.button {
            btn.image = makeChevronIcon(expanded: false)
            btn.imagePosition = .imageOnly
            btn.setAccessibilityLabel(L("菜单栏收纳", "Menu Bar Organizer"))
            btn.target = self
            btn.action = #selector(toggleStatusItemClicked(_:))
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])

            let hoverView = StatusToggleTrackingView(frame: btn.bounds)
            hoverView.autoresizingMask = [.width, .height]
            hoverView.onHoverChanged = { [weak self] inside in
                self?.handleToggleHoverChanged(inside)
            }
            btn.addSubview(hoverView)
            self.toggleHoverView = hoverView
        }
        self.toggleItem = toggle

        installSpacer()
        installWorkspaceObservers()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.pollStatusItems() }
        timer.tolerance = 0.35
        RunLoop.main.add(timer, forMode: .default)
        RunLoop.main.add(timer, forMode: .eventTracking)
        statusTimer = timer
    }

    private func installSpacer() {
        // 使用 1pt 微占位而非 0，确保 AppKit 立刻分配真实窗口坐标，避免 settleNewSpacer 空转 1 秒及防误拖失效
        let spacer = NSStatusBar.system.statusItem(withLength: 1)
        spacer.autosaveName = Self.spacerAutosaveName
        if let sbtn = spacer.button {
            sbtn.title = ""
            sbtn.image = nil
            sbtn.isEnabled = true
            (sbtn.cell as? NSButtonCell)?.highlightsBy = []

            let reach: CGFloat = 140
            let hotView = SpacerBlankHotZoneView(
                frame: NSRect(x: max(0, sbtn.bounds.width - reach), y: 0, width: min(reach, max(1, sbtn.bounds.width)), height: sbtn.bounds.height)
            )
            hotView.autoresizingMask = [.minXMargin, .height]
            hotView.isPointEligible = { [weak self] screenPoint in
                self?.isPointInSafeBlankHotZone(screenPoint) == true
            }
            hotView.onHoverChanged = { [weak self] inside in
                self?.handleSpacerHotZoneHoverChanged(inside)
            }
            hotView.onClick = { [weak self] rightClick in
                guard let self, !self.moveInProgress else { return }
                if rightClick {
                    self.showToggleContextMenu()
                } else {
                    self.togglePrimaryAction()
                }
            }
            sbtn.addSubview(hotView)
            self.spacerHotZoneView = hotView
        }
        self.spacerItem = spacer
    }

    private func teardownStatusItems() {
        displayGeneration &+= 1
        waitingForStableScan = false
        statusTimer?.invalidate()
        statusTimer = nil
        statusElements.removeAll()
        scanGeneration &+= 1
        finishPendingScans()
        cancelAllTimers()
        alignmentWork?.cancel()
        alignmentWork = nil
        lastSpacerRepair = -.infinity
        removeEventMonitors()
        removeWorkspaceObservers()
        capsulePanel.hide(animated: false)

        // removeStatusItem 会清掉系统保存的位置。关掉收纳再开启时仍用原来的分界线。
        let defaults = UserDefaults.standard
        let saved = [Self.toggleAutosaveName, Self.spacerAutosaveName].compactMap { name -> (String, Double)? in
            let key = "NSStatusItem Preferred Position \(name)"
            let position = defaults.double(forKey: key)
            return position > 0 ? (key, position) : nil
        }
        if let spacer = spacerItem {
            spacer.length = 0
            NSStatusBar.system.removeStatusItem(spacer)
            spacerItem = nil
        }
        if let toggle = toggleItem {
            NSStatusBar.system.removeStatusItem(toggle)
            toggleItem = nil
        }
        for (key, position) in saved { defaults.set(position, forKey: key) }
        toggleHoverView = nil
        spacerHotZoneView = nil
        isPointerOverToggle = false
        isPointerOverSpacerHotZone = false
        isHidingLeftItems = false
        temporarySession = nil
    }

    private func makeChevronIcon(expanded: Bool) -> NSImage {
        let icon = OrganizerGlyph.icon(style: config.iconStyle, expanded: expanded)
        icon.accessibilityDescription = L(expanded ? "收起菜单栏图标" : "展开菜单栏图标",
                                          expanded ? "Collapse menu bar icons" : "Show menu bar icons")
        return icon
    }

    private func updateToggleIconAppearance() {
        let expanded = capsulePanel.isVisible || !isHidingLeftItems
        toggleItem?.button?.image = makeChevronIcon(expanded: expanded)
        let unread = !expanded && menuSession == nil && capsulePanel.viewModel.items.contains { $0.indicator?.isUnread == true }
        toggleHoverView?.showUnread(unread)
        toggleItem?.button?.setAccessibilityValue(unread ? L("有未读消息", "Unread messages") : "")
    }

    // MARK: - 防误拖保护与隐藏/展开占位条

    /// 确保占位条位于 ‹ 左侧后再拉宽隐藏，防止用户误把 ‹ 拖到占位条左边导致把自己藏没
    private func ensureSpacerOnLeftAndHide() {
        if isTemporarilyRevealed { endMenuSession() }
        guard let toggle = toggleItem, let spacer = spacerItem else { return }

        // 先检查两个状态项的水平相对位置（均在屏内时才有意义）
        if let tFrame = toggle.button?.window?.frame,
           let sFrame = spacer.button?.window?.frame,
           tFrame.width > 0, sFrame.width > 0,
           sFrame.minX > tFrame.maxX - 2 {
            // spacer 意外跑到了 toggle 右边：绝不拉宽；若未触发冷却则重建到 toggle 左侧自愈，冷却期内保留 1pt 不丢弃实例
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastSpacerRepair >= 2 {
                lastSpacerRepair = now
                NSStatusBar.system.removeStatusItem(spacer)
                spacerItem = nil
                isHidingLeftItems = false
                updateToggleIconAppearance()
                resetSpacerPreferredPositionLeftOfToggle()
                installSpacer()
                settleNewSpacer(showPreview: false, repairing: true)
            } else {
                spacer.length = 1
                isHidingLeftItems = false
                updateToggleIconAppearance()
            }
            return
        }

        hiddenSpacerWidth = MenuBarOrganizerLogic.foldedWidth(screens: NSScreen.screens.map(\.frame))
        spacer.length = hiddenSpacerWidth
        if let sbtn = spacer.button, let hotView = spacerHotZoneView {
            let reach: CGFloat = 140
            hotView.frame = NSRect(x: max(0, sbtn.bounds.width - reach), y: 0, width: min(reach, sbtn.bounds.width), height: sbtn.bounds.height)
        }
        isHidingLeftItems = true
        updateToggleIconAppearance()
        scheduleAlignmentCheck()
    }

    private func expandWholeBar() {
        guard let spacer = spacerItem else { return }
        // 展开前启动的扫描可能在展开后才返回，此时它的分界线已经失效。
        scanGeneration &+= 1
        spacer.length = 0
        isHidingLeftItems = false
        updateToggleIconAppearance()
    }

    private func resetSpacerPreferredPositionLeftOfToggle() {
        let defaults = UserDefaults.standard
        let toggleKey = "NSStatusItem Preferred Position \(Self.toggleAutosaveName)"
        let spacerKey = "NSStatusItem Preferred Position \(Self.spacerAutosaveName)"
        if let togglePos = defaults.object(forKey: toggleKey) as? Double {
            defaults.set(togglePos + 2, forKey: spacerKey)
        } else {
            defaults.removeObject(forKey: spacerKey)
        }
    }

    // 等系统排完图标，再复核一次。只重建闪点自己的占位条，不拖动任何第三方图标。
    private func scheduleAlignmentCheck() {
        alignmentWork?.cancel()
        guard config.enabled, isHidingLeftItems, !isTemporarilyRevealed else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let gap = self.currentSpacerGap(), gap > 8 else { return }
            let confirm = DispatchWorkItem { [weak self] in
                guard let self, let next = self.currentSpacerGap(), abs(next - gap) <= 1,
                      let old = self.spacerItem, self.toggleItem != nil,
                      !self.capsulePanel.viewModel.dragging,
                      !CGEventSource.buttonState(.combinedSessionState, button: .left),
                      !CGEventSource.buttonState(.combinedSessionState, button: .right) else { return }
                let now = ProcessInfo.processInfo.systemUptime
                guard now - self.lastSpacerRepair >= 5 else { return }
                self.lastSpacerRepair = now
                NSStatusBar.system.removeStatusItem(old)
                self.resetSpacerPreferredPositionLeftOfToggle()
                self.installSpacer()
                self.settleNewSpacer(showPreview: false, repairing: true)
            }
            self.alignmentWork = confirm
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: confirm)
        }
        alignmentWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    // 创建后系统会先把窗口放在屏幕边缘。启动、手动复位和自动修复都等它排到箭头左侧。
    private func settleNewSpacer(showPreview: Bool, repairing: Bool = false) {
        guard let toggle = toggleItem, let spacer = spacerItem else { return }
        func check(_ remaining: Int) {
            guard self.config.enabled, self.toggleItem === toggle, self.spacerItem === spacer,
                  (!self.moveInProgress || repairing), !repairing || !self.isTemporarilyRevealed else { return }
            let ready = MenuBarOrganizerLogic.canExtendSpacer(
                toggle: toggle.button?.window?.frame ?? .zero, spacer: spacer.button?.window?.frame ?? .zero)
            if !ready && remaining > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check(remaining - 1) }
                return
            }
            self.ensureSpacerOnLeftAndHide()
            self.refreshScanAsync(showCapsuleAfter: self.capsulePanel.isVisible, fullScan: !repairing) { [weak self] items, _ in
                guard let self, self.spacerItem === spacer, self.isHidingLeftItems else { return }
                if !repairing { self.capsulePanel.prewarm() }
                guard showPreview, AXIsProcessTrusted(),
                      !MenuBarOrganizerLogic.visibleCapsuleItems(from: items, config: self.config).isEmpty else { return }
                self.openCapsule()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check(20) }
    }

    private func currentSpacerGap() -> CGFloat? {
        guard config.enabled, isHidingLeftItems, !isTemporarilyRevealed, !moveInProgress,
              let toggle = toggleItem?.button?.window?.frame,
              let spacer = spacerItem?.button?.window?.frame else { return nil }
        return MenuBarOrganizerLogic.spacerGap(toggle: toggle, spacer: spacer, hiddenWidth: self.hiddenSpacerWidth)
    }

    // MARK: - 交互入口（左键 / 右键 / 悬停）

    @objc private func toggleStatusItemClicked(_ sender: NSStatusBarButton) {
        guard !moveInProgress else { return }
        guard let event = NSApp.currentEvent else {
            togglePrimaryAction()
            return
        }
        let isRight = event.type == .rightMouseUp || event.modifierFlags.contains(.control)
        if isRight {
            showToggleContextMenu()
        } else {
            togglePrimaryAction()
        }
    }

    private func togglePrimaryAction() {
        endMenuSession()
        cancelHoverExpandTimer()
        cancelTempRevealRestore()

        // 1. 已授辅助功能权限：完整第二排毛玻璃胶囊模式
        if AXIsProcessTrusted() {
            if !isHidingLeftItems {
                // 如果正处于临时展开主栏状态，点一下立刻收起恢复清爽
                ensureSpacerOnLeftAndHide()
                refreshAfterCollapse()
                return
            }
            if capsulePanel.isVisible {
                // 悬停只预览，第一次点击固定，下一次点击关闭。
                if moveCapsuleToToggleScreenIfNeeded() || openedByHover {
                    openedByHover = false
                    cancelAutoHideTimer()
                    return
                }
                hideCapsule(animated: true)
            } else {
                openCapsule(triggeredByHover: false)
            }
            return
        }

        // 2. 无辅助功能权限：100% 公开 API 单排推拉折叠降级兜底
        if isHidingLeftItems {
            expandWholeBar()
            let delay = config.autoHideDelaySeconds > 0 ? max(config.autoHideDelaySeconds, 3.0) : 5.0
            scheduleFallbackRehide(after: delay)
            if !didShowFallbackTipThisSession {
                didShowFallbackTipThisSession = true
                ToastHUD.shared.show(
                    message: L("单排折叠已展开", "Menu Bar Expanded"),
                    subtitle: L("在设置中开启辅助功能可解锁第二排毛玻璃胶囊", "Grant Accessibility in Settings for the 2nd-row glass capsule"),
                    symbol: "menubar.arrow.up.rectangle",
                    tint: .systemBlue,
                    duration: 2.4
                )
            }
        } else {
            ensureSpacerOnLeftAndHide()
        }
    }

    @discardableResult
    private func moveCapsuleToToggleScreenIfNeeded() -> Bool {
        guard capsulePanel.isVisible, !capsulePanel.viewModel.dragging,
              let (anchor, screen) = currentToggleAnchorAndScreen() else { return false }
        guard !capsulePanel.isOnScreen(screen) else { return false }
        capsulePanel.updateLayoutIfVisible(anchorRectInCocoa: anchor, on: screen)
        // 切屏时状态项的全局坐标也会迁移，增量快扫（~20ms）即可秒级更新
        refreshScanAsync(showCapsuleAfter: true, fullScan: false)
        return true
    }

    private func currentSafeHotZoneRect() -> NSRect? {
        guard config.enabled, isHidingLeftItems, !isTemporarilyRevealed, !moveInProgress,
              let (anchor, screen) = currentToggleAnchorAndScreen(),
              anchor.width > 0 else {
            return nil
        }
        return MenuBarOrganizerLogic.safeBlankHotZone(
            toggleFrame: anchor,
            screenFrame: screen.frame,
            auxiliaryTopRight: screen.auxiliaryTopRightArea
        )
    }

    private func isPointInSafeBlankHotZone(_ screenPoint: NSPoint) -> Bool {
        guard let zone = currentSafeHotZoneRect() else { return false }
        return zone.contains(screenPoint)
    }

    private func handleSpacerHotZoneHoverChanged(_ inside: Bool) {
        guard isPointerOverSpacerHotZone != inside else { return }
        isPointerOverSpacerHotZone = inside
        evaluateTopTriggerHover()
    }

    private func handleToggleHoverChanged(_ inside: Bool) {
        isPointerOverToggle = inside
        evaluateTopTriggerHover()
    }

    private func evaluateTopTriggerHover() {
        let inside = isPointerOverTopTrigger
        guard config.enabled, !moveInProgress else { return }

        if inside {
            guard menuSession == nil else { return }
            cancelAutoHideTimer()
            if config.hoverToExpand && capsulePanel.isVisible {
                moveCapsuleToToggleScreenIfNeeded()
                return
            }
            guard config.hoverToExpand,
                  AXIsProcessTrusted(),
                  isHidingLeftItems,
                  !capsulePanel.isVisible else { return }
            cancelHoverExpandTimer()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self, self.isPointerOverTopTrigger, self.config.enabled, self.menuSession == nil else { return }
                self.openCapsule(triggeredByHover: true)
            }
            hoverExpandWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.055, execute: work)
        } else {
            cancelHoverExpandTimer()
            if capsulePanel.isVisible {
                scheduleAutoHideIfNeeded()
            }
        }
    }

    private func showToggleContextMenu() {
        hideCapsule(animated: false)
        guard let btn = toggleItem?.button else { return }
        let menu = NSMenu()

        if AXIsProcessTrusted() {
            let openItem = NSMenuItem(
                title: L("展开第二排", "Show Second-Row Capsule"),
                action: #selector(contextOpenCapsuleAction),
                keyEquivalent: ""
            )
            openItem.target = self
            menu.addItem(openItem)
        }

        let tempExpandItem = NSMenuItem(
            title: isHidingLeftItems
                ? L("临时全部展开（便于 ⌘ 拖拽排序）", "Temporarily Expand All (for ⌘-Drag)")
                : L("立即收起隐藏图标", "Hide Tucked Icons Now"),
            action: #selector(contextToggleAllExpandAction),
            keyEquivalent: ""
        )
        tempExpandItem.target = self
        menu.addItem(tempExpandItem)

        menu.addItem(.separator())

        let resetPosItem = NSMenuItem(
            title: L("重置箭头位置", "Reset ‹ Position to Main Bar"),
            action: #selector(contextResetDividerAction),
            keyEquivalent: ""
        )
        resetPosItem.target = self
        menu.addItem(resetPosItem)

        let settingsItem = NSMenuItem(
            title: L("菜单栏收纳设置…", "Menu Bar Settings…"),
            action: #selector(contextOpenSettingsAction),
            keyEquivalent: ""
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let disableItem = NSMenuItem(
            title: L("关闭菜单栏收纳", "Turn Off Menu Bar Organizer"),
            action: #selector(contextDisableOrganizerAction),
            keyEquivalent: ""
        )
        disableItem.target = self
        menu.addItem(disableItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: btn.bounds.height + 2), in: btn)
    }

    @objc private func contextOpenCapsuleAction() {
        ensureSpacerOnLeftAndHide()
        openCapsule()
    }

    @objc private func contextToggleAllExpandAction() {
        if isHidingLeftItems {
            expandWholeBar()
            ToastHUD.shared.show(
                message: L("已临时展开全部图标", "All Icons Expanded"),
                subtitle: L("按住 ⌘ 拖到 ‹ 右侧留主栏，完事再点 ‹ 收起", "⌘-drag right of ‹ to pin; click ‹ again to tuck"),
                symbol: "arrow.left.and.right",
                tint: .systemBlue,
                duration: 2.6
            )
        } else {
            ensureSpacerOnLeftAndHide()
            refreshAfterCollapse()
        }
    }

    @objc private func contextResetDividerAction() {
        resetDividerPosition(showCapsulePreview: true)
    }

    @objc private func contextOpenSettingsAction() {
        onOpenSettingsRequested?()
    }

    @objc private func contextDisableOrganizerAction() {
        var prefs = ExternalToolManager.loadPreferences()
        var cfg = prefs.effectiveMenuBarOrganizer
        cfg.enabled = false
        prefs.menuBarOrganizer = cfg
        ExternalToolManager.savePreferences(prefs)
        apply(config: cfg)
        ToastHUD.shared.show(
            message: L("已关闭菜单栏收纳", "Menu Bar Organizer Off"),
            symbol: "menubar.rectangle",
            tint: .systemGray
        )
    }

    // MARK: - 第二排展开、刷新与自动收起

    /// 全局快捷键一键呼出 / 收起菜单栏收纳浮窗（支持全屏应用上方直接弹出并开启方向键选择）
    func toggleCapsuleFromShortcut() {
        guard !moveInProgress else { return }
        guard ProGate.canUse(.menuBarOrganizer, onUnlocked: { [weak self] in
            self?.toggleCapsuleFromShortcut()
        }) else { return }
        guard config.enabled else {
            ToastHUD.shared.show(
                message: L("菜单栏收纳尚未开启", "Menu Bar Organizer is Off"),
                subtitle: L("可在设置中开启图标收纳", "Turn it on in Menu Bar Settings"),
                symbol: "menubar.rectangle",
                tint: .systemBlue
            )
            return
        }
        guard AXIsProcessTrusted() else {
            togglePrimaryAction()
            return
        }
        if capsulePanel.isVisible {
            hideCapsule(animated: true)
            return
        }
        if !isHidingLeftItems {
            ensureSpacerOnLeftAndHide()
        }
        openCapsule(triggeredByHover: false, activateKeyboard: true, preferMouseScreen: true)
    }

    /// 从胶囊浮窗内上拖或点按管理菜单，直接将应用移回顶部常驻栏最右侧
    private func pinItemToMainBarFromCapsule(_ item: MenuBarAppItem) {
        guard config.enabled, !moveInProgress else { return }
        hideCapsule(animated: false)
        let rightmost = MenuBarOrganizerLogic.rightmostPinnedItem(in: latestScannedItems, excluding: item.id)
        moveItem(item, to: .mainBar, adjacentTo: rightmost, after: true) { [weak self] result in
            guard let self else { return }
            if result == .moved {
                self.config.alwaysHiddenKeys.removeAll { $0 == item.id || $0 == item.bundleID }
                let realMainOrder = self.latestScannedItems
                    .filter { $0.section == .mainBar }
                    .sorted { $0.cgFrame.minX < $1.cgFrame.minX }
                    .map(\.id)
                self.config.mainBarOrderKeys = realMainOrder
                var prefs = ExternalToolManager.loadPreferences()
                prefs.menuBarOrganizer = self.config
                ExternalToolManager.savePreferences(prefs)
                self.updateCapsuleItemsFromLatestScan()
                self.onConfigMutatedFromCapsule?()
                ToastHUD.shared.show(
                    message: L("已将「\(item.appName)」移到顶部菜单栏", "Pinned \(item.appName) to Menu Bar"),
                    symbol: "pin.fill",
                    tint: .systemBlue,
                    duration: 1.8
                )
            } else {
                ToastHUD.shared.show(
                    message: L("顶部菜单栏空间不足，未能移入「\(item.appName)」", "Not enough room on menu bar for \(item.appName)"),
                    subtitle: L("请先收起一两个常驻图标，或按住 ⌘ 将收纳图标稍向右移", "Tuck a pinned icon or ⌘-drag the tray icon right"),
                    symbol: "exclamationmark.circle",
                    tint: .systemOrange,
                    duration: 2.6
                )
            }
        }
    }

    /// 从胶囊浮窗内快捷彻底隐藏某枚图标
    private func hideItemFromCapsule(_ item: MenuBarAppItem) {
        guard config.enabled else { return }
        if !config.alwaysHiddenKeys.contains(item.id) {
            config.alwaysHiddenKeys.append(item.id)
        }
        var prefs = ExternalToolManager.loadPreferences()
        prefs.menuBarOrganizer = config
        ExternalToolManager.savePreferences(prefs)
        updateCapsuleItemsFromLatestScan()
        onConfigMutatedFromCapsule?()
        if capsulePanel.viewModel.items.isEmpty {
            hideCapsule(animated: true)
        } else if capsulePanel.isVisible, let (anchor, screen) = currentToggleAnchorAndScreen() {
            capsulePanel.updateLayoutIfVisible(anchorRectInCocoa: anchor, on: screen)
        }
        ToastHUD.shared.show(
            message: L("已隐藏「\(item.appName)」", "Hidden \(item.appName)"),
            subtitle: L("随时可在菜单栏收纳设置中恢复", "Restore anytime in Menu Bar Settings"),
            symbol: "eye.slash",
            tint: .systemGray,
            duration: 2.0
        )
    }

    private func openCapsule(triggeredByHover: Bool = false, activateKeyboard: Bool = false, preferMouseScreen: Bool = false) {
        endMenuSession()
        scheduleAlignmentCheck()
        cancelAutoHideTimer()
        openedByHover = triggeredByHover
        guard let (anchorRect, screen) = currentToggleAnchorAndScreen(preferMouseScreen: preferMouseScreen) else { return }

        // 若已有最近一次缓存列表，先瞬间弹出保证零卡顿，同时后台静默刷新最新列表
        if !latestScannedItems.isEmpty {
            updateCapsuleItemsFromLatestScan()
            capsulePanel.show(anchorRectInCocoa: anchorRect, on: screen, activateKeyboard: activateKeyboard)
            installCapsuleDismissMonitors()
            updateToggleIconAppearance()
        } else {
            capsulePanel.viewModel.isScanning = true
            capsulePanel.show(anchorRectInCocoa: anchorRect, on: screen, activateKeyboard: activateKeyboard)
            installCapsuleDismissMonitors()
            updateToggleIconAppearance()
        }

        refreshScanAsync(showCapsuleAfter: true, fullScan: latestScannedItems.isEmpty)
    }

    private func hideCapsule(animated: Bool) {
        openedByHover = false
        cancelAutoHideTimer()
        removeCapsuleDismissMonitors()
        capsulePanel.hide(animated: animated)
        updateToggleIconAppearance()
    }

    private func refreshScanAsync(
        showCapsuleAfter: Bool,
        fullScan: Bool = false,
        rechecks: Int = 2,
        previousLoss: MenuBarOrganizerLogic.ScanLoss? = nil,
        completion: (([MenuBarAppItem], Bool) -> Void)? = nil
    ) {
        if let completion { pendingScans.append(completion) }
        guard !moveInProgress, !isTemporarilyRevealed else { return }
        scanGeneration &+= 1
        let gen = scanGeneration
        let spacerActive = isHidingLeftItems
        let dividerCGMinX = MenuBarOrganizerLogic.sectionBoundary(
            toggleX: currentDividerCGMinX(), spacer: spacerItem?.button?.window?.frame,
            hiddenWidth: spacerActive ? self.hiddenSpacerWidth : 0)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scanResult = MenuBarScanner.shared.scan(
                dividerCGMinX: dividerCGMinX,
                ownSpacerActive: spacerActive,
                fullScan: fullScan
            )
            DispatchQueue.main.async {
                guard let self = self, self.scanGeneration == gen else { return }
                let width = self.spacerItem?.button?.window?.frame.width ?? 0
                let mixed = spacerActive && MenuBarOrganizerLogic.mixedPinnedRows(scanResult.items)
                let loss = MenuBarOrganizerLogic.scanLoss(previous: self.latestScannedItems,
                    scanned: scanResult.items, runningPIDs: scanResult.runningPIDs, unreadablePIDs: scanResult.unreadablePIDs)
                let unstable = self.isHidingLeftItems != spacerActive ||
                    (spacerActive && width < self.hiddenSpacerWidth - 8)
                if rechecks > 0 && (mixed || unstable || loss.requiresConfirmation ||
                    MenuBarOrganizerLogic.needsLayoutRecheck(previous: self.latestScannedItems,
                        scanned: scanResult.items, collapsed: spacerActive, spacerWidth: width,
                        hiddenWidth: self.hiddenSpacerWidth)) {
                    // 批量丢失时保留原面板，等分界位置稳定，再用完整扫描核对同一批应用。
                    let delay = loss.requiresConfirmation && rechecks == 1 ? 0.25 : 0.09
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        guard self.scanGeneration == gen else { return }
                        self.refreshScanAsync(showCapsuleAfter: showCapsuleAfter,
                            fullScan: fullScan || loss.requiresConfirmation, rechecks: rechecks - 1, previousLoss: loss)
                    }
                    return
                }
                if !mixed, !unstable, loss.readFailed, loss == previousLoss, loss.reclassified.isEmpty {
                    let retained = loss.retainedIcons(previous: self.latestScannedItems, scanned: scanResult.items)
                    if retained.count == loss.unreadable.count {
                        var recovered = scanResult
                        recovered.items.append(contentsOf: retained)
                        self.publishScan(recovered, showCapsuleAfter: showCapsuleAfter)
                        return
                    }
                }
                if mixed || unstable || !loss.canPublish(after: previousLoss) {
                    // 超时或两次结果不一致时保留上次列表，延后补扫一次，不让刷新和移动回调一直等。
                    if !self.waitingForStableScan {
                        self.waitingForStableScan = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                            guard let self, self.waitingForStableScan, self.scanGeneration == gen else { return }
                            self.handleEnvironmentChanged()
                        }
                    }
                    self.capsulePanel.viewModel.isScanning = false
                    self.finishPendingScans()
                    return
                }
                self.publishScan(scanResult, showCapsuleAfter: showCapsuleAfter)
            }
        }
    }

    private func publishScan(_ scanResult: MenuBarScanner.ScanResult, showCapsuleAfter: Bool) {
        waitingForStableScan = false
        latestScannedItems = scanResult.items
        statusElements = scanResult.statusElements
        hasConflictingHider = scanResult.hasConflictingHider
        capsulePanel.viewModel.isScanning = false
        let conflictChanged = capsulePanel.viewModel.hasConflictingHider != scanResult.hasConflictingHider
        if conflictChanged {
            capsulePanel.viewModel.hasConflictingHider = scanResult.hasConflictingHider
        }
        let itemsChanged = updateCapsuleItemsFromLatestScan()
        detectNewlyTuckedAppsIfNeeded(in: scanResult.items)

        // 仅当扫描结果确实变化时才微调胶囊尺寸，避免每次展开 80ms 后无意义重排抖动
        if capsulePanel.isVisible && (itemsChanged || conflictChanged || showCapsuleAfter && capsulePanel.needsReposition),
           let (anchor, screen) = currentToggleAnchorAndScreen() {
            capsulePanel.updateLayoutIfVisible(anchorRectInCocoa: anchor, on: screen)
        }

        onScanUpdated?(scanResult.items, scanResult.hasConflictingHider)
        finishPendingScans()
    }

    private func finishPendingScans() {
        let items = latestScannedItems, conflict = hasConflictingHider
        let callbacks = pendingScans
        pendingScans.removeAll()
        callbacks.forEach { $0(items, conflict) }
    }

    @discardableResult
    private func updateCapsuleItemsFromLatestScan() -> Bool {
        let visible = MenuBarOrganizerLogic.visibleCapsuleItems(from: latestScannedItems, config: config)
        guard capsulePanel.viewModel.items != visible else { return false }
        capsulePanel.viewModel.items = visible
        capsulePanel.refreshTooltip()
        updateToggleIconAppearance()
        return true
    }

    // 使用扫描时缓存的状态项，只轮询当前收纳组，不扫描其他窗口、主栏和已隐藏组。
    private func pollStatusItems() {
        guard config.enabled, !screenOrSessionSleeping, !statusPollInFlight, !moveInProgress, isHidingLeftItems,
              !capsulePanel.viewModel.dragging, !statusElements.isEmpty, AXIsProcessTrusted() else { return }
        let elements = statusElements
        let items = capsulePanel.viewModel.items
        guard !items.isEmpty else { return }
        let generation = scanGeneration
        statusPollInFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var changed: [String: MenuBarAppItem] = [:]
            for item in items {
                guard let node = elements[item.id],
                      let update = MenuBarScanner.shared.refreshedStatus(item, element: node),
                      update != item else { continue }
                changed[item.id] = update
            }
            RunLoop.main.perform(inModes: [.default, .eventTracking]) { [weak self, changed] in
                guard let self else { return }
                self.statusPollInFlight = false
                guard self.scanGeneration == generation, !changed.isEmpty, !self.moveInProgress else { return }
                for i in self.latestScannedItems.indices {
                    let item = self.latestScannedItems[i]
                    guard let update = changed[item.id], item.pid == update.pid else { continue }
                    self.latestScannedItems[i].detailTitle = update.detailTitle
                    self.latestScannedItems[i].indicator = update.indicator
                }
                self.updateCapsuleItemsFromLatestScan()
                self.onScanUpdated?(self.latestScannedItems, self.hasConflictingHider)
            }
        }
    }

    /// 检测新启动且此前从未进入过收纳区的软件，首次被隐藏进收纳区时轻提示一次，消除“新打开软件不知去哪了”的困惑
    private func detectNewlyTuckedAppsIfNeeded(in items: [MenuBarAppItem]) {
        guard config.enabled, isHidingLeftItems else { return }
        let visibleTucked = items.filter {
            $0.section == .capsule && !config.isAlwaysHidden(itemKey: $0.id, bundleID: $0.bundleID)
        }
        if !hasEstablishedBaselineThisRun {
            hasEstablishedBaselineThisRun = true
            let initialIDs = Set(visibleTucked.map(\.bundleID))
            let merged = Set(config.knownCapsuleBundleIDs).union(initialIDs)
            if merged.count != config.knownCapsuleBundleIDs.count {
                config.knownCapsuleBundleIDs = Array(merged).sorted()
                var prefs = ExternalToolManager.loadPreferences()
                prefs.menuBarOrganizer = config
                ExternalToolManager.savePreferences(prefs)
            }
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        recentlyLaunchedPIDs = recentlyLaunchedPIDs.filter { now - $0.value <= 25 }
        guard !recentlyLaunchedPIDs.isEmpty else { return }

        var known = Set(config.knownCapsuleBundleIDs)
        var newlyTuckedNames: [String] = []
        for item in visibleTucked where recentlyLaunchedPIDs[item.pid] != nil {
            if known.insert(item.bundleID).inserted {
                newlyTuckedNames.append(item.appName)
            }
            recentlyLaunchedPIDs.removeValue(forKey: item.pid)
        }
        guard !newlyTuckedNames.isEmpty else { return }

        config.knownCapsuleBundleIDs = Array(known).sorted()
        var prefs = ExternalToolManager.loadPreferences()
        prefs.menuBarOrganizer = config
        ExternalToolManager.savePreferences(prefs)

        let label = newlyTuckedNames.first ?? ""
        ToastHUD.shared.show(
            message: L("「\(label)」已收进菜单栏收纳", "\(label) tucked into Menu Bar Tray"),
            subtitle: L("滑至顶部收纳图标即可查看，往上拖出可常驻顶栏", "Hover the top tray icon to view, or drag up to pin"),
            symbol: "menubar.rectangle",
            tint: .systemBlue,
            duration: 2.6
        )
    }

    var trayScreenWidth: CGFloat {
        currentToggleAnchorAndScreen()?.1.visibleFrame.width ?? 1440
    }

    private func currentToggleAnchorAndScreen(preferMouseScreen: Bool = false) -> (NSRect, NSScreen)? {
        let mouseLoc = NSEvent.mouseLocation
        let mouseScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) })

        if let win = toggleItem?.button?.window {
            let frame = win.frame
            let screens = NSScreen.screens
            let index = MenuBarOrganizerLogic.toggleScreenIndex(anchor: frame, screens: screens.map(\.frame))
            let toggleScreen = index.map({ screens[$0] }) ?? win.screen
            if preferMouseScreen, let ms = mouseScreen {
                if toggleScreen === ms, frame.minY < ms.frame.maxY {
                    return (frame, ms)
                }
                // 全屏应用收起顶栏或鼠标在另一块屏按快捷键时，直接在当前屏幕顶部偏右安全区弹出
                let anchorX = min(ms.frame.maxX - 160, max(ms.frame.midX + 120, ms.frame.minX + 120))
                let virtualAnchor = NSRect(x: anchorX, y: ms.visibleFrame.maxY, width: 20, height: 24)
                return (virtualAnchor, ms)
            }
            if let screen = toggleScreen ?? mouseScreen ?? NSScreen.main ?? screens.first {
                return (frame, screen)
            }
        }
        guard let screen = mouseScreen ?? NSScreen.main ?? NSScreen.screens.first else {
            return nil
        }
        let fallbackRect = NSRect(x: screen.frame.maxX - 240, y: screen.frame.maxY - 28, width: 20, height: 24)
        return (fallbackRect, screen)
    }

    private func currentDividerCGMinX() -> CGFloat {
        if let frame = toggleItem?.button?.window?.frame, frame.width > 0 {
            return MenuBarScanner.cocoaRectToCG(frame).minX
        }
        let mainWidth = NSScreen.screens.first?.frame.width ?? 1440
        return mainWidth - 240
    }

    // MARK: - 点击胶囊图标转发至原软件

    private static let directActionChatBundleIDs: Set<String> = [
        "com.tencent.qq", "com.tencent.xinwechat", "com.bytedance.macos.feishu", "com.bytedance.macos.lark"
    ]

    private func handleCapsuleItemTriggered(_ item: MenuBarAppItem, rightClick: Bool) {
        // 切屏时系统可能还没收到另一个按键的抬起事件。保留浮窗，不代用户松键。
        if CGEventSource.buttonState(.combinedSessionState, button: rightClick ? .left : .right) {
            ToastHUD.shared.show(message: L("请松开鼠标按键后再点", "Release the mouse buttons and try again"),
                symbol: "computermouse", tint: .systemOrange)
            return
        }
        let session = SingleMenuSession(item: item, capsuleFrame: capsulePanel.visibleFrame)
        hideCapsule(animated: false)
        cancelTempRevealRestore()
        endMenuSession()
        menuSession = session
        updateToggleIconAppearance()

        // 先等上一个图标归位，避免收回时的拖动关掉刚弹出的新菜单。
        if let previous = temporarySession {
            previous.afterRestore = { [weak self, weak session] in
                guard let self, let session, self.menuSession === session else { return }
                self.startTrigger(item, rightClick: rightClick, session: session)
            }
        } else {
            startTrigger(item, rightClick: rightClick, session: session)
        }
    }

    private func startTrigger(_ item: MenuBarAppItem, rightClick: Bool, session: SingleMenuSession) {
        guard session.input == .current() else { endMenuSession(); return }
        triggerOriginal(item, rightClick: rightClick, session: session)
    }

    /// 顶栏被刘海挤满放不下临时图标时的兜底菜单展示；或已露出真图标但该应用自身未响应右键（如 WPS）时在真图标下方弹出辅助菜单
    private func triggerFallbackMenu(_ item: MenuBarAppItem, rightClick: Bool, exposedCGFrame: CGRect?, crowded: Bool, session: SingleMenuSession) {
        MenuBarScanner.shared.readMenu(for: item) { [weak self] entries in
            guard let self, self.menuSession === session else { return }
            if entries.contains(where: { !$0.title.isEmpty && $0.enabled }) {
                self.presentMenu(MenuBarScanner.MenuCommand.makeMenu(entries), anchorCGFrame: exposedCGFrame, session: session)
            } else if rightClick && item.bundleID.lowercased() == "cn.wps.wpscloudsvr" {
                let menu = NSMenu()
                let open = menu.addItem(withTitle: L("打开 WPS 主窗口", "Open WPS Main Window"),
                                        action: #selector(openMainWindow(_:)), keyEquivalent: "")
                open.target = self
                open.representedObject = item
                self.presentMenu(menu, anchorCGFrame: exposedCGFrame, session: session)
            } else {
                self.endMenuSession()
                if crowded && session.input == .current() {
                    self.showCrowdedMenuBarNotice(for: item, fallbackOpenOnLeftClick: !rightClick)
                } else if !rightClick && exposedCGFrame == nil && session.input == .current() {
                    self.openApplication(item)
                }
            }
        }
    }

    @objc private func openMainWindow(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? MenuBarAppItem else { return }
        openApplication(item)
    }

    private func openApplication(_ item: MenuBarAppItem) {
        MenuBarScanner.shared.openHostApplication(for: item) { opened in
            if !opened {
                ToastHUD.shared.show(message: L("无法打开「\(item.appName)」", "Could not open \(item.appName)"),
                    symbol: "exclamationmark.circle", tint: .systemOrange)
            }
        }
    }

    private func presentMenu(_ menu: NSMenu, anchorCGFrame: CGRect? = nil, session: SingleMenuSession) {
        guard session.input == .current(), let (divider, toggleScreen) = currentToggleAnchorAndScreen() else {
            endMenuSession()
            return
        }
        let screen = session.capsuleScreen ?? toggleScreen
        let anchor = anchorCGFrame.flatMap { cg -> CGPoint? in
            guard !cg.isEmpty else { return nil }
            return MenuBarScanner.cgPointToCocoa(CGPoint(x: cg.minX, y: cg.maxY))
        }
        let origin = MenuBarOrganizerLogic.menuOrigin(icon: anchor, divider: divider,
            capsule: session.capsuleFrame, visible: screen.visibleFrame, rightInsetX: screen.auxiliaryTopRightArea?.minX)
        session.menu = menu
        menu.popUp(positioning: nil, at: origin, in: nil)
        if menuSession === session { endMenuSession() }
    }

    private func triggerOriginal(_ item: MenuBarAppItem, rightClick: Bool, session: SingleMenuSession) {
        guard menuSession === session else { return }
        guard session.input == .current(), !moveInProgress, config.enabled, !screenOrSessionSleeping,
              let (_, toggleScreen) = currentToggleAnchorAndScreen() else { endMenuSession(); return }
        let screen = session.capsuleScreen ?? toggleScreen
        let bounds = MenuBarScanner.cocoaRectToCG(screen.frame)
        let track = MenuBarOrganizerLogic.menuBarTrack(screen: bounds, rightInsetX: screen.auxiliaryTopRightArea?.minX)
        guard isHidingLeftItems, !hasConflictingHider else {
            finishTrigger(.failed, rightClick: rightClick, session: session)
            return
        }
        // 全屏时箭头可能已移到屏外，或快捷键在另一块屏幕唤出了浮窗。
        // 此时不能移动真图标，直接在浮窗所在屏读取并显示菜单。
        let divider = currentDividerCGFrame()
        guard MenuBarOrganizerLogic.isOnMenuBar(divider, screen: bounds) else {
            triggerFallbackMenu(item, rightClick: rightClick, exposedCGFrame: nil, crowded: false, session: session)
            return
        }
        alignmentWork?.cancel()
        scanGeneration &+= 1
        session.savedSpacerPosition = UserDefaults.standard.double(forKey: "NSStatusItem Preferred Position \(Self.spacerAutosaveName)")
        session.savedTogglePosition = UserDefaults.standard.double(forKey: "NSStatusItem Preferred Position \(Self.toggleAutosaveName)")
        let availableLeftRoom = divider.minX - track.minX
        let neededWidth = max(item.cgFrame.width, 22) + 2
        let isMenuBarCrowded = availableLeftRoom < neededWidth
        temporarySession = session
        moveTemporaryIcon(session, purpose: .showIcon(track), remaining: 3) { [weak self] sent in
            guard let self, self.temporarySession === session else { return }
            session.placing = false
            guard sent else {
                self.releaseTemporaryIcon(session)
                if self.menuSession === session {
                    if session.input == .current() {
                        self.triggerFallbackMenu(item, rightClick: rightClick, exposedCGFrame: nil, crowded: isMenuBarCrowded, session: session)
                    } else {
                        self.finishTrigger(.handled, rightClick: rightClick, session: session)
                    }
                }
                return
            }
            guard self.menuSession === session else { self.restoreTemporaryIcon(session); return }
            let divider = self.currentDividerCGFrame()
            let clickable = track.intersection(CGRect(x: track.minX, y: track.minY,
                width: max(0, divider.minX - track.minX + 2), height: track.height))
            MenuBarScanner.shared.triggerItem(item, rightClick: rightClick, track: clickable, input: session.input,
                active: { session.active }) { [weak self] result in
                self?.finishTrigger(result, rightClick: rightClick, session: session)
            }
        }
    }

    private func moveTemporaryIcon(_ session: SingleMenuSession, purpose: MenuBarTransfer.Purpose, remaining: Int,
                                   completion: @escaping (Bool) -> Void) {
        guard temporarySession === session, config.enabled, !screenOrSessionSleeping, isHidingLeftItems,
              let frame = spacerItem?.button?.window?.frame, let pointer = CGEvent(source: nil)?.location
        else { completion(false); return }
        let display = displayGeneration
        let divider = currentDividerCGFrame()
        let screens = NSScreen.screens.map { MenuBarScanner.cocoaRectToCG($0.frame) }
        let input = MenuBarInputStamp.current()
        MenuBarScanner.shared.moveItemAcrossDivider(session.item, to: .capsule, adjacentTo: nil, after: false,
            divider: divider, spacer: MenuBarScanner.cocoaRectToCG(frame), screens: screens, pointer: pointer,
            purpose: purpose, active: {
                self.temporarySession === session && self.isHidingLeftItems && !self.moveInProgress &&
                    !self.screenOrSessionSleeping && self.displayGeneration == display && input == .current() &&
                    (!session.placing || (self.menuSession === session && session.input == input)) &&
                    self.currentDividerCGFrame() == divider && self.spacerItem?.button?.window?.frame == frame
            }, completion: { result in
                guard self.temporarySession === session else { return }
                if remaining > 0, result == .layoutChanged || result == .interrupted,
                   !session.placing || (self.menuSession === session && session.input == .current()) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                        self.moveTemporaryIcon(session, purpose: purpose, remaining: remaining - 1, completion: completion)
                    }
                    return
                }
                completion(result == .dragSent)
            })
    }

    private func showCrowdedMenuBarNotice(for item: MenuBarAppItem, fallbackOpenOnLeftClick: Bool) {
        if fallbackOpenOnLeftClick {
            // 若该应用本身拥有常规主窗口，仍尝试激活其窗口，同时给出顶栏空间满溢的清晰说明
            MenuBarScanner.shared.openHostApplication(for: item) { _ in }
        }
        ToastHUD.shared.show(
            message: L("顶栏空间不足，腾不出位置展开「\(item.appName)」", "Not enough menu bar space for \(item.appName)"),
            subtitle: L("请收起一两个常驻图标，或按住 ⌘ 将收纳图标稍向右移", "Tuck a pinned icon or ⌘-drag the tray icon right"),
            symbol: "menubar.arrow.up.rectangle",
            tint: .systemOrange,
            duration: 2.8
        )
    }

    private func finishTrigger(_ result: MenuBarScanner.TriggerResult, rightClick: Bool, session: SingleMenuSession) {
        guard menuSession === session else { return }
        switch result {
        case .menu(let popup):
            observeMenu(popup, session: session)
        case .handled:
            endMenuSession()
        case .exposedNoMenu(let exposedCGFrame):
            // 图标已在顶栏露出，但右键未唤起原生弹窗（例如 WPS）：尝试在其露出的真图标正下方展示可用菜单，用完自动收回
            triggerFallbackMenu(session.item, rightClick: rightClick, exposedCGFrame: exposedCGFrame, crowded: false, session: session)
        case .failed:
            endMenuSession()
            guard session.input == .current() else { return }
            if rightClick {
                openCapsule()
            } else {
                openApplication(session.item)
            }
        }
    }

    private func observeMenu(_ popup: MenuBarScanner.Popup, session: SingleMenuSession) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self, weak session] in
            guard let self, let session, self.menuSession === session else { return }
            MenuBarScanner.shared.checkPopup(popup) { [weak self] open in
                guard let self, self.menuSession === session else { return }
                if session.lifetime.shouldClose(visible: open) { self.endMenuSession() }
                else { self.observeMenu(popup, session: session) }
            }
        }
    }

    private func restoreTemporaryIcon(_ session: SingleMenuSession) {
        guard temporarySession === session, !session.placing else { return }
        moveTemporaryIcon(session, purpose: .hideIcon, remaining: 6) { [weak self] sent in
            // 让系统完成收回动画，再允许设置页和分组扫描读取实际位置。
            DispatchQueue.main.asyncAfter(deadline: .now() + (sent ? 0.14 : 0)) {
                self?.releaseTemporaryIcon(session)
            }
        }
    }

    private func releaseTemporaryIcon(_ session: SingleMenuSession) {
        guard temporarySession === session else { return }
        temporarySession = nil
        // 系统会把临时空隙也写入偏好。图标已收回且用户没移动箭头时，保留原分界。
        let defaults = UserDefaults.standard
        let toggle = defaults.double(forKey: "NSStatusItem Preferred Position \(Self.toggleAutosaveName)")
        if let gap = currentSpacerGap(), gap <= 8, toggle > 0, toggle == session.savedTogglePosition,
           session.savedSpacerPosition > 0 {
            defaults.set(session.savedSpacerPosition, forKey: "NSStatusItem Preferred Position \(Self.spacerAutosaveName)")
        }
        scheduleAlignmentCheck()
        refreshAfterCollapse()
        session.afterRestore?()
        if menuSession == nil, !capsulePanel.isVisible, isPointerOverToggle,
           toggleItem?.button?.window?.frame.contains(NSEvent.mouseLocation) == true {
            handleToggleHoverChanged(true)
        }
    }

    private func refreshAfterCollapse() {
        guard config.enabled, !moveInProgress else { return }
        scanGeneration &+= 1
        let generation = scanGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.scanGeneration == generation, self.config.enabled else { return }
            self.refreshScanAsync(showCapsuleAfter: false)
        }
    }

    private func endMenuSession() {
        guard let session = menuSession else { return }
        menuSession = nil
        session.cancel()
        restoreTemporaryIcon(session)
        updateToggleIconAppearance()
    }

    private func scheduleFallbackRehide(after delay: TimeInterval) {
        cancelTempRevealRestore()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.config.enabled, !self.isHidingLeftItems else { return }
            self.ensureSpacerOnLeftAndHide()
        }
        tempRevealRestoreWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - 计时器与事件监听管理

    private func scheduleAutoHideIfNeeded(edgeRecheck: Bool = false) {
        cancelAutoHideTimer()
        guard openedByHover, config.autoHideDelaySeconds > 0.05 else { return }
        let delay = edgeRecheck ? 0.12 : config.autoHideDelaySeconds

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.openedByHover, let frame = self.capsulePanel.visibleFrame else { return }
            self.autoHideWorkItem = nil
            if self.capsulePanel.viewModel.dragging {
                self.scheduleAutoHideIfNeeded()
                return
            }
            let point = NSEvent.mouseLocation
            let onTrigger = self.toggleItem?.button?.window?.frame.contains(point) == true ||
                (self.isPointerOverSpacerHotZone && self.isPointInSafeBlankHotZone(point))
            switch CapsuleAutoHide.decision(point: point, panel: frame, overTrigger: onTrigger, allowGrace: !edgeRecheck) {
            case .keep: return
            case .recheck: self.scheduleAutoHideIfNeeded(edgeRecheck: true)
            case .hide: self.hideCapsule(animated: true)
            }
        }
        autoHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelHoverExpandTimer() {
        hoverExpandWorkItem?.cancel()
        hoverExpandWorkItem = nil
    }

    private func cancelAutoHideTimer() {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
    }

    private func cancelTempRevealRestore() {
        tempRevealRestoreWorkItem?.cancel()
        tempRevealRestoreWorkItem = nil
    }

    private func cancelAllTimers() {
        cancelHoverExpandTimer()
        cancelAutoHideTimer()
        cancelTempRevealRestore()
    }

    private func installCapsuleDismissMonitors() {
        removeCapsuleDismissMonitors()
        // 非激活胶囊面板在别的软件处于前台时也要支持按 Esc 立刻收起
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] evt in
            guard let self = self, self.capsulePanel.isVisible else { return }
            if evt.type == .keyDown {
                if evt.keyCode == 53 { self.hideCapsule(animated: true) }
                return
            }
            let loc = NSEvent.mouseLocation
            if self.capsulePanel.containsScreenPoint(loc) { return }
            if let tFrame = self.toggleItem?.button?.window?.frame, tFrame.contains(loc) { return }
            if self.isPointInSafeBlankHotZone(loc) { return }
            self.hideCapsule(animated: true)
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] evt in
            guard let self = self, self.capsulePanel.isVisible else { return evt }
            if evt.type != .keyDown {
                let point = NSEvent.mouseLocation
                if !self.capsulePanel.containsScreenPoint(point),
                   self.toggleItem?.button?.window?.frame.contains(point) != true,
                   !self.isPointInSafeBlankHotZone(point) {
                    self.hideCapsule(animated: true)
                }
                return evt
            }
            switch evt.keyCode {
            case 53: // Esc
                self.hideCapsule(animated: true)
                return nil
            case 123: // ←
                self.capsulePanel.moveKeyboardSelection(dx: -1, dy: 0)
                return nil
            case 124: // →
                self.capsulePanel.moveKeyboardSelection(dx: 1, dy: 0)
                return nil
            case 126: // ↑（按住 ⌘ + ↑ 直接移回顶部菜单栏）
                if evt.modifierFlags.contains(.command), let selected = self.capsulePanel.currentKeyboardItem() {
                    self.pinItemToMainBarFromCapsule(selected)
                } else {
                    self.capsulePanel.moveKeyboardSelection(dx: 0, dy: -1)
                }
                return nil
            case 125: // ↓
                self.capsulePanel.moveKeyboardSelection(dx: 0, dy: 1)
                return nil
            case 36, 76, 49: // Return / Enter / Space
                if let selected = self.capsulePanel.currentKeyboardItem() {
                    let asRight = evt.modifierFlags.contains(.option) || evt.modifierFlags.contains(.control)
                    self.handleCapsuleItemTriggered(selected, rightClick: asRight)
                    return nil
                }
                return evt
            default:
                return evt
            }
        }
    }

    private func removeCapsuleDismissMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
    }

    private func removeEventMonitors() {
        removeCapsuleDismissMonitors()
        endMenuSession()
    }

    private func installWorkspaceObservers() {
        removeWorkspaceObservers()
        let wsNC = NSWorkspace.shared.notificationCenter
        let launchObs = wsNC.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                let pid = app.processIdentifier
                MenuBarScanner.shared.markProcessLaunched(pid)
                self?.recentlyLaunchedPIDs[pid] = ProcessInfo.processInfo.systemUptime
            }
            self?.handleEnvironmentChanged()
            // 部分软件在启动后 0.8s 才创建 NSStatusItem，延迟补扫一次确保新图标入栏提示及时送达
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                self?.handleEnvironmentChanged()
            }
        }
        let termObs = wsNC.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                let pid = app.processIdentifier
                MenuBarScanner.shared.markProcessTerminated(pid)
                self?.recentlyLaunchedPIDs.removeValue(forKey: pid)
                if self?.menuSession?.item.pid == pid { self?.endMenuSession() }
            }
            self?.handleEnvironmentChanged()
        }
        let screenObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.displayChanged()
        }
        let spaceObs = wsNC.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.displayChanged()
        }
        let moveObs = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let window = note.object as? NSWindow,
                  window === self.toggleItem?.button?.window || window === self.spacerItem?.button?.window else { return }
            self.scheduleAlignmentCheck()
            if self.waitingForStableScan, !self.moveInProgress {
                self.waitingForStableScan = false
                self.handleEnvironmentChanged()
            }
            // 跨屏时系统可能先发进入事件，再移动箭头窗口。
            if self.config.hoverToExpand, self.capsulePanel.isVisible,
               window === self.toggleItem?.button?.window, window.frame.contains(NSEvent.mouseLocation) {
                self.handleToggleHoverChanged(true)
            }
        }
        let sleepObs = wsNC.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenOrSessionSleeping = true
            self?.endMenuSession()
        }
        let wakeObs = wsNC.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenOrSessionSleeping = false
            self?.handleEnvironmentChanged()
        }
        let resignObs = wsNC.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenOrSessionSleeping = true
            self?.endMenuSession()
        }
        let activeObs = wsNC.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenOrSessionSleeping = false
            self?.handleEnvironmentChanged()
        }
        workspaceObservers = [launchObs, termObs, screenObs, spaceObs, moveObs, sleepObs, wakeObs, resignObs, activeObs]
    }

    private func removeWorkspaceObservers() {
        let wsNC = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            wsNC.removeObserver(obs)
            NotificationCenter.default.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    private func displayChanged() {
        displayGeneration &+= 1
        let generation = displayGeneration
        endMenuSession()
        let width = MenuBarOrganizerLogic.foldedWidth(screens: NSScreen.screens.map(\.frame))
        if isHidingLeftItems, width != hiddenSpacerWidth {
            hiddenSpacerWidth = width
            spacerItem?.length = width
        }
        handleEnvironmentChanged()
        // 全屏切换通知可能早于菜单栏窗口归位。只让最后一次切换补扫。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.displayGeneration == generation, !self.screenOrSessionSleeping else { return }
            self.handleEnvironmentChanged()
        }
    }

    private func handleEnvironmentChanged() {
        guard config.enabled else { return }
        scheduleAlignmentCheck()
        if capsulePanel.isVisible { capsulePanel.needsReposition = true }
        refreshScanAsync(showCapsuleAfter: capsulePanel.isVisible)
    }
}

/// 挂在主栏 ‹ 按钮上的轻量鼠标追踪视图（用于支持“悬停展开”）
private final class StatusToggleTrackingView: NSView {
    private var unreadDot: CALayer?

    func showUnread(_ visible: Bool) {
        if visible && unreadDot == nil {
            wantsLayer = true
            let dot = CALayer()
            dot.backgroundColor = NSColor.systemRed.cgColor
            dot.borderColor = NSColor.white.cgColor
            dot.borderWidth = 0.75
            dot.cornerRadius = 3.5
            dot.frame = CGRect(x: bounds.maxX - 8, y: bounds.maxY - 8, width: 7, height: 7)
            dot.autoresizingMask = [.layerMinXMargin, .layerMinYMargin]
            layer?.addSublayer(dot)
            unreadDot = dot
        }
        unreadDot?.isHidden = !visible
    }
    var onHoverChanged: ((Bool) -> Void)?
    private var trackingArea: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? {
        // 穿透所有点击事件，不抢占 NSStatusBarButton 的左右键点击
        return nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingArea { removeTrackingArea(old) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }
}

/// 挂在隐藏占位条右端（紧邻 ‹ 左侧空白菜单栏安全段）的零轮询唤醒热区视图：
/// 让用户鼠标随手滑到或点击菜单栏右侧空白处即可丝滑唤出收纳浮窗，无需穿针引线瞄准 20pt 小箭头，且点击时绝不触发整条占位条的灰白高亮。
private final class SpacerBlankHotZoneView: NSView {
    var isPointEligible: ((NSPoint) -> Bool)?
    var onHoverChanged: ((Bool) -> Void)?
    var onClick: ((Bool) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var currentlyInsideEligible = false
    private var pressedRight: Bool?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let win = window else { return nil }
        let inWin = convert(point, to: nil)
        let onScreen = win.convertPoint(toScreen: inWin)
        guard isPointEligible?(onScreen) == true else { return nil }
        return self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingArea { removeTrackingArea(old) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func evaluateCurrentMouse() {
        let eligible = isPointEligible?(NSEvent.mouseLocation) == true
        if eligible != currentlyInsideEligible {
            currentlyInsideEligible = eligible
            onHoverChanged?(eligible)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        evaluateCurrentMouse()
    }

    override func mouseMoved(with event: NSEvent) {
        evaluateCurrentMouse()
    }

    override func mouseExited(with event: NSEvent) {
        if currentlyInsideEligible {
            currentlyInsideEligible = false
            onHoverChanged?(false)
        }
    }

    override func mouseDown(with event: NSEvent) {
        pressedRight = event.modifierFlags.contains(.control)
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressedRight = nil }
        guard let wasRight = pressedRight,
              isPointEligible?(NSEvent.mouseLocation) == true else { return }
        onClick?(wasRight || event.modifierFlags.contains(.control))
    }

    override func rightMouseDown(with event: NSEvent) {
        pressedRight = true
    }

    override func rightMouseUp(with event: NSEvent) {
        defer { pressedRight = nil }
        guard pressedRight == true,
              isPointEligible?(NSEvent.mouseLocation) == true else { return }
        onClick?(true)
    }
}

/// 一次浮窗点击及其原生菜单的生命周期。取消转发后，已临时显示的图标仍需收回。
private final class SingleMenuSession {
    let item: MenuBarAppItem
    let capsuleFrame: NSRect?
    var capsuleScreen: NSScreen? {
        guard let frame = capsuleFrame else { return nil }
        return NSScreen.screens.first { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }
    let input = MenuBarInputStamp.current()
    var placing = true
    var savedSpacerPosition: Double = 0
    var savedTogglePosition: Double = 0
    var afterRestore: (() -> Void)?
    weak var menu: NSMenu?
    init(item: MenuBarAppItem, capsuleFrame: NSRect?) {
        self.item = item
        self.capsuleFrame = capsuleFrame
    }

    private let lock = NSLock()
    private var cancelled = false
    var active: Bool { lock.withLock { !cancelled } }
    var lifetime = MenuBarOrganizerLogic.MenuLifetime()

    func cancel() {
        lock.withLock { cancelled = true }
        menu?.cancelTracking()
    }
}
