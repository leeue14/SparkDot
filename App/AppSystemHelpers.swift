import Cocoa
import FinderSync

extension AppDelegate {
    func refreshExtensionState(syncPreferences: Bool = true) {
        _ = isFinderExtensionEnabled()
        if syncPreferences {
            preferencesController?.reloadData()
        }
    }

    func isFinderExtensionEnabled() -> Bool {
        if FIFinderSyncController.isExtensionEnabled {
            return true
        }
        let output = runShell("/usr/bin/pluginkit", arguments: ["-m", "-v", "-i", AppConfig.extensionBundleID])
        for line in output.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("+") && trimmed.contains(AppConfig.extensionBundleID) {
                return true
            }
        }
        return false
    }

    /// 若应用程序目录仍残留旧版 MenuSpark.app，提示用户停用旧扩展并将其移到废纸篓，避免右键菜单出现两份闪点
    func promptToTrashLegacyMenuSparkIfNeeded() {
        let fm = FileManager.default
        let legacyAppURL = AppConfig.legacyAppBundleURL
        guard fm.fileExists(atPath: legacyAppURL.path) else { return }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L("发现旧版闪点（MenuSpark）", "Legacy MenuSpark App Detected")
        alert.informativeText = L(
            "旧版闪点仍在「应用程序」文件夹中，可能会导致访达右键菜单出现两份重复项。你的设置、模板与 API Key 已自动迁移到新版 \(L10n.brandFullName)，要将旧版移到废纸篓吗？",
            "The older MenuSpark app is still in /Applications and may cause duplicate Finder context menu entries. Your settings, templates, and API key have already been migrated to \(L10n.brandEnglishName). Move the old app to Trash?"
        )
        alert.addButton(withTitle: L("移到废纸篓", "Move to Trash"))
        alert.addButton(withTitle: L("稍后再说", "Later"))

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // 先优雅退出旧进程并停用旧右键扩展，再移入废纸篓
        _ = runShell("/usr/bin/pkill", arguments: ["-x", AppConfig.legacyAppName])
        _ = runShell("/usr/bin/pkill", arguments: ["-x", "\(AppConfig.legacyAppName)FinderSync"])
        _ = runShell("/usr/bin/pluginkit", arguments: ["-e", "ignore", "-i", AppConfig.legacyExtensionBundleID])
        let legacyAppexPath = legacyAppURL.appendingPathComponent("Contents/PlugIns/\(AppConfig.legacyAppName)FinderSync.appex").path
        _ = runShell("/usr/bin/pluginkit", arguments: ["-r", legacyAppexPath])

        do {
            try fm.trashItem(at: legacyAppURL, resultingItemURL: nil)
            ToastHUD.shared.show(
                message: L("已将旧版移到废纸篓", "Moved Old App to Trash"),
                subtitle: L("右键菜单现在仅保留新版 \(L10n.brandName)", "Finder now shows only \(L10n.brandName)"),
                symbol: "trash.fill",
                tint: .systemGreen,
                duration: 2.0
            )
        } catch {
            showErrorAlert(
                title: L("无法移到废纸篓", "Unable to Move to Trash"),
                detail: L("请手动将 /Applications/MenuSpark.app 拖入废纸篓。\n原因：\(error.localizedDescription)", "Please drag /Applications/MenuSpark.app to Trash manually.\nReason: \(error.localizedDescription)")
            )
        }
    }

    /// 老用户从 MenuSpark 升级改名为闪点后首次启动，若未授予录屏权限，明确提醒并一键跳转录屏设置页
    func promptScreenCapturePermissionAfterMigrationIfNeeded(didMigrateLegacy: Bool) {
        let defaultsKey = "sparkdot.didPromptLegacyScreenCapture"
        guard !UserDefaults.standard.bool(forKey: defaultsKey) else { return }

        let hadLegacy = didMigrateLegacy || FileManager.default.fileExists(atPath: AppConfig.legacyAppSupportDirectoryURL.path)
        guard hadLegacy else { return }

        // 已具备录屏权限则静默记为已完成，不再打扰
        if CGPreflightScreenCaptureAccess() {
            UserDefaults.standard.set(true, forKey: defaultsKey)
            return
        }

        UserDefaults.standard.set(true, forKey: defaultsKey)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L("改名提醒：请重新开启录屏权限", "Renamed to SparkDot: Re-enable Screen Recording")
        alert.informativeText = L(
            "「闪点」已从 MenuSpark 升级更名，你的设置、模板与 API Key 已自动迁移。\n\n因为软件更名后系统会将其视为新应用，请前往「系统设置 → 隐私与安全性 → 录屏与系统录音」重新打开一次「闪点」开关（若开关显示已开，先关掉再打开即可），之后 ⌥S 截图与 ⌃⌥T 原位翻译即可正常使用。",
            "SparkDot migrated your settings, templates, and API key from MenuSpark.\n\nBecause macOS treats the renamed app as a new identity, please re-enable SparkDot in System Settings → Privacy & Security → Screen & System Audio Recording (toggle off and on if already blue) to use ⌥S capture and ⌃⌥T translation."
        )
        alert.addButton(withTitle: L("去打开录屏设置", "Open Screen Recording Settings"))
        alert.addButton(withTitle: L("稍后再说", "Later"))
        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// 若扩展尚未处于启用态（如 brew upgrade / 覆盖重装后登记丢失），由宿主 App 在正常用户态静默重新登记并启用
    func ensureFinderExtensionRegisteredIfNeeded(completion: (() -> Void)? = nil) {
        guard !isFinderExtensionEnabled() else {
            DispatchQueue.main.async { completion?() }
            return
        }
        let appPath = Bundle.main.bundlePath
        let appexPath = Bundle.main.bundleURL
            .appendingPathComponent("Contents/PlugIns/\(AppConfig.appName)FinderSync.appex").path
        let lsreg = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        if FileManager.default.isExecutableFile(atPath: lsreg) {
            _ = runShell(lsreg, arguments: ["-f", appPath])
        }
        if FileManager.default.fileExists(atPath: appexPath) {
            _ = runShell("/usr/bin/pluginkit", arguments: ["-a", appexPath])
        }
        _ = runShell("/usr/bin/pluginkit", arguments: ["-e", "use", "-i", AppConfig.extensionBundleID])
        // 系统登记要一小会儿才生效，等一下再刷新状态、再决定要不要提示用户
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.refreshExtensionState()
            completion?()
        }
    }

    func presentExtensionDisabledGuideIfNeeded() {
        refreshExtensionState()
        guard !isFinderExtensionEnabled() else { return }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L("访达右键扩展尚未启用", "Finder Extension Not Enabled")
        alert.informativeText = L(
            "启用「\(L10n.brandName)」访达扩展后，才能在右键菜单中使用复制路径、新建文件、查看大小等功能。",
            "Enable the \(L10n.brandName) Finder extension in System Settings to show right-click actions in Finder."
        )
        alert.addButton(withTitle: L("去打开", "Open Settings"))
        alert.addButton(withTitle: L("稍后再说", "Later"))
        if alert.runModal() == .alertFirstButtonReturn {
            openExtensionsSettings()
        }
    }

    func enableFinderExtensionSilently() {
        _ = runShell("/usr/bin/pluginkit", arguments: ["-e", "use", "-i", AppConfig.extensionBundleID])
        DispatchQueue.main.async { [weak self] in
            self?.refreshExtensionState()
        }
    }

    @objc func enableFinderExtensionAction() {
        enableFinderExtensionSilently()
        if isFinderExtensionEnabled() {
            ToastHUD.shared.show(message: L("Finder 扩展已启用", "Finder Extension Enabled"))
        } else {
            openExtensionsSettings()
        }
    }

    @objc func openExtensionsSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    @objc func openTemplatesFolder() {
        FileCreationHelper.ensureTemplatesDirectory()
        NSWorkspace.shared.open(AppConfig.templatesDirectoryURL)
    }

    @objc func showAboutAndHelpAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let captureKeyPrefix = ExternalToolManager.loadPreferences().effectiveHotkey(.capture).map { "\($0.displayString) " } ?? ""
        let alert = NSAlert()
        alert.messageText = "\(L10n.brandFullName)  v\(UpdateChecker.currentVersion)"
        alert.informativeText = L("""
        作者：\(AppConfig.authorNameZh) · 抖音搜索「\(AppConfig.douyinName)」
        源码主页：\(AppConfig.githubRepoURL)（PolyForm Shield 1.0.0）
        原生 Swift 构建 · 可选自己填 API Key 或本机命令行

        在访达的文件、文件夹或空白处点击右键即可使用：
        1. 复制路径与更多复制：复制路径、打包代码发给 AI（自动挡住敏感文件）、复制目录树、复制 @路径。
        2. 新建文件：新建 Word / Excel / PPT、自定义文件名、粘贴剪贴板存文件与自定义模板。
        3. 智能截图与识别图片文字：\(captureKeyPrefix)全屏冻结截图、标注打码、原地贴图、在本机识别文字（不上传）、原位翻译。
        4. 查看大小与详情：文件大小、图片尺寸、文件校验及文件夹空间排行。
        5. 在此处打开 & AI 助手：一键打开终端/编辑器；开启 AI 后支持 AI 总结、翻译、AI 解释与批量智能重命名。
        """, """
        Author: \(AppConfig.authorNameEn) (@leeue14) · Douyin: \(AppConfig.douyinName)
        GitHub: \(AppConfig.githubRepoURL) (PolyForm Shield 1.0.0)
        Pure Native Swift · Optional API Key or Local CLI

        Right-click files, folders, or empty space in Finder:
        1. Copy & Pack for AI: copy paths, pack folder code (sensitive files blocked), copy directory tree, or copy @paths.
        2. New File: Word / Excel / PPT, custom filenames, save clipboard as file, and custom templates.
        3. Smart Screenshot & Extract Text: \(captureKeyPrefix)freeze capture, annotations, pin on screen, on-device text recognition, and in-place translation.
        4. Size & Details: file size, image dimensions, checksums, and folder space breakdown.
        5. Open Here & AI Assistant: launch terminals/editors; optionally summarize, translate, explain, and smart rename.
        """)
        alert.addButton(withTitle: L("好的", "OK"))
        alert.addButton(withTitle: L("请作者喝杯咖啡 ☕", "Buy Me a Coffee ☕"))
        alert.addButton(withTitle: L("GitHub 主页", "GitHub Repo"))
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            SponsorWindowController.shared.show()
        } else if response == .alertThirdButtonReturn {
            if let url = URL(string: AppConfig.githubRepoURL) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: - Updates

    func checkUpdatesAutomaticallyIfDue() {
        var prefs = ExternalToolManager.loadPreferences()
        let now = Date().timeIntervalSince1970
        let oneDay: Double = 24 * 60 * 60
        if let last = prefs.lastUpdateCheckTimestamp, (now - last) < oneDay {
            return
        }
        prefs.lastUpdateCheckTimestamp = now
        ExternalToolManager.savePreferences(prefs)

        UpdateChecker.checkForUpdates { [weak self] result in
            guard let self = self else { return }
            if case .success(let maybeInfo) = result, let info = maybeInfo {
                self.applyAvailableUpdate(info, userInitiated: false)
            }
        }
    }

    @objc func checkUpdatesManuallyAction() {
        ToastHUD.shared.show(message: L("正在检查新版本…", "Checking for updates…"), symbol: "arrow.triangle.2.circlepath", tint: .systemBlue, duration: 1.0)
        UpdateChecker.checkForUpdates { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let maybeInfo):
                if let info = maybeInfo {
                    self.applyAvailableUpdate(info, userInitiated: true)
                } else {
                    self.availableUpdate = nil
                    self.updateBannerItem.isHidden = true
                    ToastHUD.shared.show(
                        message: L("已是最新版本", "You're Up to Date"),
                        subtitle: L("当前版本 v\(UpdateChecker.currentVersion)", "Current version v\(UpdateChecker.currentVersion)"),
                        symbol: "checkmark.circle.fill",
                        tint: .systemGreen,
                        duration: 1.8
                    )
                }
            case .failure(let err):
                ToastHUD.shared.show(
                    message: L("检查更新失败", "Update Check Failed"),
                    subtitle: err.localizedDescription,
                    symbol: "wifi.exclamationmark",
                    tint: .systemOrange,
                    duration: 2.0
                )
            }
        }
    }

    func applyAvailableUpdate(_ info: ReleaseUpdateInfo, userInitiated: Bool) {
        availableUpdate = info
        updateBannerItem.title = L("🎉 发现新版本 v\(info.version) — 点击下载", "🎉 New Version v\(info.version) — Download")
        updateBannerItem.isHidden = false

        var prefs = ExternalToolManager.loadPreferences()
        let alreadyNotified = (prefs.lastNotifiedVersion == info.version)
        if userInitiated || !alreadyNotified {
            prefs.lastNotifiedVersion = info.version
            ExternalToolManager.savePreferences(prefs)
            showUpdatePrompt(info)
        }
    }

    @objc func openAvailableUpdateAction() {
        guard let info = availableUpdate else {
            checkUpdatesManuallyAction()
            return
        }
        showUpdatePrompt(info)
    }

    func showUpdatePrompt(_ info: ReleaseUpdateInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("发现 \(L10n.brandName) 新版本 v\(info.version)", "\(L10n.brandName) v\(info.version) Available")
        let clipped = UpdateChecker.plainTextReleaseNotes(from: info.releaseNotes, isEnglish: L10n.isEnglish, maxLength: 320)
        alert.informativeText = L("""
        当前版本：v\(UpdateChecker.currentVersion)  →  最新版本：v\(info.version)

        \(clipped.isEmpty ? "前往 GitHub Releases 查看更新详情并下载最新通用安装包。" : clipped)
        """, """
        Current: v\(UpdateChecker.currentVersion)  →  Latest: v\(info.version)

        \(clipped.isEmpty ? "Visit GitHub Releases to view release notes and download the latest Universal build." : clipped)
        """)
        let canSelfUpdate = info.zipURL != nil
        let isBrew = UpdateChecker.isManagedByHomebrew()

        if isBrew {
            alert.informativeText += L(
                "\n\n提示：检测到你通过 Homebrew 安装了闪点，推荐用 brew upgrade --cask leeue14/tap/sparkdot 升级，以保持 Homebrew 版本记录同步。",
                "\n\nNote: SparkDot appears to be installed via Homebrew. Upgrading with `brew upgrade --cask leeue14/tap/sparkdot` keeps Homebrew's version metadata in sync."
            )
            alert.addButton(withTitle: L("复制 brew 升级命令", "Copy brew upgrade"))
            if canSelfUpdate {
                alert.addButton(withTitle: L("直接应用内更新", "Update In-App"))
            } else {
                alert.addButton(withTitle: L("查看更新说明", "Release Notes"))
            }
            alert.addButton(withTitle: L("稍后再说", "Later"))

            let resp = alert.runModal()
            if resp == .alertFirstButtonReturn {
                let cmd = "brew upgrade --cask leeue14/tap/sparkdot"
                writeClipboard(cmd)
                ToastHUD.shared.show(
                    message: L("已复制升级命令", "Upgrade Command Copied"),
                    subtitle: cmd,
                    symbol: "terminal.fill",
                    tint: .systemGreen,
                    duration: 2.2
                )
            } else if resp == .alertSecondButtonReturn {
                if canSelfUpdate {
                    startInAppSelfUpdate(info)
                } else {
                    NSWorkspace.shared.open(info.pageURL)
                }
            }
            return
        }

        alert.addButton(withTitle: canSelfUpdate
            ? L("立即更新并重启", "Update & Relaunch")
            : (info.dmgURL != nil ? L("直接下载 .dmg", "Download .dmg") : L("前往下载页", "Open Download Page")))
        alert.addButton(withTitle: L("查看更新说明", "Release Notes"))
        alert.addButton(withTitle: L("稍后再说", "Later"))

        let resp = alert.runModal()
        if resp == .alertFirstButtonReturn {
            if canSelfUpdate {
                startInAppSelfUpdate(info)
            } else {
                NSWorkspace.shared.open(info.dmgURL ?? info.pageURL)
            }
        } else if resp == .alertSecondButtonReturn {
            NSWorkspace.shared.open(info.pageURL)
        }
    }

    private func startInAppSelfUpdate(_ info: ReleaseUpdateInfo) {
        UpdateChecker.downloadAndInstallUpdate(
            info,
            onProgress: { status in
                ToastHUD.shared.show(
                    message: status,
                    symbol: "arrow.down.circle.fill",
                    tint: .systemBlue,
                    duration: 2.4
                )
            },
            completion: { [weak self] result in
                switch result {
                case .success:
                    NSApp.terminate(nil)
                case .failure(let err):
                    self?.showErrorAlert(
                        title: L("自动更新失败", "Auto-Update Failed"),
                        detail: err.localizedDescription + L("\n\n你也可以打开 GitHub 发布页手动更新，或运行 brew upgrade --cask leeue14/tap/sparkdot。", "\n\nYou can also update from GitHub Releases or run: brew upgrade --cask leeue14/tap/sparkdot")
                    )
                }
            }
        )
    }

    // MARK: - PreferencesWindowDelegate

    func preferencesCheckUpdates() {
        checkUpdatesManuallyAction()
    }

    func preferencesShowAbout() {
        showAboutAndHelpAlert()
    }

    func preferencesIsFinderExtensionEnabled() -> Bool {
        isFinderExtensionEnabled()
    }

    func preferencesIsLaunchAtLoginEnabled() -> Bool {
        isLaunchAtLoginEnabled()
    }

    func preferencesToggleLaunchAtLogin() {
        toggleLaunchAtLogin()
    }

    func preferencesEnableFinderExtension() {
        enableFinderExtensionAction()
    }

    func preferencesOpenExtensionsSettings() {
        openExtensionsSettings()
    }

    func preferencesOpenTemplatesFolder() {
        openTemplatesFolder()
    }

    func preferencesAddCustomApp() {
        addCustomAppAction()
    }

    func preferencesRemoveCustomApp(id: String) {
        var prefs = ExternalToolManager.loadPreferences()
        let removedName = prefs.customApps.first(where: { $0.id == id })?.name ?? L("应用", "App")
        prefs.customApps.removeAll { $0.id == id }
        if prefs.preferredTerminalID == id {
            prefs.preferredTerminalID = nil
        }
        ExternalToolManager.savePreferences(prefs)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tools = ExternalToolManager.refreshAndSaveCache()
            DispatchQueue.main.async {
                self?.updateToolMenuSummary(tools)
                ToastHUD.shared.show(message: L("已移除自定义应用 \(removedName)", "Removed \(removedName)"))
            }
        }
    }

    func preferencesRefreshTools(completion: @escaping ([ExternalTool]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tools = ExternalToolManager.refreshAndSaveCache()
            DispatchQueue.main.async {
                self?.updateToolMenuSummary(tools)
                completion(tools)
            }
        }
    }

    func preferencesDidChangeSettings() {
        setupEditMenu()
        refreshLocalizedStaticMenuTitles()
        refreshExtensionState(syncPreferences: false)
        let tools = ExternalToolManager.loadCachedTools()
        updateToolMenuSummary(tools, syncPreferences: false)
        refreshCaptureTitles()
        setupWindowSubmenu()
        refreshAIEngineMenuTitle()
        toggleHiddenFilesMenuItem.state = FinderHiddenFilesHelper.readSystemStateAndSyncCache() ? .on : .off
        windowHotkeysToggleItem.state = WindowManager.shared.hotkeysEnabled ? .on : .off
    }

    // MARK: - Launch at Login

    func isLaunchAtLoginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: AppConfig.launchAgentURL.path)
    }

    @objc func toggleLaunchAtLogin() {
        let fm = FileManager.default
        let plistURL = AppConfig.launchAgentURL
        if isLaunchAtLoginEnabled() {
            try? fm.removeItem(at: plistURL)
            ToastHUD.shared.show(message: L("已关闭开机自动启动", "Launch at Login Disabled"))
        } else {
            let dir = plistURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let execPath = Bundle.main.executablePath ?? "/Applications/\(AppConfig.appName).app/Contents/MacOS/\(AppConfig.appName)"
            let plist: [String: Any] = [
                "Label": AppConfig.launchAgentLabel,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: plistURL, options: .atomic)
            }
            ToastHUD.shared.show(message: L("已开启开机自动启动", "Launch at Login Enabled"))
        }
    }

    func runShell(_ path: String, arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
