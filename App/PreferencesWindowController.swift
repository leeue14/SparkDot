import Cocoa
import SwiftUI

protocol PreferencesWindowDelegate: AnyObject {
    func preferencesIsFinderExtensionEnabled() -> Bool
    func preferencesIsLaunchAtLoginEnabled() -> Bool
    func preferencesToggleLaunchAtLogin()
    func preferencesEnableFinderExtension()
    func preferencesOpenExtensionsSettings()
    func preferencesOpenTemplatesFolder()
    func preferencesAddCustomApp()
    func preferencesRemoveCustomApp(id: String)
    func preferencesRefreshTools(completion: @escaping ([ExternalTool]) -> Void)
    func preferencesCheckUpdates()
    func preferencesShowAbout()
    func preferencesDidChangeSettings()
}

enum PreferencesTab: Int, CaseIterable {
    case general = 0
    /// 新加的标签，编号接在最后，老代码里 openPreferences(tab: 1/4) 不受影响
    case capture = 5
    case contextMenu = 1
    case tools = 2
    case windows = 3
    case ai = 4

    var toolbarIdentifier: NSToolbarItem.Identifier {
        switch self {
        case .general: return NSToolbarItem.Identifier("sparkdot.pref.general")
        case .capture: return NSToolbarItem.Identifier("sparkdot.pref.capture")
        case .contextMenu: return NSToolbarItem.Identifier("sparkdot.pref.contextMenu")
        case .tools: return NSToolbarItem.Identifier("sparkdot.pref.tools")
        case .windows: return NSToolbarItem.Identifier("sparkdot.pref.windows")
        case .ai: return NSToolbarItem.Identifier("sparkdot.pref.ai")
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .capture: return "camera.viewfinder"
        case .contextMenu: return "cursorarrow"
        case .tools: return "terminal"
        case .windows: return "rectangle.grid.2x2"
        case .ai: return "sparkles"
        }
    }

    var title: String {
        switch self {
        case .general: return L("通用", "General")
        case .capture: return L("截图", "Screenshot")
        case .contextMenu: return L("右键菜单", "Context Menu")
        case .tools: return L("终端与应用", "Tools & Apps")
        case .windows: return L("窗口整理", "Windows")
        case .ai: return L("AI", "AI")
        }
    }

    static func from(identifier: NSToolbarItem.Identifier) -> PreferencesTab? {
        allCases.first { $0.toolbarIdentifier == identifier }
    }
}

/// 截图识别文字以后做什么（对应偏好里的 ocrCopyOnly + autoCopyOCRResult 两个开关）
enum OCRAfterAction: CaseIterable {
    case showEditor
    case showAndCopy
    case copyOnly

    var title: String {
        switch self {
        case .showEditor:  return L("弹出编辑窗", "Show Editor")
        case .showAndCopy: return L("弹出编辑窗并复制", "Show Editor & Copy")
        case .copyOnly:    return L("直接复制，不弹窗", "Copy Only")
        }
    }

    var footnote: String {
        switch self {
        case .showEditor:
            return L("可以先改错字再复制。文字都在本机识别，不上传。", "Fix typos before copying. Recognized on this Mac, never uploaded.")
        case .showAndCopy:
            return L("文字已经在剪贴板里，编辑窗留着方便核对。在本机识别，不上传。", "Text is copied; the editor stays open for checking. Recognized on this Mac.")
        case .copyOnly:
            return L("框选后松手文字就进剪贴板，适合连续摘抄。访达里右键图片识别时仍会弹窗。", "Release and the text is on your clipboard. Finder right-click still shows the editor.")
        }
    }
}

/// 驱动 SwiftUI 分组表单设置页的数据模型
final class PreferencesViewModel: ObservableObject {
    weak var delegate: PreferencesWindowDelegate?
    var onLayoutChange: (() -> Void)?
    var onLanguageChange: (() -> Void)?
    var onTriggerWindowAction: ((WindowAction) -> Void)?

    @Published var selectedTab: PreferencesTab = .general
    @Published var revision: Int = 0

    // General
    @Published var finderExtensionEnabled: Bool = false
    @Published var conflictingFinderExtensions: [String] = []
    @Published var accessibilityEnabled: Bool = false
    @Published var appLanguage: AppLanguage = .system
    @Published var launchAtLogin: Bool = false
    @Published var autoCheckUpdates: Bool = true
    @Published var autoCopyOCR: Bool = true
    /// 截图 / 提字 / 翻译当前生效的快捷键（没有的表示关闭）
    @Published var hotkeys: [HotkeyAction: HotkeyCombo] = [:]
    @Published var hotkeyStatuses: [HotkeyAction: WindowManager.CaptureShortcutStatus] = [:]
    @Published var ocrCopyOnly: Bool = true
    /// 权限都正常时默认收成一行，点“详情”才展开
    @Published var showPermissionDetails: Bool = false

    var permissionsAllGood: Bool { finderExtensionEnabled && accessibilityEnabled }

    /// 两个提字开关合成一个三选一，界面上只露这一个
    var ocrAfterAction: OCRAfterAction {
        if ocrCopyOnly { return .copyOnly }
        return autoCopyOCR ? .showAndCopy : .showEditor
    }

    // Context Menu
    @Published var menuVisibility: MenuVisibility = .allEnabled
    @Published var showIWorkTemplates: Bool = false
    @Published var favoriteFolders: [FavoriteFolderEntry] = []

    // Tools & Apps
    @Published var detectedTools: [ExternalTool] = []
    @Published var preferredTerminalID: String = ""
    @Published var selectedOpenWithIDs: Set<String> = []
    @Published var customApps: [CustomAppEntry] = []
    @Published var openWithLimitWarning: Bool = false

    // Windows
    @Published var windowHotkeysEnabled: Bool = true
    @Published var windowGap: Double = 8

    // AI
    @Published var aiEnabled: Bool = false
    @Published var aiMode: AIEngineMode = .api
    @Published var aiPreset: AIProviderPreset = .deepseek
    @Published var aiBaseURL: String = ""
    @Published var aiModel: String = ""
    @Published var aiAPIKey: String = ""
    @Published var aiKeyRevealed: Bool = false
    @Published var aiVisionEnabled: Bool = true
    @Published var aiLocalCLI: LocalAICLIProvider = .agy
    @Published var aiLocalCLIPath: String? = nil
    @Published var installedLocalCLIPaths: [LocalAICLIProvider: String] = [:]
    @Published var aiTesting: Bool = false
    @Published var aiTestResultSuccess: Bool? = nil
    @Published var aiTestResultMessage: String = ""

    private var isReloading = false
    private var aiTestGeneration: Int = 0

    private func resetAITestState() {
        aiTestGeneration &+= 1
        if aiTesting { aiTesting = false }
        if aiTestResultSuccess != nil { aiTestResultSuccess = nil }
        if !aiTestResultMessage.isEmpty { aiTestResultMessage = "" }
    }

    private func notifySettingsChangedAsync() {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.preferencesDidChangeSettings()
        }
    }

    private var cliProbeGeneration = 0
    private var conflictProbeGeneration = 0

    private func refreshConflictingFinderExtensionsAsync() {
        conflictProbeGeneration &+= 1
        let gen = conflictProbeGeneration
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
            proc.arguments = ["-m", "-v", "-p", "com.apple.FinderSync"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = Pipe()
            var detected: [String] = []
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if let out = String(data: data, encoding: .utf8) {
                    detected = FinderExtensionConflictDetector.parseConflictingExtensions(from: out)
                }
            }
            DispatchQueue.main.async {
                guard let self = self, self.conflictProbeGeneration == gen else { return }
                if self.conflictingFinderExtensions != detected {
                    self.conflictingFinderExtensions = detected
                    self.onLayoutChange?()
                }
            }
        }
    }

    /// 极速更新本机 CLI 路径：主线程仅做 < 0.1ms 固定路径探测，登录 Shell 兜底全部移至后台线程（彻底消除打开设置窗卡顿）
    private func refreshInstalledLocalCLIPaths(runLoginShellFallbackAsync: Bool = true) {
        var fastMap = installedLocalCLIPaths
        var missingProviders: [LocalAICLIProvider] = []
        for cli in LocalAICLIProvider.allCases {
            if let path = ExternalToolManager.resolveLocalAICLIPathFast(for: cli) {
                fastMap[cli] = path
            } else if fastMap[cli] == nil || !FileManager.default.isExecutableFile(atPath: fastMap[cli] ?? "") {
                fastMap.removeValue(forKey: cli)
                missingProviders.append(cli)
            }
        }
        if installedLocalCLIPaths != fastMap {
            installedLocalCLIPaths = fastMap
        }
        guard runLoginShellFallbackAsync, !missingProviders.isEmpty else { return }

        cliProbeGeneration &+= 1
        let gen = cliProbeGeneration
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var resolved: [LocalAICLIProvider: String] = [:]
            for cli in missingProviders {
                if let p = ExternalToolManager.resolveLocalAICLIPath(for: cli) {
                    resolved[cli] = p
                }
            }
            guard !resolved.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self = self, self.cliProbeGeneration == gen else { return }
                var merged = self.installedLocalCLIPaths
                for (k, v) in resolved { merged[k] = v }
                if self.installedLocalCLIPaths != merged {
                    self.installedLocalCLIPaths = merged
                }
                if let activePath = merged[self.aiLocalCLI], self.aiLocalCLIPath != activePath {
                    self.aiLocalCLIPath = activePath
                    var prefs = ExternalToolManager.loadPreferences()
                    var cfg = prefs.effectiveAIConfig
                    if cfg.localCLI == self.aiLocalCLI && cfg.localCLIPath != activePath {
                        cfg.localCLIPath = activePath
                        prefs.aiConfig = cfg
                        ExternalToolManager.savePreferences(prefs)
                    }
                }
            }
        }
    }

    func reload() {
        isReloading = true
        defer {
            isReloading = false
        }

        let prefs = ExternalToolManager.loadPreferences()
        let tools = ExternalToolManager.loadCachedTools()

        let nextExt = delegate?.preferencesIsFinderExtensionEnabled() ?? false
        if finderExtensionEnabled != nextExt { finderExtensionEnabled = nextExt }
        refreshConflictingFinderExtensionsAsync()
        let nextAx = WindowManager.hasAccessibilityPermission
        if accessibilityEnabled != nextAx { accessibilityEnabled = nextAx }
        let nextLang = prefs.effectiveAppLanguage
        if appLanguage != nextLang { appLanguage = nextLang }
        let nextLogin = delegate?.preferencesIsLaunchAtLoginEnabled() ?? false
        if launchAtLogin != nextLogin { launchAtLogin = nextLogin }
        let nextAutoUpd = prefs.effectiveAutoCheckUpdates
        if autoCheckUpdates != nextAutoUpd { autoCheckUpdates = nextAutoUpd }
        let nextAutoCopy = prefs.effectiveAutoCopyOCRResult
        if autoCopyOCR != nextAutoCopy { autoCopyOCR = nextAutoCopy }
        let nextCaptureHotkeys = prefs.effectiveHotkeys
        if hotkeys != nextCaptureHotkeys { hotkeys = nextCaptureHotkeys }
        // 用户刚在系统设置里开了辅助功能：被占用的快捷键、或者选了微信同款 ⌃⌘A 的，重新抢一次
        WindowManager.shared.retakeHotkeysIfAccessibilityGranted()
        let nextStatuses = currentHotkeyStatuses()
        if hotkeyStatuses != nextStatuses { hotkeyStatuses = nextStatuses }
        let nextCopyOnly = prefs.effectiveOCRCopyOnly
        if ocrCopyOnly != nextCopyOnly { ocrCopyOnly = nextCopyOnly }

        let nextVis = prefs.effectiveMenuVisibility
        if menuVisibility != nextVis { menuVisibility = nextVis }
        let nextIWork = prefs.effectiveShowIWorkTemplates
        if showIWorkTemplates != nextIWork { showIWorkTemplates = nextIWork }
        let nextFavs = prefs.effectiveFavoriteFolders
        if favoriteFolders != nextFavs { favoriteFolders = nextFavs }

        if detectedTools != tools { detectedTools = tools }
        let nextPrefTerm = ExternalToolManager.resolvePreferredTerminal(from: tools, prefs: prefs)?.id ?? ""
        if preferredTerminalID != nextPrefTerm { preferredTerminalID = nextPrefTerm }

        let nextOpenWith: Set<String>
        if let explicit = prefs.enabledOpenWithToolIDs {
            // 只算本机还装着的软件，卸掉的不占 5 个名额
            let installed = Set(tools.map(\.id))
            nextOpenWith = Set(explicit.filter { installed.contains($0) }.prefix(ExternalToolManager.maxOpenWithMenuTools))
        } else {
            nextOpenWith = Set(ExternalToolManager.defaultSelectedOpenWithToolIDs(from: tools, preferences: prefs))
        }
        if selectedOpenWithIDs != nextOpenWith { selectedOpenWithIDs = nextOpenWith }
        if customApps != prefs.customApps { customApps = prefs.customApps }
        if openWithLimitWarning { openWithLimitWarning = false }

        let nextHotkeys = WindowManager.shared.hotkeysEnabled
        if windowHotkeysEnabled != nextHotkeys { windowHotkeysEnabled = nextHotkeys }
        let nextGap = prefs.effectiveWindowGap
        if windowGap != nextGap { windowGap = nextGap }

        var cfg = prefs.effectiveAIConfig
        let savedKey = AISecretStore.loadAPIKey() ?? ""
        let hasSavedKey = !savedKey.isEmpty
        if cfg.hasAPIKey != hasSavedKey {
            cfg.hasAPIKey = hasSavedKey
            var updated = prefs
            updated.aiConfig = cfg
            ExternalToolManager.savePreferences(updated)
        }

        refreshInstalledLocalCLIPaths()
        let detectedCLI = installedLocalCLIPaths[cfg.localCLI]
        if let p = detectedCLI, cfg.localCLIPath != p {
            cfg.localCLIPath = p
            var updated = ExternalToolManager.loadPreferences()
            updated.aiConfig = cfg
            ExternalToolManager.savePreferences(updated)
        }

        if aiEnabled != cfg.enabled { aiEnabled = cfg.enabled }
        if aiMode != cfg.mode { aiMode = cfg.mode }
        if aiPreset != cfg.preset { aiPreset = cfg.preset }
        if aiBaseURL != cfg.baseURL { aiBaseURL = cfg.baseURL }
        if aiModel != cfg.model { aiModel = cfg.model }
        if aiAPIKey != savedKey { aiAPIKey = savedKey }
        if aiVisionEnabled != cfg.visionEnabled { aiVisionEnabled = cfg.visionEnabled }
        if aiLocalCLI != cfg.localCLI { aiLocalCLI = cfg.localCLI }
        if aiLocalCLIPath != detectedCLI { aiLocalCLIPath = detectedCLI }
        if !aiTesting {
            if aiTestResultSuccess != nil { aiTestResultSuccess = nil }
            if !aiTestResultMessage.isEmpty { aiTestResultMessage = "" }
        }
    }

    // MARK: - General Mutations

    func setLanguage(_ chosen: AppLanguage) {
        guard !isReloading, appLanguage != chosen else { return }
        appLanguage = chosen
        var prefs = ExternalToolManager.loadPreferences()
        prefs.appLanguage = chosen
        ExternalToolManager.savePreferences(prefs)
        DispatchQueue.main.async { [weak self] in
            self?.onLanguageChange?()
            self?.delegate?.preferencesDidChangeSettings()
        }
        ToastHUD.shared.show(
            message: L("语言已切换为 \(chosen.displayTitle)", "Language set to \(chosen.displayTitle)"),
            symbol: "globe",
            tint: .systemBlue
        )
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isReloading else { return }
        let current = delegate?.preferencesIsLaunchAtLoginEnabled() ?? false
        if current != enabled {
            delegate?.preferencesToggleLaunchAtLogin()
        }
        launchAtLogin = delegate?.preferencesIsLaunchAtLoginEnabled() ?? enabled
    }

    func setAutoCheckUpdates(_ enabled: Bool) {
        guard !isReloading else { return }
        autoCheckUpdates = enabled
        var prefs = ExternalToolManager.loadPreferences()
        prefs.autoCheckUpdates = enabled
        ExternalToolManager.savePreferences(prefs)
    }

    func setAutoCopyOCR(_ enabled: Bool) {
        guard !isReloading else { return }
        autoCopyOCR = enabled
        var prefs = ExternalToolManager.loadPreferences()
        prefs.autoCopyOCRResult = enabled
        ExternalToolManager.savePreferences(prefs)
    }

    func setOCRAfterAction(_ action: OCRAfterAction) {
        guard !isReloading else { return }
        var prefs = ExternalToolManager.loadPreferences()
        switch action {
        case .showEditor:  prefs.ocrCopyOnly = false; prefs.autoCopyOCRResult = false
        case .showAndCopy: prefs.ocrCopyOnly = false; prefs.autoCopyOCRResult = true
        case .copyOnly:    prefs.ocrCopyOnly = true;  prefs.autoCopyOCRResult = true
        }
        ExternalToolManager.savePreferences(prefs)
        ocrCopyOnly = prefs.effectiveOCRCopyOnly
        autoCopyOCR = prefs.effectiveAutoCopyOCRResult
    }

    func setShowPermissionDetails(_ show: Bool) {
        showPermissionDetails = show
        onLayoutChange?()
    }

    private func currentHotkeyStatuses() -> [HotkeyAction: WindowManager.CaptureShortcutStatus] {
        var result: [HotkeyAction: WindowManager.CaptureShortcutStatus] = [:]
        for action in HotkeyAction.allCases { result[action] = WindowManager.shared.status(for: action) }
        return result
    }

    /// 录到一个新组合（nil 表示用户按了删除键，关掉这个快捷键）
    func setHotkey(_ combo: HotkeyCombo?, for action: HotkeyAction) {
        guard !isReloading else { return }
        var prefs = ExternalToolManager.loadPreferences()
        if let combo = combo {
            var others = prefs.effectiveHotkeys
            others[action] = nil
            if let problem = HotkeyRules.validate(combo, for: action, others: others) {
                ToastHUD.shared.show(
                    message: L("\(combo.displayString) 用不了", "\(combo.displayString) can't be used"),
                    subtitle: problem.message,
                    symbol: "keyboard",
                    tint: .systemOrange,
                    duration: 2.4
                )
                return
            }
            if prefs.effectiveHotkey(action) == combo { return }
        }
        prefs.setHotkey(combo, for: action)
        saveAndApplyHotkeys(prefs, changed: action)
    }

    func resetHotkey(_ action: HotkeyAction) {
        guard !isReloading else { return }
        var prefs = ExternalToolManager.loadPreferences()
        var others = prefs.effectiveHotkeys
        others[action] = nil
        if let problem = HotkeyRules.validate(action.defaultCombo, for: action, others: others) {
            // 默认键已经被另一个功能占了（比如把提字设成了 ⌥S），先提示，不硬改
            ToastHUD.shared.show(
                message: L("恢复不了默认的 \(action.defaultCombo.displayString)", "Can't restore \(action.defaultCombo.displayString)"),
                subtitle: problem.message,
                symbol: "keyboard",
                tint: .systemOrange,
                duration: 2.4
            )
            return
        }
        prefs.resetHotkey(action)
        saveAndApplyHotkeys(prefs, changed: action)
    }

    private func saveAndApplyHotkeys(_ prefs: UserPreferences, changed action: HotkeyAction) {
        ExternalToolManager.savePreferences(prefs)
        let combos = prefs.effectiveHotkeys
        hotkeys = combos
        WindowManager.shared.applyCaptureHotkeys(combos)
        hotkeyStatuses = currentHotkeyStatuses()
        onLayoutChange?()
        notifySettingsChangedAsync()

        let status = WindowManager.shared.status(for: action)
        let key = combos[action]?.displayString ?? ""
        let toastMsg: String
        switch status {
        case .disabled:
            toastMsg = L("已关闭“\(action.title)”快捷键", "\(action.title) shortcut turned off")
        case .interceptedViaAccessibility:
            toastMsg = L("“\(action.title)”已设为 \(key)，并优先于其他软件响应", "\(action.title) set to \(key), taking priority over other apps")
        case .conflictNeedsAccessibility:
            toastMsg = L("\(key) 被其他软件占用了，换一个，或开启辅助功能让闪点优先", "\(key) is used by another app. Pick another or enable Accessibility")
        case .registered:
            toastMsg = L("“\(action.title)”已设为 \(key)", "\(action.title) set to \(key)")
        }
        ToastHUD.shared.show(
            message: toastMsg,
            symbol: "keyboard",
            tint: status == .conflictNeedsAccessibility ? .systemOrange : .systemBlue
        )
    }

    func enableFinderExtension() {
        delegate?.preferencesEnableFinderExtension()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.finderExtensionEnabled = self?.delegate?.preferencesIsFinderExtensionEnabled() ?? false
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Context Menu Mutations

    func updateMenuVisibility(_ mutate: (inout MenuVisibility) -> Void) {
        guard !isReloading else { return }
        var vis = menuVisibility
        mutate(&vis)
        menuVisibility = vis
        var prefs = ExternalToolManager.loadPreferences()
        prefs.menuVisibility = vis
        ExternalToolManager.savePreferences(prefs)
        notifySettingsChangedAsync()
    }

    func setShowIWorkTemplates(_ enabled: Bool) {
        guard !isReloading else { return }
        showIWorkTemplates = enabled
        var prefs = ExternalToolManager.loadPreferences()
        prefs.showIWorkTemplates = enabled
        ExternalToolManager.savePreferences(prefs)
        notifySettingsChangedAsync()
    }

    func addFavoriteFoldersViaPanel() {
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
            favoriteFolders = list
            prefs.favoriteFolders = list
            ExternalToolManager.savePreferences(prefs)
            onLayoutChange?()
            notifySettingsChangedAsync()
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

    func removeFavoriteFolder(id: String) {
        guard !isReloading else { return }
        var list = favoriteFolders
        list.removeAll { $0.id == id }
        favoriteFolders = list
        var prefs = ExternalToolManager.loadPreferences()
        prefs.favoriteFolders = list
        ExternalToolManager.savePreferences(prefs)
        onLayoutChange?()
        notifySettingsChangedAsync()
    }

    func moveFavoriteFolder(id: String, offset: Int) {
        guard !isReloading else { return }
        var list = favoriteFolders
        guard FavoriteFolderManager.moveFolder(id: id, offset: offset, in: &list) else { return }
        favoriteFolders = list
        var prefs = ExternalToolManager.loadPreferences()
        prefs.favoriteFolders = list
        ExternalToolManager.savePreferences(prefs)
        notifySettingsChangedAsync()
    }

    func openFavoriteFolderInFinder(path: String) {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(url)
        } else {
            ToastHUD.shared.show(
                message: L("文件夹不存在", "Folder Not Found"),
                symbol: "folder.badge.questionmark",
                tint: .systemOrange
            )
        }
    }

    // MARK: - Tools & Apps Mutations

    func setPreferredTerminal(_ termID: String) {
        guard !isReloading, !termID.isEmpty else { return }
        preferredTerminalID = termID
        var prefs = ExternalToolManager.loadPreferences()
        prefs.preferredTerminalID = termID
        ExternalToolManager.savePreferences(prefs)
        delegate?.preferencesRefreshTools { [weak self] _ in
            self?.reload()
        }
    }

    func setToolInOpenWith(_ toolID: String, enabled: Bool) {
        guard !isReloading else { return }
        var next = selectedOpenWithIDs
        if enabled {
            if !next.contains(toolID) && next.count >= ExternalToolManager.maxOpenWithMenuTools {
                openWithLimitWarning = true
                ToastHUD.shared.show(
                    message: L("最多选择 \(ExternalToolManager.maxOpenWithMenuTools) 个软件", "Select up to \(ExternalToolManager.maxOpenWithMenuTools) apps"),
                    symbol: "exclamationmark.circle",
                    tint: .systemOrange
                )
                return
            }
            next.insert(toolID)
            openWithLimitWarning = false
        } else {
            next.remove(toolID)
            openWithLimitWarning = false
        }
        selectedOpenWithIDs = next
        // 按 detectedTools 的自然顺序持久化，保持菜单顺序稳定
        let ordered = detectedTools.map(\.id).filter { next.contains($0) }
        var prefs = ExternalToolManager.loadPreferences()
        prefs.enabledOpenWithToolIDs = ordered
        ExternalToolManager.savePreferences(prefs)
        notifySettingsChangedAsync()
    }

    func refreshTools() {
        delegate?.preferencesRefreshTools { [weak self] tools in
            self?.reload()
            self?.onLayoutChange?()
            ToastHUD.shared.show(
                message: L("已刷新 \(tools.count) 个开发工具", "Refreshed \(tools.count) tools"),
                symbol: "wrench.and.screwdriver.fill",
                tint: .systemOrange
            )
        }
    }

    func addCustomApp() {
        delegate?.preferencesAddCustomApp()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.reload()
            self?.onLayoutChange?()
        }
    }

    func removeCustomApp(_ id: String) {
        delegate?.preferencesRemoveCustomApp(id: id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.reload()
            self?.onLayoutChange?()
        }
    }

    // MARK: - Windows Mutations

    func setWindowHotkeys(_ enabled: Bool) {
        guard !isReloading else { return }
        windowHotkeysEnabled = enabled
        if enabled {
            _ = WindowManager.requestAccessibilityPermissionIfNeeded()
        }
        WindowManager.shared.setHotkeysEnabled(enabled)
        var prefs = ExternalToolManager.loadPreferences()
        prefs.windowHotkeysEnabled = enabled
        ExternalToolManager.savePreferences(prefs)
        notifySettingsChangedAsync()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.accessibilityEnabled = WindowManager.hasAccessibilityPermission
        }
    }

    func setWindowGap(_ gap: Double) {
        guard !isReloading else { return }
        let rounded = (gap / 2.0).rounded() * 2.0
        windowGap = rounded
        var prefs = ExternalToolManager.loadPreferences()
        prefs.windowGap = rounded
        ExternalToolManager.savePreferences(prefs)
    }

    // MARK: - AI Mutations（完全保持原有 AI 引擎调用与存储协议）

    var currentAIConfigSnapshot: AIConfig {
        var cfg = ExternalToolManager.loadPreferences().effectiveAIConfig
        cfg.enabled = aiEnabled
        cfg.mode = aiMode
        cfg.preset = aiPreset
        cfg.baseURL = aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        cfg.model = aiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        cfg.visionEnabled = aiVisionEnabled
        cfg.localCLI = aiLocalCLI
        cfg.localCLIPath = aiLocalCLIPath
        cfg.hasAPIKey = !aiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return cfg
    }

    @discardableResult
    func persistAIConfig(showToast: Bool) -> (AIConfig, String?) {
        var prefs = ExternalToolManager.loadPreferences()
        var cfg = prefs.effectiveAIConfig
        cfg.enabled = aiEnabled
        cfg.mode = aiMode

        var saveKeyOK = true
        if aiMode == .api {
            cfg.preset = aiPreset
            cfg.baseURL = aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            cfg.model = aiModel.trimmingCharacters(in: .whitespacesAndNewlines)
            cfg.visionEnabled = aiVisionEnabled

            let typedKey = aiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            saveKeyOK = AISecretStore.saveAPIKey(typedKey)
            aiAPIKey = typedKey
        } else {
            cfg.localCLI = aiLocalCLI
            let path = installedLocalCLIPaths[aiLocalCLI] ?? ExternalToolManager.resolveLocalAICLIPathFast(for: aiLocalCLI)
            cfg.localCLIPath = path
            aiLocalCLIPath = path
        }

        let effectiveKey = AISecretStore.loadAPIKey()
        cfg.hasAPIKey = (effectiveKey != nil)

        prefs.aiConfig = cfg
        ExternalToolManager.savePreferences(prefs)
        if cfg.isReady && cfg.mode == .localCLI && cfg.localCLI == .agy {
            AgyWarmSession.shared.prewarmIfConfigured()
        } else {
            AgyWarmSession.shared.shutdown()
        }
        notifySettingsChangedAsync()

        if showToast {
            if !saveKeyOK {
                ToastHUD.shared.show(
                    message: L("保存 API Key 失败", "Failed to save API Key"),
                    subtitle: L("无法写入凭据文件，请检查磁盘权限", "Could not write credentials file"),
                    symbol: "exclamationmark.triangle.fill",
                    tint: .systemOrange
                )
            } else {
                ToastHUD.shared.show(
                    message: cfg.isReady ? L("AI 配置已保存并就绪", "AI Settings Saved & Ready") : L("AI 配置已保存", "AI Settings Saved"),
                    subtitle: cfg.isReady
                        ? L("当前引擎：\(cfg.activeDisplayName)", "Active: \(cfg.activeDisplayName)")
                        : (cfg.enabled ? L("请补全必填项后生效", "Complete required fields to activate") : L("当前为关闭状态", "Currently off")),
                    symbol: "sparkles",
                    tint: cfg.isReady ? .systemGreen : .systemBlue
                )
            }
        }
        return (cfg, effectiveKey)
    }

    func setAIEnabled(_ enabled: Bool) {
        guard !isReloading else { return }
        aiEnabled = enabled
        resetAITestState()
        _ = persistAIConfig(showToast: false)
    }

    func setAIMode(_ mode: AIEngineMode) {
        guard !isReloading, aiMode != mode else { return }
        _ = persistAIConfig(showToast: false)
        aiMode = mode
        if mode == .localCLI {
            refreshInstalledLocalCLIPaths()
            aiLocalCLIPath = installedLocalCLIPaths[aiLocalCLI]
        }
        resetAITestState()
        _ = persistAIConfig(showToast: false)
        DispatchQueue.main.async { [weak self] in
            self?.onLayoutChange?()
        }
    }

    func setAIPreset(_ preset: AIProviderPreset) {
        guard !isReloading, aiPreset != preset else { return }
        aiPreset = preset
        if !preset.defaultBaseURL.isEmpty {
            aiBaseURL = preset.defaultBaseURL
        }
        aiModel = preset.defaultModel
        resetAITestState()
        _ = persistAIConfig(showToast: false)
    }

    func setAIVisionEnabled(_ enabled: Bool) {
        guard !isReloading, aiVisionEnabled != enabled else { return }
        aiVisionEnabled = enabled
        _ = persistAIConfig(showToast: false)
    }

    func setAILocalCLI(_ cli: LocalAICLIProvider) {
        guard !isReloading, aiLocalCLI != cli else { return }
        aiLocalCLI = cli
        aiLocalCLIPath = installedLocalCLIPaths[cli] ?? ExternalToolManager.resolveLocalAICLIPathFast(for: cli)
        if let p = aiLocalCLIPath {
            installedLocalCLIPaths[cli] = p
        } else {
            refreshInstalledLocalCLIPaths(runLoginShellFallbackAsync: true)
        }
        resetAITestState()
        _ = persistAIConfig(showToast: false)
    }

    func redetectLocalCLI() {
        refreshInstalledLocalCLIPaths()
        aiLocalCLIPath = installedLocalCLIPaths[aiLocalCLI]
        resetAITestState()
        _ = persistAIConfig(showToast: false)
    }

    func clearAPIKey() {
        AISecretStore.deleteAPIKey()
        aiAPIKey = ""
        resetAITestState()
        _ = persistAIConfig(showToast: false)
        ToastHUD.shared.show(message: L("已清除本地保存的 API Key", "Cleared saved API Key"), symbol: "trash", tint: .systemOrange)
    }

    func testAIConnection() {
        let (cfg, key) = persistAIConfig(showToast: false)
        aiTestGeneration &+= 1
        let gen = aiTestGeneration
        aiTesting = true
        aiTestResultSuccess = nil
        aiTestResultMessage = L("正在连接 \(cfg.activeDisplayName)…", "Connecting to \(cfg.activeDisplayName)…")

        // 25 秒兜底复位，避免底层异常未回调时按钮永久禁用
        DispatchQueue.main.asyncAfter(deadline: .now() + 25.0) { [weak self] in
            guard let self = self, self.aiTestGeneration == gen, self.aiTesting else { return }
            self.aiTesting = false
            self.aiTestResultSuccess = false
            self.aiTestResultMessage = L("连接超时，请重试", "Connection timed out")
        }

        AIClient.testConnection(config: cfg, apiKey: key) { [weak self] res in
            guard let self = self, self.aiTestGeneration == gen else { return }
            self.aiTesting = false
            self.aiTestResultSuccess = res.success
            self.aiTestResultMessage = res.message
        }
    }

    /// 快捷键下方要不要多一行状态说明（被占用、正在靠辅助功能抢先响应，或常用组合未开辅助功能时的引导）
    func hotkeyStatusNote(for action: HotkeyAction) -> (text: String, isWarning: Bool, showSettingsButton: Bool)? {
        guard let combo = hotkeys[action] else { return nil }
        switch hotkeyStatuses[action] ?? .disabled {
        case .conflictNeedsAccessibility:
            return (L("\(combo.displayString) 被其他软件占用，开启辅助功能可让闪点优先响应，或换一个组合",
                      "\(combo.displayString) is used by another app. Enable Accessibility to take priority, or pick another."), true, !accessibilityEnabled)
        case .interceptedViaAccessibility:
            // 只在第一条启用拦截的行显示一次绿点说明，避免三行重复刷屏
            let firstIntercepted = HotkeyAction.allCases.first { hotkeyStatuses[$0] == .interceptedViaAccessibility }
            guard action == firstIntercepted else { return nil }
            return (L("已通过辅助功能优先响应，不会被其他软件抢占",
                      "Prioritized via Accessibility so other apps won't steal these shortcuts"), false, false)
        case .registered:
            let mayOverlapOtherApps = combo == HotkeyAction.capture.defaultCombo || combo == HotkeyAction.ocr.defaultCombo
            guard mayOverlapOtherApps else { return nil }
            if !accessibilityEnabled {
                return (L("\(combo.displayString) 已生效，如与其他软件冲突，开启辅助功能可优先响应",
                          "\(combo.displayString) is active. Enable Accessibility to take priority if another app uses it."), false, true)
            }
            return (L("\(combo.displayString) 已退回普通注册，如被其他软件占用，请在辅助功能里重新开关闪点",
                      "\(combo.displayString) fell back to standard registration. Re-toggle SparkDot in Accessibility if another app captures it."), true, true)
        case .disabled:
            return nil
        }
    }

    /// 供窗口随页平滑调整高度的目标内容高度
    func preferredContentHeight(for tab: PreferencesTab) -> CGFloat {
        switch tab {
        case .general:
            let expanded = !permissionsAllGood || showPermissionDetails
            let hasConflictBanner = expanded && !conflictingFinderExtensions.isEmpty
            let collapseRow = permissionsAllGood && showPermissionDetails
            return 470 + (expanded ? 62 : 0) + (hasConflictBanner ? 30 : 0) + (collapseRow ? 28 : 0)
        case .capture:
            let hotkeyBanners = HotkeyAction.allCases.filter { hotkeyStatusNote(for: $0) != nil }.count
            return 350 + CGFloat(hotkeyBanners * 24)
        case .contextMenu:
            let favRows = min(max(favoriteFolders.count, 1), 5)
            return CGFloat(740 + favRows * 38)
        case .tools:
            let toolRows = min(max(detectedTools.count, 3), 8)
            let customExtra = customApps.isEmpty ? 0 : min(customApps.count * 34 + 28, 120)
            return CGFloat(310 + toolRows * 34 + customExtra)
        case .windows:
            return 548
        case .ai:
            return aiMode == .api ? 595 : 490
        }
    }
}

// MARK: - 原生 NSToolbar + SwiftUI Form(.grouped) 设置窗口控制器

final class PreferencesWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    weak var prefsDelegate: PreferencesWindowDelegate?
    private let viewModel = PreferencesViewModel()
    private let hostingController: NSHostingController<PreferencesRootView>
    private let windowWidth: CGFloat = 560

    init(delegate: PreferencesWindowDelegate) {
        self.prefsDelegate = delegate
        viewModel.delegate = delegate

        let rootView = PreferencesRootView(vm: viewModel)
        self.hostingController = NSHostingController(rootView: rootView)

        let initialHeight = viewModel.preferredContentHeight(for: .general)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: windowWidth, height: initialHeight),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = PreferencesTab.general.title
        win.isReleasedWhenClosed = false
        win.hidesOnDeactivate = false
        win.toolbarStyle = .preference
        win.contentViewController = hostingController

        super.init(window: win)
        win.delegate = self

        let toolbar = NSToolbar(identifier: NSToolbar.Identifier("sparkdot.preferences.toolbar"))
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.displayMode = .iconAndLabel
        toolbar.selectedItemIdentifier = PreferencesTab.general.toolbarIdentifier
        win.toolbar = toolbar

        viewModel.onLayoutChange = { [weak self] in
            self?.resizeWindowForCurrentTab(animated: true)
        }
        viewModel.onLanguageChange = { [weak self] in
            self?.refreshToolbarTitles()
        }
        viewModel.onTriggerWindowAction = { [weak self] action in
            self?.window?.orderOut(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                WindowManager.shared.perform(action)
            }
        }

        viewModel.reload()
        resizeWindowForCurrentTab(animated: false)
        win.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showAndFocus(tab: Int? = nil) {
        viewModel.reload()
        refreshToolbarTitles()

        if let tabIdx = tab, let target = PreferencesTab(rawValue: tabIdx) {
            selectTab(target, animated: window?.isVisible == true)
        } else {
            resizeWindowForCurrentTab(animated: false)
        }

        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private var reloadScheduled = false

    func reloadData() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.reloadScheduled = false
            self.viewModel.reload()
            self.refreshToolbarTitles()
        }
    }

    private func selectTab(_ tab: PreferencesTab, animated: Bool) {
        viewModel.selectedTab = tab
        window?.toolbar?.selectedItemIdentifier = tab.toolbarIdentifier
        window?.title = tab.title
        resizeWindowForCurrentTab(animated: animated)
    }

    private func refreshToolbarTitles() {
        guard let toolbar = window?.toolbar else { return }
        for item in toolbar.items {
            if let tab = PreferencesTab.from(identifier: item.itemIdentifier) {
                item.label = tab.title
                item.paletteLabel = tab.title
            }
        }
        window?.title = viewModel.selectedTab.title
    }

    private func resizeWindowForCurrentTab(animated: Bool) {
        guard let win = window else { return }
        let targetContentHeight = viewModel.preferredContentHeight(for: viewModel.selectedTab)
        let targetContentRect = NSRect(x: 0, y: 0, width: windowWidth, height: targetContentHeight)
        var targetFrameSize = win.frameRect(forContentRect: targetContentRect).size
        // 小屏笔记本上放不下就别超出屏幕，多出来的内容在页面里滚动
        let visible = (win.screen ?? NSScreen.main)?.visibleFrame
        if let visible = visible {
            targetFrameSize.height = min(targetFrameSize.height, visible.height - 12)
        }

        var frame = win.frame
        let deltaH = targetFrameSize.height - frame.size.height
        frame.origin.y -= deltaH
        frame.size = targetFrameSize
        if let visible = visible {
            if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
            if frame.minY < visible.minY { frame.origin.y = visible.minY }
        }

        win.minSize = NSSize(width: windowWidth, height: min(targetFrameSize.height, 420))
        win.maxSize = NSSize(width: windowWidth, height: max(targetFrameSize.height, 700))
        win.setFrame(frame, display: true, animate: animated)
    }

    // MARK: - NSToolbarDelegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        PreferencesTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        PreferencesTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        PreferencesTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let tab = PreferencesTab.from(identifier: itemIdentifier) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.title
        item.paletteLabel = tab.title
        item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
        item.target = self
        item.action = #selector(toolbarTabClicked(_:))
        return item
    }

    @objc private func toolbarTabClicked(_ sender: NSToolbarItem) {
        guard let tab = PreferencesTab.from(identifier: sender.itemIdentifier) else { return }
        selectTab(tab, animated: true)
    }
}

// MARK: - SwiftUI 分组设置页视图（双灰排版 + 状态圆点 + Switch 开关）

private struct PreferencesRootView: View {
    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Group {
            switch vm.selectedTab {
            case .general:
                GeneralSettingsTab(vm: vm)
            case .capture:
                CaptureSettingsTab(vm: vm)
            case .contextMenu:
                ContextMenuSettingsTab(vm: vm)
            case .tools:
                ToolsSettingsTab(vm: vm)
            case .windows:
                WindowsSettingsTab(vm: vm)
            case .ai:
                AISettingsTab(vm: vm)
            }
        }
        .id("\(vm.selectedTab.rawValue)-\(vm.appLanguage.rawValue)")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StatusDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
    }
}

// MARK: Tab 1 · 通用

private struct GeneralSettingsTab: View {
    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Form {
            Section(L("权限与扩展", "Permissions & Extension")) {
                if vm.permissionsAllGood && !vm.showPermissionDetails {
                    // 都开好了就收成一行，有问题才展开，页面不用一直摆着三行绿灯
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("权限都已开启", "All Permissions Granted"))
                                .foregroundStyle(.primary)
                            Text(vm.conflictingFinderExtensions.isEmpty
                                 ? L("访达右键扩展、辅助功能", "Finder extension and Accessibility")
                                 : L("另有其他访达扩展在运行，右键里看不到闪点时点“详情”", "Other Finder extensions are active. Open Details if SparkDot is missing."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("详情", "Details")) {
                            vm.setShowPermissionDetails(true)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        StatusDot(color: vm.finderExtensionEnabled ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("访达右键扩展", "Finder Context Menu Extension"))
                                .foregroundStyle(.primary)
                            Text(vm.finderExtensionEnabled
                                 ? L("已启用，在访达右键菜单中可用", "Enabled in Finder right-click menu")
                                 : L("未启用，点击右侧按钮开启", "Disabled; click to enable"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !vm.finderExtensionEnabled {
                            Button(L("启用", "Enable")) {
                                vm.enableFinderExtension()
                            }
                        }
                        Button(L("打开系统设置", "Open Settings")) {
                            vm.delegate?.preferencesOpenExtensionsSettings()
                        }
                    }

                    if !vm.conflictingFinderExtensions.isEmpty {
                        let names = vm.conflictingFinderExtensions.prefix(3).joined(separator: L("、", ", "))
                        HStack(spacing: 8) {
                            StatusDot(color: .orange)
                            Text(L("检测到其他已启用的访达扩展（\(names)），若右键未显示闪点可前往关闭冲突项",
                                   "Other Finder extensions enabled (\(names)). Disable conflicting ones if SparkDot does not appear."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(L("去检查", "Review")) {
                                vm.delegate?.preferencesOpenExtensionsSettings()
                            }
                            .controlSize(.small)
                        }
                    }

                    HStack(spacing: 8) {
                        StatusDot(color: vm.accessibilityEnabled ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("辅助功能（窗口整理）", "Accessibility (Window Arranging)"))
                                .foregroundStyle(.primary)
                            Text(vm.accessibilityEnabled
                                 ? L("已授权", "Granted")
                                 : L("未授权，使用窗口分屏前需要开启", "Not granted; required for window arranging"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("打开系统设置", "Open Settings")) {
                            vm.openAccessibilitySettings()
                        }
                    }
                    if vm.permissionsAllGood {
                        HStack {
                            Spacer()
                            Button(L("收起", "Collapse")) {
                                vm.setShowPermissionDetails(false)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Section(L("基本偏好", "Preferences")) {
                Picker(L("界面语言", "Language"), selection: Binding(
                    get: { vm.appLanguage },
                    set: { val in DispatchQueue.main.async { vm.setLanguage(val) } }
                )) {
                    ForEach(AppLanguage.allCases, id: \.self) { lang in
                        Text(lang.displayTitle).tag(lang)
                    }
                }

                Toggle(L("开机自动启动", "Launch at Login"), isOn: Binding(
                    get: { vm.launchAtLogin },
                    set: { vm.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)

            }

            Section(L("模板与更新", "Templates & Updates")) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("自定义新建文件模板", "Custom New-File Templates"))
                            .foregroundStyle(.primary)
                        Text(L("放入任意文件即可在右键「新建文件」中显示", "Drop any file here to show under New File"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("打开文件夹", "Open Folder")) {
                        vm.delegate?.preferencesOpenTemplatesFolder()
                    }
                }

                HStack {
                    Toggle(isOn: Binding(
                        get: { vm.autoCheckUpdates },
                        set: { vm.setAutoCheckUpdates($0) }
                    )) {
                        Text(L("每天自动检查新版本", "Check for Updates Daily"))
                            .foregroundStyle(.primary)
                    }
                    .toggleStyle(.switch)
                    Spacer()
                    Button(L("立即检查", "Check Now")) {
                        vm.delegate?.preferencesCheckUpdates()
                    }
                }

                HStack {
                    Text(L("版本 \(Self.appVersion)", "Version \(Self.appVersion)"))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("关于\(L10n.brandName)", "About \(L10n.brandName)")) {
                        vm.delegate?.preferencesShowAbout()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Tab · 截图

private struct CaptureSettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Form {
            Section {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    HotkeySettingRow(vm: vm, action: action)
                }
            } header: {
                Text(L("快捷键", "Shortcuts"))
            } footer: {
                Text(L("点一下按键框，直接按想要的组合就录上了。按 Esc 取消，按删除键关闭这个快捷键。",
                       "Click a box and press the new combination. Esc cancels, Delete turns the shortcut off."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker(L("识别完文字后", "After Recognizing Text"), selection: Binding(
                    get: { vm.ocrAfterAction },
                    set: { val in DispatchQueue.main.async { vm.setOCRAfterAction(val) } }
                )) {
                    ForEach(OCRAfterAction.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
            } header: {
                Text(L("识别图片文字", "Text Recognition"))
            } footer: {
                Text(vm.ocrAfterAction.footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Tab 2 · 右键菜单

private struct ContextMenuSettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Form {
            Section(L("访达右键显示项目", "Finder Right-Click Items")) {
                menuToggle(
                    title: L("复制路径", "Copy Path"),
                    subtitle: L("复制选中文件路径，或在空白处复制当前目录路径", "Copy selected file paths or current folder path"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showCopyPath },
                        set: { val in vm.updateMenuVisibility { $0.showCopyPath = val } }
                    )
                )

                menuToggle(
                    title: L("剪切 / 移动粘贴", "Cut & Move Here"),
                    subtitle: L("在选中文件「更多」中剪切，目标目录空白处顶部直接出现「移动粘贴到此处」", "Cut via selected-file More menu, then Move Here appears at top of target folder"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showCutAndMove },
                        set: { val in vm.updateMenuVisibility { $0.showCutAndMove = val } }
                    )
                )

                menuToggle(
                    title: L("新建文件", "New File"),
                    subtitle: L("新建 Word/Excel/PPT、自定义文件名、粘贴剪贴板存文件与模板", "Word/Excel/PPT, custom file, save clipboard & templates"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showNewFile },
                        set: { val in vm.updateMenuVisibility { $0.showNewFile = val } }
                    )
                )

                menuToggle(
                    title: L("识别图片文字", "Extract Text from Image"),
                    subtitle: L("右键图片时显示，在本机识别，不上传", "Shown for images; recognized on this Mac, never uploaded"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showOCR },
                        set: { val in vm.updateMenuVisibility { $0.showOCR = val } }
                    )
                )

                menuToggle(
                    title: L("更多复制", "More Copy"),
                    subtitle: L("打包代码发给 AI、复制目录结构树、复制 @路径", "Pack code for AI, copy directory tree, or copy @path"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showMoreCopy },
                        set: { val in vm.updateMenuVisibility { $0.showMoreCopy = val } }
                    )
                )

                menuToggle(
                    title: L("在此处打开", "Open Here With"),
                    subtitle: L("用选中的终端、AI 命令行或编辑器打开目录", "Open folder in selected terminals, AI CLIs, or editors"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showOpenWith },
                        set: { val in vm.updateMenuVisibility { $0.showOpenWith = val } }
                    )
                )

                menuToggle(
                    title: L("常用文件夹", "Favorite Folders"),
                    subtitle: L("右键一键直达常用目录、收藏当前目录，或将选中文件移动/复制到常用目录", "Open favorites, star folders, or move/copy files to favorite folders"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showFavoriteFolders },
                        set: { val in vm.updateMenuVisibility { $0.showFavoriteFolders = val } }
                    )
                )

                menuToggle(
                    title: L("打包干净 ZIP", "Compress Clean ZIP"),
                    subtitle: L("在选中文件「更多」中打包，自动剔除 .DS_Store 与 __MACOSX", "Available in selected-file More menu; strips .DS_Store & __MACOSX"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showCleanZip },
                        set: { val in vm.updateMenuVisibility { $0.showCleanZip = val } }
                    )
                )

                menuToggle(
                    title: L("查看大小与详情", "Size & Details"),
                    subtitle: L("在「更多」中查看文件大小、图片尺寸、校验值及空间占用排行", "Available in More menu: size, image dimensions, checksums & usage"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showFileInspector },
                        set: { val in vm.updateMenuVisibility { $0.showFileInspector = val } }
                    )
                )

                menuToggle(
                    title: L("显示隐藏文件", "Show Hidden Files"),
                    subtitle: L("切换 .env、.git 等隐藏文件的显示状态", "Toggle visibility of .env, .git and dotfiles in Finder"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showToggleHiddenFiles },
                        set: { val in vm.updateMenuVisibility { $0.showToggleHiddenFiles = val } }
                    )
                )

                menuToggle(
                    title: L("整理窗口", "Arrange Windows"),
                    subtitle: L("在空白处右键「更多」中整理窗口", "Arrange windows from the empty-space More submenu"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showWindowArrange },
                        set: { val in vm.updateMenuVisibility { $0.showWindowArrange = val } }
                    )
                )

                menuToggle(
                    title: L("AI 助手", "AI Assistant"),
                    subtitle: L("AI 总结、翻译、AI 解释与批量智能重命名（需先开启 AI）", "AI Summary, Translate, Explain & Smart Rename (requires AI)"),
                    isOn: Binding(
                        get: { vm.menuVisibility.showAIAssistant },
                        set: { val in vm.updateMenuVisibility { $0.showAIAssistant = val } }
                    )
                )
            }

            Section(L("新建文件模板", "New File Templates")) {
                menuToggle(
                    title: L("显示 Pages / Numbers / Keynote", "Show Pages / Numbers / Keynote"),
                    subtitle: L("默认只显示 Word、Excel、PPT；开启后自动显示本机已安装的苹果三件套", "Only Word, Excel, PPT are shown by default; hides uninstalled iWork apps"),
                    isOn: Binding(
                        get: { vm.showIWorkTemplates },
                        set: { vm.setShowIWorkTemplates($0) }
                    )
                )
            }

            Section(L("常用文件夹（最多 \(FavoriteFolderManager.maxCount) 个）", "Favorite Folders (Up to \(FavoriteFolderManager.maxCount))")) {
                if vm.favoriteFolders.isEmpty {
                    HStack {
                        Text(L("还没有常用文件夹，可在下方添加，或在访达右键目录选择「加入常用」", "No favorite folders yet. Add below or right-click any folder in Finder."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                } else {
                    ForEach(Array(vm.favoriteFolders.enumerated()), id: \.element.id) { idx, entry in
                        let exists = FavoriteFolderManager.directoryExists(atPath: entry.path)
                        HStack(spacing: 8) {
                            Image(systemName: exists ? "folder.fill" : "folder.badge.questionmark")
                                .foregroundStyle(exists ? Color.orange : Color.secondary)
                                .frame(width: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(FavoriteFolderManager.displayTitle(for: entry, in: vm.favoriteFolders))
                                    .foregroundStyle(exists ? .primary : .secondary)
                                    .lineLimit(1)
                                Text(exists ? entry.abbreviatedPath : L("路径不存在：\(entry.abbreviatedPath)", "Missing: \(entry.abbreviatedPath)"))
                                    .font(.caption2)
                                    .foregroundStyle(exists ? Color.secondary : Color.orange)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button {
                                vm.openFavoriteFolderInFinder(path: entry.path)
                            } label: {
                                Image(systemName: "arrow.up.right.square")
                            }
                            .buttonStyle(.borderless)
                            .help(L("在访达中打开", "Open in Finder"))
                            .disabled(!exists)

                            Button {
                                vm.moveFavoriteFolder(id: entry.id, offset: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.borderless)
                            .disabled(idx == 0)

                            Button {
                                vm.moveFavoriteFolder(id: entry.id, offset: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.borderless)
                            .disabled(idx == vm.favoriteFolders.count - 1)

                            Button {
                                vm.removeFavoriteFolder(id: entry.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help(L("移除", "Remove"))
                        }
                    }
                }

                HStack {
                    Text(L("同时会出现在访达右键与顶部菜单栏「常用文件夹」中", "Appears in both Finder right-click menu and the menu bar"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("添加文件夹…", "Add Folder…")) {
                        vm.addFavoriteFoldersViaPanel()
                    }
                    .disabled(vm.favoriteFolders.count >= FavoriteFolderManager.maxCount)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func menuToggle(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
    }
}

// MARK: Tab 3 · 终端与应用

private struct ToolsSettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel

    private var terminals: [ExternalTool] {
        vm.detectedTools.filter { $0.category == .terminal }
    }

    var body: some View {
        Form {
            Section(L("默认终端", "Default Terminal")) {
                if terminals.isEmpty {
                    Text(L("未检测到终端应用", "No terminal apps detected"))
                        .foregroundStyle(.secondary)
                } else {
                    Picker(L("用于启动 AI 命令行", "Used for AI CLIs"), selection: Binding(
                        get: { vm.preferredTerminalID },
                        set: { val in DispatchQueue.main.async { vm.setPreferredTerminal(val) } }
                    )) {
                        ForEach(terminals, id: \.id) { term in
                            Text(term.name).tag(term.id)
                        }
                    }
                }

                HStack {
                    Text(L("重新扫描本机已安装的终端、命令行与编辑器", "Rescan installed terminals, CLIs, and editors"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("刷新列表", "Refresh")) {
                        vm.refreshTools()
                    }
                }
            }

            Section {
                ForEach(vm.detectedTools, id: \.id) { tool in
                    let isSelected = vm.selectedOpenWithIDs.contains(tool.id)
                    Toggle(isOn: Binding(
                        get: { isSelected },
                        set: { vm.setToolInOpenWith(tool.id, enabled: $0) }
                    )) {
                        HStack(spacing: 8) {
                            toolIcon(for: tool)
                                .frame(width: 18, height: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tool.name)
                                    .foregroundStyle(.primary)
                                Text(categoryLabel(tool.category))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.switch)
                }
            } header: {
                HStack {
                    Text(L("右键「在此处打开」显示软件", "Shown in Right-Click “Open Here With”"))
                    Spacer()
                    Text(L("已选 \(vm.selectedOpenWithIDs.count) / \(ExternalToolManager.maxOpenWithMenuTools)",
                           "\(vm.selectedOpenWithIDs.count) / \(ExternalToolManager.maxOpenWithMenuTools) selected"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text(vm.openWithLimitWarning
                     ? L("最多选择 \(ExternalToolManager.maxOpenWithMenuTools) 个软件，请先关闭一个再勾选。",
                         "Up to \(ExternalToolManager.maxOpenWithMenuTools) apps can be selected. Turn one off first.")
                     : vm.selectedOpenWithIDs.isEmpty
                     ? L("一个都没选，右键里就不显示「在此处打开」。打开上面任意一个就会回来。",
                         "Nothing selected, so “Open Here With” is hidden. Turn any app on to bring it back.")
                     : L("默认只勾选一个终端和一个编辑器，保持右键菜单简洁。",
                         "One terminal and one editor are selected by default to keep the menu clean."))
                    .foregroundStyle(.secondary)
            }

            Section(L("自定义应用", "Custom Apps")) {
                if vm.customApps.isEmpty {
                    HStack {
                        Text(L("可添加本机任意 .app 到「在此处打开」", "Add any local .app to Open Here With"))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(L("添加应用…", "Add App…")) {
                            vm.addCustomApp()
                        }
                    }
                } else {
                    ForEach(vm.customApps, id: \.id) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.name)
                                    .foregroundStyle(.primary)
                                Text(entry.category == .terminal ? L("终端", "Terminal") : L("编辑器 / 应用", "Editor / App"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(L("移除", "Remove")) {
                                vm.removeCustomApp(entry.id)
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        Button(L("添加应用…", "Add App…")) {
                            vm.addCustomApp()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func toolIcon(for tool: ExternalTool) -> some View {
        let iconURL = ExternalToolManager.cachedIconURL(for: tool.id)
        if let nsImg = NSImage(contentsOf: iconURL) {
            Image(nsImage: nsImg)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: tool.sfSymbol)
                .foregroundStyle(.secondary)
        }
    }

    private func categoryLabel(_ category: ExternalToolCategory) -> String {
        switch category {
        case .terminal: return L("终端", "Terminal")
        case .aiCLI: return L("AI 命令行", "AI CLI")
        case .editor: return L("编辑器 / 应用", "Editor / App")
        }
    }
}

// MARK: Tab 4 · 窗口整理

/// 一行快捷键设置：名称 + 按键框 + 恢复默认，下面按需显示“被占用”之类的状态
private struct HotkeySettingRow: View {
    @ObservedObject var vm: PreferencesViewModel
    let action: HotkeyAction

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(action.title)
                    .foregroundStyle(.primary)
                Spacer()
                HotkeyRecorderField(combo: vm.hotkeys[action]) { combo in
                    DispatchQueue.main.async { vm.setHotkey(combo, for: action) }
                }
                .frame(width: 132, height: 24)
                Button(L("恢复默认", "Reset")) {
                    vm.resetHotkey(action)
                }
                .controlSize(.small)
                .disabled(vm.hotkeys[action] == action.defaultCombo)
                .help(L("恢复成 \(action.defaultCombo.displayString)", "Reset to \(action.defaultCombo.displayString)"))
            }
            if let note = vm.hotkeyStatusNote(for: action) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(note.isWarning ? Color.orange : Color.green)
                        .frame(width: 7, height: 7)
                    Text(note.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if note.showSettingsButton {
                        Button(L("打开系统设置", "Open System Settings")) {
                            vm.openAccessibilitySettings()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }
}

private struct WindowsSettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Form {
            Section(L("窗口整理", "Window Arranging")) {
                Toggle(L("启用全局窗口快捷键 (⌃⌥…)", "Enable Global Window Hotkeys (⌃⌥…)"), isOn: Binding(
                    get: { vm.windowHotkeysEnabled },
                    set: { vm.setWindowHotkeys($0) }
                ))
                .toggleStyle(.switch)

                HStack(spacing: 12) {
                    Text(L("窗口间距", "Window Gap"))
                        .foregroundStyle(.primary)
                    Slider(value: Binding(
                        get: { vm.windowGap },
                        set: { vm.setWindowGap($0) }
                    ), in: 0...16, step: 2)
                    Text("\(Int(vm.windowGap)) px")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            }

            Section(L("快捷操作", "Quick Actions")) {
                HStack(spacing: 10) {
                    Button(L("双应用左右分屏", "Left / Right Split")) {
                        vm.onTriggerWindowAction?(.arrangeTwoLeftRight)
                    }
                    Button(L("双应用上下分屏", "Top / Bottom Split")) {
                        vm.onTriggerWindowAction?(.arrangeTwoTopBottom)
                    }
                    Spacer()
                }
                HStack(spacing: 10) {
                    Button(L("智能整理窗口", "Smart Arrange")) {
                        vm.onTriggerWindowAction?(.arrangeAutoTile)
                    }
                    Button(L("撤销上次整理", "Undo Last Arrange")) {
                        vm.onTriggerWindowAction?(.undoLastArrange)
                    }
                    Spacer()
                }
            }

            Section(L("快捷键速查", "Shortcut Reference")) {
                shortcutRow(L("单窗四向", "Halves"), "⌃⌥←  ⌃⌥→  ⌃⌥↑  ⌃⌥↓")
                shortcutRow(L("铺满 / 居中 / 跨屏", "Fill / Center / Next"), "⌃⌥↩︎  ⌃⌥C  ⌃⌥N")
                shortcutRow(L("三分 / 四分屏", "Thirds / Quarters"), "⌃⌥[  ⌃⌥]  ⌃⌥1~4")
                shortcutRow(L("双应用分屏 / 智能整理 / 撤销", "Multi / Tile / Undo"), "⌃⌥H  ⌃⌥V  ⌃⌥A  ⌃⌥Z")
                shortcutRow(L("原位翻译 / 识别图片文字 / 打开设置", "Translate / Extract / Settings"),
                            "\(vm.hotkeys[.translate]?.displayString ?? "—")  \(vm.hotkeys[.ocr]?.displayString ?? "—")  ⌃⌥,")
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutRow(_ label: String, _ keys: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.primary)
            Spacer()
            Text(keys)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: Tab 5 · AI

private struct AISettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel

    private var statusDotColor: Color {
        if vm.aiTesting { return .secondary }
        if let ok = vm.aiTestResultSuccess {
            return ok ? .green : .orange
        }
        let cfg = vm.currentAIConfigSnapshot
        if cfg.isReady { return .green }
        if !cfg.enabled { return .secondary }
        return .orange
    }

    private var statusMessage: String {
        if !vm.aiTestResultMessage.isEmpty {
            return vm.aiTestResultMessage
        }
        let cfg = vm.currentAIConfigSnapshot
        if cfg.isReady {
            return L("已就绪（\(cfg.activeDisplayName)）", "Ready (\(cfg.activeDisplayName))")
        }
        if !cfg.enabled {
            return L("未开启（零网络请求）", "Off (no network requests)")
        }
        if cfg.mode == .localCLI {
            return L("未检测到所选本机命令行工具", "Selected local CLI not found")
        }
        return L("请补全接口地址、模型与 API Key", "Complete Base URL, model, and API Key")
    }

    var body: some View {
        Form {
            Section(L("AI 增强", "AI Enhancement")) {
                Toggle(isOn: Binding(
                    get: { vm.aiEnabled },
                    set: { vm.setAIEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("开启 AI 功能", "Enable AI Features"))
                            .foregroundStyle(.primary)
                        Text(L("用于截图解释、文档总结、多轮追问与批量智能重命名", "For screenshot explain, document summary, chat, and smart rename"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Picker(L("接入方式", "Mode"), selection: Binding(
                    get: { vm.aiMode },
                    set: { val in DispatchQueue.main.async { vm.setAIMode(val) } }
                )) {
                    Text(L("自己填 API Key", "Your Own API Key")).tag(AIEngineMode.api)
                    Text(L("本机命令行（免 Key）", "Local CLI (No Key)")).tag(AIEngineMode.localCLI)
                }
                .pickerStyle(.segmented)
            }

            if vm.aiMode == .api {
                Section(L("API 设置", "API Settings")) {
                    Picker(L("服务商", "Provider"), selection: Binding(
                        get: { vm.aiPreset },
                        set: { val in DispatchQueue.main.async { vm.setAIPreset(val) } }
                    )) {
                        ForEach(AIProviderPreset.allCases, id: \.self) { preset in
                            Text(preset.displayTitle).tag(preset)
                        }
                    }

                    TextField(L("接口地址", "Base URL"), text: $vm.aiBaseURL, prompt: Text("https://api.deepseek.com"))
                        .font(.system(.body, design: .monospaced))

                    HStack(spacing: 6) {
                        TextField(L("模型名称", "Model"), text: $vm.aiModel, prompt: Text(vm.aiPreset.modelPlaceholder))
                            .font(.system(.body, design: .monospaced))
                        if !vm.aiPreset.recommendedModels.isEmpty {
                            Menu(L("常用", "Presets")) {
                                ForEach(vm.aiPreset.recommendedModels, id: \.self) { item in
                                    Button(item) {
                                        vm.aiModel = item
                                    }
                                }
                            }
                            .frame(width: 68)
                        }
                    }

                    HStack(spacing: 6) {
                        if vm.aiKeyRevealed {
                            TextField("API Key", text: $vm.aiAPIKey, prompt: Text(keyPlaceholder))
                                .font(.system(.body, design: .monospaced))
                        } else {
                            SecureField("API Key", text: $vm.aiAPIKey, prompt: Text(keyPlaceholder))
                                .font(.system(.body, design: .monospaced))
                        }
                        Button(vm.aiKeyRevealed ? L("隐藏", "Hide") : L("显示", "Show")) {
                            vm.aiKeyRevealed.toggle()
                        }
                        Button(L("清除", "Clear")) {
                            vm.clearAPIKey()
                        }
                        .disabled(vm.aiAPIKey.isEmpty)
                    }

                    Toggle(isOn: Binding(
                        get: { vm.aiVisionEnabled },
                        set: { vm.setAIVisionEnabled($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("允许识图", "Enable Vision Input"))
                                .foregroundStyle(.primary)
                            Text(L("截图解释与图片总结时直接发送图片给支持视觉的模型", "Send images directly to vision-capable models"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                }
            } else {
                Section(L("本机命令行", "Local CLI")) {
                    Picker(L("选择工具", "CLI Tool"), selection: Binding(
                        get: { vm.aiLocalCLI },
                        set: { val in DispatchQueue.main.async { vm.setAILocalCLI(val) } }
                    )) {
                        ForEach(LocalAICLIProvider.allCases, id: \.self) { cli in
                            let installed = vm.installedLocalCLIPaths[cli] != nil
                            Text(installed ? "\(cli.displayTitle) (\(L("已安装", "Installed")))" : "\(cli.displayTitle) (\(L("未找到", "Not found")))")
                                .tag(cli)
                        }
                    }

                    HStack(spacing: 8) {
                        StatusDot(color: vm.aiLocalCLIPath != nil ? .green : .orange)
                        Text(vm.aiLocalCLIPath ?? L("未检测到 \(vm.aiLocalCLI.binaryName)，请先安装并在终端登录", "\(vm.aiLocalCLI.binaryName) not found in PATH"))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(L("重新探测", "Detect")) {
                            vm.redetectLocalCLI()
                        }
                    }

                    Text(L("复用你本机已登录的官方命令行工具，无需填写 API Key。第一次慢，之后两秒左右出字。",
                           "Uses your signed-in local CLI without an API key. First response takes a moment; follow-ups stream in about 2 seconds."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                HStack(spacing: 10) {
                    StatusDot(color: statusDotColor)
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button(L("测试连接", "Test")) {
                        vm.testAIConnection()
                    }
                    .disabled(vm.aiTesting)

                    Button(L("保存", "Save")) {
                        _ = vm.persistAIConfig(showToast: true)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } footer: {
                Text(L("密钥只存在你这台电脑上；.env、.key、.pem 等敏感文件会自动拦住，不会上传。",
                       "Your API key stays on this Mac. Sensitive files like .env, .key, and .pem are blocked automatically."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var keyPlaceholder: String {
        vm.aiPreset.requiresAPIKey
            ? L("粘贴你的 API Key，密钥只存在你这台电脑上", "Paste your API Key (stored only on this Mac)")
            : L("本地 Ollama 无需填写", "Not required for local Ollama")
    }
}

/// 极简原生毛玻璃「请作者喝杯咖啡」赞赏浮窗（零打扰，仅在「关于闪点」中主动点击时打开）
final class SponsorWindowController: NSWindowController {
    static let shared = SponsorWindowController()

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 356, height: 472),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.minSize = NSSize(width: 356, height: 472)
        win.maxSize = NSSize(width: 356, height: 472)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.hidesOnDeactivate = false
        win.level = .floating
        win.standardWindowButton(.miniaturizeButton)?.isHidden = true
        win.standardWindowButton(.zoomButton)?.isHidden = true

        super.init(window: win)
        buildUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        buildUI()
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildUI() {
        guard let win = window else { return }

        let root = NSVisualEffectView(frame: win.contentRect(forFrameRect: win.frame))
        root.material = .hudWindow
        root.blendingMode = .behindWindow
        root.state = .active
        win.contentView = root

        let titleLbl = NSTextField(labelWithString: L("请作者喝杯咖啡 ☕", "Buy the Author a Coffee ☕"))
        titleLbl.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        titleLbl.alignment = .center
        titleLbl.translatesAutoresizingMaskIntoConstraints = false

        let subLbl = NSTextField(wrappingLabelWithString: L(
            "\(L10n.brandFullName) 永久免费。如果它每天都在帮你省时间，欢迎微信扫码请作者喝杯咖啡，或在 GitHub 点个 Star 支持！",
            "\(L10n.brandEnglishName) is free to use. If it saves you time every day, feel free to scan via WeChat or star the repo on GitHub!"
        ))
        subLbl.font = NSFont.systemFont(ofSize: 12)
        subLbl.textColor = .secondaryLabelColor
        subLbl.alignment = .center
        subLbl.preferredMaxLayoutWidth = 304
        subLbl.translatesAutoresizingMaskIntoConstraints = false

        let qrCard = NSView()
        qrCard.wantsLayer = true
        qrCard.layer?.cornerRadius = 14
        qrCard.layer?.backgroundColor = NSColor.white.cgColor
        qrCard.layer?.borderWidth = 0.8
        qrCard.layer?.borderColor = NSColor.separatorColor.cgColor
        qrCard.layer?.masksToBounds = true
        qrCard.translatesAutoresizingMaskIntoConstraints = false

        let qrImageView = NSImageView()
        qrImageView.imageScaling = .scaleProportionallyUpOrDown
        qrImageView.translatesAutoresizingMaskIntoConstraints = false
        if let resURL = Bundle.main.url(forResource: "SponsorQR", withExtension: "jpg"),
           let img = NSImage(contentsOf: resURL) {
            qrImageView.image = img
        }
        qrCard.addSubview(qrImageView)

        let authorLbl = NSTextField(labelWithString: L(
            "作者：\(AppConfig.authorNameZh)  ·  抖音搜索「\(AppConfig.douyinName)」",
            "Author: \(AppConfig.authorNameEn)  ·  Douyin: \(AppConfig.douyinName)"
        ))
        authorLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        authorLbl.textColor = .labelColor
        authorLbl.alignment = .center
        authorLbl.lineBreakMode = .byTruncatingTail
        authorLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        authorLbl.translatesAutoresizingMaskIntoConstraints = false

        let copyDouyinBtn = NSButton(title: L("复制抖音名", "Copy Douyin"), target: self, action: #selector(copyDouyinAction))
        copyDouyinBtn.bezelStyle = .rounded
        copyDouyinBtn.controlSize = .regular

        let githubBtn = NSButton(title: L("GitHub 点 Star ⭐", "Star on GitHub ⭐"), target: self, action: #selector(openGitHubAction))
        githubBtn.bezelStyle = .rounded
        githubBtn.controlSize = .regular

        let btnRow = NSStackView(views: [copyDouyinBtn, githubBtn])
        btnRow.orientation = .horizontal
        btnRow.spacing = 10
        btnRow.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(titleLbl)
        root.addSubview(subLbl)
        root.addSubview(qrCard)
        root.addSubview(authorLbl)
        root.addSubview(btnRow)

        NSLayoutConstraint.activate([
            titleLbl.topAnchor.constraint(equalTo: root.topAnchor, constant: 26),
            titleLbl.centerXAnchor.constraint(equalTo: root.centerXAnchor),

            subLbl.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 8),
            subLbl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 26),
            subLbl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -26),

            qrCard.topAnchor.constraint(equalTo: subLbl.bottomAnchor, constant: 14),
            qrCard.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            qrCard.widthAnchor.constraint(equalToConstant: 252),
            qrCard.heightAnchor.constraint(equalToConstant: 252),

            qrImageView.topAnchor.constraint(equalTo: qrCard.topAnchor),
            qrImageView.leadingAnchor.constraint(equalTo: qrCard.leadingAnchor),
            qrImageView.trailingAnchor.constraint(equalTo: qrCard.trailingAnchor),
            qrImageView.bottomAnchor.constraint(equalTo: qrCard.bottomAnchor),

            authorLbl.topAnchor.constraint(equalTo: qrCard.bottomAnchor, constant: 14),
            authorLbl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            authorLbl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            btnRow.topAnchor.constraint(equalTo: authorLbl.bottomAnchor, constant: 14),
            btnRow.centerXAnchor.constraint(equalTo: root.centerXAnchor)
        ])
    }

    @objc private func copyDouyinAction() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(AppConfig.douyinName, forType: .string)
        ToastHUD.shared.show(
            message: L("已复制抖音名「\(AppConfig.douyinName)」", "Copied Douyin: \(AppConfig.douyinName)"),
            subtitle: L("去抖音搜索关注，获取最新更新动态", "Search on Douyin to follow updates"),
            symbol: "checkmark.circle.fill",
            tint: .systemGreen
        )
    }

    @objc private func openGitHubAction() {
        if let url = URL(string: AppConfig.githubRepoURL) {
            NSWorkspace.shared.open(url)
        }
    }
}
