import SwiftUI

// 只在当前窗口内识别拖动。用同一坐标系记录分组和图标，落在图标上时优先按图标排序。
private struct BarTarget: Hashable {
    let section: MenuBarItemPlacement
    let id: String?
}

private struct BarFrames: PreferenceKey {
    static let defaultValue: [BarTarget: CGRect] = [:]
    static func reduce(value: inout [BarTarget: CGRect], nextValue: () -> [BarTarget: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private extension View {
    @ViewBuilder func acceptOrganizerClick() -> some View {
        if #available(macOS 15, *) { allowsWindowActivationEvents(true) }
        else { self }
    }

    func barTarget(_ section: MenuBarItemPlacement, id: String? = nil) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: BarFrames.self, value: [
                BarTarget(section: section, id: id): proxy.frame(in: .named("organizerBoard"))
            ])
        })
    }
}

struct MenuBarSettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel
    @ObservedObject private var proGate = ProGate.shared
    @AppStorage("sparkdot.organizer.viewMode") private var listMode = false
    @State private var search = ""
    @State private var showHidden = false
    @State private var hover: String?
    @State private var frames = BarFrames.defaultValue
    @GestureState private var drag: (item: MenuBarAppItem, point: CGPoint)?

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var useList: Bool { listMode || !query.isEmpty }

    /// 统计同 bundleID 拥有的菜单栏状态项数量，多图标应用自动露出各自的状态副标题以便区分
    private var bundleCounts: [String: Int] {
        var map: [String: Int] = [:]
        for item in vm.menuBarScannedItems {
            map[item.bundleID, default: 0] += 1
        }
        return map
    }

    private func visible(_ section: MenuBarItemPlacement) -> [MenuBarAppItem] {
        let items = vm.items(in: section)
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.displayLabel.localizedStandardContains(query) ||
            $0.bundleID.localizedStandardContains(query) ||
            $0.hostAppURL?.deletingPathExtension().lastPathComponent.localizedStandardContains(query) == true
        }
    }

    private func target(at point: CGPoint) -> BarTarget? {
        let hits = frames.filter { $0.value.contains(point) }
        return hits.keys.first { $0.id != nil } ?? hits.keys.first
    }

    private var destination: BarTarget? { drag.flatMap { target(at: $0.point) } }

    private var actionHint: String {
        if useList { return L("从右侧菜单切换每个图标的位置。", "Choose a location for each icon.") }
        if let drag, let destination, destination.section != vm.placement(of: drag.item) {
            return L("松开将「\(drag.item.appName)」放入「\(destination.section.title)」",
                     "Drop \(drag.item.appName) in \(destination.section.title)")
        }
        if let hover, let item = vm.menuBarScannedItems.first(where: { $0.id == hover }), drag == nil {
            return vm.placement(of: item) == .capsule
                ? L("点击将「\(item.appName)」移到顶部常驻末尾", "Click to pin \(item.appName) at the end of menu bar")
                : L("点击将「\(item.appName)」收进下方浮窗末尾", "Click to tuck \(item.appName) into tray")
        }
        return L("点击换栏，拖动排序，右键隐藏。", "Click to move, drag to sort, right-click to hide.")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !vm.menuBarEnabled {
                    disabledHeroCard
                } else {
                    if !vm.accessibilityEnabled {
                        permissionBanner
                    } else {
                        if vm.menuBarHasConflict {
                            Label(L("检测到另一个菜单栏隐藏工具正在运行，建议先关闭以免互相挤压。", "Another menu bar organizer is active."),
                                  systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(.orange)
                        }
                        toolbarRow
                        if vm.menuBarScannedItems.isEmpty {
                            emptyScanCard
                        } else if !query.isEmpty {
                            searchResultsCard
                        } else {
                            organizerBoard
                        }
                    }
                    behaviorSettingsCard
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 2)
            .padding(.bottom, 18)
        }
        .onDisappear { vm.cancelPendingTaps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)) { _ in
            vm.cancelPendingTaps(showNotice: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            vm.cancelPendingTaps(showNotice: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if vm.menuBarEnabled && vm.menuBarMovingItemID == nil { vm.refreshMenuBarItems() }
        }
    }

    // MARK: - 未开启与权限引导

    private var disabledHeroCard: some View {
        HStack(spacing: 14) {
            Image(nsImage: OrganizerGlyph.sidebar)
                .renderingMode(.template)
                .resizable()
                .frame(width: 22, height: 22)
                .foregroundStyle(Color.accentColor)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(L("保持顶部菜单栏清爽", "Keep Your Menu Bar Clean"))
                    .font(.system(size: 14, weight: .semibold))
                Text(L("把不常用的图标收进浮窗。点收纳入口就能查看，向上拖出浮窗就能放回顶栏。",
                       "Click the tray to see extra icons. Drag an icon above the tray to pin it."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !proGate.isUnlocked {
                    Text(proGate.canStartTrial
                         ? L("支持 7 天免费试用，也可直接用离线激活码解锁。", "7-day free trial available, or unlock with an offline license code.")
                         : L("7 天免费试用已结束，输入离线激活码即可继续使用。", "7-day trial ended. Enter your offline license code to continue."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            Button(proGate.isUnlocked ? L("开启收纳", "Turn On") : (proGate.canStartTrial ? L("试用 / 开启", "Try / Turn On") : L("解锁开启", "Unlock"))) {
                vm.setMenuBarEnabled(true)
            }
                .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .settingsCard()
    }

    private var permissionBanner: some View {
        HStack {
            Label(L("当前仅支持基础折叠。开启辅助功能权限后，即可可视化排列与展开浮窗。",
                    "Allow Accessibility to organize icons and open the floating tray."),
                  systemImage: "hand.raised.circle")
                .font(.callout)
            Spacer()
            Button(L("打开系统设置", "System Settings")) { vm.openAccessibilitySettings() }
        }
        .padding(15)
        .settingsCard()
    }

    private var emptyScanCard: some View {
        HStack {
            Text(vm.menuBarScanning ? L("正在识别菜单栏图标…", "Scanning…") : L("暂时没找到可收纳的第三方菜单栏图标", "No third-party icons found"))
                .foregroundStyle(.secondary)
            Spacer()
            Button(L("刷新", "Refresh")) { vm.refreshMenuBarItems() }.disabled(vm.menuBarScanning)
        }
        .padding(16)
        .settingsCard()
    }

    // MARK: - 顶部搜索与状态反馈条

    private var toolbarRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                TextField(L("搜索应用（含已隐藏）", "Find app, including hidden"), text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(L("清除搜索", "Clear search"))
                }
            }
            .padding(.horizontal, 9)
            .frame(width: 200, height: 27)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            statusMessageView

            Spacer(minLength: 4)

            Picker(L("视图", "View"), selection: $listMode) {
                Image(systemName: "square.grid.2x2").tag(false)
                Image(systemName: "list.bullet").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 68)
            .disabled(!query.isEmpty)
            .help(L("切换图标网格与列表视图", "Switch between grid and list view"))

            Button {
                vm.refreshMenuBarItems()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(vm.menuBarScanning || vm.menuBarMovingItemID != nil)
            .help(L("刷新菜单栏图标", "Refresh menu bar icons"))
        }
        .frame(minHeight: 34)
        .acceptOrganizerClick()
    }

    @ViewBuilder private var statusMessageView: some View {
        if let id = vm.menuBarMovingItemID, let item = vm.menuBarScannedItems.first(where: { $0.id == id }) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L("正在移动「\(item.appName)」…", "Moving \(item.appName)…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if let next = vm.pendingTaps.first {
            HStack(spacing: 6) {
                Text(L("等待移动「\(next.item.appName)」", "Waiting to move \(next.item.appName)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(L("取消", "Cancel")) { vm.cancelPendingTaps() }
                    .font(.caption)
                    .buttonStyle(.link)
            }
        } else if let notice = vm.menuBarQueueNotice {
            HStack(spacing: 5) {
                Text(notice).font(.callout).lineLimit(2).foregroundStyle(.secondary)
                Button { vm.menuBarQueueNotice = nil } label: { Image(systemName: "xmark.circle.fill").font(.caption) }
                    .buttonStyle(.plain)
            }
        } else if let failure = vm.placementFailure {
            HStack(spacing: 6) {
                Text(failure.message).font(.callout).lineLimit(2).foregroundStyle(.orange)
                Button(L("重试", "Retry")) { vm.retryPlacement() }.font(.caption).buttonStyle(.link)
                Button { vm.placementFailure = nil } label: { Image(systemName: "xmark.circle.fill").font(.caption) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 8) {
                if vm.undoPlacement != nil {
                    Button { vm.undoLastPlacement() } label: {
                        Label(L("撤销", "Undo"), systemImage: "arrow.uturn.backward")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.link)
                    .disabled(vm.menuBarMovingItemID != nil)
                }
                Text(actionHint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    // MARK: - 主整理面板（上方横向拟真顶栏预览带 + 下方全宽收纳网格 + 折叠已隐藏区）

    private var organizerBoard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. 上方：横向拟真「顶部菜单栏（始终显示）」预览带
            pinnedMenuBarPreviewSection
                .padding(.horizontal, 16)
                .padding(.top, 13)
                .padding(.bottom, 12)
                .background(destination?.section == .mainBar ? Color.accentColor.opacity(0.08) : .clear,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
                .barTarget(.mainBar)

            Divider().padding(.horizontal, 16)

            // 2. 下方：全宽「展开浮窗（收纳区）」网格
            capsuleTraySection
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(destination?.section == .capsule ? Color.accentColor.opacity(0.08) : .clear,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
                .barTarget(.capsule)

            Divider().padding(.horizontal, 16)

            // 3. 底部折叠：「已隐藏」抽屉
            hiddenSection
                .padding(.horizontal, 16)
        }
        .settingsCard()
        .overlay(alignment: .topLeading) {
            if let drag {
                itemIcon(drag.item, size: 34)
                    .shadow(radius: 5, y: 2)
                    .position(drag.point)
                    .allowsHitTesting(false)
            }
        }
        .coordinateSpace(name: "organizerBoard")
        .onPreferenceChange(BarFrames.self) { frames = $0 }
        .animation(.easeInOut(duration: 0.16), value: vm.menuBarAlwaysHiddenKeys)
    }

    private var pinnedMenuBarPreviewSection: some View {
        let pinnedItems = visible(.mainBar)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                sectionHeader(.mainBar)
                Spacer()
                Text(L("顺序与屏幕顶部一致", "Matches your real menu bar left to right"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if useList {
                listRows(for: pinnedItems, in: .mainBar)
            } else {
                // 拟真顶部菜单栏轨道：左侧收纳入口示意 -> 中间真实常驻图标 -> 右侧闪点与系统控制中心方位参照
                HStack(alignment: .center, spacing: 8) {
                    liveTogglePreviewPill

                    if pinnedItems.isEmpty {
                        Text(L("点击下方图标或拖到这里，常驻在屏幕顶部", "Click or drag icons here to keep them on the menu bar"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 54)
                    } else {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 68, maximum: 84), spacing: 4)],
                            alignment: .leading,
                            spacing: 4
                        ) {
                            ForEach(pinnedItems) { item in
                                compactTile(item, section: .mainBar, iconSize: 28, cellHeight: 56)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    systemRightReferencePill
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.7)
                )
            }
        }
    }

    /// 轨道最左侧：实时反映当前所选“顶栏图标样式”（细箭头 / 圆点 / 隐形）的预览标识
    private var liveTogglePreviewPill: some View {
        VStack(spacing: 3) {
            ZStack {
                if vm.menuBarIconStyle == .invisible {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2]))
                        .frame(width: 22, height: 22)
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.accentColor.opacity(0.13))
                        .frame(width: 26, height: 24)
                    Image(nsImage: OrganizerGlyph.icon(style: vm.menuBarIconStyle, expanded: false))
                        .renderingMode(.template)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .frame(height: 26)
            Text(L("收纳位", "Tray"))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .frame(width: 42)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 轨道最右侧：淡化的闪点与控制中心剪影，帮助用户一眼定位常驻图标在屏幕顶部的相对方位
    private var systemRightReferencePill: some View {
        HStack(spacing: 7) {
            Divider().frame(height: 24).opacity(0.45)
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                    Image(systemName: "switch.2")
                        .font(.system(size: 11))
                }
                .foregroundStyle(.secondary)
                .frame(height: 26)
                Text(L("系统右侧", "System"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.trailing, 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var capsuleTraySection: some View {
        let trayItems = visible(.capsule)
        let columns = vm.menuBarRowMode.columns(count: trayItems.count,
                                                availableWidth: MenuBarOrganizerController.shared.trayScreenWidth)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                sectionHeader(.capsule)
                Spacer()
                Text(columns > 8 && !useList
                     ? L("左右滚动查看整排图标", "Scroll sideways to see the full row")
                     : L("从浮窗向上拖出可置顶，按住 ⌥ 点击可管理", "Drag above the tray to pin. ⌥-click to manage."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if trayItems.isEmpty {
                Text(L("暂无收纳图标，点击上方常驻图标即可收进这里", "No tucked icons. Click any pinned icon above to tuck it here."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [4]))
                    )
            } else if useList {
                listRows(for: trayItems, in: .capsule)
            } else {
                // 预览沿用真实浮窗的换行位置，手动单排放不下时横向查看。
                if columns > 8 {
                    ScrollView(.horizontal) {
                        trayGrid(trayItems, columns: columns)
                            .frame(width: CGFloat(columns) * 80)
                            .padding(.bottom, 7)
                    }
                } else {
                    trayGrid(trayItems, columns: columns)
                }
            }
        }
    }

    private func trayGrid(_ items: [MenuBarAppItem], columns: Int) -> some View {
        let layout = Array(repeating: GridItem(.flexible(minimum: 40), spacing: 4), count: columns)
        return LazyVGrid(columns: layout, spacing: 6) {
            ForEach(items) { item in
                compactTile(item, section: .capsule, iconSize: 32, cellHeight: 62)
            }
        }
        .frame(maxWidth: CGFloat(columns) * 100)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hiddenSection: some View {
        let hiddenCount = vm.items(in: .hidden).count
        return VStack(spacing: 0) {
            Button {
                showHidden.toggle()
            } label: {
                HStack(spacing: 7) {
                    sectionHeader(.hidden)
                    if !showHidden && hiddenCount == 0 {
                        Text(L("拖到这里，图标就不会出现在浮窗里", "Drag here to hide icons from the tray"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: showHidden ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(height: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showHidden {
                let hiddenItems = visible(.hidden)
                if hiddenItems.isEmpty {
                    Text(L("暂无彻底隐藏的图标", "No hidden icons"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .padding(.bottom, 10)
                } else if useList {
                    listRows(for: hiddenItems, in: .hidden)
                        .padding(.bottom, 10)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72, maximum: 90), spacing: 4)], spacing: 6) {
                        ForEach(hiddenItems) { item in
                            compactTile(item, section: .hidden, iconSize: 30, cellHeight: 60)
                        }
                    }
                    .padding(.bottom, 10)
                }
            }
        }
        .background(destination?.section == .hidden ? Color.accentColor.opacity(0.11) : .clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .barTarget(.hidden)
    }

    private var searchResultsCard: some View {
        let matches = MenuBarItemPlacement.allCases.filter { !visible($0).isEmpty }
        return VStack(alignment: .leading, spacing: 12) {
            if matches.isEmpty {
                Text(L("没找到匹配的应用，试试其他关键词。", "No matching apps found."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(matches, id: \.self) { section in
                VStack(alignment: .leading, spacing: 6) {
                    sectionHeader(section)
                    listRows(for: visible(section), in: section)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard()
        .disabled(vm.menuBarMovingItemID != nil)
    }

    // MARK: - 图标格子与列表行

    private func sectionHeader(_ section: MenuBarItemPlacement) -> some View {
        HStack(spacing: 6) {
            Group {
                switch section {
                case .mainBar: Image(systemName: "pin.fill").rotationEffect(.degrees(35))
                case .capsule: Image(nsImage: OrganizerGlyph.sidebar).renderingMode(.template)
                case .hidden:  Image(systemName: "eye.slash")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(section == .hidden ? Color.secondary : .accentColor)
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)

            Text(section.title)
                .font(.system(size: 13, weight: section == .hidden ? .medium : .semibold))
                .foregroundStyle(section == .hidden ? .secondary : .primary)

            Text(String(vm.items(in: section).count))
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5.5)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    @ViewBuilder private func listRows(for items: [MenuBarAppItem], in section: MenuBarItemPlacement) -> some View {
        ForEach(items) { item in
            HStack(spacing: 10) {
                itemIcon(item, size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.appName)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if let sub = item.statusSubtitle {
                        Text(sub)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Picker(item.appName, selection: Binding(get: { section }, set: { vm.setMenuBarItemPlacement(item, to: $0) })) {
                    ForEach(MenuBarItemPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 132)
                .controlSize(.small)
                .disabled(vm.menuBarMovingItemID != nil)
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder private func itemIcon(_ item: MenuBarAppItem, size: CGFloat) -> some View {
        let moving = vm.menuBarMovingItemID == item.id
        let queued = vm.pendingTaps.contains { $0.item.id == item.id }
        StatusAppIcon(item: item, size: size, compact: size <= 28)
            .opacity(moving || queued ? 0.45 : 1)
            .overlay {
                if moving {
                    ProgressView().controlSize(.small)
                } else if queued {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.accentColor)
                }
            }
    }

    private func tileSubtitle(for item: MenuBarAppItem) -> String? {
        let hasTwin = (bundleCounts[item.bundleID] ?? 1) > 1
        if hasTwin {
            return item.statusSubtitle ?? "#\(item.indexInApp + 1)"
        }
        return nil
    }

    private func compactTile(_ item: MenuBarAppItem, section: MenuBarItemPlacement, iconSize: CGFloat, cellHeight: CGFloat) -> some View {
        let next: MenuBarItemPlacement = (section == .mainBar || section == .hidden) ? .capsule : .mainBar
        let help = next == .mainBar ? L("移到顶部", "Pin to menu bar") : L("移入收纳", "Move to tray")
        let busy = vm.menuBarMovingItemID == item.id
            || vm.pendingTaps.contains { $0.item.id == item.id }
            || vm.pendingTaps.count >= 2
        let showAction = hover == item.id && drag == nil && !busy
        let sub = tileSubtitle(for: item)

        return VStack(spacing: 3) {
            itemIcon(item, size: iconSize)
                .overlay(alignment: .topTrailing) {
                    if showAction {
                        Image(systemName: next == .mainBar ? "pin.circle.fill" : "arrow.down.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .font(.system(size: 14, weight: .bold))
                            .offset(x: 5, y: -2)
                    }
                }
            Text(item.appName)
                .font(.system(size: 11.5))
                .foregroundColor(showAction ? .accentColor : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .truncationMode(.tail)
            if let sub {
                Text(sub)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 3)
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
        .frame(height: sub == nil ? cellHeight : cellHeight + 12, alignment: .top)
        .background(
            Color.accentColor.opacity(destination?.id == item.id ? 0.22 : (hover == item.id ? 0.09 : 0)),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .opacity(drag?.item.id == item.id ? 0.38 : 1)
        .contentShape(Rectangle())
        .barTarget(section, id: item.id)
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named("organizerBoard"))
                .updating($drag) { value, state, _ in
                    guard vm.menuBarMovingItemID == nil else { return }
                    state = (item, value.location)
                }
                .onEnded { value in
                    guard vm.menuBarMovingItemID == nil,
                          let hit = target(at: value.location),
                          hit.id != item.id else { return }
                    let anchor = hit.id ?? (hit.section == section ? visible(section).last?.id : nil)
                    guard anchor != item.id else { return }
                    vm.setMenuBarItemPlacement(item, to: hit.section, at: anchor)
                }
        )
        .onTapGesture { vm.tapMenuBarItem(item, from: section) }
        .acceptOrganizerClick()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { vm.tapMenuBarItem(item, from: section) }
        .help(item.displayLabel + " · " + help)
        .accessibilityLabel(item.displayLabel)
        .accessibilityHint(help)
        .onHover { inside in
            if inside { hover = item.id }
            else if hover == item.id { hover = nil }
        }
        .onDisappear { if hover == item.id { hover = nil } }
        .disabled(busy)
        .transition(.identity)
        .contextMenu {
            ForEach(MenuBarItemPlacement.allCases.filter { $0 != section }, id: \.self) { destination in
                Button(destination == .hidden ? L("隐藏此图标", "Hide Icon") : destination.title) {
                    vm.setMenuBarItemPlacement(item, to: destination)
                }
                .disabled(vm.menuBarMovingItemID != nil)
            }
        }
    }

    // MARK: - 浮窗和顶栏设置

    private var behaviorSettingsCard: some View {
        VStack(spacing: 10) {
            controlPair {
                triggerControls
            } trailing: {
                rowControls
            }
            Divider()
            controlPair {
                iconStyleControls
            } trailing: {
                shortcutControls
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .settingsCard()
    }

    private func controlPair<First: View, Second: View>(
        @ViewBuilder _ first: () -> First, @ViewBuilder trailing: () -> Second
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                first()
                Spacer(minLength: 6)
                trailing()
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) { first() }
                HStack(spacing: 10) { trailing() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var triggerControls: some View {
        Text(L("触发方式", "Trigger"))
            .font(.system(size: 12.5, weight: .medium))
        Picker(L("触发方式", "Trigger"), selection: Binding(get: { vm.menuBarHoverToExpand }, set: vm.setMenuBarHoverToExpand)) {
            Text(L("悬停即开", "Hover")).tag(true)
            Text(L("点击展开", "Click")).tag(false)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(width: 132)

        if vm.menuBarHoverToExpand {
            Picker(L("收起", "Auto-hide"), selection: Binding(get: { vm.menuBarAutoHideDelay }, set: vm.setMenuBarAutoHideDelay)) {
                ForEach(MenuBarAutoHideDelay.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .frame(width: 124)
            .controlSize(.small)
            .help(L("鼠标移开浮窗后自动收起的等待时间", "Delay before closing after pointer leaves"))
        }
    }

    @ViewBuilder private var rowControls: some View {
        Text(L("浮窗行数", "Rows"))
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
        Picker(L("浮窗行数", "Rows"), selection: Binding(get: { vm.menuBarRowMode }, set: vm.setRowMode)) {
            ForEach(MenuBarRowMode.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(width: 156)
    }

    @ViewBuilder private var iconStyleControls: some View {
        Text(L("顶栏图标", "Bar Icon"))
            .font(.system(size: 12.5, weight: .medium))
        Picker(L("顶栏图标", "Bar Icon"), selection: Binding(get: { vm.menuBarIconStyle }, set: vm.setMenuBarIconStyle)) {
            ForEach(MenuBarToggleIconStyle.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(width: 156)

        Button(vm.menuBarIconStyle == .invisible
               ? L("重置隐形入口位置", "Reset Invisible Target")
               : L("找回收纳图标", "Reset Icon Position")) {
            vm.resetMenuBarDividerPosition()
        }
        .controlSize(.small)
        .disabled(vm.menuBarMovingItemID != nil)
        .help(L("把收纳入口移回闪点图标旁，保留当前分组和快捷键", "Reset tray icon position beside SparkDot"))
    }

    @ViewBuilder private var shortcutControls: some View {
        Text(L("快捷键", "Shortcut"))
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
        HotkeyRecorderField(combo: vm.hotkeys[.menuBar]) { combo in
            DispatchQueue.main.async { vm.setHotkey(combo, for: .menuBar) }
        }
        .frame(width: 132, height: 24)
        .help(L("全屏或任意桌面下一键展开收纳浮窗，支持方向键选择、回车打开", "Open tray anywhere with arrow keys & Return"))

        if vm.hotkeys[.menuBar] != HotkeyAction.menuBar.defaultCombo {
            Button(L("用 ⌃⌘B", "Use ⌃⌘B")) {
                vm.resetHotkey(.menuBar)
            }
            .controlSize(.small)
        }
    }
}
