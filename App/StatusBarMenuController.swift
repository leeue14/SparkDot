import Cocoa

extension AppDelegate {
    // MARK: - Edit Menu

    func setupEditMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L("退出 \(L10n.brandName)", "Quit \(L10n.brandName)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: L("文件", "File"))
        fileMenu.addItem(withTitle: L("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: L("编辑", "Edit"))
        editMenu.addItem(withTitle: L("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: L("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Status Bar Menu（极简高频直达，低频运维收入「维护与工具 ▸」）

    /// 与「闪点 · SparkDot」App 图标同源的 18×18 实心圆角方盾镂空闪点矢量图标（在菜单栏一眼醒目，自动适配深浅色模式）
    func makeMenuBarSparkIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            let badge = NSBezierPath(
                roundedRect: NSRect(x: 1.5, y: 1.5, width: 15.0, height: 15.0),
                xRadius: 4.2,
                yRadius: 4.2
            )

            func starPath(center: NSPoint, outer: CGFloat, inner: CGFloat) -> NSBezierPath {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: center.x, y: center.y + outer))
                p.curve(to: NSPoint(x: center.x + outer, y: center.y),
                        controlPoint1: NSPoint(x: center.x + inner * 0.35, y: center.y + inner * 1.15),
                        controlPoint2: NSPoint(x: center.x + inner * 1.15, y: center.y + inner * 0.35))
                p.curve(to: NSPoint(x: center.x, y: center.y - outer),
                        controlPoint1: NSPoint(x: center.x + inner * 1.15, y: center.y - inner * 0.35),
                        controlPoint2: NSPoint(x: center.x + inner * 0.35, y: center.y - inner * 1.15))
                p.curve(to: NSPoint(x: center.x - outer, y: center.y),
                        controlPoint1: NSPoint(x: center.x - inner * 0.35, y: center.y - inner * 1.15),
                        controlPoint2: NSPoint(x: center.x - inner * 1.15, y: center.y - inner * 0.35))
                p.curve(to: NSPoint(x: center.x, y: center.y + outer),
                        controlPoint1: NSPoint(x: center.x - inner * 1.15, y: center.y + inner * 0.35),
                        controlPoint2: NSPoint(x: center.x - inner * 0.35, y: center.y + inner * 1.15))
                p.close()
                return p
            }

            badge.append(starPath(center: NSPoint(x: 8.3, y: 8.6), outer: 5.7, inner: 2.25))
            badge.append(starPath(center: NSPoint(x: 13.3, y: 13.3), outer: 2.0, inner: 0.8))
            badge.windingRule = .evenOdd
            NSColor.black.setFill()
            badge.fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = L10n.brandFullName
        return img
    }

    func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = makeMenuBarSparkIcon()
        }

        statusMenu.delegate = self

        func menuSymbol(_ name: String) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)
        }

        // 0. 发现新版本横幅（有更新时自动出现）
        updateBannerItem.target = self
        updateBannerItem.image = menuSymbol("arrow.down.circle")
        updateBannerItem.isHidden = true
        statusMenu.addItem(updateBannerItem)

        // 1. 高频核心直达动作
        smartCaptureMenuItem.target = self
        smartCaptureMenuItem.image = menuSymbol("camera.viewfinder")
        statusMenu.addItem(smartCaptureMenuItem)

        captureTranslateMenuItem.target = self
        captureTranslateMenuItem.image = menuSymbol("globe")
        statusMenu.addItem(captureTranslateMenuItem)

        captureOCRMenuItem.target = self
        captureOCRMenuItem.image = menuSymbol("text.viewfinder")
        statusMenu.addItem(captureOCRMenuItem)

        windowRootItem.image = menuSymbol("rectangle.split.2x1")
        windowRootItem.submenu = windowMenu
        statusMenu.addItem(windowRootItem)

        toggleHiddenFilesMenuItem.target = self
        toggleHiddenFilesMenuItem.image = menuSymbol("eye")
        toggleHiddenFilesMenuItem.state = FinderHiddenFilesHelper.readSystemStateAndSyncCache() ? .on : .off
        statusMenu.addItem(toggleHiddenFilesMenuItem)

        undoLastRenameMenuItem.target = self
        undoLastRenameMenuItem.image = menuSymbol("arrow.uturn.backward")
        undoLastRenameMenuItem.isHidden = true
        statusMenu.addItem(undoLastRenameMenuItem)

        statusMenu.addItem(.separator())

        // 2. 配置与 AI 引擎
        aiEngineMenuItem.target = self
        aiEngineMenuItem.image = menuSymbol("sparkles")
        statusMenu.addItem(aiEngineMenuItem)

        prefsMenuItem.target = self
        prefsMenuItem.image = menuSymbol("gearshape")
        statusMenu.addItem(prefsMenuItem)

        // 3. 低频运维与工具统一收纳至二级菜单
        toolsMaintMenu.removeAllItems()
        extStateItem.isEnabled = false
        toolsMaintMenu.addItem(extStateItem)
        toolsCountItem.isEnabled = false
        toolsMaintMenu.addItem(toolsCountItem)
        toolsMaintMenu.addItem(.separator())

        enableExtMenuItem.target = self
        toolsMaintMenu.addItem(enableExtMenuItem)
        openExtSettingsMenuItem.target = self
        toolsMaintMenu.addItem(openExtSettingsMenuItem)
        toolsMaintMenu.addItem(.separator())

        defaultTerminalRootItem.submenu = defaultTerminalMenu
        toolsMaintMenu.addItem(defaultTerminalRootItem)
        addCustomMenuItem.target = self
        toolsMaintMenu.addItem(addCustomMenuItem)
        removeCustomRootItem.submenu = removeCustomMenu
        removeCustomRootItem.isHidden = true
        toolsMaintMenu.addItem(removeCustomRootItem)
        refreshToolsMenuItem.target = self
        toolsMaintMenu.addItem(refreshToolsMenuItem)
        toolsMaintMenu.addItem(.separator())

        templatesMenuItem.target = self
        toolsMaintMenu.addItem(templatesMenuItem)
        loginItemMenuItem.target = self
        loginItemMenuItem.state = isLaunchAtLoginEnabled() ? .on : .off
        toolsMaintMenu.addItem(loginItemMenuItem)

        toolsMaintRootItem.image = menuSymbol("wrench.and.screwdriver")
        toolsMaintRootItem.submenu = toolsMaintMenu
        statusMenu.addItem(toolsMaintRootItem)

        statusMenu.addItem(.separator())

        // 4. 更新、帮助与退出
        checkUpdateMenuItem.target = self
        checkUpdateMenuItem.image = menuSymbol("arrow.triangle.2.circlepath")
        statusMenu.addItem(checkUpdateMenuItem)

        helpMenuItem.target = self
        helpMenuItem.image = menuSymbol("info.circle")
        statusMenu.addItem(helpMenuItem)

        quitMenuItem.target = self
        quitMenuItem.image = menuSymbol("xmark.square")
        statusMenu.addItem(quitMenuItem)

        refreshLocalizedStaticMenuTitles()
        refreshCaptureTitles()
        setupWindowSubmenu()
        refreshAIEngineMenuTitle()

        statusItem.menu = statusMenu
    }

    func refreshLocalizedStaticMenuTitles() {
        statusItem?.button?.toolTip = L(
            "\(L10n.brandFullName) — AI 时代的 macOS 效率伴侣",
            "\(L10n.brandFullName) — Native macOS Finder & Desktop Companion"
        )
        prefsMenuItem.title = L("偏好设置…", "Preferences…")
        toolsMaintRootItem.title = L("维护与工具", "Maintenance & Tools")
        toolsMaintMenu.title = toolsMaintRootItem.title
        enableExtMenuItem.title = L("一键启用 Finder 扩展", "Enable Finder Extension")
        openExtSettingsMenuItem.title = L("打开「系统设置 → 扩展」…", "Open System Settings → Extensions…")
        windowRootItem.title = L("窗口快捷整理", "Arrange Windows")
        windowMenu.title = windowRootItem.title
        toggleHiddenFilesMenuItem.title = L("显示隐藏文件（. 开头）", "Show Hidden Files (Dotfiles)")
        windowHotkeysToggleItem.title = L("启用全局窗口快捷键 (⌃⌥…)", "Enable Global Window Hotkeys (⌃⌥…)")
        defaultTerminalRootItem.title = L("默认终端（用于 AI CLI）", "Default Terminal (for AI CLI)")
        defaultTerminalMenu.title = defaultTerminalRootItem.title
        addCustomMenuItem.title = L("添加自定义终端 / 应用…", "Add Custom Terminal / App…")
        removeCustomRootItem.title = L("移除自定义应用", "Remove Custom App")
        removeCustomMenu.title = removeCustomRootItem.title
        refreshToolsMenuItem.title = L("刷新已安装开发工具", "Refresh Installed Dev Tools")
        templatesMenuItem.title = L("打开自定义模板文件夹…", "Open Custom Templates Folder…")
        loginItemMenuItem.title = L("开机自动启动", "Launch at Login")
        checkUpdateMenuItem.title = L("检查更新…", "Check for Updates…")
        helpMenuItem.title = L("关于与使用说明", "About & Help")
        quitMenuItem.title = L("退出 \(L10n.brandName)", "Quit \(L10n.brandName)")
        if let info = availableUpdate {
            updateBannerItem.title = L("🎉 发现新版本 v\(info.version) — 点击下载", "🎉 New Version v\(info.version) Available — Download")
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshLocalizedStaticMenuTitles()
        refreshExtensionState()
        let tools = ExternalToolManager.loadCachedTools()
        updateToolMenuSummary(tools)
        refreshCaptureTitles()
        setupWindowSubmenu()
        refreshAIEngineMenuTitle()
        toggleHiddenFilesMenuItem.state = FinderHiddenFilesHelper.readSystemStateAndSyncCache() ? .on : .off
        windowHotkeysToggleItem.state = WindowManager.shared.hotkeysEnabled ? .on : .off
        loginItemMenuItem.state = isLaunchAtLoginEnabled() ? .on : .off
    }

    func refreshAIEngineMenuTitle() {
        let cfg = ExternalToolManager.loadPreferences().effectiveAIConfig
        if cfg.isReady {
            let shortName = cfg.activeDisplayName
                .components(separatedBy: " (")
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? cfg.activeDisplayName
            aiEngineMenuItem.title = L(
                "AI 引擎：\(shortName)…",
                "AI Engine: \(shortName)…"
            )
        } else {
            aiEngineMenuItem.title = L(
                "AI 引擎设置…",
                "AI Engine Settings…"
            )
        }
    }

    func refreshCaptureTitles() {
        let badge = ExternalToolManager.loadPreferences().effectiveCaptureShortcut.shortBadge
        let baseSmart = L("智能截图", "Smart Screenshot")
        smartCaptureMenuItem.title = badge.isEmpty ? baseSmart : "\(baseSmart)    \(badge)"
        captureTranslateMenuItem.title = L("原位划区翻译    ⌃⌥T", "In-Place Translate    ⌃⌥T")
        captureOCRMenuItem.title = L("识别图片文字    ⌃⌥O", "Extract Text    ⌃⌥O")
        if AIRenameUndoManager.shared.hasUndoableBatch {
            let cnt = AIRenameUndoManager.shared.lastBatchCount
            undoLastRenameMenuItem.title = L("撤销上次 AI 重命名 (\(cnt) 项)", "Undo Last AI Rename (\(cnt))")
            undoLastRenameMenuItem.isHidden = false
        } else {
            undoLastRenameMenuItem.isHidden = true
        }
    }

    func triggerSmartCapture(saveDirectory: URL, mode: WeChatStyleCaptureController.StartMode = .standard) {
        WeChatStyleCaptureController.shared.startCapture(
            mode: mode,
            callbacks: WeChatStyleCaptureController.Callbacks(
                saveDirectory: saveDirectory,
                onCopiedImage: { _ in
                    ToastHUD.shared.show(
                        message: L("截图已复制到剪贴板", "Screenshot Copied"),
                        subtitle: L("按 ⌘V 直接粘贴使用", "Press ⌘V to paste"),
                        symbol: "checkmark.circle.fill",
                        tint: .systemGreen,
                        duration: 1.2
                    )
                },
                onSavedImage: { [weak self] savedURL in
                    self?.revealInFinder(savedURL)
                    ToastHUD.shared.show(
                        message: L("截图已保存", "Screenshot Saved"),
                        subtitle: savedURL.lastPathComponent,
                        symbol: "camera.viewfinder",
                        tint: .systemGreen
                    )
                },
                onCopyOCRText: { [weak self] text in
                    self?.writeClipboard(text)
                    ToastHUD.shared.show(
                        message: L("已提取并复制图中文字", "Extracted & Copied Text"),
                        subtitle: L("共 \(text.count) 字", "\(text.count) chars"),
                        symbol: "doc.on.clipboard.fill",
                        tint: .systemBlue
                    )
                },
                onExpandOCR: { [weak self] text, placeholderURL in
                    let autoCopy = ExternalToolManager.loadPreferences().effectiveAutoCopyOCRResult
                    if autoCopy {
                        self?.writeClipboard(text)
                    }
                    self?.presentOCRResultDialog(text: text, sourceURLs: [placeholderURL], didAutoCopy: autoCopy)
                },
                onFastTranslate: { [weak self] img, blocks, text, screenRect in
                    self?.presentFastTranslateDialog(
                        sourceLabel: L("截图内容", "Screenshot"),
                        image: img,
                        blocks: blocks,
                        fallbackText: text,
                        anchorScreenRect: screenRect,
                        saveDirectory: saveDirectory
                    )
                },
                onAIExplain: { [weak self] ocrText, maybeImage in
                    let label = L("截图内容", "Screenshot")
                    if let img = maybeImage {
                        DispatchQueue.global(qos: .userInitiated).async {
                            let dataURI = AIClient.encodeImageAsDataURI(from: img)
                            DispatchQueue.main.async {
                                self?.presentAIResultDialog(
                                    task: .explain,
                                    sourceLabel: label,
                                    sourceText: ocrText,
                                    imageDataURI: dataURI,
                                    saveDirectory: saveDirectory
                                )
                            }
                        }
                    } else {
                        self?.presentAIResultDialog(
                            task: .explain,
                            sourceLabel: label,
                            sourceText: ocrText,
                            imageDataURI: nil,
                            saveDirectory: saveDirectory
                        )
                    }
                }
            )
        )
    }

    @objc func captureToClipboardAction() {
        let desktop = AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
        triggerSmartCapture(saveDirectory: desktop, mode: .standard)
    }

    @objc func captureAndTranslateAction() {
        let desktop = AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
        triggerSmartCapture(saveDirectory: desktop, mode: .instantTranslate)
    }

    @objc func quitAppAction() {
        NSApp.terminate(nil)
    }

    @objc func undoLastAIRenameAction() {
        AIRenameUndoManager.shared.undoLastBatch()
    }

    @objc func captureAndOCRAction() {
        ScreenshotManager.shared.captureAndOCR { [weak self] text, placeholderURL in
            let autoCopy = ExternalToolManager.loadPreferences().effectiveAutoCopyOCRResult
            if autoCopy {
                self?.writeClipboard(text)
            }
            self?.presentOCRResultDialog(text: text, sourceURLs: [placeholderURL], didAutoCopy: autoCopy)
        }
    }

    @objc func toggleHiddenFilesAction() {
        let current = FinderHiddenFilesHelper.readSystemStateAndSyncCache()
        let nextState = !current
        FinderHiddenFilesHelper.saveCachedState(nextState)
        toggleHiddenFilesMenuItem.state = nextState ? .on : .off

        DispatchQueue.global(qos: .userInitiated).async {
            let defaultsTask = Process()
            defaultsTask.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            defaultsTask.arguments = [
                "write", "com.apple.finder", "AppleShowAllFiles",
                "-bool", nextState ? "true" : "false"
            ]
            try? defaultsTask.run()
            defaultsTask.waitUntilExit()

            CFPreferencesSetAppValue(
                "AppleShowAllFiles" as CFString,
                (nextState ? kCFBooleanTrue : kCFBooleanFalse),
                "com.apple.finder" as CFString
            )
            CFPreferencesAppSynchronize("com.apple.finder" as CFString)

            // 触发 Finder 轻重启刷新桌面与所有访达窗口（macOS 自动恢复原窗口与路径，零权限要求）
            let restartTask = Process()
            restartTask.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            restartTask.arguments = ["Finder"]
            try? restartTask.run()
            restartTask.waitUntilExit()

            DispatchQueue.main.async {
                ToastHUD.shared.show(
                    message: nextState ? L("已显示隐藏文件", "Showing Hidden Files") : L("已隐藏系统与点文件", "Hidden Files Restored"),
                    subtitle: nextState ? L(".env、.git 等隐藏文件已可见", ".env, .git and dotfiles are now visible") : L("已恢复默认清爽视图", "Default clean Finder view restored"),
                    symbol: nextState ? "eye.fill" : "eye.slash.fill",
                    tint: nextState ? .systemBlue : .systemOrange,
                    duration: 1.6
                )
            }
        }
    }

    func setupWindowSubmenu() {
        windowMenu.removeAllItems()

        func addActionItem(_ action: WindowAction) {
            let item = NSMenuItem(
                title: "\(action.title)    \(action.shortcutHint)",
                action: #selector(performWindowActionFromMenu(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = action.rawValue
            windowMenu.addItem(item)
        }

        // 1. 多应用一键分屏（智能整理桌面置顶）
        addActionItem(.arrangeAutoTile)
        addActionItem(.arrangeTwoLeftRight)
        addActionItem(.arrangeTwoTopBottom)
        addActionItem(.undoLastArrange)

        windowMenu.addItem(.separator())

        // 2. 当前窗口精准分屏
        addActionItem(.leftHalf)
        addActionItem(.rightHalf)
        addActionItem(.topHalf)
        addActionItem(.bottomHalf)
        addActionItem(.maximize)
        addActionItem(.center)
        addActionItem(.leftTwoThirds)
        addActionItem(.rightOneThird)

        windowMenu.addItem(.separator())

        // 3. 四分屏与多屏切换
        addActionItem(.topLeft)
        addActionItem(.topRight)
        addActionItem(.bottomLeft)
        addActionItem(.bottomRight)
        addActionItem(.nextScreen)

        windowMenu.addItem(.separator())

        windowHotkeysToggleItem.target = self
        windowHotkeysToggleItem.state = WindowManager.shared.hotkeysEnabled ? .on : .off
        windowMenu.addItem(windowHotkeysToggleItem)
    }

    @objc func performWindowActionFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let action = WindowAction(rawValue: raw) else { return }
        WindowManager.shared.perform(action)
    }

    @objc func toggleWindowHotkeysAction() {
        let nextEnabled = !WindowManager.shared.hotkeysEnabled
        if nextEnabled {
            _ = WindowManager.requestAccessibilityPermissionIfNeeded()
        }
        WindowManager.shared.setHotkeysEnabled(nextEnabled)
        var prefs = ExternalToolManager.loadPreferences()
        prefs.windowHotkeysEnabled = nextEnabled
        ExternalToolManager.savePreferences(prefs)
        windowHotkeysToggleItem.state = nextEnabled ? .on : .off

        ToastHUD.shared.show(
            message: nextEnabled ? L("已开启窗口全局快捷键", "Global Window Hotkeys Enabled") : L("已关闭窗口全局快捷键", "Global Window Hotkeys Disabled"),
            subtitle: nextEnabled
                ? L("支持 ⌃⌥←/→/↑/↓、⌃⌥H 左右双窗、⌃⌥A 智能平铺", "Use ⌃⌥←/→/↑/↓, ⌃⌥H split, ⌃⌥A auto tile")
                : L("仍可通过顶部菜单栏点击整理窗口", "Still available from the menu bar"),
            symbol: "keyboard",
            tint: nextEnabled ? .systemGreen : .systemGray
        )
    }

    func updateToolMenuSummary(_ tools: [ExternalTool]) {
        let preferred = ExternalToolManager.resolvePreferredTerminal(from: tools)
        toolsCountItem.title = L(
            "已识别工具：\(tools.count) 个（默认终端：\(preferred?.name ?? "Terminal")）",
            "Detected Tools: \(tools.count) (Default: \(preferred?.name ?? "Terminal"))"
        )

        defaultTerminalMenu.removeAllItems()
        let terminals = tools.filter { $0.category == .terminal }
        for term in terminals {
            let item = NSMenuItem(title: term.name, action: #selector(selectPreferredTerminal(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = term.id
            item.state = (term.id == preferred?.id) ? .on : .off
            defaultTerminalMenu.addItem(item)
        }

        let prefs = ExternalToolManager.loadPreferences()
        removeCustomMenu.removeAllItems()
        removeCustomRootItem.isHidden = prefs.customApps.isEmpty
        for entry in prefs.customApps {
            let role = entry.category == .terminal ? L("终端", "Terminal") : L("应用", "App")
            let item = NSMenuItem(
                title: L("移除 \(entry.name)（\(role)）", "Remove \(entry.name) (\(role))"),
                action: #selector(removeCustomAppAction(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = entry.id
            removeCustomMenu.addItem(item)
        }
    }

    @objc func selectPreferredTerminal(_ sender: NSMenuItem) {
        guard let termID = sender.representedObject as? String else { return }
        var prefs = ExternalToolManager.loadPreferences()
        prefs.preferredTerminalID = termID
        ExternalToolManager.savePreferences(prefs)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tools = ExternalToolManager.refreshAndSaveCache()
            DispatchQueue.main.async {
                self?.updateToolMenuSummary(tools)
                let chosenName = tools.first(where: { $0.id == termID })?.name ?? sender.title
                ToastHUD.shared.show(
                    message: L("默认终端已切换为 \(chosenName)", "Default Terminal: \(chosenName)"),
                    subtitle: L("AI CLI 将优先使用此终端启动", "AI CLIs will launch in this terminal"),
                    symbol: "terminal.fill",
                    tint: .systemOrange
                )
            }
        }
    }

    @objc func addCustomAppAction() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = L("选择要添加的终端或编辑器应用", "Choose Terminal or Editor App")
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]

        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        let appName = appURL.deletingPathExtension().lastPathComponent

        let roleAlert = NSAlert()
        roleAlert.messageText = L("将「\(appName)」添加为哪种类型？", "How would you like to add \"\(appName)\"?")
        roleAlert.informativeText = L("选择「终端」后，还可以将其设为 AI CLI 的默认启动终端。", "Adding as a Terminal allows setting it as the default terminal for AI CLIs.")
        roleAlert.addButton(withTitle: L("作为终端添加", "Add as Terminal"))
        roleAlert.addButton(withTitle: L("作为编辑器 / 应用添加", "Add as Editor / App"))
        roleAlert.addButton(withTitle: L("取消", "Cancel"))
        let resp = roleAlert.runModal()
        guard resp == .alertFirstButtonReturn || resp == .alertSecondButtonReturn else { return }

        let category: ExternalToolCategory = (resp == .alertFirstButtonReturn) ? .terminal : .editor
        let newID = "custom-\(UUID().uuidString.prefix(8).lowercased())"

        var prefs = ExternalToolManager.loadPreferences()
        prefs.customApps.removeAll { $0.appPath == appURL.path }
        prefs.customApps.append(CustomAppEntry(id: newID, name: appName, category: category, appPath: appURL.path))
        if category == .terminal {
            prefs.preferredTerminalID = newID
        }
        ExternalToolManager.savePreferences(prefs)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tools = ExternalToolManager.refreshAndSaveCache()
            DispatchQueue.main.async {
                self?.updateToolMenuSummary(tools)
                ToastHUD.shared.show(
                    message: L("已添加 \(appName)", "Added \(appName)"),
                    subtitle: category == .terminal
                        ? L("已设为默认终端并加入右键菜单", "Set as default terminal & added to menu")
                        : L("已加入右键「在此处打开」", "Added to 'Open Here With' menu"),
                    symbol: "plus.app.fill",
                    tint: .systemGreen
                )
            }
        }
    }

    @objc func removeCustomAppAction(_ sender: NSMenuItem) {
        guard let entryID = sender.representedObject as? String else { return }
        var prefs = ExternalToolManager.loadPreferences()
        let removedName = prefs.customApps.first(where: { $0.id == entryID })?.name ?? L("应用", "App")
        prefs.customApps.removeAll { $0.id == entryID }
        if prefs.preferredTerminalID == entryID {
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

    @objc func refreshToolsAction() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tools = ExternalToolManager.refreshAndSaveCache()
            DispatchQueue.main.async {
                self?.updateToolMenuSummary(tools)
                let names = tools.prefix(4).map(\.name).joined(separator: L("、", ", "))
                ToastHUD.shared.show(
                    message: L("已识别 \(tools.count) 个开发工具", "Detected \(tools.count) Tools"),
                    subtitle: names,
                    symbol: "wrench.and.screwdriver.fill",
                    tint: .systemOrange
                )
            }
        }
    }

}
