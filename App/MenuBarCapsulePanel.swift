import Cocoa
import SwiftUI

/// 支持快捷键呼出时在不抢夺前台全屏焦点的前提下接收方向键与回车的非激活浮窗面板
private final class CapsuleKeyablePanel: NSPanel {
    var allowKeyFocus = false
    override var canBecomeKey: Bool { allowKeyFocus }
    override var canBecomeMain: Bool { false }
}

/// 按下位置可能靠近格子边缘。用指针相对格子中心的位置选择落点，手指微移不算拖动。
enum CapsuleDrag: Equatable {
    case pin
    case reorder(column: Int, row: Int)

    init?(start: CGPoint, point: CGPoint, center: CGPoint, panelHeight: CGFloat, command: Bool) {
        let dy = point.y - start.y
        if point.y > panelHeight + 8 || (command && dy > 10) {
            self = .pin
            return
        }
        guard hypot(point.x - start.x, dy) >= 6 else { return nil }
        let step = MenuBarCapsulePanelController.slotSize + MenuBarCapsulePanelController.slotSpacing
        let column = Int(((point.x - center.x) / step).rounded())
        let row = Int(((center.y - point.y) / step).rounded())
        guard column != 0 || row != 0 else { return nil }
        self = .reorder(column: column, row: row)
    }
}

enum CapsuleAutoHide {
    case keep, recheck, hide

    static func decision(point: CGPoint, panel: CGRect, overTrigger: Bool, allowGrace: Bool) -> Self {
        if panel.contains(point) || overTrigger { return .keep }
        // 顶栏和浮窗之间有空隙，斜着移入时给一次缓冲。空隙本身收不到离开事件。
        let bridge = CGRect(x: panel.minX - 14, y: panel.minY - 10,
                            width: panel.width + 28, height: panel.height + 36)
        return allowGrace && bridge.contains(point) ? .recheck : .hide
    }
}

/// 胶囊视图数据模型（由控制器更新，驱动 SwiftUI 丝滑渲染）
final class MenuBarCapsuleViewModel: ObservableObject {
    @Published var items: [MenuBarAppItem] = []
    @Published var isScanning: Bool = false
    @Published var hasConflictingHider: Bool = false

    @Published var columns = 1
    @Published var scrolls = false
    @Published var dropID: String?
    @Published var pinningToMainBarID: String?
    @Published var keyboardIndex: Int?
    /// 提示框使用当前悬停项，单个格子的高亮由格子自己刷新。
    var hoveredItemID: String? = nil
    var dragging = false
    var onReorder: ((String, Int) -> Void)?
    var onTriggerItem: ((MenuBarAppItem, Bool) -> Void)?
    var onPinToMainBar: ((MenuBarAppItem) -> Void)?
    var onHideItem: ((MenuBarAppItem) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    func updateDrag(_ drag: CapsuleDrag?, item: MenuBarAppItem, ended: Bool) {
        dragging = !ended
        var target: Int?
        if case let .reorder(dx, dy) = drag, columns > 0,
           let source = items.firstIndex(where: { $0.id == item.id }) {
            let column = source % columns + dx
            let index = (source / columns + dy) * columns + column
            if (0..<columns).contains(column), items.indices.contains(index) { target = index }
        }
        let drop = ended ? nil : target.map { items[$0].id }
        let pin = !ended && drag == .pin ? item.id : nil
        if dropID != drop { dropID = drop }
        if pinningToMainBarID != pin { pinningToMainBarID = pin }
        guard ended else { return }
        // 回调可能立即重排或收起面板，先清除拖动高亮。
        if drag == .pin, items.contains(where: { $0.id == item.id }) {
            onPinToMainBar?(item)
        } else if let target {
            onReorder?(item.id, target)
        }
    }
}

/// 跟随菜单栏箭头的收纳浮窗。采用苹果同心圆角（14pt 外框 = 8pt 边距 + 6pt 内圆角）与 22pt 精致图标比例，纯粹无冗余按钮。
final class MenuBarCapsulePanelController: NSObject {
    let viewModel = MenuBarCapsuleViewModel()

    private var panel: CapsuleKeyablePanel?
    private var effectView: NSVisualEffectView?

    /// 悬停在某个图标或拖拽/键盘选中时，紧贴胶囊正下方浮出的迷你状态药丸
    private var tooltipPanel: NSPanel?
    private var tooltipEffectView: NSVisualEffectView?
    private var tooltipLabel: NSTextField?
    private var tooltipDetail: NSTextField?
    private var tooltipCenterX: CGFloat?
    private var tooltipHideWork: DispatchWorkItem?

    private(set) var isVisible: Bool = false
    private var lastMaskKey: String = ""
    private var rowsOverflow = false

    /// 静默预热毛玻璃面板与 SwiftUI 宿主视图，让首次点击/悬停达到毫秒级零卡顿瞬开
    func prewarm() {
        guard !isVisible else { return }
        ensurePanelCreated()
        ensureTooltipCreated()
        if let panel = panel {
            let (size, radius) = preferredMetrics()
            updatePanelSizeAndMask(size: size, cornerRadius: radius)
            panel.alphaValue = 0
        }
    }

    var rowMode = MenuBarRowMode.automatic
    var needsReposition = false
    static let slotSize: CGFloat = 34
    static let slotSpacing: CGFloat = 4
    private static let horizontalPadding: CGFloat = 8
    private static let verticalPadding: CGFloat = 8

    func show(anchorRectInCocoa: NSRect, on screen: NSScreen, activateKeyboard: Bool = false) {
        ensurePanelCreated()
        guard let panel = panel else { return }

        let (targetSize, cornerRadius) = preferredMetrics(on: screen)
        let finalFrame = MenuBarOrganizerLogic.computeCapsuleFrame(
            capsuleSize: targetSize,
            anchorRectInCocoa: anchorRectInCocoa,
            screenFrame: screen.frame,
            screenVisibleFrame: screen.visibleFrame,
            safeTopInset: screen.safeAreaInsets.top,
            verticalGap: 5
        )

        let scrolls = rowsOverflow || finalFrame.height < targetSize.height
        if viewModel.scrolls != scrolls { viewModel.scrolls = scrolls }
        updatePanelSizeAndMask(size: finalFrame.size, cornerRadius: cornerRadius)

        panel.allowKeyFocus = activateKeyboard
        if activateKeyboard && !viewModel.items.isEmpty {
            viewModel.keyboardIndex = 0
        } else if !activateKeyboard {
            viewModel.keyboardIndex = nil
        }

        let wasVisible = isVisible
        isVisible = true
        panel.setFrame(finalFrame, display: true)
        if !wasVisible {
            panel.alphaValue = 0
            if activateKeyboard {
                panel.makeKeyAndOrderFront(nil)
            } else {
                panel.orderFrontRegardless()
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.09
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        } else if activateKeyboard {
            panel.makeKeyAndOrderFront(nil)
        }

        if activateKeyboard, let idx = viewModel.keyboardIndex, viewModel.items.indices.contains(idx) {
            updateKeyboardTooltip(forIndex: idx)
        }
    }

    func enableKeyboardFocusIfVisible() {
        guard isVisible, let panel = panel else { return }
        panel.allowKeyFocus = true
        panel.makeKeyAndOrderFront(nil)
    }

    func updateLayoutIfVisible(anchorRectInCocoa: NSRect, on screen: NSScreen) {
        guard isVisible, let panel = panel else { return }
        if !isOnScreen(screen) {
            hideTooltip()
            viewModel.hoveredItemID = nil
        }
        let (targetSize, cornerRadius) = preferredMetrics(on: screen)
        let finalFrame = MenuBarOrganizerLogic.computeCapsuleFrame(
            capsuleSize: targetSize,
            anchorRectInCocoa: anchorRectInCocoa,
            screenFrame: screen.frame,
            screenVisibleFrame: screen.visibleFrame,
            safeTopInset: screen.safeAreaInsets.top,
            verticalGap: 5
        )
        let scrolls = rowsOverflow || finalFrame.height < targetSize.height
        if viewModel.scrolls != scrolls { viewModel.scrolls = scrolls }
        updatePanelSizeAndMask(size: finalFrame.size, cornerRadius: cornerRadius)
        panel.setFrame(finalFrame, display: true)
        refreshTooltip()
    }

    func isOnScreen(_ screen: NSScreen) -> Bool {
        guard isVisible, let frame = panel?.frame else { return false }
        return screen.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    func hide(animated: Bool = true) {
        hideTooltip()
        guard isVisible else { return }
        isVisible = false
        viewModel.hoveredItemID = nil
        viewModel.dragging = false
        viewModel.dropID = nil
        viewModel.pinningToMainBarID = nil
        viewModel.keyboardIndex = nil
        guard let panel = panel else { return }
        panel.allowKeyFocus = false

        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.08
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self, weak panel] in
                guard let self = self, !self.isVisible else { return }
                panel?.orderOut(nil)
            })
        } else {
            panel.alphaValue = 0
            panel.orderOut(nil)
        }
    }

    var visibleFrame: NSRect? { isVisible ? panel?.frame : nil }

    func containsScreenPoint(_ point: NSPoint) -> Bool {
        visibleFrame?.contains(point) == true
    }

    // MARK: - 键盘导航支持

    func moveKeyboardSelection(dx: Int, dy: Int) {
        let count = viewModel.items.count
        guard isVisible, count > 0 else { return }
        enableKeyboardFocusIfVisible()
        let cols = max(1, viewModel.columns)
        let current = viewModel.keyboardIndex
            ?? viewModel.items.firstIndex(where: { $0.id == viewModel.hoveredItemID })
            ?? -1
        let next: Int
        if current < 0 {
            next = 0
        } else if dy != 0 {
            let candidate = current + dy * cols
            next = min(max(candidate, 0), count - 1)
        } else {
            next = (current + dx + count) % count
        }
        viewModel.hoveredItemID = nil
        viewModel.keyboardIndex = next
        updateKeyboardTooltip(forIndex: next)
    }

    func currentKeyboardItem() -> MenuBarAppItem? {
        guard isVisible,
              let idx = viewModel.keyboardIndex,
              viewModel.items.indices.contains(idx) else { return nil }
        return viewModel.items[idx]
    }

    private func updateKeyboardTooltip(forIndex idx: Int) {
        guard isVisible, let panel = panel, viewModel.items.indices.contains(idx) else { return }
        let cols = max(1, viewModel.columns)
        let col = idx % cols
        let step = Self.slotSize + Self.slotSpacing
        let localX = Self.horizontalPadding + CGFloat(col) * step + Self.slotSize / 2
        let screenX = panel.frame.minX + localX
        updateHoverTooltip(for: viewModel.items[idx], slotScreenCenterX: screenX)
    }

    // MARK: - 底部悬浮状态药丸

    func updateHoverTooltip(for item: MenuBarAppItem?, slotScreenCenterX: CGFloat?, customText: String? = nil) {
        tooltipHideWork?.cancel()
        tooltipHideWork = nil
        let text = customText ?? item?.tooltipTitle
        guard isVisible, let displayText = text, !displayText.isEmpty, let panel = panel else {
            hideTooltip()
            return
        }
        ensureTooltipCreated()
        guard let tip = tooltipPanel, let lbl = tooltipLabel, let detail = tooltipDetail, let fx = tooltipEffectView else { return }
        tooltipCenterX = slotScreenCenterX

        lbl.stringValue = displayText
        detail.stringValue = customText == nil ? (item?.statusSubtitle ?? "") : ""
        let hasDetail = !detail.stringValue.isEmpty
        detail.isHidden = !hasDetail
        let titleSize = lbl.intrinsicContentSize
        let detailSize = hasDetail ? detail.intrinsicContentSize : .zero
        let activeScreen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: panel.frame.midX, y: panel.frame.midY)) } ?? panel.screen
        let maxAllowedWidth = min(420, (activeScreen?.visibleFrame.width ?? 1200) - 24)
        let width = min(ceil(max(titleSize.width, detailSize.width)) + 24, maxAllowedWidth)
        let height: CGFloat = max(23, ceil(titleSize.height + detailSize.height) + (hasDetail ? 11 : 8))
        let size = NSSize(width: max(width, 52), height: height)

        let centerX = slotScreenCenterX ?? panel.frame.midX
        var x = round(centerX - size.width / 2)
        if let screenFrame = activeScreen?.visibleFrame {
            x = min(max(x, screenFrame.minX + 10), screenFrame.maxX - 10 - size.width)
        }
        let y = round(panel.frame.minY - height - 5)

        let sizeChanged = tip.frame.size != size
        let frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        if tip.frame != frame { tip.setFrame(frame, display: false) }
        fx.frame = NSRect(origin: .zero, size: size)
        fx.layer?.cornerRadius = min(12, height / 2)
        fx.layer?.cornerCurve = .continuous
        let titleY = hasDetail ? height - titleSize.height - 5 : floor((height - titleSize.height) / 2)
        lbl.frame = NSRect(x: 10, y: titleY, width: size.width - 20, height: titleSize.height)
        detail.frame = NSRect(x: 10, y: 5, width: size.width - 20, height: detailSize.height)
        if sizeChanged { tip.invalidateShadow() }
        if !tip.isVisible {
            tip.orderFrontRegardless()
        }
    }

    private func leaveSlot() {
        // 跨过格子间的 4 点空隙时复用提示窗，进入下一格会取消这次关闭。
        guard tooltipPanel?.isVisible == true, tooltipHideWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.hideTooltip() }
        tooltipHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
    }

    private func hideTooltip() {
        tooltipHideWork?.cancel()
        tooltipHideWork = nil
        if tooltipPanel?.isVisible == true { tooltipPanel?.orderOut(nil) }
    }

    func refreshTooltip() {
        guard tooltipPanel?.isVisible == true, tooltipHideWork == nil, !viewModel.dragging else { return }
        if let idx = viewModel.keyboardIndex, viewModel.items.indices.contains(idx) {
            updateKeyboardTooltip(forIndex: idx)
            return
        }
        updateHoverTooltip(for: viewModel.items.first { $0.id == viewModel.hoveredItemID }, slotScreenCenterX: tooltipCenterX)
    }

    // MARK: - 快捷管理菜单（⌥ + 点击 / 右键）

    func showQuickManageMenu(for item: MenuBarAppItem, anchoredIn view: NSView) {
        hideTooltip()
        let menu = NSMenu()
        menu.autoenablesItems = false

        let pinItem = NSMenuItem(
            title: L("移到顶部菜单栏", "Pin to Menu Bar"),
            action: #selector(quickPinAction(_:)),
            keyEquivalent: ""
        )
        pinItem.image = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)
        pinItem.target = self
        pinItem.representedObject = item
        menu.addItem(pinItem)

        let hideItem = NSMenuItem(
            title: L("隐藏此图标", "Hide Icon"),
            action: #selector(quickHideAction(_:)),
            keyEquivalent: ""
        )
        hideItem.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)
        hideItem.target = self
        hideItem.representedObject = item
        menu.addItem(hideItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: L("菜单栏收纳设置…", "Menu Bar Settings…"),
            action: #selector(quickOpenSettingsAction),
            keyEquivalent: ""
        )
        settingsItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 2, y: -4), in: view)
    }

    @objc private func quickPinAction(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? MenuBarAppItem else { return }
        viewModel.onPinToMainBar?(item)
    }

    @objc private func quickHideAction(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? MenuBarAppItem else { return }
        viewModel.onHideItem?(item)
    }

    @objc private func quickOpenSettingsAction() {
        viewModel.onOpenSettings?()
    }

    // MARK: - 面板构建与同心圆角尺寸计算

    private func preferredMetrics(on screen: NSScreen? = nil) -> (NSSize, CGFloat) {
        needsReposition = false
        rowsOverflow = false
        let count = viewModel.items.count
        if count == 0 {
            let width: CGFloat = viewModel.hasConflictingHider ? 320 : 236
            let height: CGFloat = viewModel.hasConflictingHider ? 54 : 40
            return (NSSize(width: width, height: height), 14)
        }

        let cols = rowMode.columns(count: count, availableWidth: screen?.visibleFrame.width ?? 1440)
        if viewModel.columns != cols { viewModel.columns = cols }
        let totalRows = (count + cols - 1) / cols
        let rows = rowMode.visibleRows(totalRows)
        rowsOverflow = rows < totalRows
        let iconsWidth = CGFloat(cols) * Self.slotSize + CGFloat(max(cols - 1, 0)) * Self.slotSpacing
        let rawWidth = Self.horizontalPadding * 2 + iconsWidth
        let minWidth: CGFloat = viewModel.hasConflictingHider ? 290 : 50
        let width = max(rawWidth, minWidth)

        let iconsHeight = CGFloat(rows) * Self.slotSize + CGFloat(max(rows - 1, 0)) * Self.slotSpacing
        let conflictExtra: CGFloat = viewModel.hasConflictingHider ? 20 : 0
        let height = Self.verticalPadding * 2 + iconsHeight + conflictExtra
        // 同心圆角定律：外边距 8pt + 内部槽位圆角 6~8pt => 14pt 连续圆角最自然协调
        let radius: CGFloat = 14
        return (NSSize(width: width, height: height), radius)
    }

    private func ensurePanelCreated() {
        guard panel == nil else { return }

        let initialRect = NSRect(x: 0, y: 0, width: 236, height: 40)
        let p = CapsuleKeyablePanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let trackContainer = CapsuleHoverTrackingView(frame: NSRect(origin: .zero, size: initialRect.size))
        trackContainer.autoresizingMask = [.width, .height]
        trackContainer.onHoverChanged = { [weak self] inside in
            if !inside, self?.viewModel.dragging != true { self?.hideTooltip() }
            self?.viewModel.onHoverChanged?(inside)
        }

        let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialRect.size))
        fx.autoresizingMask = [.width, .height]
        fx.material = .popover
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 14
        fx.layer?.cornerCurve = .continuous
        fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.5
        fx.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        let host = NSHostingView(rootView: MenuBarCapsuleRootView(
            vm: viewModel,
            onSlotHoverFrame: { [weak self] item, screenCenterX, customText in
                self?.updateHoverTooltip(for: item, slotScreenCenterX: screenCenterX, customText: customText)
            },
            onSlotExit: { [weak self] in self?.leaveSlot() },
            onQuickManage: { [weak self] item, anchorView in
                self?.showQuickManageMenu(for: item, anchoredIn: anchorView)
            }
        ))
        host.frame = NSRect(origin: .zero, size: initialRect.size)
        host.autoresizingMask = [.width, .height]

        fx.addSubview(host)
        trackContainer.addSubview(fx)
        p.contentView = trackContainer

        self.panel = p
        self.effectView = fx
    }

    private func ensureTooltipCreated() {
        guard tooltipPanel == nil else { return }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 80, height: 23),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.animationBehavior = .none
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let fx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 80, height: 23))
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 11.5
        fx.layer?.cornerCurve = .continuous
        fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.5
        fx.layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor

        let lbl = NSTextField(labelWithString: "")
        lbl.font = .systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .labelColor
        let detail = NSTextField(labelWithString: "")
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        for field in [lbl, detail] {
            field.alignment = .center
            field.usesSingleLineMode = true
            field.lineBreakMode = .byTruncatingTail
            fx.addSubview(field)
        }
        self.tooltipDetail = detail
        p.contentView = fx

        self.tooltipPanel = p
        self.tooltipEffectView = fx
        self.tooltipLabel = lbl
    }

    private func updatePanelSizeAndMask(size: NSSize, cornerRadius: CGFloat) {
        let key = "\(Int(ceil(size.width)))x\(Int(ceil(size.height)))-\(Int(cornerRadius * 10))"
        let sizeChanged = panel?.frame.size != size
        if sizeChanged { panel?.setContentSize(size) }
        if lastMaskKey != key {
            lastMaskKey = key
            effectView?.layer?.cornerRadius = cornerRadius
            effectView?.layer?.cornerCurve = .continuous
            if sizeChanged { panel?.invalidateShadow() }
        }
    }
}

/// 负责监听鼠标进出整个胶囊浮窗区域，用于精准控制自动收起计时器
private final class CapsuleHoverTrackingView: NSView {
    var onHoverChanged: ((Bool) -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingArea {
            removeTrackingArea(old)
        }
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

// MARK: - SwiftUI 纯粹胶囊内容视图（无右侧冗余齿轮，支持上拖回顶栏与键盘导航）

struct MenuBarCapsuleRootView: View {
    @ObservedObject var vm: MenuBarCapsuleViewModel
    let onSlotHoverFrame: (MenuBarAppItem?, CGFloat?, String?) -> Void
    let onSlotExit: () -> Void
    let onQuickManage: (MenuBarAppItem, NSView) -> Void

    private static let slot = MenuBarCapsulePanelController.slotSize
    private static let gap = MenuBarCapsulePanelController.slotSpacing

    private var gridWidth: CGFloat {
        CGFloat(vm.columns) * Self.slot + CGFloat(max(vm.columns - 1, 0)) * Self.gap
    }

    private var iconGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.slot), spacing: Self.gap), count: vm.columns),
                  alignment: .leading, spacing: Self.gap) {
            ForEach(Array(vm.items.enumerated()), id: \.element.id) { index, item in
                slotView(for: item, index: index)
            }
        }
        .frame(width: gridWidth)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if vm.items.isEmpty {
                emptyGuideView
            } else if vm.scrolls {
                ScrollViewReader { reader in
                    ScrollView(.vertical, showsIndicators: false) { iconGrid }
                        .frame(width: gridWidth)
                        .onChange(of: vm.keyboardIndex) { index in
                            guard let index, vm.items.indices.contains(index) else { return }
                            reader.scrollTo(vm.items[index].id)
                        }
                }
            } else {
                iconGrid
            }

            if vm.hasConflictingHider {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(L("检测到其他菜单栏隐藏工具，建议先关闭以免互相挤压", "Another menu bar hider is active; disable it to avoid overlap"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func slotView(for item: MenuBarAppItem, index: Int) -> some View {
        let isKeyboardSelected = vm.keyboardIndex == index
        let isPinning = vm.pinningToMainBarID == item.id
        return CapsuleAppSlotView(
            item: item,
            isTarget: vm.dropID == item.id,
            isKeyboardSelected: isKeyboardSelected,
            isPinningUp: isPinning,
            onDrag: { drag, centerX, ended in
                if !ended && drag == .pin {
                    if vm.pinningToMainBarID != item.id {
                        onSlotHoverFrame(
                            item, centerX,
                            L("↑ 松开将「\(item.appName)」移回顶部菜单栏", "↑ Release to pin \(item.appName) to menu bar")
                        )
                    }
                } else if ended || !vm.dragging || vm.pinningToMainBarID != nil {
                    onSlotHoverFrame(nil, nil, nil)
                }
                vm.updateDrag(drag, item: item, ended: ended)
            },
            onHover: { inside, centerX in
                if inside {
                    if vm.keyboardIndex != nil { vm.keyboardIndex = nil }
                    vm.hoveredItemID = item.id
                    if !vm.dragging { onSlotHoverFrame(item, centerX, nil) }
                } else if vm.hoveredItemID == item.id {
                    vm.hoveredItemID = nil
                    if !vm.dragging { onSlotExit() }
                }
            },
            onTrigger: { rightClick in
                onSlotHoverFrame(nil, nil, nil)
                vm.onTriggerItem?(item, rightClick)
            },
            onQuickManage: { anchorView in
                onQuickManage(item, anchorView)
            }
        )
    }

    private var emptyGuideView: some View {
        HStack(spacing: 8) {
            Image(systemName: "menubar.rectangle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Text(vm.isScanning
                 ? L("正在识别菜单栏图标…", "Scanning icons…")
                 : L("暂无收纳图标，打开收纳设置整理", "No tucked icons yet"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                vm.onOpenSettings?()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(L("打开菜单栏收纳设置", "Open Menu Bar Settings"))
        }
    }
}

/// 复用同一套角标，收纳浮窗和顶部临时图标不会出现两个不同的未读数。
struct StatusAppIcon: View {
    let item: MenuBarAppItem
    let size: CGFloat
    var compact = false

    var body: some View {
        Image(nsImage: MenuBarScanner.shared.icon(for: item))
            .resizable().aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) {
                if let state = item.indicator {
                    mark(state)
                        .fixedSize()
                        .overlay(Capsule().stroke(.white.opacity(0.9), lineWidth: 0.8))
                        .offset(x: compact ? 4 : 3.5, y: compact ? -2 : -2.5)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder private func mark(_ state: StatusIndicator) -> some View {
        switch state {
        case .unread(.some(let number)):
            let h: CGFloat = compact ? 12 : 14
            Text(number)
                .font(.system(size: compact ? 8.5 : 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, compact ? 2.5 : 3)
                .frame(minWidth: h, minHeight: h)
                .background(Color(red: 0.91, green: 0.12, blue: 0.19), in: Capsule())
        case .unread(nil): Circle().fill(.red).frame(width: 8, height: 8)
        case .connected: Circle().fill(.green).frame(width: 8, height: 8)
        case .disconnected: Circle().fill(.gray).frame(width: 8, height: 8)
        case .syncing, .paused:
            Image(systemName: state == .syncing ? "arrow.triangle.2.circlepath" : "pause.fill")
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 12, height: 12)
                .background(state == .syncing ? Color.blue : Color.orange, in: Circle())
        }
    }
}

/// 每个图标槽位（34×34pt 槽位承载 22×22pt 精致圆角图标，留出原生呼吸感）。
private struct CapsuleAppSlotView: View {
    let item: MenuBarAppItem
    let isTarget: Bool
    let isKeyboardSelected: Bool
    let isPinningUp: Bool
    let onDrag: (CapsuleDrag?, CGFloat?, Bool) -> Void
    let onHover: (Bool, CGFloat?) -> Void
    let onTrigger: (Bool) -> Void
    let onQuickManage: (NSView) -> Void
    @State private var isHovered = false

    private var highlightFill: Color {
        if isPinningUp { return Color.accentColor.opacity(0.28) }
        if isTarget { return Color.accentColor.opacity(0.32) }
        if isHovered || isKeyboardSelected { return Color.primary.opacity(0.12) }
        return Color.clear
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(highlightFill)
                .overlay {
                    if isKeyboardSelected || isPinningUp {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.75), lineWidth: 1.2)
                    }
                }

            StatusAppIcon(item: item, size: 22)
                .scaleEffect((isHovered || isKeyboardSelected) ? 1.07 : 1.0)
                .offset(y: isPinningUp ? -3 : 0)
                .animation(.easeOut(duration: 0.09), value: isHovered)
                .animation(.easeOut(duration: 0.09), value: isPinningUp)

            CapsuleMouseCatcher(
                itemID: item.id,
                onHover: { inside, centerX in
                    if isHovered != inside { isHovered = inside }
                    onHover(inside, centerX)
                },
                onTrigger: onTrigger,
                onQuickManage: onQuickManage,
                onDrag: onDrag
            )
        }
        .frame(width: MenuBarCapsulePanelController.slotSize, height: MenuBarCapsulePanelController.slotSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.displayLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTrigger(false) }
        .accessibilityAction(named: Text(L("打开右键菜单", "Open Context Menu"))) { onTrigger(true) }
    }
}

/// 精准捕获左/右键点击、⌥+点击管理菜单、内部排序拖拽及向上拖回顶栏手势
private struct CapsuleMouseCatcher: NSViewRepresentable {
    let itemID: String
    let onHover: (Bool, CGFloat?) -> Void
    let onTrigger: (Bool) -> Void
    let onQuickManage: (NSView) -> Void
    let onDrag: (CapsuleDrag?, CGFloat?, Bool) -> Void

    func makeNSView(context: Context) -> CatcherNSView {
        let v = CatcherNSView()
        v.itemID = itemID
        v.onDrag = onDrag
        v.onHover = onHover
        v.onTrigger = onTrigger
        v.onQuickManage = onQuickManage
        return v
    }

    func updateNSView(_ nsView: CatcherNSView, context: Context) {
        nsView.itemID = itemID
        nsView.onDrag = onDrag
        nsView.onHover = onHover
        nsView.onTrigger = onTrigger
        nsView.onQuickManage = onQuickManage
    }

    final class CatcherNSView: NSView {
        var itemID = ""
        private static weak var hovered: CatcherNSView?
        private var pendingClick: CapsuleClick?
        var onHover: ((Bool, CGFloat?) -> Void)?
        var onTrigger: ((Bool) -> Void)?
        var onQuickManage: ((NSView) -> Void)?
        var onDrag: ((CapsuleDrag?, CGFloat?, Bool) -> Void)?
        private var area: NSTrackingArea?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let old = area { removeTrackingArea(old) }
            let ta = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(ta)
            area = ta
        }

        private var slotScreenCenterX: CGFloat? {
            let centerInWin = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
            return window?.convertPoint(toScreen: centerInWin).x
        }

        override func mouseEntered(with event: NSEvent) {
            if Self.hovered !== self {
                Self.hovered?.onHover?(false, nil)
                Self.hovered = self
            }
            onHover?(true, slotScreenCenterX)
        }

        override func mouseExited(with event: NSEvent) {
            guard Self.hovered === self else { return }
            Self.hovered = nil
            onHover?(false, nil)
        }

        private var start: CGPoint?
        private var dragging = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window == nil else { return }
            start = nil
            pendingClick = nil
            if Self.hovered === self {
                Self.hovered = nil
                onHover?(false, nil)
            }
            if dragging {
                dragging = false
                onDrag?(nil, nil, true)
            }
        }

        override func mouseDown(with event: NSEvent) {
            let flags = event.modifierFlags
            pendingClick = CapsuleClick(
                itemID: itemID,
                rightButton: false,
                controlDown: flags.contains(.control),
                optionDown: flags.contains(.option)
            )
            start = event.locationInWindow
            dragging = false
        }

        private func dragDestination(_ event: NSEvent) -> CapsuleDrag? {
            guard let start, let click = pendingClick, click.itemID == itemID,
                  !click.controlDown, !click.optionDown, let window else { return nil }
            return CapsuleDrag(start: start, point: event.locationInWindow,
                center: convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil),
                panelHeight: window.frame.height, command: event.modifierFlags.contains(.command))
        }

        override func mouseDragged(with event: NSEvent) {
            let destination = dragDestination(event)
            guard dragging || destination != nil else { return }
            dragging = true
            onDrag?(destination, slotScreenCenterX, false)
        }

        override func mouseUp(with event: NSEvent) {
            guard start != nil else { return }
            let destination = dragging ? dragDestination(event) : nil
            self.start = nil
            if dragging {
                pendingClick = nil
                dragging = false
                onDrag?(destination, slotScreenCenterX, true)
            } else {
                finishClick(event, rightButton: false)
            }
        }

        override func rightMouseDown(with event: NSEvent) {
            guard start == nil else { return }
            pendingClick = CapsuleClick(
                itemID: itemID,
                rightButton: true,
                controlDown: false,
                optionDown: event.modifierFlags.contains(.option)
            )
        }

        override func rightMouseUp(with event: NSEvent) {
            guard start == nil else { return }
            finishClick(event, rightButton: true)
        }

        private func finishClick(_ event: NSEvent, rightButton: Bool) {
            let click = pendingClick
            pendingClick = nil
            let inside = bounds.contains(convert(event.locationInWindow, from: nil))
            guard let resolvedRight = click?.resolve(itemID: itemID, rightButton: rightButton, inside: inside, dragged: dragging) else {
                return
            }
            if click?.optionDown == true || event.modifierFlags.contains(.option) {
                onQuickManage?(self)
                return
            }
            onTrigger?(resolvedRight)
        }
    }
}
