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
    let captureTranslateMenuItem = NSMenuItem(title: "", action: #selector(captureAndTranslateAction), keyEquivalent: "")
    let captureOCRMenuItem = NSMenuItem(title: "", action: #selector(captureAndOCRAction), keyEquivalent: "")
    let undoLastRenameMenuItem = NSMenuItem(title: "", action: #selector(undoLastAIRenameAction), keyEquivalent: "")
    let prefsMenuItem = NSMenuItem(title: "", action: #selector(openPreferencesWindow), keyEquivalent: ",")
    let aiEngineMenuItem = NSMenuItem(title: "", action: #selector(openAIEnginePreferences), keyEquivalent: "")
    let toolsMaintMenu = NSMenu(title: "")
    let toolsMaintRootItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let extStateItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let toolsCountItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let enableExtMenuItem = NSMenuItem(title: "", action: #selector(enableFinderExtensionAction), keyEquivalent: "")
    let openExtSettingsMenuItem = NSMenuItem(title: "", action: #selector(openExtensionsSettings), keyEquivalent: "")
    let defaultTerminalMenu = NSMenu(title: "")
    let defaultTerminalRootItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let addCustomMenuItem = NSMenuItem(title: "", action: #selector(addCustomAppAction), keyEquivalent: "")
    let refreshToolsMenuItem = NSMenuItem(title: "", action: #selector(refreshToolsAction), keyEquivalent: "")
    let templatesMenuItem = NSMenuItem(title: "", action: #selector(openTemplatesFolder), keyEquivalent: "")
    let windowMenu = NSMenu(title: "")
    let windowRootItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let toggleHiddenFilesMenuItem = NSMenuItem(title: "", action: #selector(toggleHiddenFilesAction), keyEquivalent: "")
    let windowHotkeysToggleItem = NSMenuItem(title: "", action: #selector(toggleWindowHotkeysAction), keyEquivalent: "")
    let removeCustomMenu = NSMenu(title: "")
    let removeCustomRootItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let loginItemMenuItem = NSMenuItem(title: "", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    let checkUpdateMenuItem = NSMenuItem(title: "", action: #selector(checkUpdatesManuallyAction), keyEquivalent: "")
    let helpMenuItem = NSMenuItem(title: "", action: #selector(showAboutAndHelpAlert), keyEquivalent: "")
    let quitMenuItem = NSMenuItem(title: "", action: #selector(quitAppAction), keyEquivalent: "q")

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        setupEditMenu()
        setupStatusBar()
        refreshExtensionState()
        // 覆盖重装 / brew upgrade 后静默自动重新登记并启用访达扩展，避免右键菜单掉线
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.ensureFinderExtensionRegisteredIfNeeded()
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let tools = ExternalToolManager.refreshAndSaveCache()
            DispatchQueue.main.async {
                self?.updateToolMenuSummary(tools)
            }
        }

        // 启动后依次检查：残留旧版清理 → 改名迁移后录屏权限引导 → 访达右键扩展开启检测
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.promptToTrashLegacyMenuSparkIfNeeded()
            self?.promptScreenCapturePermissionAfterMigrationIfNeeded(didMigrateLegacy: didMigrateLegacy)
            self?.presentExtensionDisabledGuideIfNeeded()
        }

        // 绑定全局截图热键回调（独立默认开启 ⌥S，不依赖辅助功能权限）
        WindowManager.shared.onCaptureShortcut = { [weak self] in
            self?.captureToClipboardAction()
        }
        WindowManager.shared.onCaptureOCRShortcut = { [weak self] in
            self?.captureAndOCRAction()
        }
        WindowManager.shared.onCaptureTranslateShortcut = { [weak self] in
            self?.captureAndTranslateAction()
        }

        let prefs = ExternalToolManager.loadPreferences()
        WindowManager.shared.applyCaptureShortcut(prefs.effectiveCaptureShortcut)
        if prefs.windowHotkeysEnabled == true {
            WindowManager.shared.setHotkeysEnabled(true)
        }

        // 若开启自动检查更新，延迟 4 秒执行每日一次检查，不影响启动速度
        if prefs.effectiveAutoCheckUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                self?.checkUpdatesAutomaticallyIfDue()
            }
        }

        // 若启用了 Antigravity (agy) 本机 CLI 模式，延迟 2 秒后台静默预热常驻会话
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            AgyWarmSession.shared.prewarmIfConfigured()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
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

    func openPreferences(tab: Int?) {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController(delegate: self)
        }
        preferencesController?.showAndFocus(tab: tab)
    }

    /// 处理由 FinderSync 扩展发来的 URL Scheme（sparkdot://...）

    func writeClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }


    func presentOCRResultDialog(text: String, sourceURLs: [URL], didAutoCopy: Bool = false) {
        activeOCRController?.close()
        let controller = OCRResultWindowController(
            text: text,
            sourceURLs: sourceURLs,
            didAutoCopy: didAutoCopy,
            onCopy: { [weak self] latest in
                self?.writeClipboard(latest)
                ToastHUD.shared.show(
                    message: L("已复制识别文字", "OCR Text Copied"),
                    subtitle: L("共 \(latest.count) 字", "\(latest.count) chars"),
                    symbol: "doc.on.clipboard.fill",
                    tint: .systemPurple
                )
            },
            onSaved: { [weak self] savedURL in
                self?.revealInFinder(savedURL)
                ToastHUD.shared.show(
                    message: L("已保存 OCR 文字", "OCR Text Saved"),
                    subtitle: savedURL.lastPathComponent,
                    symbol: "doc.text.fill",
                    tint: .systemGreen
                )
            },
            onFastTranslate: { [weak self] currentText in
                let label = sourceURLs.first?.lastPathComponent ?? L("OCR 识别内容", "OCR Text")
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
                let label = sourceURLs.first?.lastPathComponent ?? L("OCR 识别内容", "OCR Text")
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
                subtitle: L("菜单栏 ✦ → AI 引擎设置…", "Menu Bar ✦ → AI Engine Settings…"),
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
