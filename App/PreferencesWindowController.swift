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
    func preferencesDidChangeSettings()
}

enum PreferencesTab: Int, CaseIterable {
    case general = 0
    /// 新加的标签，编号接在最后，老代码里 openPreferences(tab: 1/4) 不受影响
    case capture = 5
    case contextMenu = 1
    case tools = 2
    case windows = 3
    case menuBar = 7
    case ai = 4
    case clipboard = 6
    case about = 8

    var iconColor: Color {
        switch self {
        case .about: return .blue
        case .general: return Color(red: 0.43, green: 0.49, blue: 0.57)
        case .menuBar: return .blue
        case .windows: return Color(red: 0.31, green: 0.34, blue: 0.86)
        case .capture: return Color(red: 0.87, green: 0.26, blue: 0.32)
        case .clipboard: return Color(red: 0.88, green: 0.49, blue: 0.06)
        case .contextMenu: return Color(red: 0.02, green: 0.57, blue: 0.61)
        case .tools: return Color(red: 0.18, green: 0.22, blue: 0.29)
        case .ai: return Color(red: 0.57, green: 0.28, blue: 0.88)
        }
    }

    @ViewBuilder var glyph: some View {
        switch self {
        case .about: Image(systemName: "info.circle")
        case .general: Image(systemName: "gearshape.fill")
        case .menuBar: Image(nsImage: OrganizerGlyph.sidebar).renderingMode(.template)
        case .windows: Image(systemName: "rectangle.split.2x1.fill")
        case .capture: Image(systemName: "camera.viewfinder")
        case .clipboard: Image(systemName: "list.clipboard.fill")
        case .contextMenu: Image(systemName: "cursorarrow.click.2")
        case .tools: Image(systemName: "terminal")
        case .ai: Image(systemName: "sparkles")
        }
    }

    var title: String {
        switch self {
        case .about: return L("关于闪点", "About SparkDot")
        case .general: return L("通用", "General")
        case .capture: return L("截图与识别", "Capture & OCR")
        case .contextMenu: return L("访达右键", "Finder Menu")
        case .tools: return L("终端与应用", "Tools & Apps")
        case .windows: return L("窗口整理", "Windows")
        case .menuBar: return L("菜单栏收纳", "Menu Bar")
        case .clipboard: return L("剪贴板", "Clipboard")
        case .ai: return L("AI 助手", "AI Assistant")
        }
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
    var onTitleChange: ((String) -> Void)?
    @Published var session = UUID()
    @Published var finderSection = 0
    var onTriggerWindowAction: ((WindowAction) -> Void)?

    @Published var selectedTab: PreferencesTab = .general
    @Published var expandSponsorRequested: Bool = false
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

    // Windows
    @Published var windowHotkeysEnabled: Bool = true
    @Published var windowGap: Double = 8

    // Menu Bar Capsule Organizer
    @Published var menuBarEnabled: Bool = false
    @Published var menuBarHoverToExpand: Bool = true
    @Published var menuBarRowMode: MenuBarRowMode = .automatic
    @Published var menuBarIconStyle: MenuBarToggleIconStyle = .chevron
    struct PreviousPlacement {
        let itemID: String
        let placement: MenuBarItemPlacement
        let order: [String]
        let mainOrder: [String]?
        let neighbor: String?
        let after: Bool
    }
    @Published var undoPlacement: PreviousPlacement?
    struct PlacementFailure {
        let itemID: String
        let destination: MenuBarItemPlacement
        let anchor: String?
        let restoring: PreviousPlacement?
        let message: String
    }
    @Published var placementFailure: PlacementFailure?

    func retryPlacement() {
        guard let failure = placementFailure, menuBarMovingItemID == nil else { return }
        guard let item = menuBarScannedItems.first(where: { $0.id == failure.itemID }) else {
            placementFailure = nil
            refreshMenuBarItems()
            return
        }
        placementFailure = nil
        setMenuBarItemPlacement(item, to: failure.destination, at: failure.anchor, restoring: failure.restoring)
    }

    @Published var menuBarAutoHideDelay: MenuBarAutoHideDelay = .normal
    @Published var menuBarAlwaysHiddenKeys: [String] = []
    @Published var menuBarCustomOrderKeys: [String] = []
    @Published var menuBarMainOrderKeys: [String]?
    private var menuBarKnownBundleIDs: [String] = []
    @Published var menuBarScannedItems: [MenuBarAppItem] = []
    @Published var menuBarHasConflict: Bool = false
    @Published var menuBarScanning: Bool = false
    @Published var menuBarMovingItemID: String? = nil
    struct PendingTap {
        let item: MenuBarAppItem
        let from: MenuBarItemPlacement
        let deadline: TimeInterval
    }
    @Published private(set) var pendingTaps: [PendingTap] = []
    private var nextTapTime: TimeInterval = 0
    private var tapWork: DispatchWorkItem?
    private var queuedInput: MenuBarInputStamp?
    var canContinueOrganizerTaps: () -> Bool = { true }
    @Published var menuBarQueueNotice: String?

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

        let nextHotkeys = WindowManager.shared.hotkeysEnabled
        if windowHotkeysEnabled != nextHotkeys { windowHotkeysEnabled = nextHotkeys }
        let nextGap = prefs.effectiveWindowGap
        if windowGap != nextGap { windowGap = nextGap }

        let barCfg = prefs.effectiveMenuBarOrganizer
        let effectiveBarEnabled = barCfg.enabled && ProGate.isAvailable(.menuBarOrganizer)
        if menuBarEnabled != effectiveBarEnabled { menuBarEnabled = effectiveBarEnabled }
        if menuBarHoverToExpand != barCfg.hoverToExpand { menuBarHoverToExpand = barCfg.hoverToExpand }
        if menuBarRowMode != barCfg.rowMode { menuBarRowMode = barCfg.rowMode }
        if menuBarIconStyle != barCfg.iconStyle { menuBarIconStyle = barCfg.iconStyle }
        let nextDelay = barCfg.effectiveAutoHideDelay
        if menuBarAutoHideDelay != nextDelay { menuBarAutoHideDelay = nextDelay }
        if menuBarAlwaysHiddenKeys != barCfg.alwaysHiddenKeys { menuBarAlwaysHiddenKeys = barCfg.alwaysHiddenKeys }
        if menuBarCustomOrderKeys != barCfg.customOrderKeys { menuBarCustomOrderKeys = barCfg.customOrderKeys }
        if menuBarMainOrderKeys != barCfg.mainBarOrderKeys { menuBarMainOrderKeys = barCfg.mainBarOrderKeys }
        menuBarKnownBundleIDs = barCfg.knownCapsuleBundleIDs
        if selectedTab == .menuBar {
            refreshMenuBarItems()
        }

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
            if let self { self.onTitleChange?(self.selectedTab.title) }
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

    func setToolInOpenWith(_ toolID: String, enabled: Bool, replacing oldID: String? = nil) {
        guard !isReloading else { return }
        var next = selectedOpenWithIDs
        if let oldID {
            guard enabled, oldID != toolID, detectedTools.contains(where: { $0.id == toolID }),
                  !next.contains(toolID), next.remove(oldID) != nil else { return }
        }
        if enabled {
            if !next.contains(toolID) && next.count >= ExternalToolManager.maxOpenWithMenuTools {
                ToastHUD.shared.show(
                    message: L("最多选择 \(ExternalToolManager.maxOpenWithMenuTools) 个软件", "Select up to \(ExternalToolManager.maxOpenWithMenuTools) apps"),
                    symbol: "exclamationmark.circle",
                    tint: .systemOrange
                )
                return
            }
            next.insert(toolID)
        } else {
            next.remove(toolID)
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
        }
    }

    func removeCustomApp(_ id: String) {
        delegate?.preferencesRemoveCustomApp(id: id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.reload()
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

    // MARK: - Menu Bar Capsule Organizer Mutations

    var menuBarCapsuleItems: [MenuBarAppItem] {
        MenuBarOrganizerLogic.allCapsuleItemsForSettings(
            from: menuBarScannedItems,
            customOrderKeys: menuBarCustomOrderKeys
        )
    }

    /// 常驻栏始终以真实屏幕顶部菜单栏从左到右的物理坐标为准，彻底杜绝设置页顺序与真顶栏左右相反
    var menuBarMainItems: [MenuBarAppItem] {
        menuBarScannedItems
            .filter { $0.section == .mainBar }
            .sorted { lhs, rhs in
                if abs(lhs.cgFrame.minX - rhs.cgFrame.minX) > 0.5 {
                    return lhs.cgFrame.minX < rhs.cgFrame.minX
                }
                return lhs.id < rhs.id
            }
    }

    func refreshMenuBarItems() {
        menuBarScanning = true
        MenuBarOrganizerController.shared.refreshScanForSettings { [weak self] items, conflict in
            guard let self = self else { return }
            self.menuBarScanning = false
            guard self.menuBarMovingItemID == nil else { return }
            self.menuBarScannedItems = items
            self.menuBarHasConflict = conflict
            self.accessibilityEnabled = WindowManager.hasAccessibilityPermission
        }
    }

    func setMenuBarEnabled(_ enabled: Bool) {
        guard !isReloading else { return }
        if enabled {
            guard ProGate.canUse(.menuBarOrganizer, onUnlocked: { [weak self] in
                self?.setMenuBarEnabled(true)
            }) else {
                menuBarEnabled = false
                return
            }
        }
        if !enabled { cancelPendingTaps() }
        placementFailure = nil
        menuBarEnabled = enabled
        saveAndApplyMenuBarConfig(showCapsulePreview: enabled)
        let updatedPrefs = ExternalToolManager.loadPreferences()
        let combos = updatedPrefs.effectiveHotkeys
        hotkeys = combos
        WindowManager.shared.applyCaptureHotkeys(combos)
        hotkeyStatuses = currentHotkeyStatuses()
        if enabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.refreshMenuBarItems()
            }
            ToastHUD.shared.show(
                message: L("已开启菜单栏收纳", "Menu Bar Capsule Enabled"),
                subtitle: L("点顶部箭头查看收纳的图标", "Left-side icons tucked into capsule; click buttons below to move"),
                symbol: "menubar.rectangle",
                tint: .systemGreen,
                duration: 2.4
            )
        } else {
            ToastHUD.shared.show(
                message: L("已关闭菜单栏收纳", "Menu Bar Capsule Disabled"),
                symbol: "menubar.rectangle",
                tint: .systemGray
            )
        }
    }

    func resetMenuBarDividerPosition() {
        MenuBarOrganizerController.shared.resetDividerPosition(showCapsulePreview: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.refreshMenuBarItems()
        }
        ToastHUD.shared.show(
            message: L("已重置收纳入口的位置", "Tray icon position reset"),
            symbol: "arrow.counterclockwise",
            tint: .systemBlue
        )
    }

    func placement(of item: MenuBarAppItem) -> MenuBarItemPlacement {
        if item.section == .mainBar { return .mainBar }
        return menuBarAlwaysHiddenKeys.contains(item.id) || menuBarAlwaysHiddenKeys.contains(item.bundleID) ? .hidden : .capsule
    }

    func items(in section: MenuBarItemPlacement) -> [MenuBarAppItem] {
        if section == .mainBar { return menuBarMainItems }
        return menuBarCapsuleItems.filter { placement(of: $0) == section }
    }

    // 只暂存明确点中的图标。拖动、重试和撤销仍然需要最新布局。
    func tapMenuBarItem(_ item: MenuBarAppItem, from: MenuBarItemPlacement) {
        guard menuBarEnabled, !isReloading, menuBarMovingItemID != item.id,
              !pendingTaps.contains(where: { $0.item.id == item.id }),
              let live = menuBarScannedItems.first(where: { MenuBarOrganizerLogic.sameItem($0, item) }),
              placement(of: live) == from else { return }
        if menuBarMovingItemID != nil || tapWork != nil || nextTapTime > ProcessInfo.processInfo.systemUptime {
            guard pendingTaps.count < 2 else { return }
            queuedInput = .current()
            pendingTaps.append(PendingTap(item: live, from: from, deadline: ProcessInfo.processInfo.systemUptime + 1.5))
            if menuBarMovingItemID == nil && tapWork == nil { continuePendingTaps() }
            return
        }
        setMenuBarItemPlacement(live, to: from == .capsule ? .mainBar : .capsule, tapped: true)
    }

    func cancelPendingTaps(showNotice: Bool = false) {
        if showNotice, !pendingTaps.isEmpty {
            let names = pendingTaps.map { $0.item.appName }.joined(separator: "、")
            menuBarQueueNotice = L("已取消移动「\(names)」，需要时请重新点击。", "Move canceled for \(names). Click again to move.")
        }
        queuedInput = nil
        tapWork?.cancel()
        tapWork = nil
        if !pendingTaps.isEmpty { pendingTaps.removeAll() }
    }

    private func continuePendingTaps() {
        guard !pendingTaps.isEmpty else { return }
        let wait = nextTapTime - ProcessInfo.processInfo.systemUptime
        if wait > 0 {
            let work = DispatchWorkItem { [weak self] in
                self?.tapWork = nil
                self?.continuePendingTaps()
            }
            tapWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
            return
        }
        // 系统重排菜单栏也会让窗口失焦。只有出现新的用户输入或窗口状态变化才中断。
        let tap = pendingTaps[0]
        guard queuedInput == .current(), canContinueOrganizerTaps(),
              ProcessInfo.processInfo.systemUptime <= tap.deadline, !menuBarHasConflict,
              let live = menuBarScannedItems.first(where: { MenuBarOrganizerLogic.sameItem($0, tap.item) }),
              placement(of: live) == tap.from else {
            cancelPendingTaps(showNotice: true)
            return
        }
        pendingTaps.removeFirst()
        if pendingTaps.isEmpty { queuedInput = nil }
        setMenuBarItemPlacement(live, to: tap.from == .capsule ? .mainBar : .capsule, tapped: true)
        // 解除隐藏只改本地配置，不会收到系统移动回调。
        if menuBarMovingItemID == nil { continuePendingTaps() }
    }

    func undoLastPlacement() {
        guard let undo = undoPlacement, let item = menuBarScannedItems.first(where: { $0.id == undo.itemID }) else {
            undoPlacement = nil
            return
        }
        setMenuBarItemPlacement(item, to: undo.placement, at: undo.neighbor, restoring: undo)
    }

    func setMenuBarItemPlacement(_ item: MenuBarAppItem, to destination: MenuBarItemPlacement,
                                 at anchor: String? = nil, restoring: PreviousPlacement? = nil, tapped: Bool = false) {
        guard !isReloading, menuBarEnabled, menuBarMovingItemID == nil else { return }
        if !tapped { cancelPendingTaps() }
        menuBarQueueNotice = nil
        placementFailure = nil
        let from = placement(of: item)
        let current = items(in: from)
        guard let index = current.firstIndex(where: { $0.id == item.id }) else { return }
        // 撤销要还原系统菜单栏的实际位置。设置页的左栏可能已按点击顺序排列。
        let original = from == .mainBar ? current.sorted { $0.cgFrame.minX < $1.cgFrame.minX } : current
        let originalIndex = original.firstIndex { $0.id == item.id } ?? index
        let previous = PreviousPlacement(itemID: item.id, placement: from, order: menuBarCustomOrderKeys,
            mainOrder: menuBarMainOrderKeys,
            neighbor: original.count < 2 ? nil : original[originalIndex == 0 ? 1 : originalIndex - 1].id,
            after: originalIndex != 0)
        let target: MenuBarAppItem.Section = destination == .mainBar ? .mainBar : .capsule
        let destItems = items(in: destination)
        let explicitNeighbor = destItems.first { $0.id == anchor && $0.id != item.id }
        // 点按只换组。只有明确拖到某一项或撤销时，才指定相邻图标。
        if anchor != nil && explicitNeighbor == nil && restoring == nil {
            placementFailure = PlacementFailure(itemID: item.id, destination: destination,
                anchor: nil, restoring: nil, message: L("原来的落点已消失，请重新选择位置。", "The destination disappeared. Choose a new position."))
            return
        }
        let destIndex = destItems.firstIndex { $0.id == explicitNeighbor?.id }
        let after = restoring?.after ?? (from == destination && index < (destIndex ?? index))
        guard restoring != nil || from != destination || explicitNeighbor != nil else { return }

        // 跨分组时，等系统确认图标已经移动后再保存隐藏状态，避免失败后留下错误配置。
        let commit = { [weak self] (confirmedItems: [MenuBarAppItem]) in
            guard let self else { return }
            if from != destination {
                self.menuBarAlwaysHiddenKeys.removeAll { $0 == item.id || $0 == item.bundleID }
                if destination == .hidden { self.menuBarAlwaysHiddenKeys.append(item.id) }
            }
            if let restoring {
                self.menuBarCustomOrderKeys = restoring.order
                self.menuBarMainOrderKeys = restoring.mainOrder
            } else if destination != .hidden || explicitNeighbor != nil {
                // 移出栏按原顺序自然前移。移入栏沿用点击前的格子，忽略系统把新图标插到最左端的坐标。
                let pinned = destination == .mainBar
                let stored = pinned ? (self.menuBarMainOrderKeys ?? []) : self.menuBarCustomOrderKeys
                let order: [String]
                if explicitNeighbor == nil && from != destination {
                    let visible = pinned
                        ? MenuBarOrganizerLogic.mainItemsForSettings(from: confirmedItems, order: stored)
                        : MenuBarOrganizerLogic.allCapsuleItemsForSettings(
                            from: confirmedItems, customOrderKeys: stored
                        ).filter { self.placement(of: $0) == .capsule }
                    order = MenuBarOrganizerLogic.appendingToEnd(
                        existingVisibleIDs: destItems.map(\.id) + visible.map(\.id),
                        moving: item.id, stored: stored)
                } else {
                    let ids = destItems.map(\.id) + (from == destination ? [] : [item.id])
                    guard let to = MenuBarOrganizerLogic.dropIndex(ids, moving: item.id,
                        anchor: explicitNeighbor?.id, after: after) else { return }
                    order = MenuBarOrganizerLogic.reordered(ids, moving: item.id, to: to, stored: stored)
                }
                if pinned {
                    // 常驻栏顺序直接同步为已确认扫描中屏幕顶栏的真实从左到右物理顺序
                    self.menuBarMainOrderKeys = confirmedItems
                        .filter { $0.section == .mainBar }
                        .sorted { $0.cgFrame.minX < $1.cgFrame.minX }
                        .map(\.id)
                } else {
                    self.menuBarCustomOrderKeys = order
                }
            }
            self.undoPlacement = restoring == nil ? previous : nil
            self.saveAndApplyMenuBarConfig()
        }
        if item.section == target && (target == .capsule || explicitNeighbor == nil) {
            commit(menuBarScannedItems)
            return
        }
        menuBarMovingItemID = item.id
        let applyMoveResult: (MenuBarScanner.MoveResult) -> Void = { [weak self] result in
            guard let self else { return }
            self.menuBarMovingItemID = nil
            let skipped = self.pendingTaps.map { $0.item.appName }.joined(separator: "、")
            if result != .moved || !self.menuBarEnabled { self.cancelPendingTaps() }
            guard self.menuBarEnabled else {
                self.menuBarScannedItems = MenuBarOrganizerController.shared.latestScannedItems
                return
            }
            if result == .moved {
                // 先写入新排序再刷新扫描列表，消除移入瞬间先闪到前排再跳到末尾的视觉抖动
                let confirmedItems = MenuBarOrganizerController.shared.latestScannedItems
                commit(confirmedItems)
                self.menuBarScannedItems = confirmedItems
                // 系统已更新分组，但其余图标可能仍在滑动。首个点击不等待，只有连续换组需要留出间隔。
                self.nextTapTime = ProcessInfo.processInfo.systemUptime + 0.10
                self.continuePendingTaps()
                return
            }
            self.menuBarScannedItems = MenuBarOrganizerController.shared.latestScannedItems
            var message: String
            switch result {
            case .notPermitted:
                self.accessibilityEnabled = false
                return
            case .layoutChanged:
                message = L("菜单栏位置有变化，已重新读取图标。", "Menu bar changed. Icons have been refreshed.")
            case .interrupted:
                message = L("鼠标正在使用，已停止移动。", "Pointer in use. Move stopped.")
            case .failed, .dragSent, .moved:
                if let actual = self.menuBarScannedItems.first(where: { MenuBarOrganizerLogic.sameItem($0, item) }) {
                    let position = self.placement(of: actual).title
                    message = L("「\(item.appName)」仍在「\(position)」，未确认目标位置。", "Could not confirm the move. \(item.appName) is in \(position).")
                } else {
                    message = L("没有找到「\(item.appName)」，请刷新列表。", "Could not find \(item.appName). Refresh the list.")
                }
            }
            if !skipped.isEmpty { message += L("已取消移动「\(skipped)」。", " Canceled move for \(skipped).") }
            self.placementFailure = PlacementFailure(itemID: item.id, destination: destination,
                anchor: anchor, restoring: restoring, message: message)
        }

        // 点击移到顶部（无显式拖拽锚点）时，优先放到当前真顶栏最右侧常驻图标之后，保证真顶栏与设置页都在末尾追加
        let resolvedNeighbor: MenuBarAppItem?
        let resolvedAfter: Bool
        if target == .mainBar {
            if let explicitNeighbor {
                resolvedNeighbor = explicitNeighbor
                resolvedAfter = after
            } else if restoring == nil,
                      let rightmost = MenuBarOrganizerLogic.rightmostPinnedItem(in: menuBarScannedItems, excluding: item.id) {
                resolvedNeighbor = rightmost
                resolvedAfter = true
            } else {
                resolvedNeighbor = nil
                resolvedAfter = after
            }
        } else {
            resolvedNeighbor = nil
            resolvedAfter = after
        }

        MenuBarOrganizerController.shared.moveItem(
            item,
            to: target,
            adjacentTo: resolvedNeighbor,
            after: resolvedAfter,
            completion: applyMoveResult
        )
    }

    func setMenuBarHoverToExpand(_ enabled: Bool) {
        guard !isReloading else { return }
        menuBarHoverToExpand = enabled
        saveAndApplyMenuBarConfig()
    }

    func setMenuBarAutoHideDelay(_ delay: MenuBarAutoHideDelay) {
        guard !isReloading else { return }
        menuBarAutoHideDelay = delay
        saveAndApplyMenuBarConfig()
    }

    func setRowMode(_ mode: MenuBarRowMode) {
        guard !isReloading else { return }
        menuBarRowMode = mode
        saveAndApplyMenuBarConfig()
    }

    func setMenuBarIconStyle(_ style: MenuBarToggleIconStyle) {
        guard !isReloading, menuBarIconStyle != style else { return }
        menuBarIconStyle = style
        saveAndApplyMenuBarConfig()
    }

    private func saveAndApplyMenuBarConfig(showCapsulePreview: Bool = false) {
        var prefs = ExternalToolManager.loadPreferences()
        // 保留控制器在后台可能刚刚更新过的已知收纳应用基线
        let latestKnown = prefs.menuBarOrganizer?.knownCapsuleBundleIDs ?? menuBarKnownBundleIDs
        menuBarKnownBundleIDs = latestKnown
        let cfg = MenuBarOrganizerConfig(
            enabled: menuBarEnabled,
            hoverToExpand: menuBarHoverToExpand,
            rowMode: menuBarRowMode,
            iconStyle: menuBarIconStyle,
            autoHideDelaySeconds: menuBarAutoHideDelay.rawValue,
            customOrderKeys: menuBarCustomOrderKeys,
            mainBarOrderKeys: menuBarMainOrderKeys,
            alwaysHiddenKeys: menuBarAlwaysHiddenKeys,
            knownCapsuleBundleIDs: latestKnown
        )
        prefs.menuBarOrganizer = cfg
        ExternalToolManager.savePreferences(prefs)
        MenuBarOrganizerController.shared.apply(config: cfg, showCapsulePreview: showCapsulePreview)
    }

}

// 窗口只负责尺寸、激活与外部深链。切换设置页时保持窗口位置及大小。
final class PreferencesWindowController: NSWindowController {
    private let viewModel = PreferencesViewModel()
    private var reloadScheduled = false

    init(delegate: PreferencesWindowDelegate) {
        viewModel.delegate = delegate
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 886, height: 682),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.titlebarSeparatorStyle = .none
        win.isMovableByWindowBackground = false
        let host = NSHostingController(rootView: PreferencesRootView(vm: viewModel))
        host.sizingOptions = []
        win.contentViewController = host
        win.minSize = NSSize(width: 780, height: 590)
        win.setContentSize(NSSize(width: 886, height: 682))
        super.init(window: win)
        viewModel.onTitleChange = { [weak win] title in win?.title = title }
        viewModel.onTriggerWindowAction = { [weak win] action in
            win?.orderOut(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { WindowManager.shared.perform(action) }
        }
        viewModel.canContinueOrganizerTaps = { [weak win, weak viewModel] in
            guard let win, viewModel?.selectedTab == .menuBar else { return false }
            return win.isVisible && !win.isMiniaturized && win.isOnActiveSpace
        }
        let organizer = MenuBarOrganizerController.shared
        organizer.onScanUpdated = { [weak viewModel] items, conflict in
            guard let vm = viewModel, vm.selectedTab == .menuBar else { return }
            if let failure = vm.placementFailure, !items.contains(where: { $0.id == failure.itemID }) {
                vm.placementFailure = nil
            }
            vm.menuBarHasConflict = conflict
            if vm.menuBarMovingItemID == nil { vm.menuBarScannedItems = items }
        }
        organizer.onOrderChanged = { [weak viewModel] order in
            viewModel?.menuBarCustomOrderKeys = order
            viewModel?.undoPlacement = nil
            viewModel?.placementFailure = nil
        }
        organizer.onEnabledChanged = { [weak viewModel] enabled in
            viewModel?.menuBarEnabled = enabled
            viewModel?.undoPlacement = nil
            viewModel?.placementFailure = nil
        }
        organizer.onConfigMutatedFromCapsule = { [weak self] in
            self?.reloadData()
        }
        win.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func showAndFocus(tab: Int? = nil, on screen: NSScreen? = nil) {
        if let target = tab.flatMap(PreferencesTab.init(rawValue:)) {
            viewModel.selectedTab = target
            if target == .contextMenu { viewModel.finderSection = 2 }
        }
        viewModel.reload()
        viewModel.session = UUID()
        window?.title = viewModel.selectedTab.title
        // 由菜单栏指定屏幕；设置内切页不调用这里，不移动窗口。
        if let win = window, let screen {
            if win.isMiniaturized { win.deminiaturize(nil) }
            let target = PreferencesPlacement.frame(win.frame, in: screen.visibleFrame)
            if win.frame != target { win.setFrame(target, display: false) }
        }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func showSponsor(on screen: NSScreen? = nil) {
        viewModel.expandSponsorRequested = true
        showAndFocus(tab: PreferencesTab.about.rawValue, on: screen)
    }

    func reloadData() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.reloadScheduled = false
            self.viewModel.reload()
            self.window?.title = self.viewModel.selectedTab.title
        }
    }
}

private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct ProMark: View {
    let selected: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let fg = selected
            ? Color(red: 1.0, green: 0.94, blue: 0.78)
            : (dark ? Color(red: 0.98, green: 0.82, blue: 0.45) : Color(red: 0.56, green: 0.35, blue: 0.03))
        let bg = selected
            ? Color.white.opacity(0.18)
            : (dark ? Color(red: 0.95, green: 0.72, blue: 0.24).opacity(0.16) : Color(red: 0.95, green: 0.74, blue: 0.24).opacity(0.20))
        let border = selected
            ? Color.white.opacity(0.26)
            : (dark ? Color(red: 0.98, green: 0.80, blue: 0.40).opacity(0.30) : Color(red: 0.72, green: 0.48, blue: 0.08).opacity(0.24))

        Text("PRO")
            .font(.system(size: 9.5, weight: .bold, design: .rounded))
            .tracking(0.5)
            .foregroundStyle(fg)
            .padding(.horizontal, 5.5)
            .frame(height: 16)
            .background(bg, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(border, lineWidth: 0.6))
            .fixedSize()
    }
}

private struct PreferencesRootView: View {
    @ObservedObject var vm: PreferencesViewModel
    @ObservedObject private var proGate = ProGate.shared
    @State private var hovered: PreferencesTab?
    @State private var helpfulCount: Int = SparkUsageCounter.count()
    private var paid: Bool { proGate.isPaid }

    private func entry(_ tab: PreferencesTab) -> some View {
        let selected = vm.selectedTab == tab
        return Button {
            vm.selectedTab = tab
            vm.onTitleChange?(tab.title)
            if tab == .menuBar { vm.refreshMenuBarItems() }
        } label: {
            HStack(spacing: 10) {
                tab.glyph
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 23, height: 23)
                    .background((selected ? Color.white.opacity(0.2) : tab.iconColor).gradient,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
                    .accessibilityHidden(true)
                Text(tab.title).font(.system(size: 14, weight: selected ? .semibold : .medium))
                    .lineLimit(1).minimumScaleFactor(0.86)
                Spacer(minLength: 2)
                if (tab == .menuBar || tab == .clipboard) && proGate.showsProBadge {
                    ProMark(selected: selected)
                }
            }
            .foregroundStyle(selected ? Color.white : .primary)
            .padding(.leading, 8).padding(.trailing, 10).frame(height: 38)
            .background(selected ? Color(red: 0.09,green: 0.44,blue: 0.92) : Color.primary.opacity(hovered == tab ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { inside in hovered = inside ? tab : nil }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(L10n.brandName).font(.system(size: 18, weight: .semibold))
                        if paid { ProMark(selected: false) }
                    }
                    Text("SparkDot").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 5).padding(.bottom, 17)
            entry(.general)
            sectionLabel(L("桌面", "Desktop"))
            entry(.menuBar)
            entry(.windows)
            sectionLabel(L("工具", "Tools"))
            entry(.capture)
            entry(.clipboard)
            entry(.contextMenu)
            entry(.tools)
            entry(.ai)
            Spacer(minLength: 6)
            if ProGate.licenseGateEnabled {
                if !paid {
                    sidebarProBanner
                        .padding(.bottom, 4)
                }
            } else {
                sidebarCoffeeBanner
                    .padding(.bottom, 4)
            }
            Divider().padding(.bottom, 7)
            entry(.about)
        }
        .padding(.horizontal, 13).padding(.top, 53).padding(.bottom, 13)
        .frame(width: 203).background(SidebarMaterial().overlay(PreferencesPalette.sidebar.opacity(0.66)))
        .onAppear { helpfulCount = SparkUsageCounter.count() }
        .onReceive(NotificationCenter.default.publisher(for: SparkUsageCounter.didChangeNotification)) { _ in
            helpfulCount = SparkUsageCounter.count()
        }
    }

    private var sidebarCoffeeBanner: some View {
        Button {
            vm.expandSponsorRequested = true
            vm.selectedTab = .about
            vm.onTitleChange?(PreferencesTab.about.title)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 23, height: 23)
                    .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("请作者喝杯咖啡", "Buy Me a Coffee"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(helpfulCount >= 10
                         ? L("已陪你完成 \(helpfulCount) 次操作", "\(helpfulCount) actions saved")
                         : L("免费无广告 · 随心支持", "100% free · Optional tip"))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.20), lineWidth: 0.7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var sidebarProBanner: some View {
        Button {
            ProUnlockWindowController.shared.present()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 23, height: 23)
                    .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("解锁 Pro", "Unlock Pro"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(sidebarProSubtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.22), lineWidth: 0.7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var sidebarProSubtitle: String {
        switch proGate.accessState {
        case .free:
            return L("免费试用 7 天 / 激活", "7-day trial / Activate")
        case .trial:
            return proGate.trialRemainingText ?? L("试用中 · 点击激活", "In trial · Activate")
        case .trialExpired:
            return L("试用结束 · 输入激活码", "Trial ended · Activate")
        case .licensed:
            return L("已激活", "Activated")
        }
    }

    private func sectionLabel(_ name: String) -> some View {
        Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(vm.selectedTab.title).font(.system(size: 22, weight: .semibold))
                    if (vm.selectedTab == .menuBar || vm.selectedTab == .clipboard) && proGate.showsProBadge {
                        ProMark(selected: false)
                    }
                    Spacer()
                    headerControl
                }
                .toggleStyle(.switch)
                .padding(.horizontal, 28).padding(.top, 9).frame(height: 71)
                page
                    .id("\(vm.selectedTab.rawValue)-\(vm.appLanguage.rawValue)-\(vm.session)")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }.background(PreferencesPalette.canvas)
        }.ignoresSafeArea()
    }

    @ViewBuilder private var headerControl: some View {
        switch vm.selectedTab {
        case .about: AboutUpdateCheck()
        case .menuBar:
            Toggle(L("图标收纳", "Organize icons"), isOn: Binding(get: { vm.menuBarEnabled }, set: vm.setMenuBarEnabled))
                .disabled(vm.menuBarMovingItemID != nil)
        case .windows:
            Toggle(L("全局快捷键", "Global shortcuts"), isOn: Binding(get: { vm.windowHotkeysEnabled }, set: vm.setWindowHotkeys))
        case .clipboard:
            ClipboardPauseButton(recording: .shared, history: .shared, shelf: .shared)
        case .ai:
            Toggle(L("启用助手", "Enable AI"), isOn: Binding(get: { vm.aiEnabled }, set: vm.setAIEnabled))
        default: EmptyView()
        }
    }

    @ViewBuilder private var page: some View {
        switch vm.selectedTab {
        case .about: AboutSettingsTab(vm: vm)
        case .general: GeneralSettingsTab(vm: vm)
        case .capture: CaptureSettingsTab(vm: vm)
        case .contextMenu: ContextMenuSettingsTab(vm: vm)
        case .tools: ToolsSettingsTab(vm: vm)
        case .windows: WindowsSettingsTab(vm: vm)
        case .menuBar: MenuBarSettingsTab(vm: vm)
        case .clipboard: ClipboardSettingsTab { HotkeySettingRow(vm: vm, action: .clipboard) }
        case .ai: AISettingsTab(vm: vm)
        }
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

enum SparkAppearance {
    static let key = "SparkDot.interfaceAppearance"

    static func apply() {
        switch UserDefaults.standard.string(forKey: key) {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}

private struct GeneralSettingsTab: View {
    @AppStorage(SparkAppearance.key) private var appearance = "system"

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Form {
            Section(L("启动与外观", "General")) {
                Picker(L("外观", "Appearance"), selection: $appearance) {
                    Text(L("跟随系统", "System")).tag("system")
                    Text(L("浅色", "Light")).tag("light")
                    Text(L("深色", "Dark")).tag("dark")
                }.pickerStyle(.segmented)
                    .onChange(of: appearance) { _ in SparkAppearance.apply() }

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

                Text(L("版本 \(Self.appVersion)", "Version \(Self.appVersion)"))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

// MARK: Tab · 截图

private struct CaptureSettingsTab: View {
    @State private var measuredToolbarHeight: CGFloat = 0
    @AppStorage(CaptureToolbarContent.labelsKey) private var showLabels = true
    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Form {
            Section(L("截图工具条预览", "Capture Toolbar Preview")) {
                let ready = vm.currentAIConfigSnapshot.isReady
                GeometryReader { geo in
                    CaptureToolbarPreview(aiReady: ready, width: geo.size.width - 18)
                        .id("\(showLabels)-\(ready)-\(Int(geo.size.width))")
                        .fixedSize()
                        .background(GeometryReader { bounds in
                            Color.clear
                                .onAppear { measuredToolbarHeight = bounds.size.height }
                                .onChange(of: bounds.size.height) { measuredToolbarHeight = $0 }
                        })
                        .allowsHitTesting(false).accessibilityHidden(true)
                        .padding(.horizontal, 9)
                        .background(Color(red: 0.105, green: 0.12, blue: 0.15), in: RoundedRectangle(cornerRadius: 13))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }.frame(height: max(showLabels ? 108 : 86, measuredToolbarHeight + 3))
                Toggle(L("显示工具名称", "Show tool labels"), isOn: $showLabels).toggleStyle(.switch)
            }

            Section {
                ForEach(HotkeyAction.allCases.filter { $0 != .clipboard && $0 != .menuBar }, id: \.self) { action in
                    HotkeySettingRow(vm: vm, action: action)
                }
            } header: {
                Text(L("快捷键", "Shortcuts"))
            } footer: {
                Text(L("点击按键框录制快捷键，按 Esc 取消，按删除键清除。",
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
        .scrollContentBackground(.hidden)
    }
}

// MARK: Tab 2 · 右键菜单

private extension FinderCommand {
    var label: (String, String) {
        switch self {
        case .path: return (L("复制路径", "Copy Path"), "link")
        case .create: return (L("新建文件", "New File"), "doc.badge.plus")
        case .open: return (L("在此处打开", "Open Here With"), "terminal")
        case .favorites: return (L("常用文件夹", "Favorite Folders"), "star")
        case .ai: return (L("AI 助手", "AI Assistant"), "sparkles")
        case .capture: return (L("智能截图", "Smart Screenshot"), "camera.viewfinder")
        case .windows: return (L("整理窗口", "Arrange Windows"), "rectangle.split.2x1")
        case .copy: return (L("更多复制", "More Copy"), "doc.on.doc")
        case .inspect: return (L("查看大小与详情", "Size & Details"), "info.circle")
        case .hidden: return (L("显示隐藏文件", "Show Hidden Files"), "eye")
        case .ocr: return (L("识别图片文字", "Extract Text"), "text.viewfinder")
        case .cut: return (L("剪切", "Cut"), "scissors")
        case .zip: return (L("打包干净 ZIP", "Compress Clean ZIP"), "doc.zipper")
        }
    }
}

private struct FinderPreview: View {
    @ObservedObject var vm: PreferencesViewModel
    @State private var context = 0

    var body: some View {
        Section {
            Picker(L("右键位置", "Right-click"), selection: $context) {
                Text(L("空白处", "Background")).tag(0)
                Text(L("文件", "File")).tag(1)
                Text(L("图片", "Image")).tag(2)
            }.pickerStyle(.segmented)
        } footer: {
            Text(L("拖动同组项目或点箭头排序。文件和图片共用顺序，剪切后「移动粘贴」会临时置顶。",
                   "Drag within a group or use the arrows. Files and images share an order. Move Here appears first after Cut."))
        }
        let ai = vm.currentAIConfigSnapshot.isReady
        group(context == 0 ? .background : .selection, title: L("右键菜单", "Main menu"), ai: ai)
        group(context == 0 ? .backgroundMore : .selectionMore, title: L("更多", "More"), ai: ai)
    }

    private func group(_ group: FinderGroup, title: String, ai: Bool) -> some View {
        let items = vm.menuVisibility.visible(group, image: context == 2, ai: ai, tools: !vm.selectedOpenWithIDs.isEmpty)
        let fixedSettings = group == .backgroundMore
        return Section {
            if items.isEmpty && !fixedSettings {
                Text(L("没有启用的项目", "No active items")).foregroundStyle(.secondary)
            }
            ForEach(items, id: \.self) { item in
                HStack(spacing: 9) {
                    Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                    Image(systemName: item.label.1).foregroundStyle(Color.accentColor).frame(width: 20)
                    Text(item.label.0)
                    Spacer()
                    ForEach([-1, 1], id: \.self) { offset in
                        Button {
                            if let index = items.firstIndex(of: item) { move(item, to: index + offset, in: group, items: items) }
                        } label: {
                            Image(systemName: offset < 0 ? "chevron.up" : "chevron.down").frame(width: 23, height: 20)
                        }.buttonStyle(.borderless)
                            .accessibilityLabel((offset < 0 ? L("上移", "Move up ") : L("下移", "Move down ")) + item.label.0)
                            .disabled(item == (offset < 0 ? items.first : items.last))
                    }
                }.contentShape(Rectangle())
                    .draggable("sparkdot.\(group.rawValue).\(item.rawValue)")
                    .dropDestination(for: String.self) { values, _ in
                        guard let source = items.first(where: { values.first == "sparkdot.\(group.rawValue).\($0.rawValue)" }),
                              let index = items.firstIndex(of: item), source != item else { return false }
                        move(source, to: index, in: group, items: items)
                        return true
                    }
            }
            if fixedSettings {
                Label(L("闪点设置…", "SparkDot Settings…"), systemImage: "gearshape").foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                Text(title)
                Spacer()
                if vm.menuVisibility.ordered(group) != group.commands {
                    Button(L("恢复默认顺序", "Reset order")) {
                        DispatchQueue.main.async {
                            vm.updateMenuVisibility { $0.finderOrder?[group.rawValue] = nil }
                        }
                    }.buttonStyle(.link)
                }
            }
        }
    }

    private func move(_ item: FinderCommand, to index: Int, in group: FinderGroup, items: [FinderCommand]) {
        guard items.indices.contains(index) else { return }
        var next = items.filter { $0 != item }
        next.insert(item, at: index)
        // AppKit 可能仍在更新拖放行，等本次视图更新结束再发布新顺序。
        DispatchQueue.main.async {
            vm.updateMenuVisibility { $0.reorder(group, visible: next) }
        }
    }
}

private struct ContextMenuSettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Form {
            Picker(L("管理", "Manage"), selection: Binding(
                get: { vm.finderSection },
                set: { section in
                    // 先让分段控件结束当前更新，再切换整组表单内容。
                    DispatchQueue.main.async { vm.finderSection = section }
                }
            )) {
                Text(L("菜单项目", "Items")).tag(0)
                Text(L("预览与排序", "Preview & Order")).tag(3)
                Text(L("新建模板", "Templates")).tag(1)
                Text(L("常用文件夹", "Folders")).tag(2)
            }.labelsHidden().pickerStyle(.segmented)

            if vm.finderSection == 0 {
                finderItems
            } else if vm.finderSection == 3 {
                FinderPreview(vm: vm)
            } else if vm.finderSection == 1 {
                templates
            } else {
                favoriteList
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private func finderGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Section(title) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 32), GridItem(.flexible())], spacing: 13) {
                content()
            }
            .overlay { Rectangle().fill(Color.secondary.opacity(0.16)).frame(width: 1).allowsHitTesting(false) }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var finderItems: some View {
        finderGroup(L("文件与文件夹", "Files & Folders")) {
            menuToggle(
                title: L("新建文件", "New File"),
                subtitle: L("新建 Word/Excel/PPT、自定义文件名、粘贴剪贴板存文件与模板", "Word/Excel/PPT, custom file, save clipboard & templates"),
                isOn: Binding(
                    get: { vm.menuVisibility.showNewFile },
                    set: { val in vm.updateMenuVisibility { $0.showNewFile = val } }
                )
            )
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
        }
        finderGroup(L("截图与窗口", "Capture & Windows")) {
            menuToggle(
                title: L("智能截图", "Smart Screenshot"),
                subtitle: L("在文件夹空白处右键截图，保存到当前目录", "Capture from a folder and save there"),
                isOn: Binding(get: { vm.menuVisibility.showSmartCapture },
                              set: { value in vm.updateMenuVisibility { $0.showSmartCapture = value } })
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
                title: L("整理窗口", "Arrange Windows"),
                subtitle: L("在空白处右键「更多」中整理窗口", "Arrange windows from the empty-space More submenu"),
                isOn: Binding(
                    get: { vm.menuVisibility.showWindowArrange },
                    set: { val in vm.updateMenuVisibility { $0.showWindowArrange = val } }
                )
            )
        }
        finderGroup(L("开发工具与 AI", "Developer Tools & AI")) {
            menuToggle(
                title: L("在此处打开", "Open Here With"),
                subtitle: L("用选中的终端、AI 命令行或编辑器打开目录", "Open folder in selected terminals, AI CLIs, or editors"),
                isOn: Binding(
                    get: { vm.menuVisibility.showOpenWith },
                    set: { val in vm.updateMenuVisibility { $0.showOpenWith = val } }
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
                title: L("AI 助手", "AI Assistant"),
                subtitle: L("AI 总结、翻译、AI 解释与批量智能重命名（需先开启 AI）", "AI Summary, Translate, Explain & Smart Rename (requires AI)"),
                isOn: Binding(
                    get: { vm.menuVisibility.showAIAssistant },
                    set: { val in vm.updateMenuVisibility { $0.showAIAssistant = val } }
                )
            )
        }
    }

    private var templates: some View {
        Section(L("新建文件模板", "New File Templates")) {
                Button(L("打开模板文件夹", "Open Templates Folder")) { vm.delegate?.preferencesOpenTemplatesFolder() }
                menuToggle(
                    title: L("显示 Pages / Numbers / Keynote", "Show Pages / Numbers / Keynote"),
                    subtitle: L("默认只显示 Word、Excel、PPT；开启后自动显示本机已安装的苹果三件套", "Only Word, Excel, PPT are shown by default; hides uninstalled iWork apps"),
                    isOn: Binding(
                        get: { vm.showIWorkTemplates },
                        set: { vm.setShowIWorkTemplates($0) }
                    )
                )
            }

    }

    private var favoriteList: some View {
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

    @ViewBuilder
    private func menuToggle(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .padding(.horizontal, 6)
        .help(subtitle)
        .accessibilityHint(subtitle)
    }
}

// MARK: Tab 3 · 终端与应用

private struct ToolsSettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel

    @State private var replacement: ExternalTool?
    @State private var query = ""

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
                    Text(L("查找新安装的终端和编辑器", "Rescan installed terminals, CLIs, and editors"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("刷新列表", "Refresh")) {
                        vm.refreshTools()
                    }
                }
            }

            Section {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("", text: $query, prompt: Text(L("搜索终端和应用", "Find terminal or app")))
                        .textFieldStyle(.plain).labelsHidden().accessibilityLabel(L("搜索终端和应用", "Find terminal or app"))
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("清除搜索", "Clear search"))
                    }
                }
                let searchTerm = query.trimmingCharacters(in: .whitespacesAndNewlines)
                let results = vm.detectedTools.filter { searchTerm.isEmpty || $0.name.localizedStandardContains(searchTerm) }
                if results.isEmpty { Text(L("没找到匹配的应用", "No matching apps")).foregroundStyle(.secondary) }
                ForEach(results, id: \.id) { tool in
                    let isSelected = vm.selectedOpenWithIDs.contains(tool.id)
                    Toggle(isOn: Binding(
                        get: { isSelected },
                        set: { enabled in
                            if enabled && !isSelected && vm.selectedOpenWithIDs.count >= ExternalToolManager.maxOpenWithMenuTools {
                                replacement = tool
                            } else {
                                vm.setToolInOpenWith(tool.id, enabled: enabled)
                            }
                        }
                    )) {
                        HStack(spacing: 8) {
                            toolIcon(for: tool)
                                .frame(width: 28, height: 28)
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
                    Text(L("右键「在此处打开」", "Shown in Right-Click “Open Here With”"))
                    Spacer()
                    Text(L("已选 \(vm.selectedOpenWithIDs.count) / \(ExternalToolManager.maxOpenWithMenuTools)",
                           "\(vm.selectedOpenWithIDs.count) / \(ExternalToolManager.maxOpenWithMenuTools) selected"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text(vm.selectedOpenWithIDs.count >= ExternalToolManager.maxOpenWithMenuTools
                     ? L("已选满，再选应用时可直接替换。",
                         "Select another app to replace one of your current choices.")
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
        .scrollContentBackground(.hidden)
        .sheet(isPresented: Binding(get: { replacement != nil }, set: { if !$0 { replacement = nil } })) {
            if let newTool = replacement {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L("用 \(newTool.name) 替换哪一个？", "Which app should \(newTool.name) replace?")).font(.title3.bold())
                    Text(L("只更换访达右键菜单里的应用，不会卸载软件。", "This changes the Finder menu only.")).foregroundStyle(.secondary)
                    ForEach(vm.detectedTools.filter { vm.selectedOpenWithIDs.contains($0.id) }, id: \.id) { old in
                        Button {
                            replacement = nil
                            vm.setToolInOpenWith(newTool.id, enabled: true, replacing: old.id)
                        } label: {
                            HStack {
                                toolIcon(for: old).frame(width: 26, height: 26)
                                Text(old.name)
                                Spacer()
                                Text(L("替换", "Replace")).foregroundStyle(Color.accentColor)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.horizontal, 8).frame(height: 34)
                    }
                    HStack {
                        Spacer()
                        Button(L("取消", "Cancel")) { replacement = nil }.keyboardShortcut(.cancelAction)
                    }
                }.padding(22).frame(width: 365)
            }
        }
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
struct HotkeySettingRow: View {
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
                Button(action == .clipboard ? L("用 ⌃⌘V", "Use ⌃⌘V") : L("恢复默认", "Reset")) {
                    if action == .clipboard { vm.setHotkey(action.defaultCombo, for: action) }
                    else { vm.resetHotkey(action) }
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

/// 布局图会直接操作窗口。悬停和按下时给出与侧栏一致的反馈。
private struct WindowLayoutButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.accentColor.opacity(configuration.isPressed ? 0.20 : (hovered ? 0.10 : 0)))
                    .padding(.vertical, -4)
            )
            .onHover { hovered = $0 }
    }
}

private struct WindowsSettingsTab: View {
    @ObservedObject var vm: PreferencesViewModel

    var body: some View {
        Form {
            Section(L("窗口整理", "Window Arranging")) {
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

            Section {
                HStack(spacing: 12) {
                    layoutButton(.arrangeTwoLeftRight, L("左右分屏", "Side by side"), .horizontal)
                    layoutButton(.arrangeTwoTopBottom, L("上下分屏", "Stacked"), .vertical)
                    layoutButton(.arrangeAutoTile, L("智能整理", "Smart Tile"), nil)
                }.padding(.vertical, 8)
            } header: {
                HStack {
                    Text(L("窗口布局", "Window Layout"))
                    Text(L("点按布局立即生效", "Click a layout to apply it")).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("撤销整理", "Undo")) { vm.onTriggerWindowAction?(.undoLastArrange) }.buttonStyle(.link)
                }
            }

            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                    ForEach([WindowAction.leftHalf, .rightHalf, .topHalf, .bottomHalf, .leftTwoThirds, .rightOneThird,
                             .topLeft, .topRight, .bottomLeft, .bottomRight, .maximize, .center], id: \.self) { action in
                        region(action)
                    }
                }.padding(.vertical, 5)
            } header: {
                HStack {
                    Text(L("点击移动上一个窗口", "Click to move the previous window"))
                    Spacer()
                    if NSScreen.screens.count > 1 {
                        Button(WindowAction.nextScreen.title) { vm.onTriggerWindowAction?(.nextScreen) }.buttonStyle(.link)
                    }
                }
            }
            Section {
                if !vm.windowHotkeysEnabled {
                    Label(L("打开右上角的开关后，窗口快捷键才会生效。", "Turn on Global shortcuts above to use window shortcuts."), systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
                shortcutRow(L("单窗四向", "Halves"), "⌃⌥←  ⌃⌥→  ⌃⌥↑  ⌃⌥↓")
                shortcutRow(L("铺满 / 居中 / 跨屏", "Fill / Center / Next"), "⌃⌥↩︎  ⌃⌥C  ⌃⌥N")
                shortcutRow(L("三分 / 四分屏", "Thirds / Quarters"), "⌃⌥[  ⌃⌥]  ⌃⌥1~4")
                shortcutRow(L("双应用分屏 / 智能整理 / 撤销", "Multi / Tile / Undo"), "⌃⌥H  ⌃⌥V  ⌃⌥A  ⌃⌥Z")
            } header: {
                Text(L("窗口快捷键", "Window Shortcuts"))
            }
            Section(L("其他快捷键", "Other Shortcuts")) {
                shortcutRow(L("原位翻译 / 识别图片文字 / 打开设置", "Translate / Extract / Settings"),
                            "\(vm.hotkeys[.translate]?.displayString ?? "—")  \(vm.hotkeys[.ocr]?.displayString ?? "—")  ⌃⌥,")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private func region(_ action: WindowAction) -> some View {
        let bounds = CGRect(x: 0, y: 0, width: 1200, height: 760)
        let rect = WindowLayoutEngine.frame(for: action, in: bounds, gap: 0)
        let title: String
        switch action {
        case .leftTwoThirds: title = L("左 ⅔", "Left ⅔")
        case .rightOneThird: title = L("右 ⅓", "Right ⅓")
        case .topLeft: title = L("左上", "Top left")
        case .topRight: title = L("右上", "Top right")
        case .bottomLeft: title = L("左下", "Bottom left")
        case .bottomRight: title = L("右下", "Bottom right")
        case .center: title = L("居中", "Center")
        case .maximize: title = L("铺满", "Fill")
        default: title = action.title
        }
        return Button { vm.onTriggerWindowAction?(action) } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.17))
                    RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.86))
                        .frame(width: rect.width / 25, height: rect.height / 25)
                        .offset(x: rect.minX / 25, y: rect.minY / 25)
                }.frame(width: 48, height: 30.4)
                Text(title).font(.callout).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(WindowLayoutButtonStyle()).accessibilityLabel(action.title)
            .help(action.title + (vm.windowHotkeysEnabled ? "  " + action.shortcutHint : ""))
    }

    private func layoutButton(_ action: WindowAction, _ name: String, _ axis: Axis?) -> some View {
        let gap = max(2, vm.windowGap / 3)
        return Button {
            vm.onTriggerWindowAction?(action)
        } label: {
            VStack(spacing: 7) {
                Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                    GridRow {
                        RoundedRectangle(cornerRadius: 3).fill(.blue.opacity(0.58))
                        if axis != .vertical { RoundedRectangle(cornerRadius: 3).fill(.teal.opacity(0.64)) }
                    }
                    if axis != .horizontal {
                        GridRow {
                            RoundedRectangle(cornerRadius: 3).fill(axis == nil ? .orange.opacity(0.65) : .teal.opacity(0.64))
                            if axis == nil { RoundedRectangle(cornerRadius: 3).fill(.purple.opacity(0.54)) }
                        }
                    }
                }
                .frame(width: 80, height: 46).padding(4)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.secondary.opacity(0.65)))
                Text(name)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }.buttonStyle(WindowLayoutButtonStyle())
            .help(L("立即应用", "Apply now") + " · " + name)
    }

    private func shortcutRow(_ label: String, _ keys: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.primary)
            Spacer()
            Text(keys)
                .font(.system(size: 14, weight: .medium, design: .monospaced))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

// MARK: Tab · 菜单栏收纳

enum MenuBarItemPlacement: String, CaseIterable {
    case mainBar
    case capsule
    case hidden

    var title: String {
        switch self {
        case .mainBar: return L("始终显示", "Always visible")
        case .capsule: return L("展开后显示", "On expand")
        case .hidden:  return L("已隐藏", "Hidden")
        }
    }
}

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
            Section(L("接入方式", "Connection")) {
                Picker(L("接入方式", "Mode"), selection: Binding(
                    get: { vm.aiMode },
                    set: { val in DispatchQueue.main.async { vm.setAIMode(val) } }
                )) {
                    Text(L("API 密钥", "API Key")).tag(AIEngineMode.api)
                    Text(L("本机命令行", "Local CLI")).tag(AIEngineMode.localCLI)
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
        .scrollContentBackground(.hidden)
    }

    private var keyPlaceholder: String {
        vm.aiPreset.requiresAPIKey
            ? L("粘贴你的 API Key，密钥只存在你这台电脑上", "Paste your API Key (stored only on this Mac)")
            : L("本地 Ollama 无需填写", "Not required for local Ollama")
    }
}
