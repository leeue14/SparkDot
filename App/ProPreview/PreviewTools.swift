import Cocoa
import SwiftUI
import UniformTypeIdentifiers

/// 桌面高级工具统一窗口调度器（协调剪贴板浮窗、批量处理图片、自动打码与封存的最近文件模块）
final class PreviewTools: NSObject, NSWindowDelegate {
    static let shared = PreviewTools()

    private var windows: [String: NSWindow] = [:]
    private weak var trigger: NSStatusBarButton?
    private let quick = QuickPanel()
    private var hoverTask: DispatchWorkItem?
    private var hoverOpen = false
    private var shelfOpen = false
    private var exitTimer: Timer?

    /// 主程序注入的剪贴板联动回调（保持与独立单测零耦合）
    var onOCRImage: ((NSImage) -> Void)?
    var onTranslateImage: ((NSImage) -> Void)?
    var onTranslateText: ((String) -> Void)?

    // MARK: - 超级剪贴板跨模块联动

    func runShelfOCR(_ image: NSImage) {
        onOCRImage?(image)
    }

    func runShelfTranslateImage(_ image: NSImage) {
        onTranslateImage?(image)
    }

    func runShelfTranslateText(_ text: String) {
        onTranslateText?(text)
    }

    func saveShelfPNG(_ data: Data) {
        quick.suppressAutoHide = true
        defer { quick.suppressAutoHide = false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "SparkDot-\(ScreenshotManager.makeTimestampedFileName()).png"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                ToastHUD.shared.show(
                    message: L("已保存图片", "Image Saved"),
                    subtitle: url.lastPathComponent,
                    symbol: "checkmark.circle.fill",
                    tint: .systemGreen
                )
            } catch {
                ToastHUD.shared.show(
                    message: L("保存失败", "Save Failed"),
                    subtitle: error.localizedDescription,
                    symbol: "exclamationmark.triangle.fill",
                    tint: .systemOrange
                )
            }
        }
    }

    // MARK: - 菜单绑定与面板展示

    func bindMenuItems(recentItem: NSMenuItem, batchItem: NSMenuItem, button: NSStatusBarButton?) {
        _ = ProShelf.shared
        trigger = button
        if ProGate.recentFilesVisible {
            let tracking = NSTrackingArea(
                rect: .zero,
                options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                owner: self,
                userInfo: nil
            )
            button?.addTrackingArea(tracking)
            recentItem.target = self
            recentItem.action = #selector(openRecent)
            recentItem.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
        }

        batchItem.target = self
        batchItem.action = #selector(openBatch)
        batchItem.image = NSImage(systemSymbolName: "photo.stack", accessibilityDescription: nil)
    }

    @objc func mouseEntered(_ event: NSEvent) {
        guard ProGate.recentFilesVisible,
              ProGate.isAvailable(.recentFiles),
              UserDefaults.standard.bool(forKey: "preview.filesHover"),
              !quick.isVisible else { return }
        hoverTask?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  !self.quick.isVisible,
                  !ScrollSession.shared.running,
                  let frame = self.trigger?.window?.frame,
                  frame.contains(NSEvent.mouseLocation) else { return }
            self.hoverOpen = true
            self.quick.show(RecentView(hover: true), under: frame, focus: false)
            self.quick.onHide = { [weak self] in
                self?.hoverOpen = false
                self?.exitTimer?.invalidate()
                self?.exitTimer = nil
            }
            var misses = 0
            self.exitTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                guard let self else { return }
                let pt = NSEvent.mouseLocation
                if self.quick.isKeyWindow
                    || self.quick.frame.insetBy(dx: -8, dy: -12).contains(pt)
                    || frame.contains(pt)
                    || NSEvent.pressedMouseButtons != 0 {
                    misses = 0
                } else {
                    misses += 1
                }
                if misses > 2 {
                    self.dismissHover()
                }
            }
        }
        hoverTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    @objc func mouseExited(_ event: NSEvent) {
        hoverTask?.cancel()
    }

    func dismissHover() {
        hoverTask?.cancel()
        if hoverOpen { quick.hide() }
    }

    func dismissQuickPanelIfVisible() {
        hoverTask?.cancel()
        if quick.isVisible { quick.hide() }
    }

    @objc func openRecent() {
        guard ProGate.recentFilesVisible,
              ProGate.canUse(.recentFiles, onUnlocked: { [weak self] in self?.openRecent() }) else { return }
        if quick.isVisible { quick.hide() }
        quick.show(RecentView(), under: trigger?.window?.frame)
    }

    @objc func openBatch() {
        showBatch([])
    }

    func showShelf(persistent requestedTab: Bool? = nil) {
        if quick.isVisible {
            let toggle = shelfOpen
            quick.hide()
            if toggle && requestedTab == nil { return }
        }
        let shelf = ProShelf.shared
        shelf.poll()
        let temporary = ClipboardHistory.shared
        temporary.poll()
        shelfOpen = true
        quick.onHide = { [weak self] in self?.shelfOpen = false }
        let usePersistent = ProGate.isAvailable(.superClipboard) && (requestedTab ?? (shelf.enabled || !temporary.enabled))
        // 从设置里查看记录时只复制，不向其他窗口发送粘贴。
        let target = requestedTab == nil ? PasteDestination.current() : nil
        quick.show(
            ShelfView(
                shelf: shelf,
                temporary: temporary,
                recording: shelf.recording,
                panel: quick,
                destination: target,
                persistent: usePersistent
            )
        )
    }

    func showBatch(_ urls: [URL]) {
        guard ProGate.canUse(.batchImage, onUnlocked: { [weak self] in self?.showBatch(urls) }) else { return }
        present(UUID().uuidString, L("批量处理图片", "Process Images"), 880, 600, BatchView(files: urls))
    }

    func review(_ image: NSImage, redact: Bool) {
        let feature: ProFeature = redact ? .autoRedaction : .scrollCapture
        guard ProGate.canUse(feature, onUnlocked: { [weak self] in self?.review(image, redact: redact) }) else { return }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            NSSound.beep()
            return
        }
        let title = redact ? L("自动打码", "Redact") : L("长截图", "Scrolling Capture")
        present(UUID().uuidString, title, 790, 610, ImageReview(original: cg, redact: redact))
    }

    func present<V: View>(_ key: String, _ title: String, _ width: CGFloat, _ height: CGFloat, _ view: V) {
        NSApp.activate(ignoringOtherApps: true)
        if let old = windows[key] {
            old.makeKeyAndOrderFront(nil)
            return
        }
        let activeScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let area = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
        let w = min(width, area.width - 20)
        let h = min(height, area.height - 56)
        let rect = NSRect(x: area.midX - w / 2, y: area.midY - h / 2 - 12, width: w, height: h)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = ProGate.menuTitle(title)
        win.delegate = self
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity))
        win.setFrame(win.frameRect(forContentRect: rect), display: true)
        win.contentMinSize = NSSize(width: min(w, 510), height: min(h, 370))
        windows[key] = win
        win.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ note: Notification) {
        guard let win = note.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== win }
    }
}

// MARK: - 近期文件检索（当前封存备用，由 ProGate.recentFilesVisible 控制入口）

enum RecentFiles {
    enum Kind: Int, CaseIterable {
        case modified
        case downloads
        case screenshots
        case folder

        var title: String {
            switch self {
            case .modified: return L("最近修改", "Modified")
            case .downloads: return L("下载", "Downloads")
            case .screenshots: return L("截图", "Screenshots")
            case .folder: return L("自选目录", "Folder")
            }
        }
    }

    private static let skippedDirectoryNames: Set<String> = [
        "node_modules", "DerivedData", "Pods", "__pycache__", ".git", "target", "build", ".build"
    ]
    private static let incompleteExtensions: Set<String> = ["download", "part", "crdownload", "tmp"]
    private static let screenshotExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff"]
    private static let screenshotPrefixes: [String] = ["截屏", "截图", "screenshot", "screen shot", "scroll-", "redacted-"]

    static func list(
        _ folders: [URL],
        query: String = "",
        kind: Kind = .modified,
        cancelled: () -> Bool = { false }
    ) -> (files: [URL], errors: [String]) {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey,
            .contentModificationDateKey, .addedToDirectoryDateKey
        ]
        var hits: [URL: Date] = [:]
        var errors: [String] = []
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)

        for folder in Set(folders) {
            if cancelled() { break }
            var denied = false
            guard let paths = FileManager.default.enumerator(
                at: folder,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in
                    denied = true
                    return true
                }
            ) else {
                errors.append(folder.lastPathComponent)
                continue
            }

            var visited = 0
            let maxVisited = 12_000
            let maxDepth = 6
            for case let url as URL in paths {
                if cancelled() { break }
                visited += 1
                if visited > maxVisited { break }
                let name = url.lastPathComponent
                guard let values = try? url.resourceValues(forKeys: keys),
                      values.isSymbolicLink != true else { continue }
                if values.isDirectory == true {
                    if paths.level >= maxDepth || skippedDirectoryNames.contains(name) {
                        paths.skipDescendants()
                    }
                    continue
                }
                let ext = url.pathExtension.lowercased()
                guard values.isRegularFile == true,
                      !incompleteExtensions.contains(ext),
                      term.isEmpty || name.localizedStandardContains(term) else { continue }
                if kind == .screenshots {
                    let lowerName = name.lowercased()
                    guard screenshotExtensions.contains(ext),
                          screenshotPrefixes.contains(where: lowerName.hasPrefix) else { continue }
                }
                let modified = values.contentModificationDate ?? .distantPast
                hits[url] = (kind == .downloads) ? (values.addedToDirectoryDate ?? modified) : modified
                if hits.count > 400 {
                    let top = hits.sorted { $0.value > $1.value }.prefix(100).map { ($0.key, $0.value) }
                    hits = Dictionary(uniqueKeysWithValues: top)
                }
            }
            if denied { errors.append(folder.lastPathComponent) }
        }

        let sortedFiles = hits
            .sorted { $0.value == $1.value ? $0.key.path < $1.key.path : $0.value > $1.value }
            .prefix(100)
            .map(\.key)
        return (sortedFiles, errors)
    }
}

struct RecentView: View {
    var hover = false
    @State private var files: [URL] = []
    @State private var kind = RecentFiles.Kind.modified
    @State private var query = ""
    @State private var loading = false
    @State private var errors = ""
    @State private var copied: URL?
    @AppStorage("preview.extraFolder") private var extra = ""
    @AppStorage("preview.filesHover") private var enabled = false
    @FocusState private var focus: Bool

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let dir = panel.url {
            extra = dir.path
            kind = .folder
        }
    }

    private func load() async {
        loading = true
        errors = ""
        files = []
        let fm = FileManager.default
        let desktop = fm.urls(for: .desktopDirectory, in: .userDomainMask)
        let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask)
        let chosen = extra.isEmpty ? [] : [URL(fileURLWithPath: extra, isDirectory: true)]
        let roots: [URL]
        switch kind {
        case .downloads: roots = downloads
        case .folder:    roots = chosen
        case .modified, .screenshots: roots = downloads + desktop + chosen
        }
        if !query.isEmpty {
            try? await Task.sleep(nanoseconds: 180_000_000)
        }
        if Task.isCancelled { return }
        let worker = Task.detached(priority: .userInitiated) { [query, kind] in
            RecentFiles.list(roots, query: query, kind: kind) { Task.isCancelled }
        }
        let result = await withTaskCancellationHandler(
            operation: { await worker.value },
            onCancel: { worker.cancel() }
        )
        guard !Task.isCancelled else { return }
        files = result.files
        if !result.errors.isEmpty {
            errors = L("部分目录无法读取", "Some folders could not be read")
        }
        loading = false
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                TextField(L("搜索文件名，含子目录", "Search files and subfolders"), text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus)
                Button(L("选择目录…", "Choose folder…"), action: choose)
            }
            Picker("", selection: $kind) {
                ForEach(RecentFiles.Kind.allCases, id: \.rawValue) { item in
                    Text(item.title).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            if !errors.isEmpty {
                Text(errors).foregroundStyle(.orange)
            }
            if loading {
                ProgressView().frame(maxHeight: .infinity)
            } else if files.isEmpty {
                if kind == .folder && extra.isEmpty {
                    Button(L("选择常用的导出目录…", "Choose your export folder…"), action: choose)
                        .frame(maxHeight: .infinity)
                } else {
                    ClipboardHint(icon: "folder", text: L("没有找到文件", "No files found"))
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(files, id: \.self) { url in
                            HStack {
                                HStack {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                        .resizable()
                                        .frame(width: 32, height: 32)
                                    VStack(alignment: .leading) {
                                        Text(verbatim: url.lastPathComponent)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Text(verbatim: url.deletingLastPathComponent().lastPathComponent)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                                .help(url.path)
                                .onDrag { NSItemProvider(object: url as NSURL) }

                                Button {
                                    if ShelfItem(paths: [url.path]).copy(to: .general) {
                                        copied = url
                                    } else {
                                        errors = L("文件已移动或删除", "File moved or removed")
                                    }
                                } label: {
                                    Image(systemName: copied == url ? "checkmark" : "doc.on.doc")
                                }
                                .help(L("复制文件", "Copy file"))

                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                } label: {
                                    Image(systemName: "magnifyingglass")
                                }
                                .help(L("在访达中显示", "Reveal in Finder"))
                            }
                            .buttonStyle(.borderless)
                            .padding(8)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
            Divider()
            HStack {
                Toggle(L("悬停闪点图标时显示", "Show on hover"), isOn: $enabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                Spacer()
                if !extra.isEmpty {
                    Button(L("移除目录", "Forget folder")) { extra = "" }
                        .help(extra)
                }
                Text(L("拖到聊天窗口或网页", "Drag to a chat or browser"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .task(id: [query, extra, String(kind.rawValue)]) { await load() }
        .onAppear { focus = !hover }
    }
}
