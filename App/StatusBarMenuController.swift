import Cocoa

extension AppDelegate {
    // MARK: - Edit Menu

    func setupEditMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        let appPrefsItem = NSMenuItem(title: L("设置…", "Settings…"), action: #selector(openPreferencesWindow), keyEquivalent: ",")
        appPrefsItem.target = self
        appMenu.addItem(appPrefsItem)
        appMenu.addItem(.separator())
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

    // MARK: - Status Bar Menu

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

            badge.append(starPath(center: NSPoint(x: 7.65, y: 10.35), outer: 5.35, inner: 2.45))
            // 和应用图标相同的星芒与指针，单色下保留间隙。
            let pointer = NSBezierPath()
            pointer.move(to: NSPoint(x: 10, y: 8))
            pointer.line(to: NSPoint(x: 15.3, y: 5.8))
            pointer.line(to: NSPoint(x: 13.2, y: 5.2))
            pointer.line(to: NSPoint(x: 14.4, y: 3.5))
            pointer.line(to: NSPoint(x: 13, y: 2.65))
            pointer.line(to: NSPoint(x: 11.8, y: 4.45))
            pointer.line(to: NSPoint(x: 10.6, y: 3))
            pointer.close()
            badge.append(pointer)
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

        let captureMenu = NSMenu()
        captureRootItem.image = menuSymbol("camera.viewfinder")
        captureRootItem.submenu = captureMenu
        statusMenu.addItem(captureRootItem)

        smartCaptureMenuItem.target = self
        smartCaptureMenuItem.image = menuSymbol("camera.viewfinder")
        captureMenu.addItem(smartCaptureMenuItem)

        if AppConfig.scrollCaptureVisible {
            longCaptureMenuItem.target = self
            longCaptureMenuItem.image = menuSymbol("arrow.down.to.line.compact")
            captureMenu.addItem(longCaptureMenuItem)
        }

        captureOCRMenuItem.target = self
        captureOCRMenuItem.image = menuSymbol("text.viewfinder")
        captureMenu.addItem(captureOCRMenuItem)

        _ = ClipboardHistory.shared
        clipboardItem.target = self
        clipboardItem.image = menuSymbol("doc.on.clipboard")
        statusMenu.addItem(clipboardItem)

        PreviewTools.shared.bindMenuItems(
            recentItem: recentFilesMenuItem,
            batchItem: batchImagesMenuItem,
            button: statusItem.button
        )
        if AppConfig.recentFilesVisible {
            statusMenu.addItem(recentFilesMenuItem)
        }

        statusMenu.addItem(.separator())
        organizerMenuItem.target = self
        organizerMenuItem.image = OrganizerGlyph.sidebar
        statusMenu.addItem(organizerMenuItem)

        windowRootItem.image = menuSymbol("rectangle.split.2x1")
        windowRootItem.submenu = windowMenu
        statusMenu.addItem(windowRootItem)

        let toolsMenu = NSMenu()
        toolsRootItem.image = menuSymbol("wrench.and.screwdriver")
        toolsRootItem.submenu = toolsMenu
        statusMenu.addItem(toolsRootItem)
        toolsMenu.addItem(batchImagesMenuItem)

        favoritesRootItem.image = menuSymbol("star")
        favoritesRootItem.submenu = favoritesMenu
        toolsMenu.addItem(favoritesRootItem)

        toggleHiddenFilesMenuItem.target = self
        toggleHiddenFilesMenuItem.image = menuSymbol("eye")
        toggleHiddenFilesMenuItem.state = FinderHiddenFilesHelper.readSystemStateAndSyncCache() ? .on : .off
        toolsMenu.addItem(toggleHiddenFilesMenuItem)

        undoLastRenameMenuItem.target = self
        undoLastRenameMenuItem.image = menuSymbol("arrow.uturn.backward")
        undoLastRenameMenuItem.isHidden = true
        toolsMenu.addItem(undoLastRenameMenuItem)

        statusMenu.addItem(.separator())

        prefsMenuItem.target = self
        prefsMenuItem.image = menuSymbol("gearshape")
        prefsMenuItem.keyEquivalent = ","
        prefsMenuItem.keyEquivalentModifierMask = [.control, .option]
        statusMenu.addItem(prefsMenuItem)

        let feedback = NSMenu()
        for action in FeedbackAction.allCases {
            if action == .email { feedback.addItem(.separator()) }
            let item = NSMenuItem(title: "", action: #selector(openFeedback(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
            item.image = menuSymbol(action.symbol)
            feedback.addItem(item)
        }
        feedbackMenuItem.image = menuSymbol("text.bubble")
        feedbackMenuItem.submenu = feedback
        statusMenu.addItem(feedbackMenuItem)

        sponsorMenuItem.target = self
        sponsorMenuItem.image = menuSymbol("cup.and.saucer")
        statusMenu.addItem(sponsorMenuItem)

        quitMenuItem.target = self
        quitMenuItem.image = menuSymbol("power")
        quitMenuItem.keyEquivalent = "q"
        quitMenuItem.keyEquivalentModifierMask = [.command]
        statusMenu.addItem(quitMenuItem)

        refreshLocalizedStaticMenuTitles()
        refreshCaptureTitles()
        setupWindowSubmenu()
        setupFavoritesSubmenu()

        statusItem.menu = statusMenu
    }

    @objc func openOrganizerPreferences() { openPreferences(tab: PreferencesTab.menuBar.rawValue) }
    @objc private func openFeedback(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? FeedbackAction else { return }
        DispatchQueue.main.async { action.open() }
    }

    @objc func openClipboard() {
        // 等状态栏菜单收起动画结束后再弹出非激活浮窗，避免菜单追踪退场抢走搜索框键盘焦点
        DispatchQueue.main.async {
            guard NSApp.modalWindow == nil,
                  !WeChatStyleCaptureController.shared.isActive,
                  !ScrollSession.shared.running else { return }
            PreviewTools.shared.showShelf()
        }
    }

    func refreshClipboardMenu() {
        clipboardItem.title = L("剪贴板", "Clipboard")
    }

    func refreshLocalizedStaticMenuTitles() {
        refreshClipboardMenu()
        statusItem?.button?.toolTip = L(
            "\(L10n.brandFullName) — macOS 访达右键与桌面效率伴侣",
            "\(L10n.brandFullName) — macOS Finder & Desktop Companion"
        )
        captureRootItem.title = L("截图", "Capture")
        captureRootItem.submenu?.title = captureRootItem.title
        toolsRootItem.title = L("更多工具", "More Tools")
        toolsRootItem.submenu?.title = toolsRootItem.title
        longCaptureMenuItem.title = L("长截图", "Scrolling Capture")
        recentFilesMenuItem.title = L("最近文件", "Recent Files")
        batchImagesMenuItem.title = L("批量处理图片", "Process Images")
        organizerMenuItem.title = L("菜单栏收纳…", "Menu Bar Organizer…")
        prefsMenuItem.title = L("设置…", "Settings…")
        feedbackMenuItem.title = FeedbackAction.heading
        feedbackMenuItem.submenu?.title = feedbackMenuItem.title
        for item in feedbackMenuItem.submenu?.items ?? [] {
            guard let action = item.representedObject as? FeedbackAction else { continue }
            item.title = action.title
            item.toolTip = action.hint
        }
        sponsorMenuItem.title = L("请作者喝杯咖啡…", "Buy Me a Coffee…")
        windowRootItem.title = L("整理窗口", "Arrange Windows")
        windowMenu.title = windowRootItem.title
        favoritesRootItem.title = L("常用文件夹", "Favorite Folders")
        favoritesMenu.title = favoritesRootItem.title
        toggleHiddenFilesMenuItem.title = L("显示隐藏文件", "Show Hidden Files")
        windowHotkeysToggleItem.title = L("启用全局窗口快捷键", "Enable Global Window Hotkeys")
        quitMenuItem.title = L("退出 \(L10n.brandName)", "Quit \(L10n.brandName)")
        if let info = availableUpdate {
            updateBannerItem.title = L("发现新版本 v\(info.version)…", "Update Available: v\(info.version)…")
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        PreviewTools.shared.dismissHover()
        refreshLocalizedStaticMenuTitles()
        refreshExtensionState()
        refreshCaptureTitles()
        setupWindowSubmenu()
        setupFavoritesSubmenu()
        toggleHiddenFilesMenuItem.state = FinderHiddenFilesHelper.readSystemStateAndSyncCache() ? .on : .off
        windowHotkeysToggleItem.state = WindowManager.shared.hotkeysEnabled ? .on : .off
    }

    func refreshCaptureTitles() {
        let prefs = ExternalToolManager.loadPreferences()
        applyMenuKey(prefs.effectiveHotkey(.clipboard), to: clipboardItem)
        smartCaptureMenuItem.title = L("智能截图", "Smart Screenshot")
        applyMenuKey(prefs.effectiveHotkey(.capture), to: smartCaptureMenuItem)
        captureOCRMenuItem.title = L("识别图片文字", "Extract Text from Image")
        applyMenuKey(prefs.effectiveHotkey(.ocr), to: captureOCRMenuItem)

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
                    SparkUsageCounter.increment()
                    ToastHUD.shared.show(
                        message: L("已复制到剪贴板", "Copied to Clipboard"),
                        symbol: "checkmark.circle.fill",
                        tint: .systemGreen,
                        duration: 0.95
                    )
                },
                onSavedImage: { [weak self] savedURL in
                    SparkUsageCounter.increment()
                    self?.revealInFinder(savedURL)
                    ToastHUD.shared.show(
                        message: L("截图已保存", "Screenshot Saved"),
                        subtitle: savedURL.lastPathComponent,
                        symbol: "camera.viewfinder",
                        tint: .systemGreen
                    )
                },
                onCopyOCRText: { [weak self] text in
                    SparkUsageCounter.increment()
                    self?.writeClipboard(text)
                    ToastHUD.shared.show(
                        message: L("已提取并复制图中文字", "Extracted & Copied Text"),
                        subtitle: L("共 \(text.count) 字", "\(text.count) chars"),
                        symbol: "doc.on.clipboard.fill",
                        tint: .systemBlue
                    )
                },
                onExpandOCR: { [weak self] text, placeholderURL, barcodes in
                    SparkUsageCounter.increment()
                    let autoCopy = ExternalToolManager.loadPreferences().effectiveAutoCopyOCRResult
                    if autoCopy {
                        self?.writeClipboard(text)
                    }
                    self?.presentOCRResultDialog(
                        text: text,
                        sourceURLs: [placeholderURL],
                        detectedBarcodes: barcodes,
                        didAutoCopy: autoCopy
                    )
                },
                onFastTranslate: { [weak self] img, blocks, text, screenRect in
                    SparkUsageCounter.increment()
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

    /// 菜单项右侧显示用户当前设的快捷键（只是显示，真正响应的是全局热键）
    private func applyMenuKey(_ combo: HotkeyCombo?, to item: NSMenuItem) {
        guard let combo = combo, !combo.menuKeyEquivalent.isEmpty else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
            return
        }
        item.keyEquivalent = combo.menuKeyEquivalent
        item.keyEquivalentModifierMask = combo.cocoaModifiers
    }

    @objc func scrollCaptureAction() {
        guard AppConfig.scrollCaptureVisible else { return }
        let desktop = AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
        triggerSmartCapture(saveDirectory: desktop, mode: .scrolling)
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
        let desktop = AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
        triggerSmartCapture(saveDirectory: desktop, mode: .instantOCR)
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

        func makeActionItem(_ action: WindowAction) -> NSMenuItem {
            let item = NSMenuItem(
                title: action.title,
                action: #selector(performWindowActionFromMenu(_:)),
                keyEquivalent: action.menuKeyEquivalent
            )
            item.keyEquivalentModifierMask = [.control, .option]
            item.target = self
            item.representedObject = action.rawValue
            return item
        }

        // 1. 第一层只放常用 4 项
        windowMenu.addItem(makeActionItem(.arrangeAutoTile))
        windowMenu.addItem(makeActionItem(.arrangeTwoLeftRight))
        windowMenu.addItem(makeActionItem(.arrangeTwoTopBottom))
        windowMenu.addItem(makeActionItem(.undoLastArrange))

        windowMenu.addItem(.separator())

        // 2. 单窗口方向收进第二层子菜单
        let singleMenu = NSMenu(title: L("单窗口位置", "Single Window"))
        for act: WindowAction in [.leftHalf, .rightHalf, .topHalf, .bottomHalf] {
            singleMenu.addItem(makeActionItem(act))
        }
        singleMenu.addItem(.separator())
        for act: WindowAction in [.maximize, .center, .leftTwoThirds, .rightOneThird] {
            singleMenu.addItem(makeActionItem(act))
        }
        singleMenu.addItem(.separator())
        for act: WindowAction in [.topLeft, .topRight, .bottomLeft, .bottomRight, .nextScreen] {
            singleMenu.addItem(makeActionItem(act))
        }
        let singleRoot = NSMenuItem(title: L("单窗口位置", "Single Window"), action: nil, keyEquivalent: "")
        singleRoot.submenu = singleMenu
        windowMenu.addItem(singleRoot)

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
                ? L("⌃⌥ 加方向键、⌃⌥H 左右分屏、⌃⌥A 智能整理窗口", "⌃⌥ + arrows, ⌃⌥H split, ⌃⌥A smart arrange")
                : L("仍可通过顶部菜单栏点击整理窗口", "Still available from the menu bar"),
            symbol: "keyboard",
            tint: nextEnabled ? .systemGreen : .systemGray
        )
    }

    func updateToolMenuSummary(_ tools: [ExternalTool], syncPreferences: Bool = true) {
        if syncPreferences {
            preferencesController?.reloadData()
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
        if var enabled = prefs.enabledOpenWithToolIDs, !enabled.contains(newID) {
            enabled.append(newID)
            prefs.enabledOpenWithToolIDs = enabled
        }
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

    // MARK: - Favorite Folders Menu Bar Submenu

    func setupFavoritesSubmenu() {
        favoritesMenu.removeAllItems()
        let favorites = ExternalToolManager.loadPreferences().effectiveFavoriteFolders

        func menuSymbol(_ name: String) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)
        }

        for entry in favorites {
            let exists = FavoriteFolderManager.directoryExists(atPath: entry.path)
            let baseTitle = FavoriteFolderManager.displayTitle(for: entry, in: favorites)
            let title = exists ? baseTitle : L("\(baseTitle)（不存在）", "\(baseTitle) (Missing)")
            let item = NSMenuItem(
                title: title,
                action: exists ? #selector(openFavoriteFolderMenuAction(_:)) : nil,
                keyEquivalent: ""
            )
            item.target = exists ? self : nil
            item.isEnabled = exists
            item.representedObject = entry.path
            item.toolTip = exists ? entry.abbreviatedPath : L("路径不存在：\(entry.abbreviatedPath)", "Missing: \(entry.abbreviatedPath)")
            item.image = menuSymbol(exists ? "folder" : "folder.badge.questionmark")
            favoritesMenu.addItem(item)
        }

        if !favorites.isEmpty {
            favoritesMenu.addItem(.separator())
        }

        let addItem = NSMenuItem(title: L("添加常用文件夹…", "Add Favorite Folder…"), action: #selector(addFavoriteFoldersFromMenuAction), keyEquivalent: "")
        addItem.target = self
        addItem.image = menuSymbol("folder.badge.plus")
        favoritesMenu.addItem(addItem)

        let manageItem = NSMenuItem(title: L("管理常用文件夹…", "Manage Favorite Folders…"), action: #selector(openFavoriteFoldersSettingsAction), keyEquivalent: "")
        manageItem.target = self
        manageItem.image = menuSymbol("slider.horizontal.3")
        favoritesMenu.addItem(manageItem)
    }

    @objc func openFavoriteFolderMenuAction(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        openFavoriteFolder(at: path)
    }

    @objc func addFavoriteFoldersFromMenuAction() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = L("选择要加入常用的文件夹", "Choose Favorite Folders")
        panel.prompt = L("加入常用", "Add")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        var prefs = ExternalToolManager.loadPreferences()
        var list = prefs.effectiveFavoriteFolders
        var addedCount = 0
        var reachedLimit = false
        for url in panel.urls {
            let res = FavoriteFolderManager.addFolder(path: url.path, to: &list)
            if res.added { addedCount += 1 }
            if res.limitReached { reachedLimit = true; break }
        }
        if addedCount > 0 {
            prefs.favoriteFolders = list
            ExternalToolManager.savePreferences(prefs)
            preferencesController?.reloadData()
            setupFavoritesSubmenu()
            ToastHUD.shared.show(
                message: addedCount == 1
                    ? L("已加入常用文件夹", "Added to Favorite Folders")
                    : L("已加入 \(addedCount) 个常用文件夹", "Added \(addedCount) Favorite Folders"),
                subtitle: reachedLimit ? L("已达上限（最多 \(FavoriteFolderManager.maxCount) 个）", "Reached limit (\(FavoriteFolderManager.maxCount) max)") : nil,
                symbol: "star.fill",
                tint: .systemOrange
            )
        } else if reachedLimit {
            ToastHUD.shared.show(
                message: L("常用文件夹最多 \(FavoriteFolderManager.maxCount) 个", "Up to \(FavoriteFolderManager.maxCount) Favorite Folders"),
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange
            )
        } else {
            ToastHUD.shared.show(
                message: L("所选文件夹已在常用列表中", "Already in Favorite Folders"),
                symbol: "checkmark.circle",
                tint: .systemBlue
            )
        }
    }

    @objc func openFavoriteFoldersSettingsAction() {
        openPreferences(tab: 1)
    }

}
