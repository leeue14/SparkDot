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
            LocalOCR.recognizeText(from: multiPaths) { [weak self] result in
                switch result {
                case .success(let text):
                    if silent {
                        self?.writeClipboard(text)
                        ToastHUD.shared.show(
                            message: L("已提取图片文字", "Text Extracted"),
                            subtitle: L("共 \(text.count) 字 · 在本机识别，不上传", "\(text.count) chars · Recognized locally"),
                            symbol: "text.viewfinder",
                            tint: .systemPurple,
                            duration: 1.8
                        )
                    } else {
                        let autoCopy = ExternalToolManager.loadPreferences().effectiveAutoCopyOCRResult
                        if autoCopy {
                            self?.writeClipboard(text)
                        }
                        self?.presentOCRResultDialog(text: text, sourceURLs: multiPaths, didAutoCopy: autoCopy)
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
                subtitle: L("菜单栏 ✦ → AI 引擎设置…", "Menu Bar ✦ → AI Engine Settings…"),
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
        guard kind.isIWork, let appName = kind.iWorkAppName, let bundleID = kind.iWorkBundleID else {
            showErrorAlert(
                title: L("缺少模板文件", "Missing Template"),
                detail: L("未找到内置模板 \(kind.templateFileName)，请重新安装闪点。", "Bundled template \(kind.templateFileName) is missing.")
            )
            return
        }

        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil else {
            showErrorAlert(
                title: L("未安装 \(appName)", "\(appName) Not Installed"),
                detail: L("请先从 App Store 免费安装 \(appName)，再使用「新建\(kind.title)」。你也可以直接使用 Word / Excel / PPT。",
                          "Install \(appName) from the App Store first, or create Word / Excel / PowerPoint documents instead.")
            )
            return
        }

        ToastHUD.shared.show(
            message: L("正在通过 \(appName) 新建…", "Creating via \(appName)…"),
            subtitle: targetURL.lastPathComponent,
            symbol: kind.sfSymbol,
            tint: .systemBlue,
            duration: 1.8
        )

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let escapedPath = targetURL.path
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let script = """
            tell application "\(appName)"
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

}
