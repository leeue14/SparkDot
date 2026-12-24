import Cocoa
import SwiftUI
import ApplicationServices
import os

private let orgLogger = Logger(subsystem: AppConfig.appBundleID, category: "MenuBarOrganizer")

// 两排笔画均对齐到 18pt 画布，模板图标由系统根据桌面背景着色。
enum OrganizerGlyph {
    static let expand = make(expanded: false)
    static let collapse = make(expanded: true)

    private static func make(expanded: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let dotsY: CGFloat = expanded ? 13 : 5
            for x: CGFloat in [4, 9, 14] {
                NSBezierPath(ovalIn: NSRect(x: x - 1.5, y: dotsY - 1.5, width: 3, height: 3)).fill()
            }
            let arrow = NSBezierPath()
            arrow.lineWidth = 1.9
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            let edge: CGFloat = 9
            arrow.move(to: NSPoint(x: 4.5, y: edge))
            arrow.line(to: NSPoint(x: 9, y: expanded ? 5 : 13))
            arrow.line(to: NSPoint(x: 13.5, y: edge))
            arrow.stroke()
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
    private static let hiddenSpacerWidth: CGFloat = 5000

    weak var mainStatusItem: NSStatusItem?
    private var toggleItem: NSStatusItem?
    private var spacerItem: NSStatusItem?
    private var toggleHoverView: StatusToggleTrackingView?

    private let capsulePanel = MenuBarCapsulePanelController()

    private var config: MenuBarOrganizerConfig = .default
    private var moveInProgress = false
    private var isHidingLeftItems: Bool = true
    private var isTemporarilyRevealed: Bool = false
    private var isPointerOverToggle: Bool = false
    private var isPointerOverCapsule: Bool = false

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
    var onOrderChanged: (([String]) -> Void)?
    var onEnabledChanged: ((Bool) -> Void)?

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
        }
        capsulePanel.viewModel.onOpenSettings = { [weak self] in
            self?.hideCapsule(animated: true)
            self?.onOpenSettingsRequested?()
        }
        capsulePanel.viewModel.onHoverChanged = { [weak self] inside in
            guard let self = self else { return }
            self.isPointerOverCapsule = inside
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

    /// 供设置页点击「移进胶囊 / 放回主栏」按钮，通过平滑 ⌘+拖拽一键互移指定图标
    func moveItem(
        _ item: MenuBarAppItem,
        to targetSection: MenuBarAppItem.Section,
        adjacentTo neighbor: MenuBarAppItem? = nil, after: Bool = false,
        completion: @escaping (MenuBarScanner.MoveResult) -> Void
    ) {
        guard AXIsProcessTrusted() else { completion(.notPermitted); return }
        let screens = NSScreen.screens
        let pointer = CGEvent(source: nil)?.location
        guard config.enabled, let toggle = toggleItem, !moveInProgress,
              let index = MenuBarOrganizerLogic.displayIndex(for: currentDividerCGFrame(),
                  screens: screens.map { MenuBarScanner.cocoaRectToCG($0.frame) }, pointer: pointer) else {
            completion(.failed)
            return
        }
        moveInProgress = true
        scanGeneration &+= 1
        hideCapsule(animated: false)
        cancelAllTimers()
        endMenuSession()

        let screen = screens[index]
        let bounds = MenuBarScanner.cocoaRectToCG(screen.frame)
        // 在主线程固定同一块屏幕的可拖动区域，避免后台读取 NSScreen 时切屏。
        let track = MenuBarOrganizerLogic.menuBarTrack(screen: bounds, rightInsetX: screen.auxiliaryTopRightArea?.minX)
        let top = CGPoint(x: bounds.maxX - min(360, usableWidth(screen) / 2), y: bounds.minY)
        let needsReveal = !MenuBarOrganizerLogic.isOnMenuBar(currentDividerCGFrame(), screen: bounds)
        var didMovePointer = false

        // 点按设置时菜单栏可能刚好开始收起。先移到顶部附近，再触及屏幕边缘，
        // 让系统识别为进入菜单栏。只重新唤出菜单栏，不重复拖动。
        func showBar() {
            guard self.moveInProgress, self.toggleItem === toggle, self.config.enabled,
                  !CGEventSource.buttonState(.combinedSessionState, button: .left),
                  let source = CGEventSource(stateID: .hidSystemState) else { return }
            let approach = CGPoint(x: top.x, y: top.y + 12)
            guard let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                                     mouseCursorPosition: approach, mouseButton: .left),
                  let enter = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                                      mouseCursorPosition: top, mouseButton: .left) else { return }
            didMovePointer = true
            move.post(tap: .cghidEventTap)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) {
                guard self.moveInProgress, self.toggleItem === toggle else { return }
                enter.post(tap: .cghidEventTap)
            }
        }
        if needsReveal { DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { showBar() } }
        let mainLength = mainStatusItem?.length
        let leftTrack = screen.auxiliaryTopLeftArea.map {
            CGRect(x: bounds.minX + 2, y: bounds.minY, width: max(0, $0.width - 4), height: 48)
        }
        let compact = screen.auxiliaryTopRightArea != nil && item.section == .capsule
        if compact { mainStatusItem?.length = 0 }
        revealSpacerTemporarily(forMenuTrigger: false)

        func finish(_ result: MenuBarScanner.MoveResult) {
            if compact, let mainLength { self.mainStatusItem?.length = mainLength }
            if self.config.enabled { self.ensureSpacerOnLeftAndHide() }
            if didMovePointer, let pointer, let current = CGEvent(source: nil)?.location,
               MenuBarOrganizerLogic.canRestorePointer(current: current, target: top,
                   idle: CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved)) {
                CGWarpMouseCursorPosition(pointer)
            }
            // 收回占位条时，各应用的 AX 坐标分批更新。中间帧不能显示或写入顺序。
            let before = self.latestScannedItems
            func done(_ outcome: MenuBarScanner.MoveResult) {
                self.moveInProgress = false
                guard self.config.enabled, self.toggleItem === toggle else { completion(.failed); return }
                self.scheduleAlignmentCheck()
                self.refreshScanAsync(showCapsuleAfter: false) { items, _ in
                    let placed = MenuBarOrganizerLogic.matchesPlacement(items, id: item.id,
                        section: targetSection, adjacentTo: neighbor?.id, after: after)
                    completion(placed && outcome == .moved ? .moved : (outcome == .moved ? .failed : outcome))
                }
            }
            func verify(_ remaining: Int) {
                guard self.config.enabled, self.toggleItem === toggle else { done(.failed); return }
                guard result == .dragSent else { done(result); return }
                let boundary = MenuBarOrganizerLogic.sectionBoundary(toggleX: self.currentDividerCGMinX(),
                    spacer: self.spacerItem?.button?.window?.frame,
                    hiddenWidth: self.isHidingLeftItems ? Self.hiddenSpacerWidth : 0)
                DispatchQueue.global(qos: .userInitiated).async {
                    let items = MenuBarScanner.shared.scan(dividerCGMinX: boundary, ownSpacerActive: true).items
                    DispatchQueue.main.async {
                        let stable = MenuBarOrganizerLogic.otherSectionsUnchanged(before, items, moving: item.id)
                        let placed = MenuBarOrganizerLogic.matchesPlacement(items, id: item.id,
                            section: targetSection, adjacentTo: neighbor?.id, after: after)
                        if stable && placed { done(.moved) }
                        else if remaining == 0 { done(.failed) }
                        else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { verify(remaining - 1) } }
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) { verify(2) }
        }

        var tracker = MenuBarOrganizerLogic.DividerTracker()
        var retriedLookup = false
        func waitForBar(_ remaining: Int) {
            guard self.config.enabled, self.toggleItem === toggle else { finish(.failed); return }
            let divider = self.currentDividerCGFrame()
            let visible = MenuBarOrganizerLogic.isOnMenuBar(divider, screen: bounds)
            guard tracker.observe(divider, screen: bounds) else {
                if remaining == 0 {
                    orgLogger.notice("No stable menu bar on target display")
                    finish(.itemNotVisible)
                    return
                }
                if !visible && (remaining == 7 || (!didMovePointer && remaining > 3)) { showBar() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { waitForBar(remaining - 1) }
                return
            }
            MenuBarScanner.shared.moveItemAcrossDivider(item, to: targetSection, adjacentTo: neighbor,
                after: after, dividerCGFrame: divider, track: track, leftTrack: leftTrack) { result in
                // 只有定位失败时才允许重读。发过鼠标按下事件后，绝不自动再拖一次。
                if result == .itemNotVisible, !retriedLookup {
                    retriedLookup = true
                    tracker = MenuBarOrganizerLogic.DividerTracker()
                    showBar()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { waitForBar(5) }
                } else {
                    finish(result)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { waitForBar(10) }
    }

    private func usableWidth(_ screen: NSScreen) -> CGFloat {
        screen.auxiliaryTopRightArea?.width ?? screen.frame.width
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
        refreshScanAsync(showCapsuleAfter: false, completion: completion)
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
        let toggle = NSStatusBar.system.statusItem(withLength: 22)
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
            sbtn.isEnabled = false
        }
        self.spacerItem = spacer
    }

    private func teardownStatusItems() {
        statusTimer?.invalidate()
        statusTimer = nil
        statusElements.removeAll()
        scanGeneration &+= 1
        let callbacks = pendingScans
        pendingScans.removeAll()
        callbacks.forEach { $0(latestScannedItems, hasConflictingHider) }
        cancelAllTimers()
        alignmentWork?.cancel()
        alignmentWork = nil
        lastSpacerRepair = -.infinity
        removeEventMonitors()
        removeWorkspaceObservers()
        capsulePanel.hide(animated: false)

        if let spacer = spacerItem {
            spacer.length = 0
            NSStatusBar.system.removeStatusItem(spacer)
            spacerItem = nil
        }
        if let toggle = toggleItem {
            NSStatusBar.system.removeStatusItem(toggle)
            toggleItem = nil
        }
        toggleHoverView = nil
        isHidingLeftItems = false
        isTemporarilyRevealed = false
    }

    private func makeChevronIcon(expanded: Bool) -> NSImage {
        let icon = expanded ? OrganizerGlyph.collapse : OrganizerGlyph.expand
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

        spacer.length = Self.hiddenSpacerWidth
        isHidingLeftItems = true
        isTemporarilyRevealed = false
        updateToggleIconAppearance()
        scheduleAlignmentCheck()
    }

    private func revealSpacerTemporarily(forMenuTrigger: Bool) {
        guard let spacer = spacerItem else { return }
        spacer.length = 0
        isHidingLeftItems = false
        isTemporarilyRevealed = forMenuTrigger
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
                  !self.moveInProgress, !repairing || !self.isTemporarilyRevealed else { return }
            let ready = MenuBarOrganizerLogic.canExtendSpacer(
                toggle: toggle.button?.window?.frame ?? .zero, spacer: spacer.button?.window?.frame ?? .zero)
            if !ready && remaining > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check(remaining - 1) }
                return
            }
            self.ensureSpacerOnLeftAndHide()
            self.refreshScanAsync(showCapsuleAfter: self.capsulePanel.isVisible) { [weak self] items, _ in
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
        return MenuBarOrganizerLogic.spacerGap(toggle: toggle, spacer: spacer, hiddenWidth: Self.hiddenSpacerWidth)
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
            revealSpacerTemporarily(forMenuTrigger: false)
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
        isPointerOverCapsule = false
        capsulePanel.updateLayoutIfVisible(anchorRectInCocoa: anchor, on: screen)
        // 切屏时状态项的全局坐标也会迁移，不能沿用上一个屏幕的扫描快照。
        refreshScanAsync(showCapsuleAfter: true)
        return true
    }

    private func handleToggleHoverChanged(_ inside: Bool) {
        isPointerOverToggle = inside
        guard config.enabled, !moveInProgress else { return }

        if inside {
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
                guard let self = self, self.isPointerOverToggle, self.config.enabled else { return }
                self.openCapsule(triggeredByHover: true)
            }
            hoverExpandWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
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
            revealSpacerTemporarily(forMenuTrigger: false)
            ToastHUD.shared.show(
                message: L("已临时展开全部图标", "All Icons Expanded"),
                subtitle: L("按住 ⌘ 拖到 ‹ 右侧留主栏，完事再点 ‹ 收起", "⌘-drag right of ‹ to pin; click ‹ again to tuck"),
                symbol: "arrow.left.and.right",
                tint: .systemBlue,
                duration: 2.6
            )
        } else {
            ensureSpacerOnLeftAndHide()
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

    private func openCapsule(triggeredByHover: Bool = false) {
        endMenuSession()
        scheduleAlignmentCheck()
        cancelAutoHideTimer()
        openedByHover = triggeredByHover
        guard let (anchorRect, screen) = currentToggleAnchorAndScreen() else { return }

        // 若已有最近一次缓存列表，先瞬间弹出保证零卡顿，同时后台静默刷新最新列表
        if !latestScannedItems.isEmpty {
            updateCapsuleItemsFromLatestScan()
            capsulePanel.show(anchorRectInCocoa: anchorRect, on: screen)
            installCapsuleDismissMonitors()
            updateToggleIconAppearance()
        } else {
            capsulePanel.viewModel.isScanning = true
            capsulePanel.show(anchorRectInCocoa: anchorRect, on: screen)
            installCapsuleDismissMonitors()
            updateToggleIconAppearance()
        }

        refreshScanAsync(showCapsuleAfter: true)
    }

    private func hideCapsule(animated: Bool) {
        openedByHover = false
        isPointerOverCapsule = false
        cancelAutoHideTimer()
        removeCapsuleDismissMonitors()
        capsulePanel.hide(animated: animated)
        updateToggleIconAppearance()
    }

    private func refreshScanAsync(
        showCapsuleAfter: Bool,
        completion: (([MenuBarAppItem], Bool) -> Void)? = nil
    ) {
        if let completion { pendingScans.append(completion) }
        guard !moveInProgress, !isTemporarilyRevealed else { return }
        scanGeneration &+= 1
        let gen = scanGeneration
        let spacerActive = isHidingLeftItems
        let dividerCGMinX = MenuBarOrganizerLogic.sectionBoundary(
            toggleX: currentDividerCGMinX(), spacer: spacerItem?.button?.window?.frame,
            hiddenWidth: spacerActive ? Self.hiddenSpacerWidth : 0)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scanResult = MenuBarScanner.shared.scan(dividerCGMinX: dividerCGMinX, ownSpacerActive: spacerActive)
            DispatchQueue.main.async {
                guard let self = self, self.scanGeneration == gen else { return }
                self.latestScannedItems = scanResult.items
                self.statusElements = scanResult.statusElements
                self.hasConflictingHider = scanResult.hasConflictingHider
                self.capsulePanel.viewModel.isScanning = false
                let conflictChanged = self.capsulePanel.viewModel.hasConflictingHider != scanResult.hasConflictingHider
                if conflictChanged {
                    self.capsulePanel.viewModel.hasConflictingHider = scanResult.hasConflictingHider
                }
                let itemsChanged = self.updateCapsuleItemsFromLatestScan()

                // 仅当扫描结果确实变化时才微调胶囊尺寸，避免每次展开 80ms 后无意义重排抖动
                if self.capsulePanel.isVisible && (itemsChanged || conflictChanged || showCapsuleAfter && self.capsulePanel.needsReposition),
                   let (anchor, screen) = self.currentToggleAnchorAndScreen() {
                    self.capsulePanel.updateLayoutIfVisible(anchorRectInCocoa: anchor, on: screen)
                }

                self.onScanUpdated?(scanResult.items, scanResult.hasConflictingHider)
                let callbacks = self.pendingScans
                self.pendingScans.removeAll()
                callbacks.forEach { $0(scanResult.items, scanResult.hasConflictingHider) }
            }
        }
    }

    @discardableResult
    private func updateCapsuleItemsFromLatestScan() -> Bool {
        let visible = MenuBarOrganizerLogic.visibleCapsuleItems(from: latestScannedItems, config: config)
        guard capsulePanel.viewModel.items != visible else { return false }
        capsulePanel.viewModel.items = visible
        capsulePanel.refreshTooltip()
        updateToggleIconAppearance()
        menuSession?.refreshBadge(items: visible)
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

    private func currentToggleAnchorAndScreen() -> (NSRect, NSScreen)? {
        if let win = toggleItem?.button?.window {
            let frame = win.frame
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) })
                ?? win.screen
                ?? NSScreen.main
                ?? NSScreen.screens.first else {
                return nil
            }
            return (frame, screen)
        }
        let mouseLoc = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) })
            ?? NSScreen.main
            ?? NSScreen.screens.first else {
            return nil
        }
        let fallbackRect = NSRect(x: screen.frame.maxX - 240, y: screen.frame.maxY - 28, width: 22, height: 24)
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

    private func handleCapsuleItemTriggered(_ item: MenuBarAppItem, rightClick: Bool) {
        hideCapsule(animated: false)
        cancelTempRevealRestore()
        endMenuSession()
        let session = SingleMenuSession(pid: item.pid)
        menuSession = session
        updateToggleIconAppearance()
        // 统一优先触发展开原生菜单/弹窗（含 Docker/Clash/网盘等带 Dock 图标的软件），
        // 仅当被刘海遮死无法在顶栏露面时才退回静态代理菜单或打开主应用窗口。
        guard let (_, screen) = currentToggleAnchorAndScreen() else { endMenuSession(); return }
        let bounds = MenuBarScanner.cocoaRectToCG(screen.frame)
        let track = MenuBarOrganizerLogic.menuBarTrack(screen: bounds, rightInsetX: screen.auxiliaryTopRightArea?.minX)
        let canRevealInBar: Bool
        if !isHidingLeftItems {
            canRevealInBar = true
        } else if let spacer = spacerItem?.button?.window?.frame {
            canRevealInBar = MenuBarOrganizerLogic.canReveal(live: item.cgFrame, spacerWidth: spacer.width, track: track)
        } else {
            canRevealInBar = false
        }

        if canRevealInBar {
            triggerOriginal(item, liveFrame: item.cgFrame, rightClick: rightClick, session: session)
        } else {
            triggerMenu(item, rightClick: rightClick, session: session)
        }
    }

    private func triggerMenu(_ item: MenuBarAppItem, rightClick: Bool, session: SingleMenuSession) {
        MenuBarScanner.shared.readMenu(for: item) { [weak self] entries, liveFrame in
            guard let self, self.menuSession === session else { return }
            if entries.contains(where: { !$0.title.isEmpty && $0.enabled }),
               let (divider, screen) = self.currentToggleAnchorAndScreen() {
                let center = max((screen.auxiliaryTopRightArea?.minX ?? screen.frame.minX) + 12, divider.minX - 15)
                let frame = CGRect(x: center - 12, y: divider.midY - 12, width: 24, height: 24)
                session.showBadge(for: item, frame: frame)
                let menu = MenuBarScanner.MenuCommand.makeMenu(entries)
                session.menu = menu
                menu.popUp(positioning: nil, at: NSPoint(x: frame.minX, y: divider.minY - 1), in: nil)
                session.menu = nil
                if self.menuSession === session { self.endMenuSession() }
            } else {
                self.triggerOriginal(item, liveFrame: liveFrame, rightClick: rightClick, session: session)
            }
        }
    }

    private func triggerOriginal(_ item: MenuBarAppItem, liveFrame: CGRect?, rightClick: Bool, session: SingleMenuSession) {
        guard let (divider, screen) = currentToggleAnchorAndScreen() else { endMenuSession(); return }
        let bounds = MenuBarScanner.cocoaRectToCG(screen.frame)
        let track = MenuBarOrganizerLogic.menuBarTrack(screen: bounds, rightInsetX: screen.auxiliaryTopRightArea?.minX)
        var clickTrack: CGRect? = isHidingLeftItems ? nil : track
        if isHidingLeftItems, let spacer = spacerItem?.button?.window?.frame, let liveFrame,
           MenuBarOrganizerLogic.canReveal(live: liveFrame, spacerWidth: spacer.width, track: track),
           let range = MenuBarOrganizerLogic.revealRange(items: latestScannedItems, spacer: spacer, dividerX: divider.minX,
               offsetX: liveFrame.minX - (latestScannedItems.first { $0.id == item.id }?.cgFrame.minX ?? item.cgFrame.minX)) {
            session.prepare(range: range, divider: divider, on: screen)
            let safeCenter = max((screen.auxiliaryTopRightArea?.minX ?? screen.frame.minX) + 12, divider.minX - 16)
            session.showBadge(for: item, frame: CGRect(x: safeCenter - 12, y: divider.midY - 12, width: 24, height: 24))
            revealSpacerTemporarily(forMenuTrigger: true)
            clickTrack = track
            // 给予足够时间完成稳定检测 + 点击 + 弹窗确认（2.2s），避免 0.8s 半路强杀慢响应软件
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self, weak session] in
                guard let self, let session, self.menuSession === session, self.isTemporarilyRevealed else { return }
                self.endMenuSession()
            }
        }

        MenuBarScanner.shared.triggerItem(item, rightClick: rightClick, track: clickTrack,
            active: { session.active }) { [weak self] result in
            guard let self, self.menuSession === session else { return }
            self.finishTemporaryReveal(session)
            switch result {
            case .menu(let popup):
                if let frame = popup.anchor {
                    session.showBadge(for: item, frame: MenuBarScanner.cocoaRectToCG(frame))
                }
                self.observeMenu(popup, session: session)
            case .handled:
                self.endMenuSession()
                // 若被刘海遮住未走顶栏真点击且左键未弹出可见菜单，顺滑打开主应用兜底
                if !rightClick && clickTrack == nil && MenuBarScanner.shared.hasHostWindow(item) {
                    MenuBarScanner.shared.openHostApplication(for: item) { _ in }
                }
            case .failed:
                self.endMenuSession()
                if !rightClick {
                    MenuBarScanner.shared.openHostApplication(for: item) { opened in
                        if !opened {
                            ToastHUD.shared.show(message: L("无法打开「\(item.appName)」", "Could not open \(item.appName)"),
                                symbol: "exclamationmark.circle", tint: .systemOrange)
                        }
                    }
                }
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

    private func finishTemporaryReveal(_ session: SingleMenuSession) {
        guard isTemporarilyRevealed else { return }
        isTemporarilyRevealed = false
        ensureSpacerOnLeftAndHide()
        session.removeCoversAfterLayout()
        if !pendingScans.isEmpty { refreshScanAsync(showCapsuleAfter: false) }
    }

    private func endMenuSession() {
        guard let session = menuSession else { return }
        menuSession = nil
        session.cancel()
        finishTemporaryReveal(session)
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

    private func scheduleAutoHideIfNeeded() {
        cancelAutoHideTimer()
        guard openedByHover else { return }
        let delay = config.autoHideDelaySeconds
        guard delay > 0.05 else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if self.capsulePanel.viewModel.dragging {
                self.scheduleAutoHideIfNeeded()
                return
            }
            let mouseLoc = NSEvent.mouseLocation
            if self.isPointerOverToggle || self.isPointerOverCapsule || self.capsulePanel.containsScreenPoint(mouseLoc) {
                return
            }
            self.hideCapsule(animated: true)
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
            self.hideCapsule(animated: true)
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] evt in
            guard let self = self, self.capsulePanel.isVisible else { return evt }
            if evt.type != .keyDown {
                let point = NSEvent.mouseLocation
                if !self.capsulePanel.containsScreenPoint(point),
                   self.toggleItem?.button?.window?.frame.contains(point) != true {
                    self.hideCapsule(animated: true)
                }
            } else if evt.keyCode == 53 { // Esc
                self.hideCapsule(animated: true)
                return nil
            }
            return evt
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
        let launchObs = wsNC.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.handleEnvironmentChanged()
        }
        let termObs = wsNC.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               self?.menuSession?.pid == app.processIdentifier { self?.endMenuSession() }
            self?.handleEnvironmentChanged()
        }
        let screenObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.endMenuSession()
            self?.handleEnvironmentChanged()
        }
        let spaceObs = wsNC.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.endMenuSession()
            self?.handleEnvironmentChanged()
        }
        let moveObs = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let window = note.object as? NSWindow,
                  window === self.toggleItem?.button?.window || window === self.spacerItem?.button?.window else { return }
            self.scheduleAlignmentCheck()
            // 跨屏时系统可能先发进入事件，再移动箭头窗口。
            if self.config.hoverToExpand, self.capsulePanel.isVisible,
               window === self.toggleItem?.button?.window, window.frame.contains(NSEvent.mouseLocation) {
                self.handleToggleHoverChanged(true)
            }
        }
        let sleepObs = wsNC.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenOrSessionSleeping = true
        }
        let wakeObs = wsNC.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenOrSessionSleeping = false
            self?.handleEnvironmentChanged()
        }
        let resignObs = wsNC.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenOrSessionSleeping = true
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

/// 临时展开只用于把点击交给原应用。原图标马上归位，菜单旁只保留选中应用的标记。
private final class SingleMenuSession {
    let pid: pid_t
    weak var menu: NSMenu?
    init(pid: pid_t) { self.pid = pid }

    private let lock = NSLock()
    private var cancelled = false
    var active: Bool { lock.withLock { !cancelled } }
    var lifetime = MenuBarOrganizerLogic.MenuLifetime()
    private var covers: [NSPanel] = []
    private var badge: NSPanel?
    private var badgeItem: MenuBarAppItem?

    func cancel() {
        lock.withLock { cancelled = true }
        menu?.cancelTracking()
        badge?.orderOut(nil)
        badge = nil
        if !covers.isEmpty {
            let panels = covers
            covers.removeAll()
            panels.forEach { $0.orderOut(nil) }
        }
    }

    private func panel(_ frame: NSRect) -> NSPanel {
        let window = NSPanel(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        window.isOpaque = false
        window.backgroundColor = .clear
        window.setAccessibilityElement(false)
        return window
    }

    func prepare(range: ClosedRange<CGFloat>, divider: CGRect, on activeScreen: NSScreen) {
        // 系统会把同一排状态项同步到其他屏幕。只覆盖可能露出的区域，不读取屏幕内容。
        for screen in NSScreen.screens {
            let offset = screen.frame.maxX - activeScreen.frame.maxX
            let end = min(screen.frame.maxX, range.upperBound + offset)
            let safeLeft = screen.auxiliaryTopRightArea?.minX ?? (screen.frame.minX + 260)
            let start = max(safeLeft, range.lowerBound + offset)
            guard end > start else { continue }
            let h = screen == activeScreen ? max(24, screen.frame.maxY - divider.minY) :
                max(24, screen.safeAreaInsets.top, NSStatusBar.system.thickness)
            let height = min(h, 44)
            let cover = panel(NSRect(x: start, y: screen.frame.maxY - height + 2, width: end - start, height: height - 4))
            let material = NSVisualEffectView(frame: NSRect(origin: .zero, size: cover.frame.size))
            material.blendingMode = .behindWindow
            material.material = .menu
            material.state = .active
            material.wantsLayer = true
            material.layer?.cornerRadius = min(10, material.frame.height / 2)
            material.layer?.masksToBounds = true
            cover.contentView = material
            cover.orderFrontRegardless()
            covers.append(cover)
        }
    }

    func removeCoversAfterLayout() {
        let panels = covers
        covers.removeAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.055) {
            panels.forEach { $0.orderOut(nil) }
        }
    }

    func showBadge(for item: MenuBarAppItem, frame: CGRect) {
        badge?.orderOut(nil)
        let w = panel(NSRect(x: round(frame.midX - 16), y: round(frame.midY - 12), width: 32, height: 24))
        badgeItem = item
        w.contentView = NSHostingView(rootView: StatusAppIcon(item: item, size: 20, compact: true).frame(width: 32, height: 24))
        w.orderFrontRegardless()
        badge = w
    }

    func refreshBadge(items: [MenuBarAppItem]) {
        guard let old = badgeItem, let frame = badge?.frame,
              let new = items.first(where: { $0.id == old.id && $0.pid == pid }),
              old.indicator != new.indicator else { return }
        badgeItem = new
        badge?.contentView = NSHostingView(rootView: StatusAppIcon(item: new, size: 20, compact: true)
            .frame(width: frame.width, height: frame.height))
    }
}
