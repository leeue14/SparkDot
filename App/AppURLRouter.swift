import Cocoa
import os

extension AppDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleCustomURL(url)
        }
    }

    func handleCustomURL(_ url: URL) {
        guard url.scheme == AppConfig.urlScheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return
        }

        let allItems = components.queryItems ?? []
        let queryMap = Dictionary(
            allItems.compactMap { item -> (String, String)? in
                guard let value = item.value else { return nil }
                return (item.name, value)
            },
            uniquingKeysWith: { _, last in last }
        )

        // 强校验内部共享随机令牌，静默丢弃来自外部网页/未授权进程的调用
        guard IPCAuthToken.isValid(queryMap["token"]) else {
            appLogger.warning("Rejected unauthorized custom URL action: \(components.host ?? "unknown", privacy: .public)")
            return
        }

        let multiPaths = allItems
            .filter { $0.name == "path" }
            .compactMap(\.value)
            .filter { !$0.isEmpty }
            .map { URL(fileURLWithPath: $0) }

        appLogger.info("Received action: \(components.host ?? "unknown", privacy: .public)")

        switch components.host {
        case "open-settings":
            openPreferencesWindow()

        case "new-file":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty else { return }
            let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
            presentNewFileDialog(in: dirURL)

        case "office-create":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty,
                  let kindRaw = queryMap["kind"],
                  let kind = OfficeTemplateKind(rawValue: kindRaw) else { return }
            let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
            createOfficeOrIWorkFile(kind: kind, in: dirURL)

        case "quick-create":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty,
                  let ext = queryMap["ext"] else { return }
            let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
            let builtin = BuiltinFileType.defaults.first(where: { $0.ext == ext })
            let baseName = builtin?.defaultBaseName ?? "未命名"
            let content = (builtin?.initialContent ?? "").data(using: .utf8) ?? Data()
            let executable = builtin?.isExecutable ?? false
            let targetURL = FileCreationHelper.uniqueURL(in: dirURL, baseName: baseName, ext: ext)
            do {
                let created = try FileCreationHelper.createFile(at: targetURL, content: content, executable: executable)
                revealInFinder(created)
                ToastHUD.shared.show(
                    message: L("已新建文件", "File Created"),
                    subtitle: created.lastPathComponent,
                    symbol: "doc.badge.plus",
                    tint: .systemGreen
                )
            } catch {
                appLogger.error("quick-create failed: \(error.localizedDescription, privacy: .public)")
                showErrorAlert(
                    title: L("无法新建文件", "Failed to Create File"),
                    detail: L("位置：\(dirURL.path)\n原因：\(error.localizedDescription)", "Location: \(dirURL.path)\nReason: \(error.localizedDescription)")
                )
            }

        case "paste-file":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty else { return }
            let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
            do {
                let savedURL = try ClipboardFileSaver.saveClipboard(to: dirURL)
                revealInFinder(savedURL)
                ToastHUD.shared.show(
                    message: L("已将剪贴板存为文件", "Saved Clipboard as File"),
                    subtitle: savedURL.lastPathComponent,
                    symbol: "doc.on.clipboard.fill",
                    tint: .systemGreen
                )
            } catch {
                ToastHUD.shared.show(
                    message: L("无法保存剪贴板", "Failed to Save Clipboard"),
                    subtitle: error.localizedDescription,
                    symbol: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    duration: 1.8
                )
            }

        case "template-create":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty,
                  let templatePath = queryMap["template"], !templatePath.isEmpty else { return }
            let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
            let templateURL = URL(fileURLWithPath: templatePath)
            let baseName = templateURL.deletingPathExtension().lastPathComponent
            let ext = templateURL.pathExtension
            let targetURL = FileCreationHelper.uniqueURL(in: dirURL, baseName: baseName, ext: ext)
            do {
                try FileManager.default.copyItem(at: templateURL, to: targetURL)
                revealInFinder(targetURL)
                ToastHUD.shared.show(
                    message: L("已从模板新建", "Created from Template"),
                    subtitle: targetURL.lastPathComponent,
                    symbol: "doc.on.doc.fill",
                    tint: .systemGreen
                )
            } catch {
                appLogger.error("template-create failed: \(error.localizedDescription, privacy: .public)")
                showErrorAlert(
                    title: L("从模板新建失败", "Failed to Create from Template"),
                    detail: L("位置：\(dirURL.path)\n原因：\(error.localizedDescription)", "Location: \(dirURL.path)\nReason: \(error.localizedDescription)")
                )
            }

        case "copy-path":
            // 仅接受路径列表，由主程序自行拼接内容（绝不信任 URL 中的任意 text 参数）
            guard !multiPaths.isEmpty else { return }
            let count = multiPaths.count
            let mode = queryMap["mode"] ?? "path"
            let copiedText: String
            let title: String
            let subtitle: String?
            if mode == "at" {
                copiedText = AIContextPacker.formatAtReferences(for: multiPaths)
                title = count > 1
                    ? L("已复制 \(count) 个 @引用路径", "Copied \(count) @Paths")
                    : L("已复制 @引用路径", "Copied @Path")
                subtitle = L("可直接粘贴到 Claude Code / Codex / Cursor", "Ready to paste into Claude Code / Codex / Cursor")
            } else {
                copiedText = multiPaths.map(\.path).joined(separator: "\n")
                title = count > 1
                    ? L("已复制 \(count) 项路径", "Copied \(count) Paths")
                    : L("已复制路径", "Path Copied")
                subtitle = count == 1 ? multiPaths.first?.lastPathComponent : nil
            }
            writeClipboard(copiedText)
            ToastHUD.shared.show(
                message: title,
                subtitle: subtitle,
                symbol: "doc.on.clipboard.fill",
                tint: .systemBlue
            )

        case "pack-ai":
            guard !multiPaths.isEmpty else { return }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = AIContextPacker.pack(urls: multiPaths)
                DispatchQueue.main.async {
                    guard result.fileCount > 0 else {
                        let sub = result.sensitiveSkippedCount > 0
                            ? L("已自动保护 \(result.sensitiveSkippedCount) 个密钥文件", "Protected \(result.sensitiveSkippedCount) secret file(s)")
                            : (result.skippedCount > 0 ? L("已跳过 \(result.skippedCount) 个二进制或超大文件", "Skipped \(result.skippedCount) binary/large file(s)") : nil)
                        ToastHUD.shared.show(
                            message: L("未找到可打包的文本文件", "No Text Files to Pack"),
                            subtitle: sub,
                            symbol: "exclamationmark.triangle.fill",
                            tint: .systemOrange,
                            duration: 1.8
                        )
                        return
                    }
                    self?.writeClipboard(result.markdown)
                    var sub = L("\(result.fileCount) 个文件", "\(result.fileCount) file(s)")
                    if result.sensitiveSkippedCount > 0 {
                        sub += L("，挡掉了 \(result.sensitiveSkippedCount) 个密钥文件", ", blocked \(result.sensitiveSkippedCount) secret file(s)")
                    } else if result.skippedCount > 0 {
                        sub += L("，跳过了 \(result.skippedCount) 个文件", ", skipped \(result.skippedCount)")
                    }
                    ToastHUD.shared.show(
                        message: L("已打包为 AI 上下文", "Packed for AI"),
                        subtitle: sub,
                        symbol: "sparkles",
                        tint: .systemPurple,
                        duration: 1.9
                    )
                }
            }

        case "copy-tree":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty else { return }
            let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = AIContextPacker.buildTree(for: dirURL)
                DispatchQueue.main.async {
                    self?.writeClipboard(result.treeText)
                    let sub = L(
                        "\(dirURL.lastPathComponent)/ · \(result.entryCount) 项\(result.truncated ? "（已截断）" : "")",
                        "\(dirURL.lastPathComponent)/ · \(result.entryCount) items\(result.truncated ? " (truncated)" : "")"
                    )
                    ToastHUD.shared.show(
                        message: L("已复制目录树", "Directory Tree Copied"),
                        subtitle: sub,
                        symbol: "list.bullet.indent",
                        tint: .systemIndigo,
                        duration: 1.6
                    )
                }
            }

        case "ocr-image":
            guard !multiPaths.isEmpty else { return }
            let silent = queryMap["silent"] == "1"
            LocalOCR.recognizeDetailed(from: multiPaths) { [weak self] result in
                switch result {
                case .success(let detail):
                    let text = detail.primaryText
                    if silent {
                        self?.writeClipboard(text)
                        ToastHUD.shared.show(
                            message: detail.isBarcodeOnly ? L("已识别二维码内容", "QR Content Extracted") : L("已提取图片文字", "Text Extracted"),
                            subtitle: L("共 \(text.count) 字 · 在本机识别，不上传", "\(text.count) chars · Recognized locally"),
                            symbol: detail.isBarcodeOnly ? "qrcode.viewfinder" : "text.viewfinder",
                            tint: .systemPurple,
                            duration: 1.8
                        )
                    } else {
                        let autoCopy = ExternalToolManager.loadPreferences().effectiveAutoCopyOCRResult
                        if autoCopy {
                            self?.writeClipboard(text)
                        }
                        self?.presentOCRResultDialog(
                            text: text,
                            sourceURLs: multiPaths,
                            detectedBarcodes: detail.barcodePayloads,
                            didAutoCopy: autoCopy
                        )
                    }
                case .failure(let err):
                    ToastHUD.shared.show(
                        message: L("未能识别到图片文字", "No Text Recognized"),
                        subtitle: err.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        duration: 1.8
                    )
                }
            }

        case "open-tool":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty,
                  let toolId = queryMap["tool"], !toolId.isEmpty else { return }
            let targetURL = URL(fileURLWithPath: dirPath)
            openInExternalTool(toolId: toolId, targetURL: targetURL)

        case "window-action":
            guard let rawAction = queryMap["action"],
                  let action = WindowAction(rawValue: rawAction) else { return }
            WindowManager.shared.perform(action)

        case "smart-capture":
            let dirURL: URL
            if let dirPath = queryMap["dir"], !dirPath.isEmpty {
                dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
            } else {
                dirURL = AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
            }
            triggerSmartCapture(saveDirectory: dirURL)

        case "toggle-hidden-files":
            toggleHiddenFilesAction()

        case "ai-action":
            guard !multiPaths.isEmpty else { return }
            let kindRaw = queryMap["kind"] ?? "summarize"
            handleAIFileAction(kindRaw: kindRaw, urls: multiPaths)

        case "inspect-files":
            guard !multiPaths.isEmpty else { return }
            presentFileInspectorDialog(urls: multiPaths)

        case "open-favorite":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty else { return }
            openFavoriteFolder(at: dirPath)

        case "toggle-favorite":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty else { return }
            toggleFavoriteFolder(at: dirPath)

        case "move-to-favorite":
            guard let destPath = queryMap["dest"], !destPath.isEmpty, !multiPaths.isEmpty else { return }
            transferFilesToFavorite(sources: multiPaths, destinationDirPath: destPath, isMove: true)

        case "copy-to-favorite":
            guard let destPath = queryMap["dest"], !destPath.isEmpty, !multiPaths.isEmpty else { return }
            transferFilesToFavorite(sources: multiPaths, destinationDirPath: destPath, isMove: false)

        case "open-favorite-settings":
            openPreferences(tab: 1)

        case "cut-files":
            guard !multiPaths.isEmpty else { return }
            cutFilesForMove(multiPaths)

        case "paste-move":
            guard let dirPath = queryMap["dir"], !dirPath.isEmpty else { return }
            pasteCutFiles(toDirectoryPath: dirPath)

        case "clean-zip":
            guard !multiPaths.isEmpty else { return }
            createCleanZip(for: multiPaths)

        case "batch-limit-exceeded":
            let total = Int(queryMap["total"] ?? "") ?? 0
            let limit = Int(queryMap["limit"] ?? "") ?? AppConfig.maxBatchActionFiles
            ToastHUD.shared.show(
                message: L("一次最多处理 \(limit) 项", "Up to \(limit) Items per Action"),
                subtitle: total > 0
                    ? L("当前选中 \(total) 项，未做任何改动，请分批操作或直接选父文件夹", "\(total) selected — no changes made. Split into batches or select the parent folder.")
                    : L("未做任何改动，请分批操作或直接选父文件夹", "No changes made. Split into batches or select the parent folder."),
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange,
                duration: 2.4
            )

        default:
            break
        }
    }


    func openInExternalTool(toolId: String, targetURL: URL) {
        let tools = ExternalToolManager.loadCachedTools()
        guard let tool = tools.first(where: { $0.id == toolId }) else {
            showErrorAlert(
                title: L("未找到对应工具", "Tool Not Found"),
                detail: L("请点击菜单栏「刷新已安装开发工具」后重试。", "Click 'Refresh Installed Dev Tools' in the menu bar and try again.")
            )
            return
        }

        var isDir: ObjCBool = false
        let dirURL: URL
        if FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir), isDir.boolValue {
            dirURL = targetURL
        } else {
            dirURL = targetURL.deletingLastPathComponent()
        }

        let handleFeedback: (TerminalLauncher.LaunchFeedback) -> Void = { [weak self] feedback in
            DispatchQueue.main.async {
                switch feedback {
                case .started(let title, let subtitle):
                    ToastHUD.shared.show(message: title, subtitle: subtitle, symbol: tool.sfSymbol, tint: .systemOrange, duration: 1.2)
                case .openedWithClipboardCommand(let title, let subtitle):
                    ToastHUD.shared.show(message: title, subtitle: subtitle, symbol: tool.sfSymbol, tint: .systemOrange, duration: 2.2)
                case .failed(let title, let detail):
                    self?.showErrorAlert(title: title, detail: detail)
                }
            }
        }

        switch tool.category {
        case .terminal:
            TerminalLauncher.openDirectory(dirURL, in: tool, completion: handleFeedback)

        case .editor:
            let appURL = URL(fileURLWithPath: tool.targetPath)
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open([targetURL], withApplicationAt: appURL, configuration: config) { _, error in
                if let error = error {
                    handleFeedback(.failed(title: L("打开 \(tool.name) 失败", "Failed to Open \(tool.name)"), detail: error.localizedDescription))
                } else {
                    handleFeedback(.started(title: L("正在打开 \(tool.name)", "Opening \(tool.name)"), subtitle: targetURL.lastPathComponent))
                }
            }

        case .aiCLI:
            guard let cliPath = tool.cliCommand else { return }
            guard let preferredTerminal = ExternalToolManager.resolvePreferredTerminal(from: tools) else {
                showErrorAlert(
                    title: L("未找到可用终端", "No Terminal Found"),
                    detail: L("请先在菜单栏选择默认终端。", "Please select a default terminal from the menu bar first.")
                )
                return
            }
            let baseName = tool.name.components(separatedBy: " (").first ?? tool.name
            TerminalLauncher.runCLI(cliPath, cliDisplayName: baseName, inDirectory: dirURL, using: preferredTerminal, completion: handleFeedback)
        }
    }


    func handleAIFileAction(kindRaw: String, urls: [URL]) {
        let cfg = ExternalToolManager.loadPreferences().effectiveAIConfig
        guard cfg.isReady else {
            ToastHUD.shared.show(
                message: L("请先配置并启用 AI 引擎", "Configure & Enable AI Engine First"),
                subtitle: L("已为你打开设置 → AI", "Opened Settings → AI"),
                symbol: "sparkles",
                tint: .systemOrange,
                duration: 2.0
            )
            openAIEnginePreferences()
            return
        }

        if kindRaw == "rename" {
            let fileOnlyURLs = urls.filter { url in
                var isDir: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
            }
            guard !fileOnlyURLs.isEmpty else {
                ToastHUD.shared.show(
                    message: L("请选择需要重命名的文件", "Please Select Files to Rename"),
                    symbol: "exclamationmark.triangle.fill",
                    tint: .systemOrange
                )
                return
            }
            activeAIRenameController?.close()
            let controller = AIRenameWindowController(fileURLs: fileOnlyURLs) { [weak self] in
                self?.activeAIRenameController = nil
            }
            activeAIRenameController = controller
            controller.showAndGenerate()
            return
        }

        let task: AITaskKind
        switch kindRaw {
        case "translate": task = .translate
        case "explain":   task = .explain
        case "toMarkdown": task = .toMarkdown
        default:          task = .summarize
        }

        let saveDir = urls.first?.deletingLastPathComponent()
            ?? AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)

        if urls.count == 1, let only = urls.first,
           cfg.mode == .api && cfg.visionEnabled,
           AppConfig.ocrImageExtensions.contains(only.pathExtension.lowercased()) {
            ToastHUD.shared.show(
                message: L("正在准备图片…", "Preparing Image…"),
                subtitle: only.lastPathComponent,
                symbol: "sparkles",
                tint: .systemPurple,
                duration: 1.0
            )
            DispatchQueue.global(qos: .userInitiated).async {
                let dataURI = AIClient.encodeImageAsDataURI(from: only)
                let ocrFallback = DocumentExtractor.extractShortPreviewSync(for: only, maxChars: 4000)
                DispatchQueue.main.async { [weak self] in
                    self?.presentAIResultDialog(
                        task: task,
                        sourceLabel: only.lastPathComponent,
                        sourceText: ocrFallback,
                        imageDataURI: dataURI,
                        saveDirectory: saveDir
                    )
                }
            }
            return
        }

        ToastHUD.shared.show(
            message: L("正在本地提取文件内容…", "Extracting File Content Locally…"),
            subtitle: urls.count > 1
                ? L("共 \(urls.count) 项 · 自动过滤敏感密钥", "\(urls.count) items · Secrets filtered")
                : urls.first?.lastPathComponent,
            symbol: "doc.text.magnifyingglass",
            tint: .systemPurple,
            duration: 1.2
        )

        DocumentExtractor.extractContext(from: urls) { [weak self] result in
            switch result {
            case .success(let ctx):
                if !ctx.skippedSensitiveNames.isEmpty {
                    ToastHUD.shared.show(
                        message: L("已自动保护敏感文件", "Sensitive Files Protected"),
                        subtitle: L("已跳过 \(ctx.skippedSensitiveNames.joined(separator: "、"))", "Skipped \(ctx.skippedSensitiveNames.joined(separator: ", "))"),
                        symbol: "lock.shield.fill",
                        tint: .systemOrange,
                        duration: 1.6
                    )
                }
                self?.presentAIResultDialog(
                    task: task,
                    sourceLabel: ctx.sourceLabel,
                    sourceText: ctx.text,
                    imageDataURI: nil,
                    saveDirectory: saveDir
                )
            case .failure(let error):
                ToastHUD.shared.show(
                    message: L("无法启动 AI 分析", "Unable to Start AI Analysis"),
                    subtitle: error.localizedDescription,
                    symbol: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    duration: 2.2
                )
            }
        }
    }

    // MARK: - Office & iWork Blank Document Creation

    func createOfficeOrIWorkFile(kind: OfficeTemplateKind, in dirURL: URL) {
        let fm = FileManager.default
        let targetURL = FileCreationHelper.uniqueURL(in: dirURL, baseName: kind.defaultBaseName, ext: kind.rawValue)

        // 1. 优先使用内置打包的空白模板（Word / Excel / PPT 始终内置；iWork 如存在亦直接使用）
        let bundledTemplate = Bundle.main.resourceURL?
            .appendingPathComponent("OfficeTemplates", isDirectory: true)
            .appendingPathComponent(kind.templateFileName)
        let cachedTemplateDir = AppConfig.appSupportDirectoryURL
            .appendingPathComponent("OfficeTemplatesCache", isDirectory: true)
        let cachedTemplate = cachedTemplateDir.appendingPathComponent(kind.templateFileName)

        let existingTemplate: URL? = {
            if let bundled = bundledTemplate, fm.fileExists(atPath: bundled.path) {
                return bundled
            }
            if fm.fileExists(atPath: cachedTemplate.path) {
                return cachedTemplate
            }
            return nil
        }()

        if let templateURL = existingTemplate {
            do {
                try fm.copyItem(at: templateURL, to: targetURL)
                revealInFinder(targetURL)
                ToastHUD.shared.show(
                    message: L("已新建\(kind.title)", "Created \(kind.title)"),
                    subtitle: targetURL.lastPathComponent,
                    symbol: kind.sfSymbol,
                    tint: .systemGreen
                )
            } catch {
                appLogger.error("office-create copy failed: \(error.localizedDescription, privacy: .public)")
                showErrorAlert(
                    title: L("无法新建\(kind.title)", "Failed to Create \(kind.title)"),
                    detail: L("位置：\(dirURL.path)\n原因：\(error.localizedDescription)", "Location: \(dirURL.path)\nReason: \(error.localizedDescription)")
                )
            }
            return
        }

        // 2. iWork（Pages / Numbers / Keynote）在未内置二进制模板时，直接调用本机官方 App 生成 100% 原生空白文档并缓存复用
        guard kind.isIWork, let appName = kind.iWorkAppName, !kind.iWorkBundleIDs.isEmpty else {
            showErrorAlert(
                title: L("缺少模板文件", "Missing Template"),
                detail: L("未找到内置模板 \(kind.templateFileName)，请重新安装闪点。", "Bundled template \(kind.templateFileName) is missing.")
            )
            return
        }

        guard let resolved = kind.resolveInstalledIWorkApp(lookup: {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }) else {
            DispatchQueue.main.async {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.alertStyle = .informational
                alert.messageText = L("未安装 \(appName)", "\(appName) Not Installed")
                alert.informativeText = L(
                    "请先从 App Store 免费安装 \(appName)，再使用「新建\(kind.title)」。你也可以直接使用 Word / Excel / PPT。",
                    "Install \(appName) from the App Store first, or create Word / Excel / PowerPoint documents instead."
                )
                alert.addButton(withTitle: L("前往 App Store", "Open App Store"))
                alert.addButton(withTitle: L("取消", "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn {
                    let encoded = appName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? appName
                    if let url = URL(string: "macappstore://search.itunes.apple.com/WebObjects/MZSearch.woa/wa/search?media=software&term=\(encoded)") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            return
        }

        ToastHUD.shared.show(
            message: L("正在通过 \(appName) 新建…", "Creating via \(appName)…"),
            subtitle: targetURL.lastPathComponent,
            symbol: kind.sfSymbol,
            tint: .systemBlue,
            duration: 1.8
        )

        let resolvedBundleID = resolved.bundleID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let escapedPath = targetURL.path
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            // 用实际命中的 Bundle ID 唤起，兼容新版 Creator Studio（com.apple.*）与传统版（com.apple.iWork.*）
            let script = """
            tell application id "\(resolvedBundleID)"
                set newDoc to make new document
                save newDoc in POSIX file "\(escapedPath)"
                close newDoc saving no
            end tell
            """
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            let errPipe = Pipe()
            proc.standardError = errPipe
            do {
                try proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus == 0, FileManager.default.fileExists(atPath: targetURL.path) {
                    // 缓存一份供后续毫秒级秒建
                    try? FileManager.default.createDirectory(at: cachedTemplateDir, withIntermediateDirectories: true)
                    if !FileManager.default.fileExists(atPath: cachedTemplate.path) {
                        try? FileManager.default.copyItem(at: targetURL, to: cachedTemplate)
                    }
                    DispatchQueue.main.async {
                        self?.revealInFinder(targetURL)
                        ToastHUD.shared.show(
                            message: L("已新建\(kind.title)", "Created \(kind.title)"),
                            subtitle: targetURL.lastPathComponent,
                            symbol: kind.sfSymbol,
                            tint: .systemGreen
                        )
                    }
                } else {
                    let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    DispatchQueue.main.async {
                        self?.showErrorAlert(
                            title: L("无法新建\(kind.title)", "Failed to Create \(kind.title)"),
                            detail: errStr.isEmpty
                                ? L("请在系统设置中允许闪点控制 \(appName)。", "Please allow SparkDot to automate \(appName) in System Settings.")
                                : errStr
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.showErrorAlert(
                        title: L("无法新建\(kind.title)", "Failed to Create \(kind.title)"),
                        detail: error.localizedDescription
                    )
                }
            }
        }
    }

    // MARK: - Favorite Folders Actions

    func openFavoriteFolder(at rawPath: String) {
        let norm = FavoriteFolderManager.normalizePath(rawPath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: norm, isDirectory: &isDir), isDir.boolValue else {
            ToastHUD.shared.show(
                message: L("文件夹不存在", "Folder Not Found"),
                subtitle: L("路径已失效，可在「设置 → 右键菜单」中移除", "Path no longer exists; remove it in Settings → Context Menu"),
                symbol: "folder.badge.questionmark",
                tint: .systemOrange,
                duration: 2.0
            )
            return
        }
        let dirURL = URL(fileURLWithPath: norm, isDirectory: true)
        NSWorkspace.shared.open(dirURL)
        if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            finder.activate(options: [.activateIgnoringOtherApps])
        }
    }

    func toggleFavoriteFolder(at rawPath: String) {
        let norm = FavoriteFolderManager.normalizePath(rawPath)
        var prefs = ExternalToolManager.loadPreferences()
        var list = prefs.effectiveFavoriteFolders

        if FavoriteFolderManager.isFavorite(norm, in: list) {
            FavoriteFolderManager.removeFolder(path: norm, from: &list)
            prefs.favoriteFolders = list
            ExternalToolManager.savePreferences(prefs)
            preferencesController?.reloadData()
            ToastHUD.shared.show(
                message: L("已从常用文件夹移除", "Removed from Favorite Folders"),
                subtitle: URL(fileURLWithPath: norm).lastPathComponent,
                symbol: "star.slash",
                tint: .secondaryLabelColor
            )
            return
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: norm, isDirectory: &isDir), isDir.boolValue else {
            ToastHUD.shared.show(
                message: L("只能将文件夹加入常用", "Only Folders Can Be Favorited"),
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange
            )
            return
        }

        let res = FavoriteFolderManager.addFolder(path: norm, to: &list)
        if res.limitReached {
            ToastHUD.shared.show(
                message: L("常用文件夹最多 \(FavoriteFolderManager.maxCount) 个", "Up to \(FavoriteFolderManager.maxCount) Favorite Folders"),
                subtitle: L("请先在设置中移除不常用的目录", "Remove an unused folder in Settings first"),
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange,
                duration: 2.0
            )
            return
        }

        prefs.favoriteFolders = list
        ExternalToolManager.savePreferences(prefs)
        preferencesController?.reloadData()
        ToastHUD.shared.show(
            message: L("已加入常用文件夹", "Added to Favorite Folders"),
            subtitle: res.entry?.name ?? URL(fileURLWithPath: norm).lastPathComponent,
            symbol: "star.fill",
            tint: .systemOrange
        )
    }

    func transferFilesToFavorite(
        sources: [URL],
        destinationDirPath rawDest: String,
        isMove: Bool,
        isFromCutBuffer: Bool = false,
        onFinished: ((_ remainingFailedPaths: [String], _ destinationMissing: Bool) -> Void)? = nil
    ) {
        let destNorm = FavoriteFolderManager.normalizePath(rawDest)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: destNorm, isDirectory: &isDir), isDir.boolValue else {
            onFinished?(sources.map(\.path), true)
            ToastHUD.shared.show(
                message: L("目标文件夹不存在", "Destination Folder Not Found"),
                subtitle: isFromCutBuffer
                    ? L("待移动记录已保留，可换目标目录重试", "Cut items kept; try pasting into another folder")
                    : URL(fileURLWithPath: destNorm).lastPathComponent,
                symbol: "folder.badge.questionmark",
                tint: .systemOrange,
                duration: 2.0
            )
            return
        }

        let destURL = URL(fileURLWithPath: destNorm, isDirectory: true)
        let destName = FileManager.default.displayName(atPath: destNorm)

        // 仅当操作耗时超过 0.35 秒（大文件/多文件复制或跨卷移动）时显示进行中提示，小文件不闪烁两次 Toast
        let progressWork = DispatchWorkItem {
            let verb = isMove ? L("正在移动", "Moving") : L("正在复制", "Copying")
            let title = sources.count > 1
                ? L("\(verb) \(sources.count) 项到「\(destName)」…", "\(verb) \(sources.count) items to \(destName)…")
                : L("\(verb)到「\(destName)」…", "\(verb) to \(destName)…")
            let sub = sources.count == 1 ? sources[0].lastPathComponent : nil
            ToastHUD.shared.show(
                message: title,
                subtitle: sub,
                symbol: isMove ? "folder.badge.arrow.right" : "doc.on.doc.fill",
                tint: .systemBlue,
                duration: 2.5
            )
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: progressWork)

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            var succeeded = 0
            var skippedSame = 0
            var failedPaths: [String] = []

            for src in sources {
                let check = FavoriteFolderManager.canTransfer(sourceURL: src, toDestinationDir: destURL, isMove: isMove)
                if !check.allowed {
                    if check.sameParent {
                        skippedSame += 1
                    } else {
                        failedPaths.append(src.path)
                    }
                    continue
                }

                let dst = FavoriteFolderManager.uniqueDestinationURL(
                    in: destURL,
                    preferredName: src.lastPathComponent,
                    fileManager: fm
                )
                do {
                    if isMove {
                        try fm.moveItem(at: src, to: dst)
                    } else {
                        try fm.copyItem(at: src, to: dst)
                    }
                    succeeded += 1
                } catch {
                    appLogger.error("favorite transfer failed for \(src.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    failedPaths.append(src.path)
                }
            }

            DispatchQueue.main.async {
                progressWork.cancel()
                onFinished?(failedPaths, false)

                if succeeded > 0 {
                    let actionWord = isMove ? L("移动", "Moved") : L("复制", "Copied")
                    let title = succeeded == 1
                        ? L("已\(actionWord)到「\(destName)」", "\(actionWord) to \(destName)")
                        : L("已\(actionWord) \(succeeded) 项到「\(destName)」", "\(actionWord) \(succeeded) items to \(destName)")
                    var sub: String? = nil
                    if !failedPaths.isEmpty {
                        sub = isFromCutBuffer
                            ? L("另有 \(failedPaths.count) 项未成功，已保留在待移动队列", "\(failedPaths.count) item(s) failed and remain in cut queue")
                            : L("\(failedPaths.count) 项未处理（目录冲突或权限不足）", "\(failedPaths.count) item(s) could not be processed")
                    }
                    ToastHUD.shared.show(
                        message: title,
                        subtitle: sub,
                        symbol: isMove ? "folder.badge.arrow.right" : "doc.on.doc.fill",
                        tint: .systemGreen,
                        duration: failedPaths.isEmpty ? 1.5 : 2.2
                    )
                } else if skippedSame > 0 && failedPaths.isEmpty {
                    ToastHUD.shared.show(
                        message: L("文件已在「\(destName)」中", "Already in \(destName)"),
                        symbol: "checkmark.circle",
                        tint: .systemBlue
                    )
                } else {
                    ToastHUD.shared.show(
                        message: isMove ? L("移动失败", "Move Failed") : L("复制失败", "Copy Failed"),
                        subtitle: isFromCutBuffer
                            ? L("待移动记录已保留，可换目录或检查权限后重试", "Cut items kept; check permissions or try another folder")
                            : L("不能将文件夹移入自身子目录，或目标目录无写入权限", "Cannot move a folder into itself, or permission denied"),
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        duration: 2.2
                    )
                }
            }
        }
    }

    // MARK: - Cut / Paste Move & Clean ZIP

    func cutFilesForMove(_ urls: [URL]) {
        let validPaths = urls.map(\.path).filter { FileManager.default.fileExists(atPath: $0) }
        guard !validPaths.isEmpty else { return }
        FinderCutBuffer.save(paths: validPaths)
        let count = validPaths.count
        let subtitle = count == 1
            ? URL(fileURLWithPath: validPaths[0]).lastPathComponent
            : L("在目标目录空白处右键「移动粘贴到此处」", "Right-click in target folder to Move Here")
        ToastHUD.shared.show(
            message: count == 1 ? L("已剪切，待移动", "Cut Ready to Move") : L("已剪切 \(count) 项，待移动", "Cut \(count) Items Ready to Move"),
            subtitle: subtitle,
            symbol: "scissors",
            tint: .systemBlue,
            duration: 1.5
        )
    }

    func pasteCutFiles(toDirectoryPath rawDir: String) {
        guard let payload = FinderCutBuffer.loadPayload() else {
            FinderCutBuffer.clear()
            ToastHUD.shared.show(
                message: L("没有待移动的剪切项目", "No Cut Items to Move"),
                symbol: "info.circle",
                tint: .secondaryLabelColor
            )
            return
        }
        let sources = payload.paths.map { URL(fileURLWithPath: $0) }
        let expectedCreatedAt = payload.createdAt
        transferFilesToFavorite(
            sources: sources,
            destinationDirPath: rawDir,
            isMove: true,
            isFromCutBuffer: true
        ) { remainingFailedPaths, destinationMissing in
            // 目标目录不存在时完整保留记录；否则只清空已移动成功项，失败项留待重试
            guard !destinationMissing else { return }
            FinderCutBuffer.reconcileAfterMove(
                expectedCreatedAt: expectedCreatedAt,
                remainingFailedPaths: remainingFailedPaths
            )
        }
    }

    func createCleanZip(for urls: [URL]) {
        let fm = FileManager.default
        let validURLs = urls.filter { fm.fileExists(atPath: $0.path) }
        guard !validURLs.isEmpty else { return }

        let parentDir: URL
        let relNames: [String]
        let baseName: String
        switch CleanZipHelper.resolveBatchPlan(for: validURLs) {
        case .empty:
            return
        case .tooSpreadOut:
            ToastHUD.shared.show(
                message: L("选中文件跨目录太分散，未打包", "Selected Files Too Spread Out"),
                subtitle: L("请在同一文件夹或直接子目录内多选后再打包", "Select files within the same folder or immediate subfolders"),
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange,
                duration: 2.4
            )
            return
        case .ready(let dir, let rels, let name):
            guard fm.isWritableFile(atPath: dir.path) else {
                ToastHUD.shared.show(
                    message: L("目标目录无写入权限，无法打包", "Destination Folder Not Writable"),
                    subtitle: FileManager.default.displayName(atPath: dir.path),
                    symbol: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    duration: 2.2
                )
                return
            }
            parentDir = dir
            relNames = rels
            baseName = name
        }

        let zipURL = FavoriteFolderManager.uniqueDestinationURL(in: parentDir, preferredName: "\(baseName).zip", fileManager: fm)

        ToastHUD.shared.show(
            message: L("正在打包干净 ZIP…", "Creating Clean ZIP…"),
            subtitle: zipURL.lastPathComponent,
            symbol: "doc.zipper",
            tint: .systemBlue,
            duration: 1.4
        )

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            proc.currentDirectoryURL = parentDir
            proc.arguments = CleanZipHelper.zipArguments(outputZipPath: zipURL.path, relativeNames: relNames)
            let errPipe = Pipe()
            proc.standardError = errPipe
            proc.standardOutput = Pipe()
            do {
                try proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus == 0, FileManager.default.fileExists(atPath: zipURL.path) {
                    let bytes = (try? FileManager.default.attributesOfItem(atPath: zipURL.path)[.size] as? NSNumber)?.int64Value ?? 0
                    let sizeStr = FileInspectorWindowController.formatByteCount(bytes)
                    DispatchQueue.main.async {
                        self?.revealInFinder(zipURL)
                        ToastHUD.shared.show(
                            message: L("已生成干净 ZIP", "Clean ZIP Created"),
                            subtitle: "\(zipURL.lastPathComponent) · \(sizeStr)",
                            symbol: "doc.zipper",
                            tint: .systemGreen,
                            duration: 1.6
                        )
                    }
                } else {
                    let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    DispatchQueue.main.async {
                        self?.showErrorAlert(
                            title: L("打包 ZIP 失败", "Failed to Create ZIP"),
                            detail: errStr.isEmpty ? L("压缩过程中出现错误，请检查目标目录写入权限。", "An error occurred while zipping; check folder write permissions.") : errStr
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.showErrorAlert(
                        title: L("打包 ZIP 失败", "Failed to Create ZIP"),
                        detail: error.localizedDescription
                    )
                }
            }
        }
    }

}
