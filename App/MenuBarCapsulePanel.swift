import Cocoa
import SwiftUI

/// 胶囊视图数据模型（由控制器更新，驱动 SwiftUI 丝滑渲染）
final class MenuBarCapsuleViewModel: ObservableObject {
    @Published var items: [MenuBarAppItem] = []
    @Published var hoveredItemID: String? = nil
    @Published var isScanning: Bool = false
    @Published var hasConflictingHider: Bool = false

    @Published var columns = 1
    @Published var dropID: String?
    var dragging = false
    var onReorder: ((String, Int) -> Void)?
    var onTriggerItem: ((MenuBarAppItem, Bool) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
}

/// 跟随菜单栏箭头的收纳浮窗。窗口负责尺寸，子视图只跟随内容区域缩放。
final class MenuBarCapsulePanelController: NSObject {
    let viewModel = MenuBarCapsuleViewModel()

    private var panel: NSPanel?
    private var effectView: NSVisualEffectView?

    /// 悬停在某个图标时，紧贴胶囊正下方浮出的迷你软件名小药丸
    private var tooltipPanel: NSPanel?
    private var tooltipEffectView: NSVisualEffectView?
    private var tooltipLabel: NSTextField?
    private var tooltipCenterX: CGFloat?

    private(set) var isVisible: Bool = false
    private var lastMaskKey: String = ""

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
    private static let slotSize: CGFloat = 36
    private static let slotSpacing: CGFloat = 4
    private static let horizontalPadding: CGFloat = 10
    private static let verticalPadding: CGFloat = 8
    private static let settingsButtonExtraWidth: CGFloat = 44

    func show(anchorRectInCocoa: NSRect, on screen: NSScreen) {
        ensurePanelCreated()
        guard let panel = panel else { return }

        let (targetSize, cornerRadius) = preferredMetrics(on: screen)
        let finalFrame = MenuBarOrganizerLogic.computeCapsuleFrame(
            capsuleSize: targetSize,
            anchorRectInCocoa: anchorRectInCocoa,
            screenFrame: screen.frame,
            screenVisibleFrame: screen.visibleFrame,
            safeTopInset: screen.safeAreaInsets.top,
            verticalGap: 4
        )

        updatePanelSizeAndMask(size: finalFrame.size, cornerRadius: cornerRadius)

        let wasVisible = isVisible
        isVisible = true
        panel.setFrame(finalFrame, display: true)
        if !wasVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.13
                panel.animator().alphaValue = 1
            }
        }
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
            verticalGap: 4
        )
        updatePanelSizeAndMask(size: finalFrame.size, cornerRadius: cornerRadius)
        panel.setFrame(finalFrame, display: true)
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
        guard let panel = panel else { return }

        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.12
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

    func containsScreenPoint(_ cocoaPoint: NSPoint) -> Bool {
        guard isVisible, let panel = panel else { return false }
        return panel.frame.insetBy(dx: -8, dy: -8).contains(cocoaPoint)
    }

    func updateHoverTooltip(for item: MenuBarAppItem?, slotScreenCenterX: CGFloat?) {
        guard isVisible, let item = item, let panel = panel else {
            hideTooltip()
            return
        }
        ensureTooltipCreated()
        guard let tip = tooltipPanel, let lbl = tooltipLabel, let fx = tooltipEffectView else { return }
        tooltipCenterX = slotScreenCenterX

        lbl.stringValue = item.displayLabel
        lbl.sizeToFit()
        let maxAllowedWidth = min(360, (panel.screen?.frame.width ?? 1200) - 24)
        let width = min(ceil(lbl.frame.width) + 20, maxAllowedWidth)
        let height: CGFloat = 24
        let size = NSSize(width: max(width, 54), height: height)

        let centerX = slotScreenCenterX ?? panel.frame.midX
        var x = round(centerX - size.width / 2)
        if let screenFrame = panel.screen?.frame {
            x = min(max(x, screenFrame.minX + 10), screenFrame.maxX - 10 - size.width)
        }
        let y = round(panel.frame.minY - height - 6)

        tip.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        fx.frame = NSRect(origin: .zero, size: size)
        fx.maskImage = NSVisualEffectView.roundedMaskImage(size: size, cornerRadius: height / 2)
        lbl.frame = NSRect(x: 10, y: (height - lbl.frame.height) / 2, width: size.width - 20, height: lbl.frame.height)
        tip.orderFrontRegardless()
    }

    private func hideTooltip() {
        tooltipPanel?.orderOut(nil)
    }

    func refreshTooltip() {
        guard tooltipPanel?.isVisible == true else { return }
        updateHoverTooltip(for: viewModel.items.first { $0.id == viewModel.hoveredItemID }, slotScreenCenterX: tooltipCenterX)
    }

    // MARK: - 面板构建与尺寸计算

    private func preferredMetrics(on screen: NSScreen? = nil) -> (NSSize, CGFloat) {
        needsReposition = false
        let count = viewModel.items.count
        if count == 0 {
            let width: CGFloat = viewModel.hasConflictingHider ? 330 : 286
            let height: CGFloat = viewModel.hasConflictingHider ? 56 : 44
            return (NSSize(width: width, height: height), height / 2)
        }

        let cols = rowMode.columns(count: count, availableWidth: screen?.visibleFrame.width ?? 1440)
        if viewModel.columns != cols { viewModel.columns = cols }
        let rows = (count + cols - 1) / cols
        let iconsWidth = CGFloat(cols) * Self.slotSize + CGFloat(max(cols - 1, 0)) * Self.slotSpacing
        let rawWidth = Self.horizontalPadding * 2 + iconsWidth + Self.settingsButtonExtraWidth
        let minWidth: CGFloat = viewModel.hasConflictingHider ? 300 : 128
        let width = max(rawWidth, minWidth)

        let iconsHeight = CGFloat(rows) * Self.slotSize + CGFloat(max(rows - 1, 0)) * Self.slotSpacing
        let conflictExtra: CGFloat = viewModel.hasConflictingHider ? 20 : 0
        let height = Self.verticalPadding * 2 + iconsHeight + conflictExtra
        let radius: CGFloat = rows == 1 ? 19 : 18
        return (NSSize(width: width, height: height), radius)
    }

    private func ensurePanelCreated() {
        guard panel == nil else { return }

        let initialRect = NSRect(x: 0, y: 0, width: 286, height: 44)
        let p = NSPanel(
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
            if !inside { self?.hideTooltip() }
            self?.viewModel.onHoverChanged?(inside)
        }

        let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialRect.size))
        fx.autoresizingMask = [.width, .height]
        fx.material = .popover
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 22
        fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.7
        fx.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        fx.maskImage = NSVisualEffectView.roundedMaskImage(size: initialRect.size, cornerRadius: 22)

        let host = NSHostingView(rootView: MenuBarCapsuleRootView(
            vm: viewModel,
            onSlotHoverFrame: { [weak self] item, screenCenterX in
                self?.updateHoverTooltip(for: item, slotScreenCenterX: screenCenterX)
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
            contentRect: NSRect(x: 0, y: 0, width: 80, height: 24),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let fx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 80, height: 24))
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 12
        fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.6
        fx.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor

        let lbl = NSTextField(labelWithString: "")
        lbl.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        lbl.textColor = .labelColor
        lbl.alignment = .center
        lbl.lineBreakMode = .byTruncatingTail
        fx.addSubview(lbl)
        p.contentView = fx

        self.tooltipPanel = p
        self.tooltipEffectView = fx
        self.tooltipLabel = lbl
    }

    private func updatePanelSizeAndMask(size: NSSize, cornerRadius: CGFloat) {
        let key = "\(Int(ceil(size.width)))x\(Int(ceil(size.height)))-\(Int(cornerRadius * 10))"
        // 手动修改子视图再改父视图会把尺寸差应用两次，单排切双排时会裁掉图标。
        if panel?.frame.size != size { panel?.setContentSize(size) }
        effectView?.layer?.cornerRadius = cornerRadius
        if lastMaskKey != key {
            lastMaskKey = key
            effectView?.maskImage = NSVisualEffectView.roundedMaskImage(size: size, cornerRadius: cornerRadius)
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

// MARK: - SwiftUI 真胶囊内容视图

struct MenuBarCapsuleRootView: View {
    @ObservedObject var vm: MenuBarCapsuleViewModel
    let onSlotHoverFrame: (MenuBarAppItem?, CGFloat?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if vm.items.isEmpty {
                emptyGuideView
            } else {
                HStack(alignment: .center, spacing: 7) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 4), count: vm.columns),
                              alignment: .leading, spacing: 4) {
                        ForEach(vm.items) { item in slotView(for: item) }
                    }
                    .frame(width: CGFloat(vm.columns * 40 - 4))

                    Divider()
                        .frame(height: 18)
                        .opacity(0.35)

                    Button {
                        vm.onOpenSettings?()
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 29, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L("管理菜单栏图标", "Manage main bar & capsule"))
                }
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
                .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func slotView(for item: MenuBarAppItem) -> some View {
        CapsuleAppSlotView(
            item: item,
            isHovered: vm.hoveredItemID == item.id,
            isTarget: vm.dropID == item.id,
            onDrag: { delta, ended in
                vm.dragging = !ended
                onSlotHoverFrame(nil, nil)
                defer {
                    if ended {
                        vm.dropID = nil
                    }
                }
                guard let source = vm.items.firstIndex(where: { $0.id == item.id }) else { return }
                let col = source % vm.columns + Int((delta.width / 40).rounded())
                let row = source / vm.columns - Int((delta.height / 40).rounded())
                let target = row * vm.columns + col
                guard col >= 0, col < vm.columns, vm.items.indices.contains(target) else {
                    vm.dropID = nil
                    return
                }
                vm.dropID = vm.items[target].id
                if ended { vm.onReorder?(item.id, target) }
            },
            onHover: { inside, centerX in
                if inside {
                    vm.hoveredItemID = item.id
                    onSlotHoverFrame(item, centerX)
                } else if vm.hoveredItemID == item.id {
                    vm.hoveredItemID = nil
                    onSlotHoverFrame(nil, nil)
                }
            },
            onTrigger: { rightClick in
                onSlotHoverFrame(nil, nil)
                vm.onTriggerItem?(item, rightClick)
            }
        )
    }

    private var emptyGuideView: some View {
        HStack(spacing: 8) {
            Image(systemName: "menubar.arrow.up.rectangle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
            Text(vm.isScanning
                 ? L("正在识别菜单栏图标…", "Scanning icons…")
                 : L("点右侧齿轮添加图标", "Use settings to add icons"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                vm.onOpenSettings?()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(L("打开菜单栏设置", "Open Menu Bar Settings"))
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
                        .offset(x: compact ? 5 : 4, y: compact ? -2 : -4)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder private func mark(_ state: StatusIndicator) -> some View {
        switch state {
        case .unread(.some(let number)):
            let h: CGFloat = compact ? 12 : 15
            Text(number)
                .font(.system(size: compact ? 8.5 : 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, compact ? 2.5 : 3.5)
                .frame(minWidth: h, minHeight: h)
                .background(Color(red: 0.91, green: 0.12, blue: 0.19), in: Capsule())
        case .unread(nil): Circle().fill(.red).frame(width: 9, height: 9)
        case .connected: Circle().fill(.green).frame(width: 9, height: 9)
        case .disconnected: Circle().fill(.gray).frame(width: 9, height: 9)
        case .syncing, .paused:
            Image(systemName: state == .syncing ? "arrow.triangle.2.circlepath" : "pause.fill")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 13, height: 13)
                .background(state == .syncing ? Color.blue : Color.orange, in: Circle())
        }
    }
}

/// 单个应用图标槽位：29×29 高清应用图标 + 悬停柔和圆形底光微放大 + 原生左右键捕获
private struct CapsuleAppSlotView: View {
    let item: MenuBarAppItem
    let isHovered: Bool
    let isTarget: Bool
    let onDrag: (CGSize, Bool) -> Void
    let onHover: (Bool, CGFloat?) -> Void
    let onTrigger: (Bool) -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isTarget ? Color.accentColor.opacity(0.35) : isHovered ? Color.primary.opacity(0.10) : Color.clear)

            StatusAppIcon(item: item, size: 29)
                .scaleEffect(isHovered ? 1.12 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovered)

            CapsuleMouseCatcher(itemID: item.id, onHover: onHover, onTrigger: onTrigger, onDrag: onDrag)
        }
        .frame(width: 36, height: 36)
        .accessibilityLabel(item.displayLabel)
    }
}

/// 精准捕获左键点击、右键点击和悬停中心 X 坐标（支持非激活面板首击直达）
private struct CapsuleMouseCatcher: NSViewRepresentable {
    let itemID: String
    let onHover: (Bool, CGFloat?) -> Void
    let onTrigger: (Bool) -> Void

    let onDrag: (CGSize, Bool) -> Void

    func makeNSView(context: Context) -> CatcherNSView {
        let v = CatcherNSView()
        v.itemID = itemID
        v.onDrag = onDrag
        v.onHover = onHover
        v.onTrigger = onTrigger
        return v
    }

    func updateNSView(_ nsView: CatcherNSView, context: Context) {
        nsView.itemID = itemID
        nsView.onDrag = onDrag
        nsView.onHover = onHover
        nsView.onTrigger = onTrigger
    }

    final class CatcherNSView: NSView {
        var itemID = ""
        private var pendingClick: CapsuleClick?
        var onHover: ((Bool, CGFloat?) -> Void)?
        var onTrigger: ((Bool) -> Void)?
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

        override func mouseEntered(with event: NSEvent) {
            let centerInWin = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
            let centerOnScreen = window?.convertPoint(toScreen: centerInWin).x
            onHover?(true, centerOnScreen)
        }

        override func mouseExited(with event: NSEvent) {
            onHover?(false, nil)
        }

        var onDrag: ((CGSize, Bool) -> Void)?
        private var start: CGPoint?
        private var dragging = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // 拖拽排序中途目标图标卸载时强制复位 dragging，防止胶囊永久无法自动收起
            if window == nil && dragging {
                start = nil
                pendingClick = nil
                dragging = false
                onDrag?(.zero, true)
            }
        }

        override func mouseDown(with event: NSEvent) {
            pendingClick = CapsuleClick(itemID: itemID, rightButton: false, controlDown: event.modifierFlags.contains(.control))
            start = event.locationInWindow
            dragging = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start, pendingClick?.controlDown != true else { return }
            let delta = CGSize(width: event.locationInWindow.x - start.x, height: event.locationInWindow.y - start.y)
            guard dragging || hypot(delta.width, delta.height) > 4 else { return }
            dragging = true
            onDrag?(delta, false)
        }

        override func mouseUp(with event: NSEvent) {
            guard let start else { return }
            self.start = nil
            if dragging {
                pendingClick = nil
                dragging = false
                onDrag?(CGSize(width: event.locationInWindow.x - start.x, height: event.locationInWindow.y - start.y), true)
            } else {
                finishClick(event, rightButton: false)
            }
        }

        override func rightMouseDown(with event: NSEvent) {
            guard start == nil else { return }
            pendingClick = CapsuleClick(itemID: itemID, rightButton: true, controlDown: false)
        }

        // 等原始右键松开再转发，避免真实的 mouseUp 关闭刚弹出的第三方菜单。
        override func rightMouseUp(with event: NSEvent) {
            guard start == nil else { return }
            finishClick(event, rightButton: true)
        }

        private func finishClick(_ event: NSEvent, rightButton: Bool) {
            let click = pendingClick
            pendingClick = nil
            let inside = bounds.contains(convert(event.locationInWindow, from: nil))
            if let rightClick = click?.resolve(itemID: itemID, rightButton: rightButton, inside: inside, dragged: dragging) {
                onTrigger?(rightClick)
            }
        }
    }
}
