import Cocoa
import FinderSync
import os

private let extLogger = Logger(subsystem: AppConfig.extensionBundleID, category: "FinderSync")

private struct MenuPayload {
    let targetDirectory: URL?
    let selectedURLs: [URL]
    let builtinType: BuiltinFileType?
    let officeKind: OfficeTemplateKind?
    let templateURL: URL?
    let toolId: String?
    let windowAction: String?
    let aiAction: String?

    init(
        targetDirectory: URL? = nil,
        selectedURLs: [URL] = [],
        builtinType: BuiltinFileType? = nil,
        officeKind: OfficeTemplateKind? = nil,
        templateURL: URL? = nil,
        toolId: String? = nil,
        windowAction: String? = nil,
        aiAction: String? = nil
    ) {
        self.targetDirectory = targetDirectory
        self.selectedURLs = selectedURLs
        self.builtinType = builtinType
        self.officeKind = officeKind
        self.templateURL = templateURL
        self.toolId = toolId
        self.windowAction = windowAction
        self.aiAction = aiAction
    }
}

@objc(FinderSync)
final class FinderSync: FIFinderSync {
    private var volumeObservers: [NSObjectProtocol] = []
    private var payloadByTag: [Int: MenuPayload] = [:]
    private var tagOrder: [Int] = []
    private var nextTag = 100
    private var lastSelectedURLs: [URL] = []
    private var lastTargetedURL: URL?

    override init() {
        super.init()
        updateWatchedDirectories()
        observeVolumeChanges()
        extLogger.info("SparkDot FinderSync initialized")
    }

    deinit {
        let nc = NSWorkspace.shared.notificationCenter
        for observer in volumeObservers {
            nc.removeObserver(observer)
        }
    }

    private func observeVolumeChanges() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification
        ]
        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateWatchedDirectories()
            }
            volumeObservers.append(token)
        }
    }

    private func updateWatchedDirectories() {
        var dirs: Set<URL> = [URL(fileURLWithPath: "/")]
        if let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: nil,
            options: [.skipHiddenVolumes]
        ) {
            for volume in volumes {
                dirs.insert(volume)
            }
        }
        FIFinderSyncController.default().directoryURLs = dirs
    }

    private func registerPayload(_ payload: MenuPayload) -> Int {
        let tag = nextTag
        nextTag = nextTag >= 100_000 ? 100 : (nextTag + 1)
        payloadByTag[tag] = payload
        tagOrder.append(tag)
        if tagOrder.count > 128 {
            let evicted = tagOrder.removeFirst()
            payloadByTag.removeValue(forKey: evicted)
        }
        return tag
    }

    // MARK: - 原生单色 SF Symbols 图标
    // macOS 26 起用系统模板图：访达按菜单状态自己上色，鼠标移上去会跟文字一起变白（12-07 在 macOS 26 实测确认）。
    // 更早的系统以前测过访达会丢掉模板标记，图标会变成黑色，所以旧系统还按深浅色先涂成固定的灰。

    private static let finderHonorsTemplateIcons: Bool = {
        if #available(macOS 26, *) { return true }
        return false
    }()

    private var isSystemDarkMode: Bool {
        if let style = CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String {
            return style.caseInsensitiveCompare("Dark") == .orderedSame
        }
        return UserDefaults.standard.string(forKey: "AppleInterfaceStyle")?.caseInsensitiveCompare("Dark") == .orderedSame
    }

    private func menuIcon(_ symbolName: String, fallback: String = "sparkles") -> NSImage? {
        let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: fallback, accessibilityDescription: nil)
        guard let symbol = base else { return nil }
        let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
        guard let configured = symbol.withSymbolConfiguration(cfg) else { return nil }
        let useTemplate = Self.finderHonorsTemplateIcons
        let tint: NSColor = useTemplate
            ? .black
            : (isSystemDarkMode ? NSColor(calibratedWhite: 0.95, alpha: 0.92) : NSColor(calibratedWhite: 0.18, alpha: 0.88))

        // 统一画进 16×16 画布，保证每一行图标大小、对齐一致
        let canvasSize = NSSize(width: 16, height: 16)
        let rendered = NSImage(size: canvasSize, flipped: false) { _ in
            let symSize = configured.size
            let scale = min(15.0 / max(symSize.width, 1), 15.0 / max(symSize.height, 1), 1.0)
            let drawW = symSize.width * scale
            let drawH = symSize.height * scale
            let drawRect = NSRect(
                x: (canvasSize.width - drawW) / 2.0,
                y: (canvasSize.height - drawH) / 2.0,
                width: drawW,
                height: drawH
            )
            configured.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            tint.set()
            NSRect(origin: .zero, size: canvasSize).fill(using: .sourceAtop)
            return true
        }
        rendered.isTemplate = useTemplate
        return rendered
    }

    private func toolMenuIcon(for tool: ExternalTool) -> NSImage? {
        let iconURL = ExternalToolManager.cachedIconURL(for: tool.id)
        if let img = NSImage(contentsOf: iconURL) {
            img.size = NSSize(width: 16, height: 16)
            img.isTemplate = false
            return img
        }
        return menuIcon(tool.sfSymbol, fallback: "terminal")
    }

    // MARK: - Context Menu

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems || menuKind == .contextualMenuForContainer else {
            return nil
        }

        let controller = FIFinderSyncController.default()
        let targetedURL = controller.targetedURL()
        let selectedURLs = controller.selectedItemURLs() ?? []

        lastTargetedURL = targetedURL
        lastSelectedURLs = selectedURLs

        let activeURLs: [URL]
        if menuKind == .contextualMenuForItems && !selectedURLs.isEmpty {
            activeURLs = selectedURLs
        } else if let target = targetedURL {
            activeURLs = [target]
        } else {
            activeURLs = []
        }

        let createDir: URL?
        if let target = targetedURL {
            createDir = target
        } else if let first = selectedURLs.first {
            createDir = first.deletingLastPathComponent()
        } else {
            createDir = nil
        }

        let openTargetDir: URL?
        if activeURLs.count == 1, let only = activeURLs.first {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: only.path, isDirectory: &isDir), isDir.boolValue {
                openTargetDir = only
            } else {
                openTargetDir = createDir ?? only.deletingLastPathComponent()
            }
        } else {
            openTargetDir = createDir
        }

        let imageURLs = activeURLs.filter { AppConfig.ocrImageExtensions.contains($0.pathExtension.lowercased()) }
        let userPrefs = ExternalToolManager.loadPreferences()
        let visibility = userPrefs.effectiveMenuVisibility

        let menu = NSMenu(title: "")

        // 构建各功能项的复用工厂，方便空白处右键瘦身（主层 5~6 项 +「更多」子菜单）与选中文件右键各自编排
        func makeWindowArrangeItem() -> NSMenuItem? {
            guard visibility.showWindowArrange else { return nil }
            let winRoot = NSMenuItem(title: L("整理窗口", "Arrange Windows"), action: nil, keyEquivalent: "")
            winRoot.image = menuIcon("rectangle.grid.2x2")

            let winSub = NSMenu(title: L("整理窗口", "Arrange Windows"))
            let winItems: [(title: String, action: String, symbol: String)] = [
                (L("智能整理窗口", "Smart Arrange Windows"), "arrangeAutoTile", "rectangle.grid.2x2"),
                (L("双应用左右分屏", "Split Two Left / Right"), "arrangeTwoLeftRight", "rectangle.split.2x1"),
                (L("双应用上下分屏", "Split Two Top / Bottom"), "arrangeTwoTopBottom", "rectangle.split.1x2"),
                (L("当前窗口铺满屏幕", "Fill Screen"), "maximize", "arrow.up.left.and.arrow.down.right"),
                (L("当前窗口舒适居中", "Center Window"), "center", "rectangle.center.inset.filled"),
                (L("撤销上次整理", "Undo Last Arrange"), "undoLastArrange", "arrow.uturn.backward")
            ]
            for wi in winItems {
                let item = NSMenuItem(title: wi.title, action: #selector(handleWindowAction(_:)), keyEquivalent: "")
                item.target = self
                item.tag = registerPayload(MenuPayload(windowAction: wi.action))
                item.image = menuIcon(wi.symbol)
                winSub.addItem(item)
            }
            winRoot.submenu = winSub
            return winRoot
        }

        func makeSmartCaptureItem() -> NSMenuItem? {
            guard visibility.showOCR, let dir = createDir else { return nil }
            let snapItem = NSMenuItem(title: L("智能截图", "Smart Screenshot"), action: #selector(handleSmartCapture(_:)), keyEquivalent: "")
            snapItem.target = self
            snapItem.tag = registerPayload(MenuPayload(targetDirectory: dir))
            snapItem.image = menuIcon("camera.viewfinder")
            return snapItem
        }

        func makeCopyPathItem() -> NSMenuItem? {
            guard visibility.showCopyPath && !activeURLs.isEmpty else { return nil }
            let copyTitle = activeURLs.count > 1
                ? L("复制路径 (\(activeURLs.count) 项)", "Copy Paths (\(activeURLs.count))")
                : L("复制路径", "Copy Path")
            let copyItem = NSMenuItem(title: copyTitle, action: #selector(handleCopyPath(_:)), keyEquivalent: "")
            copyItem.target = self
            copyItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs))
            copyItem.image = menuIcon("link")
            return copyItem
        }

        func makeNewFileItem() -> NSMenuItem? {
            guard visibility.showNewFile, let dir = createDir else { return nil }
            let newFileRoot = NSMenuItem(title: L("新建文件", "New File"), action: nil, keyEquivalent: "")
            newFileRoot.image = menuIcon("doc.badge.plus")

            let subMenu = NSMenu(title: L("新建文件", "New File"))

            // 最上方：Word / Excel / PPT，以及在设置里开启后的 Pages / Numbers / Keynote
            for kind in OfficeTemplateKind.officeCases {
                let item = NSMenuItem(title: kind.title, action: #selector(handleOfficeCreate(_:)), keyEquivalent: "")
                item.target = self
                item.tag = registerPayload(MenuPayload(targetDirectory: dir, officeKind: kind))
                item.image = menuIcon(kind.sfSymbol, fallback: "doc.text")
                subMenu.addItem(item)
            }
            if userPrefs.effectiveShowIWorkTemplates {
                for kind in OfficeTemplateKind.iWorkCases {
                    let item = NSMenuItem(title: kind.title, action: #selector(handleOfficeCreate(_:)), keyEquivalent: "")
                    item.target = self
                    item.tag = registerPayload(MenuPayload(targetDirectory: dir, officeKind: kind))
                    item.image = menuIcon(kind.sfSymbol, fallback: "doc.text")
                    subMenu.addItem(item)
                }
            }

            let customItem = NSMenuItem(title: L("自定义文件名…", "Custom Filename…"), action: #selector(handleCustomNewFile(_:)), keyEquivalent: "")
            customItem.target = self
            customItem.tag = registerPayload(MenuPayload(targetDirectory: dir))
            customItem.image = menuIcon("square.and.pencil")
            subMenu.addItem(customItem)

            let pasteItem = NSMenuItem(title: L("粘贴剪贴板为文件", "Save Clipboard as File"), action: #selector(handlePasteAsFile(_:)), keyEquivalent: "")
            pasteItem.target = self
            pasteItem.tag = registerPayload(MenuPayload(targetDirectory: dir))
            pasteItem.image = menuIcon("clipboard")
            subMenu.addItem(pasteItem)

            for fileType in BuiltinFileType.defaults {
                let item = NSMenuItem(title: fileType.title, action: #selector(handleQuickCreate(_:)), keyEquivalent: "")
                item.target = self
                item.tag = registerPayload(MenuPayload(targetDirectory: dir, builtinType: fileType))
                item.image = menuIcon(fileType.sfSymbol, fallback: "doc.text")
                subMenu.addItem(item)
            }

            let templates = FileCreationHelper.listUserTemplates()
            for templateURL in templates {
                let item = NSMenuItem(title: templateURL.lastPathComponent, action: #selector(handleTemplateCreate(_:)), keyEquivalent: "")
                item.target = self
                item.tag = registerPayload(MenuPayload(targetDirectory: dir, templateURL: templateURL))
                item.image = menuIcon("doc.on.doc")
                subMenu.addItem(item)
            }

            newFileRoot.submenu = subMenu
            return newFileRoot
        }

        func makeOCRImageItem() -> NSMenuItem? {
            guard visibility.showOCR && !imageURLs.isEmpty else { return nil }
            let ocrTitle = imageURLs.count > 1
                ? L("识别图片文字 (\(imageURLs.count) 张)", "Extract Text (\(imageURLs.count) Images)")
                : L("识别图片文字", "Extract Text")
            let ocrItem = NSMenuItem(title: ocrTitle, action: #selector(handleOCRImage(_:)), keyEquivalent: "")
            ocrItem.target = self
            ocrItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: imageURLs))
            ocrItem.image = menuIcon("text.viewfinder")
            return ocrItem
        }

        func makeMoreCopyItem() -> NSMenuItem? {
            guard visibility.showMoreCopy && !activeURLs.isEmpty else { return nil }
            let moreCopyRoot = NSMenuItem(title: L("更多复制", "More Copy"), action: nil, keyEquivalent: "")
            moreCopyRoot.image = menuIcon("doc.on.doc")

            let moreSub = NSMenu(title: L("更多复制", "More Copy"))

            let packTitle: String
            if activeURLs.count > 1 {
                packTitle = L("合并复制 \(activeURLs.count) 项内容（发给 AI）", "Pack \(activeURLs.count) Items for AI")
            } else if let only = activeURLs.first {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: only.path, isDirectory: &isDir), isDir.boolValue {
                    packTitle = L("合并复制文件夹代码（发给 AI）", "Pack Folder Code for AI")
                } else {
                    packTitle = L("复制文件内容（带文件名）", "Copy File Content (with Header)")
                }
            } else {
                packTitle = L("合并复制文件内容（发给 AI）", "Pack File Contents for AI")
            }

            let packItem = NSMenuItem(title: packTitle, action: #selector(handlePackAI(_:)), keyEquivalent: "")
            packItem.target = self
            packItem.tag = registerPayload(MenuPayload(targetDirectory: openTargetDir, selectedURLs: activeURLs))
            packItem.image = menuIcon("doc.text.magnifyingglass")
            moreSub.addItem(packItem)

            if let treeDir = openTargetDir {
                let treeItem = NSMenuItem(title: L("复制目录结构树", "Copy Directory Tree"), action: #selector(handleCopyTree(_:)), keyEquivalent: "")
                treeItem.target = self
                treeItem.tag = registerPayload(MenuPayload(targetDirectory: treeDir))
                treeItem.image = menuIcon("list.bullet.indent")
                moreSub.addItem(treeItem)
            }

            let atItem = NSMenuItem(title: L("复制 @路径", "Copy @Path"), action: #selector(handleCopyAtRef(_:)), keyEquivalent: "")
            atItem.target = self
            atItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs))
            atItem.image = menuIcon("at")
            moreSub.addItem(atItem)

            moreCopyRoot.submenu = moreSub
            return moreCopyRoot
        }

        func makeOpenWithItem() -> NSMenuItem? {
            guard visibility.showOpenWith, let openDir = openTargetDir else { return nil }
            let allTools = ExternalToolManager.loadCachedTools()
            let selectedTools = ExternalToolManager.resolveMenuOpenWithTools(from: allTools, preferences: userPrefs)
            guard !selectedTools.isEmpty else { return nil }

            let openRoot = NSMenuItem(title: L("在此处打开", "Open Here With"), action: nil, keyEquivalent: "")
            openRoot.image = menuIcon("terminal")

            let openSub = NSMenu(title: L("在此处打开", "Open Here With"))
            let preferredTermID = ExternalToolManager.resolvePreferredTerminal(from: allTools, prefs: userPrefs)?.id
            let terminalCount = selectedTools.filter { $0.category == .terminal }.count

            for tool in selectedTools {
                let title = (tool.category == .terminal && tool.id == preferredTermID && terminalCount > 1)
                    ? L("\(tool.name)（默认）", "\(tool.name) (Default)")
                    : tool.name
                let item = NSMenuItem(title: title, action: #selector(handleOpenTool(_:)), keyEquivalent: "")
                item.target = self
                item.tag = registerPayload(MenuPayload(targetDirectory: openDir, toolId: tool.id))
                item.image = toolMenuIcon(for: tool)
                openSub.addItem(item)
            }

            openRoot.submenu = openSub
            return openRoot
        }

        func makeInspectItem() -> NSMenuItem? {
            guard visibility.showFileInspector && !activeURLs.isEmpty else { return nil }
            let inspectTitle = activeURLs.count > 1
                ? L("查看总大小与详情 (\(activeURLs.count) 项)", "Size & Details (\(activeURLs.count))")
                : L("查看大小与详情", "Size & Details")
            let inspectItem = NSMenuItem(title: inspectTitle, action: #selector(handleInspectFiles(_:)), keyEquivalent: "")
            inspectItem.target = self
            inspectItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs))
            inspectItem.image = menuIcon("info.circle")
            return inspectItem
        }

        func makeAIAssistantItem() -> NSMenuItem? {
            guard userPrefs.effectiveAIConfig.isReady && visibility.showAIAssistant && !activeURLs.isEmpty else { return nil }
            let aiRoot = NSMenuItem(title: L("AI 助手", "AI Assistant"), action: nil, keyEquivalent: "")
            aiRoot.image = menuIcon("wand.and.stars")

            let aiSub = NSMenu(title: L("AI 助手", "AI Assistant"))

            let sumItem = NSMenuItem(title: L("AI 总结", "AI Summary"), action: #selector(handleAIAction(_:)), keyEquivalent: "")
            sumItem.target = self
            sumItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs, aiAction: "summarize"))
            sumItem.image = menuIcon("sparkles.rectangle.stack")
            aiSub.addItem(sumItem)

            if menuKind == .contextualMenuForItems {
                let renameTitle = activeURLs.count > 1
                    ? L("AI 批量智能重命名 (\(activeURLs.count) 项)…", "AI Smart Rename (\(activeURLs.count))…")
                    : L("AI 智能重命名…", "AI Smart Rename…")
                let renameItem = NSMenuItem(title: renameTitle, action: #selector(handleAIAction(_:)), keyEquivalent: "")
                renameItem.target = self
                renameItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs, aiAction: "rename"))
                renameItem.image = menuIcon("pencil.line", fallback: "square.and.pencil")
                aiSub.addItem(renameItem)
            }

            let transItem = NSMenuItem(title: L("翻译", "Translate"), action: #selector(handleAIAction(_:)), keyEquivalent: "")
            transItem.target = self
            transItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs, aiAction: "translate"))
            transItem.image = menuIcon("character.book.closed")
            aiSub.addItem(transItem)

            let explainItem = NSMenuItem(title: L("AI 解释", "AI Explain"), action: #selector(handleAIAction(_:)), keyEquivalent: "")
            explainItem.target = self
            explainItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs, aiAction: "explain"))
            explainItem.image = menuIcon("lightbulb")
            aiSub.addItem(explainItem)

            aiRoot.submenu = aiSub
            return aiRoot
        }

        func makeToggleHiddenItem() -> NSMenuItem? {
            guard visibility.showToggleHiddenFiles && menuKind == .contextualMenuForContainer else { return nil }
            let currentlyShowing = FinderHiddenFilesHelper.readStateForExtension()
            let item = NSMenuItem(
                title: L("显示隐藏文件", "Show Hidden Files"),
                action: #selector(handleToggleHiddenFiles(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.state = currentlyShowing ? .on : .off
            item.image = menuIcon("eye")
            return item
        }

        func makeSettingsItem() -> NSMenuItem {
            let item = NSMenuItem(
                title: L("闪点设置…", "SparkDot Settings…"),
                action: #selector(handleOpenSettings(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.image = menuIcon("gearshape")
            return item
        }

        if menuKind == .contextualMenuForContainer {
            // 空白处右键：第一层精简为 5~6 项（复制路径、新建文件、在此处打开、AI 助手、智能截图、更多）
            if let item = makeCopyPathItem() { menu.addItem(item) }
            if let item = makeNewFileItem() { menu.addItem(item) }
            if let item = makeOpenWithItem() { menu.addItem(item) }
            if let item = makeAIAssistantItem() { menu.addItem(item) }
            if let item = makeSmartCaptureItem() { menu.addItem(item) }

            let moreRoot = NSMenuItem(title: L("更多", "More"), action: nil, keyEquivalent: "")
            moreRoot.image = menuIcon("ellipsis.circle")
            let moreSub = NSMenu(title: L("更多", "More"))
            if let item = makeWindowArrangeItem() { moreSub.addItem(item) }
            if let item = makeMoreCopyItem() { moreSub.addItem(item) }
            if let item = makeInspectItem() { moreSub.addItem(item) }
            if let item = makeToggleHiddenItem() { moreSub.addItem(item) }
            moreSub.addItem(makeSettingsItem())
            moreRoot.submenu = moreSub
            menu.addItem(moreRoot)
        } else {
            // 选中文件右键：保持一级 6~7 项直达
            if let item = makeCopyPathItem() { menu.addItem(item) }
            if let item = makeNewFileItem() { menu.addItem(item) }
            if let item = makeOCRImageItem() { menu.addItem(item) }
            if let item = makeMoreCopyItem() { menu.addItem(item) }
            if let item = makeOpenWithItem() { menu.addItem(item) }
            if let item = makeInspectItem() { menu.addItem(item) }
            if let item = makeAIAssistantItem() { menu.addItem(item) }
        }

        guard !menu.items.isEmpty else { return nil }
        // 空白处右键系统上方已有分隔线，不再叠多余空行；仅选中文件右键时在顶部加分隔避免紧贴系统「隔空传送」
        if menuKind == .contextualMenuForItems {
            menu.insertItem(.separator(), at: 0)
        }
        return menu
    }

    // MARK: - Context Resolution

    private func resolveTargetDirectory(for sender: NSMenuItem) -> URL? {
        if let dir = payloadByTag[sender.tag]?.targetDirectory {
            return dir
        }
        let controller = FIFinderSyncController.default()
        if let target = controller.targetedURL() {
            return target
        }
        if let first = controller.selectedItemURLs()?.first {
            return first.deletingLastPathComponent()
        }
        return lastTargetedURL ?? lastSelectedURLs.first?.deletingLastPathComponent()
    }

    private func resolveSelectedURLs(for sender: NSMenuItem) -> [URL] {
        if let urls = payloadByTag[sender.tag]?.selectedURLs, !urls.isEmpty {
            return urls
        }
        let controller = FIFinderSyncController.default()
        if let selected = controller.selectedItemURLs(), !selected.isEmpty {
            return selected
        }
        if let target = controller.targetedURL() {
            return [target]
        }
        if !lastSelectedURLs.isEmpty {
            return lastSelectedURLs
        }
        if let lastTarget = lastTargetedURL {
            return [lastTarget]
        }
        return []
    }

    // MARK: - Actions

    @objc private func handleCopyPath(_ sender: NSMenuItem) {
        let urls = resolveSelectedURLs(for: sender)
        guard !urls.isEmpty else { return }

        var items: [URLQueryItem] = [
            URLQueryItem(name: "mode", value: "path")
        ]
        items.append(contentsOf: urls.prefix(200).map { URLQueryItem(name: "path", value: $0.path) })
        if let url = FileCreationHelper.makeActionURL(action: "copy-path", queryItems: items) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleCopyAtRef(_ sender: NSMenuItem) {
        let urls = resolveSelectedURLs(for: sender)
        guard !urls.isEmpty else { return }

        var items: [URLQueryItem] = [
            URLQueryItem(name: "mode", value: "at")
        ]
        items.append(contentsOf: urls.prefix(200).map { URLQueryItem(name: "path", value: $0.path) })
        if let url = FileCreationHelper.makeActionURL(action: "copy-path", queryItems: items) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handlePackAI(_ sender: NSMenuItem) {
        let urls = resolveSelectedURLs(for: sender)
        guard !urls.isEmpty else { return }
        let items = urls.prefix(40).map { URLQueryItem(name: "path", value: $0.path) }
        if let url = FileCreationHelper.makeActionURL(action: "pack-ai", queryItems: items) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleOCRImage(_ sender: NSMenuItem) {
        let urls = resolveSelectedURLs(for: sender)
            .filter { AppConfig.ocrImageExtensions.contains($0.pathExtension.lowercased()) }
        guard !urls.isEmpty else { return }
        let items = urls.prefix(10).map { URLQueryItem(name: "path", value: $0.path) }
        if let url = FileCreationHelper.makeActionURL(action: "ocr-image", queryItems: items) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleCopyTree(_ sender: NSMenuItem) {
        guard let dir = resolveTargetDirectory(for: sender),
              let url = FileCreationHelper.makeActionURL(
                action: "copy-tree",
                queryItems: [URLQueryItem(name: "dir", value: dir.path)]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleOpenTool(_ sender: NSMenuItem) {
        guard let dir = resolveTargetDirectory(for: sender) else { return }
        let cleanTitle = sender.title
            .replacingOccurrences(of: "（默认）", with: "")
            .replacingOccurrences(of: " (Default)", with: "")
        let toolId = payloadByTag[sender.tag]?.toolId
            ?? ExternalToolManager.loadCachedTools().first(where: { $0.name == cleanTitle })?.id
        guard let tid = toolId,
              let url = FileCreationHelper.makeActionURL(
                action: "open-tool",
                queryItems: [
                    URLQueryItem(name: "dir", value: dir.path),
                    URLQueryItem(name: "tool", value: tid)
                ]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleWindowAction(_ sender: NSMenuItem) {
        let fallbackMap: [String: String] = [
            "双应用左右分屏": "arrangeTwoLeftRight",
            "Split Two Left / Right": "arrangeTwoLeftRight",
            "双应用上下分屏": "arrangeTwoTopBottom",
            "Split Two Top / Bottom": "arrangeTwoTopBottom",
            "智能整理窗口": "arrangeAutoTile",
            "Smart Arrange Windows": "arrangeAutoTile",
            "智能整理桌面 (2~4 窗)": "arrangeAutoTile",
            "Auto Tile Windows (2–4)": "arrangeAutoTile",
            "多应用智能平铺 (2~4 窗)": "arrangeAutoTile",
            "Auto Tile (2–4 Windows)": "arrangeAutoTile",
            "当前窗口铺满屏幕": "maximize",
            "Fill Screen": "maximize",
            "当前窗口舒适居中": "center",
            "Center Window": "center",
            "撤销上次整理": "undoLastArrange",
            "Undo Last Arrange": "undoLastArrange"
        ]
        guard let act = payloadByTag[sender.tag]?.windowAction ?? fallbackMap[sender.title],
              let url = FileCreationHelper.makeActionURL(
                action: "window-action",
                queryItems: [URLQueryItem(name: "action", value: act)]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleCustomNewFile(_ sender: NSMenuItem) {
        guard let dir = resolveTargetDirectory(for: sender),
              let url = FileCreationHelper.makeActionURL(
                action: "new-file",
                queryItems: [URLQueryItem(name: "dir", value: dir.path)]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handlePasteAsFile(_ sender: NSMenuItem) {
        guard let dir = resolveTargetDirectory(for: sender),
              let url = FileCreationHelper.makeActionURL(
                action: "paste-file",
                queryItems: [URLQueryItem(name: "dir", value: dir.path)]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleSmartCapture(_ sender: NSMenuItem) {
        let dir = resolveTargetDirectory(for: sender)
            ?? AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
        if let url = FileCreationHelper.makeActionURL(
            action: "smart-capture",
            queryItems: [URLQueryItem(name: "dir", value: dir.path)]
        ) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleToggleHiddenFiles(_ sender: NSMenuItem) {
        if let url = FileCreationHelper.makeActionURL(action: "toggle-hidden-files", queryItems: []) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleOpenSettings(_ sender: NSMenuItem) {
        if let url = FileCreationHelper.makeActionURL(action: "open-settings", queryItems: []) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleAIAction(_ sender: NSMenuItem) {
        let kind = payloadByTag[sender.tag]?.aiAction ?? "summarize"
        let urls = resolveSelectedURLs(for: sender)
        guard !urls.isEmpty else { return }
        var items = [URLQueryItem(name: "kind", value: kind)]
        items.append(contentsOf: urls.map { URLQueryItem(name: "path", value: $0.path) })
        if let url = FileCreationHelper.makeActionURL(action: "ai-action", queryItems: items) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleInspectFiles(_ sender: NSMenuItem) {
        let urls = resolveSelectedURLs(for: sender)
        guard !urls.isEmpty else { return }
        let items = urls.map { URLQueryItem(name: "path", value: $0.path) }
        if let url = FileCreationHelper.makeActionURL(action: "inspect-files", queryItems: items) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleOfficeCreate(_ sender: NSMenuItem) {
        guard let dir = resolveTargetDirectory(for: sender),
              let kind = payloadByTag[sender.tag]?.officeKind else { return }
        if let url = FileCreationHelper.makeActionURL(
            action: "office-create",
            queryItems: [
                URLQueryItem(name: "dir", value: dir.path),
                URLQueryItem(name: "kind", value: kind.rawValue)
            ]
        ) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleQuickCreate(_ sender: NSMenuItem) {
        guard let dir = resolveTargetDirectory(for: sender) else { return }
        let fileType = payloadByTag[sender.tag]?.builtinType
            ?? BuiltinFileType.defaults.first(where: { $0.title == sender.title })
        guard let ext = fileType?.ext,
              let url = FileCreationHelper.makeActionURL(
                action: "quick-create",
                queryItems: [
                    URLQueryItem(name: "dir", value: dir.path),
                    URLQueryItem(name: "ext", value: ext)
                ]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleTemplateCreate(_ sender: NSMenuItem) {
        guard let dir = resolveTargetDirectory(for: sender) else { return }
        let templateURL = payloadByTag[sender.tag]?.templateURL
            ?? FileCreationHelper.listUserTemplates().first(where: { $0.lastPathComponent == sender.title })
        guard let tpl = templateURL,
              let url = FileCreationHelper.makeActionURL(
                action: "template-create",
                queryItems: [
                    URLQueryItem(name: "dir", value: dir.path),
                    URLQueryItem(name: "template", value: tpl.path)
                ]
              ) else { return }
        NSWorkspace.shared.open(url)
    }
}
