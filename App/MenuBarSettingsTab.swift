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
    @AppStorage("sparkdot.organizer.display") private var layoutChoice = 3
    @State private var search = ""
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var display: Int {
        if !query.isEmpty { return 2 }
        return layoutChoice == 3 ? (vm.menuBarScannedItems.count >= 12 ? 1 : 0) : layoutChoice
    }
    private func visible(_ section: MenuBarItemPlacement) -> [MenuBarAppItem] {
        let items = vm.items(in: section)
        guard !query.isEmpty else { return items }
        return items.filter { $0.displayLabel.localizedStandardContains(query) ||
            $0.bundleID.localizedStandardContains(query) || $0.hostAppURL?.deletingPathExtension().lastPathComponent.localizedStandardContains(query) == true }
    }
    @State private var showHidden = false
    @State private var showOptions = false
    @State private var hover: String?
    @State private var frames = BarFrames.defaultValue
    @GestureState private var drag: (item: MenuBarAppItem, point: CGPoint)?

    private func target(at point: CGPoint) -> BarTarget? {
        let hits = frames.filter { $0.value.contains(point) }
        return hits.keys.first { $0.id != nil } ?? hits.keys.first
    }

    private var destination: BarTarget? { drag.flatMap { target(at: $0.point) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !vm.menuBarEnabled {
                    HStack(spacing: 14) {
                        Image(systemName: "menubar.rectangle").font(.title2)
                        Text(L("打开图标收纳，把不常用的图标放到第二排。", "Turn on the organizer to move icons to a second row."))
                        Spacer()
                        Button(L("开启收纳", "Turn On")) { vm.setMenuBarEnabled(true) }
                    }.padding(18).settingsCard()
                } else {
                    if !vm.accessibilityEnabled {
                        HStack {
                            Text(L("现在只能折叠图标。允许辅助功能后就能在这里整理。", "Allow Accessibility to organize your menu bar icons."))
                            Spacer()
                            Button(L("打开系统设置", "System Settings")) { vm.openAccessibilitySettings() }
                        }.padding(16).settingsCard()
                    } else {
                        if vm.menuBarHasConflict {
                            Label(L("另一个工具正在隐藏菜单栏图标，可能影响收纳。", "Another menu bar organizer is active."), systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                        HStack(spacing: 10) {
                            HStack(spacing: 6) {
                                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                                TextField(L("搜索应用，含已隐藏", "Find app, including hidden"), text: $search)
                                    .textFieldStyle(.plain)
                                if !search.isEmpty {
                                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("清除搜索", "Clear search"))
                                }
                            }.padding(.horizontal, 10).frame(height: 29)
                                .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
                            Text(L("页面布局", "Layout")).foregroundStyle(.secondary)
                            Picker(L("页面布局", "Layout"), selection: $layoutChoice) {
                                Text(L("自动", "Auto")).tag(3)
                                Text(L("图标", "Icons")).tag(0)
                                Text(L("双栏", "Columns")).tag(1)
                                Text(L("列表", "List")).tag(2)
                            }.labelsHidden().pickerStyle(.segmented).frame(width: 235)
                                .disabled(!query.isEmpty)
                        }
                        controls
                        if vm.menuBarScannedItems.isEmpty {
                            HStack {
                                Text(vm.menuBarScanning ? L("正在查找图标…", "Scanning…") : L("暂时没找到可收纳的图标", "No icons found"))
                                Spacer()
                                Button(L("刷新", "Refresh")) { vm.refreshMenuBarItems() }.disabled(vm.menuBarScanning)
                            }.padding(18).settingsCard()
                        } else {
                            if !query.isEmpty {
                                let matches = MenuBarItemPlacement.allCases.filter { !visible($0).isEmpty }
                                VStack(alignment: .leading, spacing: 12) {
                                    if matches.isEmpty {
                                        Text(L("没找到这个应用，试试其他名称。", "No matches. Try another name."))
                                            .foregroundStyle(.secondary)
                                    }
                                    ForEach(matches, id: \.self) { section in grid(section) }
                                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).settingsCard()
                                    .disabled(vm.menuBarMovingItemID != nil)
                            } else {
                                board
                            }
                        }
                    }
                    options
                }
            }.padding(.horizontal, 28).padding(.top, 3).padding(.bottom, 22)
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if vm.menuBarEnabled && vm.menuBarMovingItemID == nil { vm.refreshMenuBarItems() }
        }
    }

    private var controls: some View {
        HStack {
            if let failure = vm.placementFailure {
                Text(failure.message).font(.callout).lineLimit(2).foregroundStyle(.secondary)
                Button(L("重试", "Retry")) { vm.retryPlacement() }.buttonStyle(.link)
                Button { vm.placementFailure = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("关闭提示", "Dismiss"))
            } else {
                if vm.undoPlacement != nil {
                    Button { vm.undoLastPlacement() } label: {
                        Label(L("撤销", "Undo"), systemImage: "arrow.uturn.backward")
                    }.buttonStyle(.link).disabled(vm.menuBarMovingItemID != nil)
                }
                Text(display == 2 ? L("从菜单选择图标的位置。", "Choose a location for each icon.") :
                        L("点图标切换位置，拖动排序，右键隐藏。", "Click to move, drag to reorder, right-click to hide."))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            Button { vm.refreshMenuBarItems() } label: {
                Label(L("刷新", "Refresh"), systemImage: "arrow.clockwise")
            }.buttonStyle(.link).disabled(vm.menuBarScanning || vm.menuBarMovingItemID != nil)
        }.frame(minHeight: 30).acceptOrganizerClick()
    }

    private var board: some View {
        VStack(spacing: 0) {
            if display == 1 {
                // 数量差距大时，较少的一组收窄到两列，给另一组多留两列。
                let main = vm.items(in: .mainBar).count
                let folded = vm.items(in: .capsule).count
                HStack(alignment: .top, spacing: 10) {
                    group(.mainBar).frame(width: main <= 6 && folded >= max(7, main * 2) ? 174 : nil)
                    Divider()
                    group(.capsule).frame(width: folded <= 6 && main >= max(7, folded * 2) ? 174 : nil)
                }
            } else {
                group(.mainBar)
                Divider()
                group(.capsule)
            }
            Divider()
            VStack(spacing: 0) {
                Button { showHidden.toggle() } label: {
                    HStack {
                        groupTitle(.hidden)
                        Spacer()
                        Image(systemName: showHidden ? "chevron.up" : "chevron.down").font(.caption)
                    }.frame(height: 43).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                if showHidden { grid(.hidden).padding(.bottom, 12) }
            }
            .background(destination?.section == .hidden ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
            .barTarget(.hidden)
        }
        .padding(.horizontal, 16).settingsCard()
        .overlay(alignment: .topLeading) {
            if let drag {
                icon(drag.item, size: 41).shadow(radius: 4, y: 2)
                    .position(drag.point).allowsHitTesting(false)
            }
        }
        .coordinateSpace(name: "organizerBoard")
        .onPreferenceChange(BarFrames.self) { frames = $0 }
        .disabled(vm.menuBarMovingItemID != nil)
        .animation(.easeInOut(duration: 0.18), value: vm.menuBarCustomOrderKeys)
        .animation(.easeInOut(duration: 0.18), value: vm.menuBarAlwaysHiddenKeys)
    }

    private func groupTitle(_ section: MenuBarItemPlacement) -> some View {
        HStack(spacing: 7) {
            Group {
                switch section {
                case .mainBar: Image(systemName: "pin.fill").rotationEffect(.degrees(35))
                case .capsule: Image(nsImage: OrganizerGlyph.expand).renderingMode(.template)
                case .hidden: Image(systemName: "eye.slash")
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(section == .hidden ? Color.secondary : .accentColor)
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
            Text(section.title).fontWeight(section == .hidden ? .regular : .semibold)
            Text(String(vm.items(in: section).count)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private func group(_ section: MenuBarItemPlacement) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            groupTitle(section)
            grid(section)
            if display == 1 { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: display == 1 ? .infinity : nil, alignment: .topLeading)
        .padding(.vertical, 13)
        .background(destination?.section == section ? Color.accentColor.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .barTarget(section)
    }

    @ViewBuilder private func grid(_ section: MenuBarItemPlacement) -> some View {
        let items = visible(section)
        if items.isEmpty {
            Text(section == .hidden ? L("暂无隐藏的图标", "No hidden icons") : L("把图标拖到这里", "Drop icons here"))
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 62)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(dash: [4])))
        } else if display == 2 {
            ForEach(items) { item in
                HStack {
                    icon(item, size: 25)
                    Text(item.displayLabel).lineLimit(1)
                    Spacer()
                    Picker(item.appName, selection: Binding(get: { section }, set: { vm.setMenuBarItemPlacement(item, to: $0) })) {
                        ForEach(MenuBarItemPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 138).controlSize(.small)
                }.padding(.vertical, 3)
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76, maximum: 100), spacing: 3)], spacing: 4) {
                ForEach(items) { item in tile(item, section: section) }
            }
        }
    }

    @ViewBuilder private func icon(_ item: MenuBarAppItem, size: CGFloat) -> some View {
        if vm.menuBarMovingItemID == item.id {
            ProgressView().controlSize(.small).frame(width: size, height: size)
        } else {
            Image(nsImage: MenuBarScanner.shared.icon(for: item)).resizable()
                .aspectRatio(contentMode: .fit).frame(width: size, height: size)
        }
    }

    private func tile(_ item: MenuBarAppItem, section: MenuBarItemPlacement) -> some View {
        let next: MenuBarItemPlacement = section == .mainBar || section == .hidden ? .capsule : .mainBar
        let help = next == .mainBar ? L("移到顶部", "Move to menu bar") : L("移入收纳", "Move to tray")
        let showAction = hover == item.id && drag == nil && vm.menuBarMovingItemID == nil
        return VStack(spacing: 4) {
            icon(item, size: 38)
                .overlay(alignment: .topTrailing) {
                    if showAction {
                        Image(systemName: next == .mainBar ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                            .symbolRenderingMode(.palette).foregroundStyle(.white, Color.accentColor)
                            .font(.system(size: 16, weight: .bold))
                            .offset(x: 5, y: -2)
                    }
                }
            Text(showAction ? help : item.appName)
                .font(.system(size: 12, weight: showAction ? .semibold : .regular))
                .foregroundColor(showAction ? .accentColor : .primary).lineLimit(2)
                .multilineTextAlignment(.center).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity).frame(height: 70, alignment: .top).padding(.top, 3)
        .background(Color.accentColor.opacity(destination?.id == item.id ? 0.22 : hover == item.id ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 10))
        .opacity(drag?.item.id == item.id ? 0.4 : 1)
        .contentShape(Rectangle())
        .barTarget(section, id: item.id)
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("organizerBoard"))
            .updating($drag) { value, state, _ in state = (item, value.location) }
            .onEnded { value in
                guard let hit = target(at: value.location), hit.id != item.id else { return }
                // 松在本组空白处时移到末尾，搜索时只针对可见的最后一个图标。
                let anchor = hit.id ?? (hit.section == section ? visible(section).last?.id : nil)
                guard anchor != item.id else { return }
                vm.setMenuBarItemPlacement(item, to: hit.section, at: anchor)
            }
        )
        .onTapGesture { vm.setMenuBarItemPlacement(item, to: next) }
        .acceptOrganizerClick()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { vm.setMenuBarItemPlacement(item, to: next) }
        .help(item.displayLabel + " · " + help)
        .accessibilityLabel(item.displayLabel)
        .accessibilityHint(help)
        .onHover { inside in
            if inside { hover = item.id }
            else if hover == item.id { hover = nil }
        }
        .onDisappear { if hover == item.id { hover = nil } }
        .contextMenu {
            ForEach(MenuBarItemPlacement.allCases.filter { $0 != section }, id: \.self) { destination in
                Button(destination == .hidden ? L("隐藏", "Hide") : destination.title) {
                    vm.setMenuBarItemPlacement(item, to: destination)
                }
            }
        }
    }

    @ViewBuilder private var options: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("展开方式", "Open with"))
                    Text(vm.menuBarHoverToExpand ? L("悬停预览，点击固定，再点收起。", "Hover to preview, click to pin, click again to close.") :
                        L("点顶部箭头展开，再点一次收起。", "Click the arrow to open or close."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Picker(L("展开方式", "Open with"), selection: Binding(get: { vm.menuBarHoverToExpand }, set: vm.setMenuBarHoverToExpand)) {
                    Text(L("点击", "Click")).tag(false)
                    Text(L("悬停", "Hover")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 126)
            }
            Divider()
            HStack {
                Text(L("顶部展开行数", "Pop-up rows"))
                Spacer()
                Picker(L("顶部展开行数", "Pop-up rows"), selection: Binding(get: { vm.menuBarRowMode }, set: vm.setRowMode)) {
                    ForEach(MenuBarRowMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 186)
            }
        }.padding(.horizontal, 17).padding(.vertical, 12).settingsCard()
        DisclosureGroup(isExpanded: $showOptions) {
            VStack(spacing: 14) {
                if vm.menuBarHoverToExpand {
                    Picker(L("移开后收起", "Hide after leaving"), selection: Binding(get: { vm.menuBarAutoHideDelay }, set: vm.setMenuBarAutoHideDelay)) {
                        ForEach(MenuBarAutoHideDelay.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                HStack {
                    Spacer()
                    Button(L("重置箭头位置", "Reset arrow position")) { vm.resetMenuBarDividerPosition() }
                }.disabled(vm.menuBarMovingItemID != nil)
            }.padding(.top, 12)
        } label: {
            Label(L("更多选项", "More options"), systemImage: "slider.horizontal.3")
        }.padding(.horizontal, 17).padding(.vertical, 12).settingsCard()
    }
}
