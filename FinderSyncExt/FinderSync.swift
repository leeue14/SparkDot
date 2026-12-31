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
    let favoritePath: String?

    init(
        targetDirectory: URL? = nil,
        selectedURLs: [URL] = [],
        builtinType: BuiltinFileType? = nil,
        officeKind: OfficeTemplateKind? = nil,
        templateURL: URL? = nil,
        toolId: String? = nil,
        windowAction: String? = nil,
        aiAction: String? = nil,
        favoritePath: String? = nil
    ) {
        self.targetDirectory = targetDirectory
        self.selectedURLs = selectedURLs
        self.builtinType = builtinType
        self.officeKind = officeKind
        self.templateURL = templateURL
        self.toolId = toolId
        self.windowAction = windowAction
        self.aiAction = aiAction
        self.favoritePath = favoritePath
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
    /// 彩色圆角徽章与外部应用 PNG 图标的内存缓存，避免每次访达右键弹出时重复绘制与读盘
    private var badgeIconCache: [String: NSImage] = [:]
    private var toolIconCache: [String: (mtime: Date?, image: NSImage)] = [:]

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
        if tagOrder.count > 2048 {
            let evicted = tagOrder.removeFirst()
            payloadByTag.removeValue(forKey: evicted)
        }
        return tag
    }

    private func resetPayloadsForNewMenu() {
        payloadByTag.removeAll(keepingCapacity: true)
        tagOrder.removeAll(keepingCapacity: true)
    }

    // MARK: - 彩色方块图标
    // 12-07 起改成「彩色圆角方块 + 白色图标」，跟微信、系统设置那排图标一个样子，
    // 混在访达一堆单色系统菜单里一眼能认出哪些是闪点的。按功能分颜色，子菜单沿用父项颜色。
    // 非模板图：鼠标移上去不会变白，保持原色（微信的图标也是这样）；新旧系统、深浅色下都一样清楚。

    private enum MenuTint {
        static let copy = NSColor(srgbRed: 0.04, green: 0.52, blue: 1.00, alpha: 1)    // 蓝：复制类
        static let create = NSColor(srgbRed: 0.20, green: 0.70, blue: 0.33, alpha: 1)  // 绿：新建
        static let capture = NSColor(srgbRed: 1.00, green: 0.55, blue: 0.00, alpha: 1) // 橙：识别文字、截图
        static let open = NSColor(srgbRed: 0.35, green: 0.36, blue: 0.42, alpha: 1)    // 深灰：在此处打开
        static let inspect = NSColor(srgbRed: 0.00, green: 0.66, blue: 0.72, alpha: 1) // 青：大小与详情
        static let ai = NSColor(srgbRed: 0.62, green: 0.32, blue: 0.95, alpha: 1)      // 紫：AI 助手
        static let window = NSColor(srgbRed: 0.35, green: 0.34, blue: 0.84, alpha: 1)  // 靛蓝：整理窗口
        static let favorite = NSColor(srgbRed: 0.95, green: 0.63, blue: 0.06, alpha: 1) // 琥珀金：常用文件夹
        static let utility = NSColor(srgbRed: 0.56, green: 0.56, blue: 0.60, alpha: 1) // 灰：更多、隐藏文件、设置
        // 新建文件里的 Office / iWork：用大家熟悉的颜色，一眼对上是哪种文件
        static let word = NSColor(srgbRed: 0.09, green: 0.35, blue: 0.74, alpha: 1)
        static let excel = NSColor(srgbRed: 0.06, green: 0.49, blue: 0.25, alpha: 1)
        static let powerPoint = NSColor(srgbRed: 0.82, green: 0.28, blue: 0.15, alpha: 1)
        static let pages = NSColor(srgbRed: 1.00, green: 0.58, blue: 0.00, alpha: 1)
        static let numbers = NSColor(srgbRed: 0.18, green: 0.72, blue: 0.30, alpha: 1)
        static let keynote = NSColor(srgbRed: 0.10, green: 0.55, blue: 1.00, alpha: 1)
    }

    private func colorCacheKey(_ color: NSColor) -> String {
        guard let c = color.usingColorSpace(.sRGB) else { return color.description }
        return String(format: "%.2f_%.2f_%.2f_%.2f", c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
    }

    private func menuIcon(_ symbolName: String, fallback: String = "sparkles", color: NSColor) -> NSImage? {
        let cacheKey = "sym:\(symbolName)|\(fallback)|\(colorCacheKey(color))"
        if let cached = badgeIconCache[cacheKey] {
            return cached
        }
        let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: fallback, accessibilityDescription: nil)
        guard let symbol = base else { return nil }
        let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        guard let configured = symbol.withSymbolConfiguration(cfg) else { return nil }

        // 先单独把符号涂成白色，再贴到彩色方块上（直接在方块上 sourceAtop 会把整个方块涂白）
        let symSize = configured.size
        let whiteSymbol = NSImage(size: symSize, flipped: false) { rect in
            configured.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSColor.white.set()
            rect.fill(using: .sourceAtop)
            return true
        }

        let maxSide: CGFloat = 10.5
        let scale = min(maxSide / max(symSize.width, 1), maxSide / max(symSize.height, 1), 1.0)
        let drawSize = NSSize(width: symSize.width * scale, height: symSize.height * scale)
        let rendered = badgeIcon(color: color) { canvas in
            let drawRect = NSRect(
                x: (canvas.width - drawSize.width) / 2.0,
                y: (canvas.height - drawSize.height) / 2.0,
                width: drawSize.width,
                height: drawSize.height
            )
            whiteSymbol.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        badgeIconCache[cacheKey] = rendered
        return rendered
    }

    /// 方块里放一个白色粗体字母，给 Word / Excel / PPT 用：大家认这三样靠「蓝 W、绿 X、橙红 P」
    private func letterIcon(_ letter: String, color: NSColor) -> NSImage {
        let cacheKey = "let:\(letter)|\(colorCacheKey(color))"
        if let cached = badgeIconCache[cacheKey] {
            return cached
        }
        let baseFont = NSFont.systemFont(ofSize: 11, weight: .heavy)
        let font = baseFont.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 11) } ?? baseFont
        let text = NSAttributedString(string: letter, attributes: [.font: font, .foregroundColor: NSColor.white])
        let textSize = text.size()
        let rendered = badgeIcon(color: color) { canvas in
            // 按字形的大写高度居中，比按整行高度居中更正
            let y = (canvas.height - font.capHeight) / 2.0 + font.descender
            text.draw(at: NSPoint(x: (canvas.width - textSize.width) / 2.0, y: y))
        }
        badgeIconCache[cacheKey] = rendered
        return rendered
    }

    /// 新建文件子菜单里每种文件对应的图标：Office / iWork 用各自好认的颜色，其他保持「新建」的绿色
    private func officeMenuIcon(for kind: OfficeTemplateKind) -> NSImage? {
        switch kind {
        case .docx: return letterIcon("W", color: MenuTint.word)
        case .xlsx: return letterIcon("X", color: MenuTint.excel)
        case .pptx: return letterIcon("P", color: MenuTint.powerPoint)
        case .pages: return menuIcon("pencil.tip", fallback: kind.sfSymbol, color: MenuTint.pages)
        case .numbers: return menuIcon("chart.bar.fill", fallback: kind.sfSymbol, color: MenuTint.numbers)
        case .key: return menuIcon("play.rectangle.fill", fallback: kind.sfSymbol, color: MenuTint.keynote)
        }
    }

    /// 统一画进 16×16 画布的圆角彩色方块，保证每一行图标大小、对齐一致
    private func badgeIcon(color: NSColor, glyph: @escaping (NSSize) -> Void) -> NSImage {
        let canvasSize = NSSize(width: 16, height: 16)
        let rendered = NSImage(size: canvasSize, flipped: false) { _ in
            let badgeRect = NSRect(origin: .zero, size: canvasSize).insetBy(dx: 0.5, dy: 0.5)
            let badge = NSBezierPath(roundedRect: badgeRect, xRadius: 3.8, yRadius: 3.8)
            let top = color.blended(withFraction: 0.18, of: .white) ?? color
            NSGradient(starting: top, ending: color)?.draw(in: badge, angle: -90)
            glyph(canvasSize)
            return true
        }
        rendered.isTemplate = false
        return rendered
    }

    private func toolMenuIcon(for tool: ExternalTool) -> NSImage? {
        let iconURL = ExternalToolManager.cachedIconURL(for: tool.id)
        let mtime = (try? FileManager.default.attributesOfItem(atPath: iconURL.path)[.modificationDate]) as? Date
        if let entry = toolIconCache[tool.id], entry.mtime == mtime {
            return entry.image
        }
        if let img = NSImage(contentsOf: iconURL) {
            img.size = NSSize(width: 16, height: 16)
            img.isTemplate = false
            toolIconCache[tool.id] = (mtime: mtime, image: img)
            return img
        }
        return menuIcon(tool.sfSymbol, fallback: "terminal", color: MenuTint.open)
    }

    // MARK: - Context Menu

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems || menuKind == .contextualMenuForContainer else {
            return nil
        }

        resetPayloadsForNewMenu()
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
            winRoot.image = menuIcon("rectangle.grid.2x2", color: MenuTint.window)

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
                item.image = menuIcon(wi.symbol, color: MenuTint.window)
                winSub.addItem(item)
            }
            winRoot.submenu = winSub
            return winRoot
        }

        func makeSmartCaptureItem() -> NSMenuItem? {
            guard visibility.showSmartCapture, let dir = createDir else { return nil }
            let snapItem = NSMenuItem(title: L("智能截图", "Smart Screenshot"), action: #selector(handleSmartCapture(_:)), keyEquivalent: "")
            snapItem.target = self
            snapItem.tag = registerPayload(MenuPayload(targetDirectory: dir))
            snapItem.image = menuIcon("camera.viewfinder", color: MenuTint.capture)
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
            copyItem.image = menuIcon("link", color: MenuTint.copy)
            return copyItem
        }

        func makeNewFileItem() -> NSMenuItem? {
            guard visibility.showNewFile, let dir = createDir else { return nil }
            let newFileRoot = NSMenuItem(title: L("新建文件", "New File"), action: nil, keyEquivalent: "")
            newFileRoot.image = menuIcon("doc.badge.plus", color: MenuTint.create)

            let subMenu = NSMenu(title: L("新建文件", "New File"))

            // 最上方：Word / Excel / PPT，以及在设置里开启后的 Pages / Numbers / Keynote
            for kind in OfficeTemplateKind.officeCases {
                let item = NSMenuItem(title: kind.title, action: #selector(handleOfficeCreate(_:)), keyEquivalent: "")
                item.target = self
                item.tag = registerPayload(MenuPayload(targetDirectory: dir, officeKind: kind))
                item.image = officeMenuIcon(for: kind)
                subMenu.addItem(item)
            }
            if userPrefs.effectiveShowIWorkTemplates {
                let cachedTemplateDir = AppConfig.appSupportDirectoryURL
                    .appendingPathComponent("OfficeTemplatesCache", isDirectory: true)
                for kind in OfficeTemplateKind.iWorkCases {
                    let hasCached = FileManager.default.fileExists(
                        atPath: cachedTemplateDir.appendingPathComponent(kind.templateFileName).path
                    )
                    let isInstalled = kind.resolveInstalledIWorkApp(lookup: {
                        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
                    }) != nil
                    guard hasCached || isInstalled else { continue }
                    let item = NSMenuItem(title: kind.title, action: #selector(handleOfficeCreate(_:)), keyEquivalent: "")
                    item.target = self
                    item.tag = registerPayload(MenuPayload(targetDirectory: dir, officeKind: kind))
                    item.image = officeMenuIcon(for: kind)
                    subMenu.addItem(item)
                }
            }

            let customItem = NSMenuItem(title: L("自定义文件名…", "Custom Filename…"), action: #selector(handleCustomNewFile(_:)), keyEquivalent: "")
            customItem.target = self
            customItem.tag = registerPayload(MenuPayload(targetDirectory: dir))
            customItem.image = menuIcon("square.and.pencil", color: MenuTint.create)
            subMenu.addItem(customItem)

            let pasteItem = NSMenuItem(title: L("粘贴剪贴板为文件", "Save Clipboard as File"), action: #selector(handlePasteAsFile(_:)), keyEquivalent: "")
            pasteItem.target = self
            pasteItem.tag = registerPayload(MenuPayload(targetDirectory: dir))
            pasteItem.image = menuIcon("clipboard", color: MenuTint.create)
            subMenu.addItem(pasteItem)

            for fileType in BuiltinFileType.defaults {
                let item = NSMenuItem(title: fileType.title, action: #selector(handleQuickCreate(_:)), keyEquivalent: "")
                item.target = self
                item.tag = registerPayload(MenuPayload(targetDirectory: dir, builtinType: fileType))
                item.image = menuIcon(fileType.sfSymbol, fallback: "doc.text", color: MenuTint.create)
                subMenu.addItem(item)
            }

            let templates = FileCreationHelper.listUserTemplates()
            for templateURL in templates {
                let item = NSMenuItem(title: templateURL.lastPathComponent, action: #selector(handleTemplateCreate(_:)), keyEquivalent: "")
                item.target = self
                item.tag = registerPayload(MenuPayload(targetDirectory: dir, templateURL: templateURL))
                item.image = menuIcon("doc.on.doc", color: MenuTint.create)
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
            ocrItem.image = menuIcon("text.viewfinder", color: MenuTint.capture)
            return ocrItem
        }

        func makeMoreCopyItem() -> NSMenuItem? {
            guard visibility.showMoreCopy && !activeURLs.isEmpty else { return nil }
            let moreCopyRoot = NSMenuItem(title: L("更多复制", "More Copy"), action: nil, keyEquivalent: "")
            moreCopyRoot.image = menuIcon("doc.on.doc", color: MenuTint.copy)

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
            packItem.image = menuIcon("doc.text.magnifyingglass", color: MenuTint.copy)
            moreSub.addItem(packItem)

            if let treeDir = openTargetDir {
                let treeItem = NSMenuItem(title: L("复制目录结构树", "Copy Directory Tree"), action: #selector(handleCopyTree(_:)), keyEquivalent: "")
                treeItem.target = self
                treeItem.tag = registerPayload(MenuPayload(targetDirectory: treeDir))
                treeItem.image = menuIcon("list.bullet.indent", color: MenuTint.copy)
                moreSub.addItem(treeItem)
            }

            let atItem = NSMenuItem(title: L("复制 @路径", "Copy @Path"), action: #selector(handleCopyAtRef(_:)), keyEquivalent: "")
            atItem.target = self
            atItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs))
            atItem.image = menuIcon("at", color: MenuTint.copy)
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
            openRoot.image = menuIcon("terminal", color: MenuTint.open)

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
            inspectItem.image = menuIcon("info", fallback: "info.circle", color: MenuTint.inspect)
            return inspectItem
        }

        func makeAIAssistantItem() -> NSMenuItem? {
            guard userPrefs.effectiveAIConfig.isReady && visibility.showAIAssistant && !activeURLs.isEmpty else { return nil }
            let aiRoot = NSMenuItem(title: L("AI 助手", "AI Assistant"), action: nil, keyEquivalent: "")
            aiRoot.image = menuIcon("wand.and.stars", color: MenuTint.ai)

            let aiSub = NSMenu(title: L("AI 助手", "AI Assistant"))

            let sumItem = NSMenuItem(title: L("AI 总结", "AI Summary"), action: #selector(handleAIAction(_:)), keyEquivalent: "")
            sumItem.target = self
            sumItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs, aiAction: "summarize"))
            sumItem.image = menuIcon("sparkles.rectangle.stack", color: MenuTint.ai)
            aiSub.addItem(sumItem)

            if menuKind == .contextualMenuForItems {
                let renameTitle = activeURLs.count > 1
                    ? L("AI 批量智能重命名 (\(activeURLs.count) 项)…", "AI Smart Rename (\(activeURLs.count))…")
                    : L("AI 智能重命名…", "AI Smart Rename…")
                let renameItem = NSMenuItem(title: renameTitle, action: #selector(handleAIAction(_:)), keyEquivalent: "")
                renameItem.target = self
                renameItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs, aiAction: "rename"))
                renameItem.image = menuIcon("pencil.line", fallback: "square.and.pencil", color: MenuTint.ai)
                aiSub.addItem(renameItem)
            }

            let transItem = NSMenuItem(title: L("翻译", "Translate"), action: #selector(handleAIAction(_:)), keyEquivalent: "")
            transItem.target = self
            transItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs, aiAction: "translate"))
            transItem.image = menuIcon("character.book.closed", color: MenuTint.ai)
            aiSub.addItem(transItem)

            let explainItem = NSMenuItem(title: L("AI 解释", "AI Explain"), action: #selector(handleAIAction(_:)), keyEquivalent: "")
            explainItem.target = self
            explainItem.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: activeURLs, aiAction: "explain"))
            explainItem.image = menuIcon("lightbulb", color: MenuTint.ai)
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
            item.image = menuIcon("eye", color: MenuTint.utility)
            return item
        }

        func makeSettingsItem() -> NSMenuItem {
            let item = NSMenuItem(
                title: L("闪点设置…", "SparkDot Settings…"),
                action: #selector(handleOpenSettings(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.image = menuIcon("gearshape", color: MenuTint.utility)
            return item
        }

        func makeFavoriteFoldersItem() -> NSMenuItem? {
            guard visibility.showFavoriteFolders else { return nil }
            let favorites = userPrefs.effectiveFavoriteFolders
            let favRoot = NSMenuItem(title: L("常用文件夹", "Favorite Folders"), action: nil, keyEquivalent: "")
            favRoot.image = menuIcon("star.fill", fallback: "folder.fill", color: MenuTint.favorite)

            let favSub = NSMenu(title: L("常用文件夹", "Favorite Folders"))
            let favExistsMap: [String: Bool] = Dictionary(
                favorites.map { ($0.id, FavoriteFolderManager.directoryExists(atPath: $0.path)) },
                uniquingKeysWith: { first, _ in first }
            )
            for entry in favorites {
                let exists = favExistsMap[entry.id] ?? false
                let baseTitle = FavoriteFolderManager.displayTitle(for: entry, in: favorites)
                let title = exists ? baseTitle : L("\(baseTitle)（不存在）", "\(baseTitle) (Missing)")
                let openItem = NSMenuItem(
                    title: title,
                    action: exists ? #selector(handleOpenFavoriteFolder(_:)) : nil,
                    keyEquivalent: ""
                )
                openItem.target = exists ? self : nil
                openItem.isEnabled = exists
                if exists {
                    openItem.tag = registerPayload(MenuPayload(favoritePath: entry.path))
                }
                openItem.image = exists
                    ? menuIcon("folder.fill", color: MenuTint.favorite)
                    : menuIcon("folder.badge.questionmark", fallback: "folder", color: MenuTint.utility)
                favSub.addItem(openItem)
            }

            if menuKind == .contextualMenuForItems && !activeURLs.isEmpty && !favorites.isEmpty {
                let moveRoot = NSMenuItem(title: L("移动到常用文件夹", "Move to Favorite Folder"), action: nil, keyEquivalent: "")
                moveRoot.image = menuIcon("arrow.right.doc.on.clipboard", fallback: "folder.fill", color: MenuTint.favorite)
                let moveSub = NSMenu(title: moveRoot.title)
                for entry in favorites {
                    let exists = favExistsMap[entry.id] ?? false
                    let baseTitle = FavoriteFolderManager.displayTitle(for: entry, in: favorites)
                    let title = exists ? baseTitle : L("\(baseTitle)（不存在）", "\(baseTitle) (Missing)")
                    let item = NSMenuItem(
                        title: title,
                        action: exists ? #selector(handleMoveToFavorite(_:)) : nil,
                        keyEquivalent: ""
                    )
                    item.target = exists ? self : nil
                    item.isEnabled = exists
                    if exists {
                        item.tag = registerPayload(MenuPayload(selectedURLs: activeURLs, favoritePath: entry.path))
                    }
                    item.image = exists
                        ? menuIcon("folder.fill", color: MenuTint.favorite)
                        : menuIcon("folder.badge.questionmark", fallback: "folder", color: MenuTint.utility)
                    moveSub.addItem(item)
                }
                moveRoot.submenu = moveSub
                favSub.addItem(moveRoot)

                let copyRoot = NSMenuItem(title: L("复制到常用文件夹", "Copy to Favorite Folder"), action: nil, keyEquivalent: "")
                copyRoot.image = menuIcon("doc.on.doc", fallback: "folder.fill", color: MenuTint.copy)
                let copySub = NSMenu(title: copyRoot.title)
                for entry in favorites {
                    let exists = favExistsMap[entry.id] ?? false
                    let baseTitle = FavoriteFolderManager.displayTitle(for: entry, in: favorites)
                    let title = exists ? baseTitle : L("\(baseTitle)（不存在）", "\(baseTitle) (Missing)")
                    let item = NSMenuItem(
                        title: title,
                        action: exists ? #selector(handleCopyToFavorite(_:)) : nil,
                        keyEquivalent: ""
                    )
                    item.target = exists ? self : nil
                    item.isEnabled = exists
                    if exists {
                        item.tag = registerPayload(MenuPayload(selectedURLs: activeURLs, favoritePath: entry.path))
                    }
                    item.image = exists
                        ? menuIcon("folder.fill", color: MenuTint.copy)
                        : menuIcon("folder.badge.questionmark", fallback: "folder", color: MenuTint.utility)
                    copySub.addItem(item)
                }
                copyRoot.submenu = copySub
                favSub.addItem(copyRoot)
            }

            if !favSub.items.isEmpty {
                favSub.addItem(.separator())
            }

            if let favDir = openTargetDir {
                let alreadyFav = FavoriteFolderManager.isFavorite(favDir.path, in: favorites)
                let localizedName = FileManager.default.displayName(atPath: favDir.path)
                let dirName = localizedName.isEmpty ? (favDir.lastPathComponent.isEmpty ? favDir.path : favDir.lastPathComponent) : localizedName
                let toggleTitle = alreadyFav
                    ? L("将「\(dirName)」移出常用", "Remove \"\(dirName)\" from Favorites")
                    : L("将「\(dirName)」加入常用", "Add \"\(dirName)\" to Favorites")
                let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(handleToggleFavoriteFolder(_:)), keyEquivalent: "")
                toggleItem.target = self
                toggleItem.tag = registerPayload(MenuPayload(favoritePath: favDir.path))
                toggleItem.image = menuIcon(alreadyFav ? "star.slash" : "star.fill", color: alreadyFav ? MenuTint.utility : MenuTint.favorite)
                favSub.addItem(toggleItem)
            }

            let manageItem = NSMenuItem(title: L("管理常用文件夹…", "Manage Favorite Folders…"), action: #selector(handleOpenFavoriteSettings(_:)), keyEquivalent: "")
            manageItem.target = self
            manageItem.image = menuIcon("slider.horizontal.3", fallback: "gearshape", color: MenuTint.utility)
            favSub.addItem(manageItem)

            favRoot.submenu = favSub
            return favRoot
        }

        func makeCutItemsItem() -> NSMenuItem? {
            guard visibility.showCutAndMove && menuKind == .contextualMenuForItems && !activeURLs.isEmpty else { return nil }
            let count = activeURLs.count
            let title = count > 1
                ? L("剪切（\(count) 项）", "Cut (\(count) Items)")
                : L("剪切", "Cut")
            let item = NSMenuItem(title: title, action: #selector(handleCutFiles(_:)), keyEquivalent: "")
            item.target = self
            item.tag = registerPayload(MenuPayload(selectedURLs: activeURLs))
            item.image = menuIcon("scissors", color: MenuTint.copy)
            return item
        }

        func makePasteMoveItem() -> NSMenuItem? {
            guard visibility.showCutAndMove && menuKind == .contextualMenuForContainer, let dir = createDir else { return nil }
            let cutPaths = FinderCutBuffer.loadValidPaths()
            guard !cutPaths.isEmpty else { return nil }
            let title = cutPaths.count > 1
                ? L("移动粘贴到此处（\(cutPaths.count) 项）", "Move Here (\(cutPaths.count) Items)")
                : L("移动粘贴到此处", "Move Here")
            let item = NSMenuItem(title: title, action: #selector(handlePasteMove(_:)), keyEquivalent: "")
            item.target = self
            item.tag = registerPayload(MenuPayload(targetDirectory: dir))
            item.image = menuIcon("arrow.right.doc.on.clipboard", fallback: "doc.on.clipboard", color: MenuTint.create)
            return item
        }

        func makeCleanZipItem() -> NSMenuItem? {
            guard visibility.showCleanZip && menuKind == .contextualMenuForItems && !activeURLs.isEmpty else { return nil }
            let item = NSMenuItem(title: L("打包干净 ZIP", "Compress Clean ZIP"), action: #selector(handleCleanZip(_:)), keyEquivalent: "")
            item.target = self
            item.tag = registerPayload(MenuPayload(selectedURLs: activeURLs))
            item.image = menuIcon("doc.zipper", fallback: "archivebox.fill", color: MenuTint.inspect)
            return item
        }

        func makeBatchImagesItem() -> NSMenuItem? {
            guard visibility.showBatchImages, !imageURLs.isEmpty, imageURLs.count == activeURLs.count else { return nil }
            let item = NSMenuItem(title: L("批量处理图片", "Process Images"),
                                  action: #selector(handleImageBatch(_:)), keyEquivalent: "")
            if imageURLs.count > AppConfig.maxBatchActionFiles {
                item.title = L("批量处理图片（每次最多 100 张）", "Process Images (up to 100)")
                item.action = nil
                item.isEnabled = false
            }
            item.target = self
            item.tag = registerPayload(MenuPayload(targetDirectory: createDir, selectedURLs: imageURLs))
            item.image = menuIcon("photo.stack", color: MenuTint.capture)
            return item
        }

        func makeItem(_ command: FinderCommand) -> NSMenuItem? {
            switch command {
            case .path: return makeCopyPathItem()
            case .create: return makeNewFileItem()
            case .open: return makeOpenWithItem()
            case .favorites: return makeFavoriteFoldersItem()
            case .ai: return makeAIAssistantItem()
            case .capture: return makeSmartCaptureItem()
            case .windows: return makeWindowArrangeItem()
            case .copy: return makeMoreCopyItem()
            case .inspect: return makeInspectItem()
            case .hidden: return makeToggleHiddenItem()
            case .ocr: return makeOCRImageItem()
            case .batchImages: return makeBatchImagesItem()
            case .cut: return makeCutItemsItem()
            case .zip: return makeCleanZipItem()
            }
        }
        func append(_ group: FinderGroup, to target: NSMenu) {
            for command in visibility.ordered(group) {
                if let item = makeItem(command) { target.addItem(item) }
            }
        }

        let background = menuKind == .contextualMenuForContainer
        if background, let paste = makePasteMoveItem() { menu.addItem(paste) }
        append(background ? .background : .selection, to: menu)
        let more = NSMenu(title: L("更多", "More"))
        append(background ? .backgroundMore : .selectionMore, to: more)
        if background { more.addItem(makeSettingsItem()) }
        if !more.items.isEmpty {
            let root = NSMenuItem(title: more.title, action: nil, keyEquivalent: "")
            root.image = menuIcon("ellipsis", fallback: "ellipsis.circle", color: MenuTint.utility)
            root.submenu = more
            menu.addItem(root)
        }

        guard !menu.items.isEmpty else { return nil }
        if menuKind == .contextualMenuForItems {
            // 与系统/其他扩展（如「隔空传送」）拉开清晰视觉分隔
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

    @objc private func handleImageBatch(_ sender: NSMenuItem) {
        let files = resolveSelectedURLs(for: sender)
        let items = files.count > AppConfig.maxBatchActionFiles ? [] : files.map { URLQueryItem(name: "path", value: $0.path) }
        if let url = FileCreationHelper.makeActionURL(action: "batch-images", queryItems: items) {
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

    @objc private func handleOpenFavoriteFolder(_ sender: NSMenuItem) {
        guard let path = payloadByTag[sender.tag]?.favoritePath,
              let url = FileCreationHelper.makeActionURL(
                action: "open-favorite",
                queryItems: [URLQueryItem(name: "dir", value: path)]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleToggleFavoriteFolder(_ sender: NSMenuItem) {
        guard let path = payloadByTag[sender.tag]?.favoritePath ?? resolveTargetDirectory(for: sender)?.path,
              let url = FileCreationHelper.makeActionURL(
                action: "toggle-favorite",
                queryItems: [URLQueryItem(name: "dir", value: path)]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    private func openBatchFileAction(action: String, urls: [URL], extraQueryItems: [URLQueryItem] = []) {
        guard !urls.isEmpty else { return }
        if urls.count > AppConfig.maxBatchActionFiles {
            if let url = FileCreationHelper.makeActionURL(
                action: "batch-limit-exceeded",
                queryItems: [
                    URLQueryItem(name: "op", value: action),
                    URLQueryItem(name: "total", value: String(urls.count)),
                    URLQueryItem(name: "limit", value: String(AppConfig.maxBatchActionFiles))
                ]
            ) {
                NSWorkspace.shared.open(url)
            }
            return
        }
        var items = extraQueryItems
        items.append(contentsOf: urls.map { URLQueryItem(name: "path", value: $0.path) })
        if let url = FileCreationHelper.makeActionURL(action: action, queryItems: items) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleMoveToFavorite(_ sender: NSMenuItem) {
        guard let dest = payloadByTag[sender.tag]?.favoritePath else { return }
        let urls = resolveSelectedURLs(for: sender)
        openBatchFileAction(
            action: "move-to-favorite",
            urls: urls,
            extraQueryItems: [URLQueryItem(name: "dest", value: dest)]
        )
    }

    @objc private func handleCopyToFavorite(_ sender: NSMenuItem) {
        guard let dest = payloadByTag[sender.tag]?.favoritePath else { return }
        let urls = resolveSelectedURLs(for: sender)
        openBatchFileAction(
            action: "copy-to-favorite",
            urls: urls,
            extraQueryItems: [URLQueryItem(name: "dest", value: dest)]
        )
    }

    @objc private func handleOpenFavoriteSettings(_ sender: NSMenuItem) {
        if let url = FileCreationHelper.makeActionURL(action: "open-favorite-settings", queryItems: []) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleCutFiles(_ sender: NSMenuItem) {
        let urls = resolveSelectedURLs(for: sender)
        openBatchFileAction(action: "cut-files", urls: urls)
    }

    @objc private func handlePasteMove(_ sender: NSMenuItem) {
        guard let dir = resolveTargetDirectory(for: sender),
              let url = FileCreationHelper.makeActionURL(
                action: "paste-move",
                queryItems: [URLQueryItem(name: "dir", value: dir.path)]
              ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleCleanZip(_ sender: NSMenuItem) {
        let urls = resolveSelectedURLs(for: sender)
        openBatchFileAction(action: "clean-zip", urls: urls)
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
