import Cocoa
import FinderSync
import os

let appLogger = Logger(subsystem: AppConfig.appBundleID, category: "App")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, PreferencesWindowDelegate {
    var statusItem: NSStatusItem!
    var activeNewFileController: NewFileWindowController?
    var activeOCRController: OCRResultWindowController?
    var activeTranslateController: TranslateOverlayWindowController?
    var activeAIResultController: AIResultWindowController?
    var activeAIRenameController: AIRenameWindowController?
    var activeFileInspectorController: FileInspectorWindowController?
    var preferencesController: PreferencesWindowController?
    let statusMenu = NSMenu()
    var availableUpdate: ReleaseUpdateInfo?
    let updateBannerItem = NSMenuItem(title: "", action: #selector(openAvailableUpdateAction), keyEquivalent: "")
    let smartCaptureMenuItem = NSMenuItem(title: "", action: #selector(captureToClipboardAction), keyEquivalent: "")
    let longCaptureMenuItem = NSMenuItem(title: "", action: #selector(scrollCaptureAction), keyEquivalent: "")
    let captureOCRMenuItem = NSMenuItem(title: "", action: #selector(captureAndOCRAction), keyEquivalent: "")
    let clipboardItem = NSMenuItem(title: "", action: #selector(openClipboard), keyEquivalent: "")
    let recentFilesMenuItem = NSMenuItem(title: "", action: #selector(PreviewTools.openRecent), keyEquivalent: "")
    let batchImagesMenuItem = NSMenuItem(title: "", action: #selector(PreviewTools.openBatch), keyEquivalent: "")
    let undoLastRenameMenuItem = NSMenuItem(title: "", action: #selector(undoLastAIRenameAction), keyEquivalent: "")
    let organizerMenuItem = NSMenuItem(title: "", action: #selector(openOrganizerPreferences), keyEquivalent: "")
    let prefsMenuItem = NSMenuItem(title: "", action: #selector(openPreferencesWindow), keyEquivalent: ",")
    let sponsorMenuItem = NSMenuItem(title: "", action: #selector(openSponsorPreferences), keyEquivalent: "")
    let captureRootItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let toolsRootItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let windowMenu = NSMenu(title: "")
    let windowRootItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let favoritesMenu = NSMenu(title: "")
    let favoritesRootItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let toggleHiddenFilesMenuItem = NSMenuItem(title: "", action: #selector(toggleHiddenFilesAction), keyEquivalent: "")
    let windowHotkeysToggleItem = NSMenuItem(title: "", action: #selector(toggleWindowHotkeysAction), keyEquivalent: "")
    let quitMenuItem = NSMenuItem(title: "", action: #selector(quitAppAction), keyEquivalent: "q")

    func applicationDidFinishLaunching(_ notification: Notification) {
        SparkAppearance.apply()
        // 在任何地方写设置之前记下：这台电脑以前有没有用过闪点（决定“在此处打开”按老用户还是新用户处理）
        let hadPreferencesBefore = FileManager.default.fileExists(atPath: ExternalToolManager.preferencesFileURL.path)
        // 首次启动优先迁移旧版 MenuSpark 的偏好设置、模板、0600 API Key 与开机自启
        let migrationSummary = LegacyMigrationHelper.migrateFromMenuSparkIfNeeded()
        let didMigrateLegacy = migrationSummary.migratedPreferences
            || migrationSummary.migratedTemplatesCount > 0
            || migrationSummary.migratedHiddenState
            || migrationSummary.migratedAPIKey
            || migrationSummary.migratedLaunchAgent
        _ = IPCAuthToken.ensureToken()
        FileCreationHelper.ensureTemplatesDirectory()
        _ = FinderHiddenFilesHelper.readSystemStateAndSyncCache()

        ProGate.shared.onLockedFeatureAttempt = { feature, onUnlocked in
            ProUnlockWindowController.shared.present(for: feature, onUnlocked: onUnlocked)
        }
        NotificationCenter.default.addObserver(
            forName: ProGate.didChangeNotification,
            object: ProGate.shared,
            queue: .main
        ) { [weak self] _ in
            self?.refreshLocalizedStaticMenuTitles()
            MenuBarOrganizerController.shared.applyCurrentPreferences()
            self?.preferencesController?.reloadData()
        }

        setupEditMenu()
        setupStatusBar()
        refreshExtensionState()
        // 覆盖重装 / brew upgrade 后静默自动重新登记并启用访达扩展，避免右键菜单掉线
        // 先补登记扩展，登记做完再检查“扩展没开”，免得刚启动时误弹
        let extensionRegistered = DispatchGroup()
        extensionRegistered.enter()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.ensureFinderExtensionRegisteredIfNeeded { extensionRegistered.leave() }
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let tools = ExternalToolManager.refreshAndSaveCache()
            let settled = ExternalToolManager.settleOpenWithSelectionIfNeeded(
                tools: tools,
                isUpgradeFromOlderVersion: hadPreferencesBefore || didMigrateLegacy
            )
            DispatchQueue.main.async {
                // 设置页如果已经开着，重新读一遍，免得用旧的勾选覆盖刚写进去的
                if settled { self?.preferencesController?.reloadData() }
                self?.updateToolMenuSummary(tools)
            }
        }

        // 启动后依次检查：残留旧版清理 → 改名迁移后录屏权限引导 → 访达右键扩展开启检测
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.promptToTrashLegacyMenuSparkIfNeeded()
            self?.promptScreenCapturePermissionAfterMigrationIfNeeded(didMigrateLegacy: didMigrateLegacy)
            extensionRegistered.notify(queue: .main) {
                self?.presentExtensionDisabledGuideIfNeeded()
            }
        }

        // 快捷键显示按当前键盘布局翻译键名
        KeyboardLayoutKeyNames.install()

        // 注入超级剪贴板的图片提字 / 原位翻译 / 文字翻译联动
        let desktopDir = AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
        PreviewTools.shared.onOCRImage = { [weak self] img in
            WeChatStyleCaptureController.shared.runDetailedOCROnImage(img) { result in
                switch result {
                case .success(let detail):
                    let placeholder = desktopDir.appendingPathComponent("\(ScreenshotManager.makeTimestampedFileName()).png")
                    self?.presentOCRResultDialog(
                        text: detail.primaryText,
                        sourceURLs: [placeholder],
                        detectedBarcodes: detail.barcodePayloads,
                        didAutoCopy: false
                    )
                case .failure(let err):
                    ToastHUD.shared.show(
                        message: L("未识别到文字", "No Text Found"),
                        subtitle: err.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange
                    )
                }
            }
        }
        PreviewTools.shared.onTranslateImage = { [weak self] img in
            WeChatStyleCaptureController.shared.runOCROnImage(img, includeBarcodes: false) { result in
                switch result {
                case .success(let blocks):
                    let text = blocks.map(\.text).joined(separator: "\n")
                    self?.presentFastTranslateDialog(
                        sourceLabel: L("剪贴板图片", "Clipboard Image"),
                        image: img,
                        blocks: blocks,
                        fallbackText: text,
                        saveDirectory: desktopDir
                    )
                case .failure(let err):
                    ToastHUD.shared.show(
                        message: L("未识别到可翻译文字", "No Translatable Text Found"),
                        subtitle: err.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .systemOrange
                    )
                }
            }
        }
        PreviewTools.shared.onTranslateText = { [weak self] text in
            self?.presentFastTranslateDialog(
                sourceLabel: L("剪贴板文字", "Clipboard Text"),
                image: nil,
                blocks: [],
                fallbackText: text,
                saveDirectory: desktopDir
            )
        }

        // 绑定全局截图与设置热键回调（不依赖辅助功能权限）
        WindowManager.shared.onHistoryShortcut = { [weak self] in
            guard self != nil, NSApp.modalWindow == nil,
                  !WeChatStyleCaptureController.shared.isActive,
                  !ScrollSession.shared.running else { return }
            PreviewTools.shared.showShelf()
        }
        WindowManager.shared.onCaptureShortcut = { [weak self] in
            self?.captureToClipboardAction()
        }
        WindowManager.shared.onCaptureOCRShortcut = { [weak self] in
            self?.captureAndOCRAction()
        }
        WindowManager.shared.onCaptureTranslateShortcut = { [weak self] in
            self?.captureAndTranslateAction()
        }
        WindowManager.shared.onMenuBarShortcut = {
            guard NSApp.modalWindow == nil,
                  !WeChatStyleCaptureController.shared.isActive,
                  !ScrollSession.shared.running else { return }
            MenuBarOrganizerController.shared.toggleCapsuleFromShortcut()
        }
        WindowManager.shared.onOpenPreferencesShortcut = { [weak self] in
            self?.openPreferencesWindow()
        }
        WindowManager.shared.registerAlwaysOnGlobalShortcuts()

        let prefs = ExternalToolManager.loadPreferences()
        WindowManager.shared.applyCaptureHotkeys(prefs.effectiveHotkeys)
        if prefs.windowHotkeysEnabled == true {
            WindowManager.shared.setHotkeysEnabled(true)
        }

        // 初始化刘海屏第二排毛玻璃胶囊菜单栏收纳（默认关闭，用户开启后立即生效）
        MenuBarOrganizerController.shared.mainStatusItem = statusItem
        MenuBarOrganizerController.shared.onOpenSettingsRequested = { [weak self] in
            self?.openPreferences(tab: PreferencesTab.menuBar.rawValue)
        }
        MenuBarOrganizerController.shared.apply(config: prefs.effectiveMenuBarOrganizer)

        // 若开启自动检查更新，延迟 4 秒执行每日一次检查，不影响启动速度
        if prefs.effectiveAutoCheckUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                self?.checkUpdatesAutomaticallyIfDue()
            }
        }

        // 后台静默预热 ScreenCaptureKit 显示器缓存（仅在已授录屏权限时执行，让截图 / 翻译 / 提字快捷键达到 ~40ms 瞬开）
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            WeChatStyleCaptureController.shared.prewarmIfAuthorized()
        }

        // 若启用了 Antigravity (agy) 本机 CLI 模式，延迟 2 秒后台静默预热常驻会话
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            AgyWarmSession.shared.prewarmIfConfigured()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        ScrollSession.shared.cancel()
        ProShelf.shared.flush()
        MenuBarOrganizerController.shared.shutdown()
        AgyWarmSession.shared.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPreferencesWindow()
        return true
    }

    @objc func openPreferencesWindow() {
        openPreferences(tab: nil)
    }

    @objc func openAIEnginePreferences() {
        openPreferences(tab: 4)
    }

    @objc func openSponsorPreferences() {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController(delegate: self)
        }
        let targetScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        preferencesController?.showSponsor(on: targetScreen)
    }

    func openPreferences(tab: Int?, on screen: NSScreen? = nil) {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController(delegate: self)
        }
        preferencesController?.showAndFocus(tab: tab, on: screen)
    }

    /// 处理由 FinderSync 扩展发来的 URL Scheme（sparkdot://...）

    func writeClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }


    func presentOCRResultDialog(
        text: String,
        sourceURLs rawSourceURLs: [URL],
        detectedBarcodes: [String] = [],
        didAutoCopy: Bool = false
    ) {
        activeOCRController?.close()
        // 截图提字时来源是系统临时文件，不能拿来当默认存储位置和文件名
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path
        let sourceURLs = rawSourceURLs.filter { !$0.resolvingSymlinksInPath().path.hasPrefix(tempRoot) }
        let controller = OCRResultWindowController(
            text: text,
            sourceURLs: sourceURLs,
            detectedBarcodes: detectedBarcodes,
            didAutoCopy: didAutoCopy,
            onCopy: { [weak self] latest in
                self?.writeClipboard(latest)
                ToastHUD.shared.show(
                    message: L("已复制识别文字", "Text Copied"),
                    subtitle: L("共 \(latest.count) 字", "\(latest.count) chars"),
                    symbol: "doc.on.clipboard.fill",
                    tint: .systemPurple
                )
            },
            onSaved: { [weak self] savedURL in
                self?.revealInFinder(savedURL)
                ToastHUD.shared.show(
                    message: L("已保存识别文字", "Text Saved"),
                    subtitle: savedURL.lastPathComponent,
                    symbol: "doc.text.fill",
                    tint: .systemGreen
                )
            },
            onFastTranslate: { [weak self] currentText in
                let label = sourceURLs.first?.lastPathComponent ?? L("识别出的文字", "Extracted Text")
                let dir = sourceURLs.first?.deletingLastPathComponent()
                    ?? AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
                self?.presentFastTranslateDialog(
                    sourceLabel: label,
                    image: nil,
                    blocks: [],
                    fallbackText: currentText,
                    saveDirectory: dir
                )
            },
            onAIAction: { [weak self] kind, currentText in
                let label = sourceURLs.first?.lastPathComponent ?? L("识别出的文字", "Extracted Text")
                let dir = sourceURLs.first?.deletingLastPathComponent()
                    ?? AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
                self?.presentAIResultDialog(
                    task: kind,
                    sourceLabel: label,
                    sourceText: currentText,
                    imageDataURI: nil,
                    saveDirectory: dir
                )
            },
            onClosed: { [weak self] in
                self?.activeOCRController = nil
            }
        )
        activeOCRController = controller
        controller.showAndFocus()
    }

    func presentAIResultDialog(
        task: AITaskKind,
        sourceLabel: String,
        sourceText: String,
        imageDataURI: String?,
        saveDirectory: URL
    ) {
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

        activeAIResultController?.close()
        let controller = AIResultWindowController(
            task: task,
            sourceLabel: sourceLabel,
            sourceText: sourceText,
            imageDataURI: imageDataURI,
            saveDirectory: saveDirectory,
            onCopy: { [weak self] text in
                self?.writeClipboard(text)
            },
            onClose: { [weak self] in
                self?.activeAIResultController = nil
            }
        )
        activeAIResultController = controller
        controller.showAndRun()
    }


    func presentFastTranslateDialog(
        sourceLabel: String,
        image: NSImage?,
        blocks: [OCRTextBlock],
        fallbackText: String,
        anchorScreenRect: NSRect? = nil,
        saveDirectory: URL
    ) {
        activeTranslateController?.close()
        let controller = TranslateOverlayWindowController(
            sourceLabel: sourceLabel,
            sourceImage: image,
            ocrBlocks: blocks,
            fallbackSourceText: fallbackText,
            anchorScreenRect: anchorScreenRect,
            saveDirectory: saveDirectory,
            onCopy: { [weak self] text in
                self?.writeClipboard(text)
            },
            onAskAIExplain: { [weak self] origText in
                self?.presentAIResultDialog(
                    task: .explain,
                    sourceLabel: sourceLabel,
                    sourceText: origText,
                    imageDataURI: nil,
                    saveDirectory: saveDirectory
                )
            },
            onClose: { [weak self] in
                self?.activeTranslateController = nil
            }
        )
        activeTranslateController = controller
        controller.showAndTranslate()
    }

    func presentFileInspectorDialog(urls: [URL]) {
        activeFileInspectorController?.close()
        let controller = FileInspectorWindowController(
            urls: urls,
            onCopy: { [weak self] text in
                self?.writeClipboard(text)
            },
            onClose: { [weak self] in
                self?.activeFileInspectorController = nil
            }
        )
        activeFileInspectorController = controller
        controller.showAndInspect()
    }

    func presentNewFileDialog(in directory: URL) {
        activeNewFileController?.close()
        let controller = NewFileWindowController(
            targetDirectory: directory,
            onCreated: { [weak self] createdURL in
                self?.revealInFinder(createdURL)
                ToastHUD.shared.show(
                    message: L("已新建文件", "File Created"),
                    subtitle: createdURL.lastPathComponent,
                    symbol: "doc.badge.plus",
                    tint: .systemGreen
                )
            },
            onClosed: { [weak self] in
                self?.activeNewFileController = nil
            }
        )
        activeNewFileController = controller
        controller.showAndFocus()
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func showErrorAlert(title: String, detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: L("知道了", "OK"))
        alert.runModal()
    }

}


let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
