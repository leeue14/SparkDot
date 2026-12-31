import Foundation
import Security

enum AppConfig {
    // 两个尚在打磨的工具暂不显示入口。
    static let scrollCaptureVisible = false
    static let recentFilesVisible = false
    static let appName = "SparkDot"
    static let authorNameZh = "程序员Lee"
    static let authorNameEn = "Coder Lee"
    static let douyinName = "程序员Lee"
    static let githubRepoURL = "https://github.com/leeue14/SparkDot"
    static let appBundleID = "io.github.leeue14.SparkDot"
    static let extensionBundleID = "io.github.leeue14.SparkDot.FinderSync"
    static let urlScheme = "sparkdot"
    static let launchAgentLabel = "io.github.leeue14.SparkDot"
    static let maxInlineClipboardBytes = 8192
    /// 单次右键文件批量操作（移动/复制/剪切/打包 ZIP）的安全上限，超出时显式提示而不静默截断
    static let maxBatchActionFiles = 100

    // 旧版 MenuSpark 常量（仅用于首次启动配置/密钥迁移及旧版清理）
    static let legacyAppName = "MenuSpark"
    static let legacyAppBundleID = "io.github.menuspark.MenuSpark"
    static let legacyExtensionBundleID = "io.github.menuspark.MenuSpark.FinderSync"
    static let legacyLaunchAgentLabel = "io.github.menuspark.MenuSpark"

    static let ocrImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "heic", "tiff", "tif", "bmp", "gif"
    ]

    static var realHomeDirectoryURL: URL {
        if let pw = getpwuid(getuid()), let home = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: home), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var appSupportDirectoryURL: URL {
        return realHomeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(appName, isDirectory: true)
    }

    static var privateDirectoryURL: URL {
        return realHomeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("\(appName)Private", isDirectory: true)
    }

    static var legacyAppSupportDirectoryURL: URL {
        return realHomeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(legacyAppName, isDirectory: true)
    }

    static var legacyPrivateDirectoryURL: URL {
        return realHomeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("\(legacyAppName)Private", isDirectory: true)
    }

    static var legacyAppBundleURL: URL {
        return URL(fileURLWithPath: "/Applications/\(legacyAppName).app", isDirectory: true)
    }

    static var templatesDirectoryURL: URL {
        return appSupportDirectoryURL
            .appendingPathComponent("Templates", isDirectory: true)
    }

    static var launchAgentURL: URL {
        return realHomeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(launchAgentLabel).plist")
    }

    static var legacyLaunchAgentURL: URL {
        return realHomeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(legacyLaunchAgentLabel).plist")
    }

    static var ipcTokenFileURL: URL {
        return appSupportDirectoryURL.appendingPathComponent(".ipc_token")
    }
}

/// 老用户平滑迁移器（MenuSpark → SparkDot）：
/// - 首次启动时把旧版偏好设置、自定义模板、0600 私有 API Key 与开机自启迁移到新位置
/// - 仅复制不删除旧目录，幂等且安全，确保老用户零配置丢失
enum LegacyMigrationHelper {
    struct MigrationSummary: Equatable {
        var migratedPreferences = false
        var migratedTemplatesCount = 0
        var migratedHiddenState = false
        var migratedAPIKey = false
        var migratedLaunchAgent = false
    }

    @discardableResult
    static func migrateFromMenuSparkIfNeeded(
        sourceSupportDir: URL = AppConfig.legacyAppSupportDirectoryURL,
        targetSupportDir: URL = AppConfig.appSupportDirectoryURL,
        sourcePrivateDir: URL = AppConfig.legacyPrivateDirectoryURL,
        targetPrivateDir: URL = AppConfig.privateDirectoryURL,
        legacyLaunchAgent: URL = AppConfig.legacyLaunchAgentURL,
        newLaunchAgent: URL = AppConfig.launchAgentURL,
        newExecutablePath: String? = nil
    ) -> MigrationSummary {
        let fm = FileManager.default
        var summary = MigrationSummary()

        // 1. 迁移偏好设置、隐藏文件状态与自定义模板（不覆盖目标已有文件，不删旧目录）
        if fm.fileExists(atPath: sourceSupportDir.path) {
            try? fm.createDirectory(at: targetSupportDir, withIntermediateDirectories: true)

            let oldPrefs = sourceSupportDir.appendingPathComponent("preferences.json")
            let newPrefs = targetSupportDir.appendingPathComponent("preferences.json")
            if fm.fileExists(atPath: oldPrefs.path), !fm.fileExists(atPath: newPrefs.path) {
                if (try? fm.copyItem(at: oldPrefs, to: newPrefs)) != nil {
                    summary.migratedPreferences = true
                }
            }

            let oldHidden = sourceSupportDir.appendingPathComponent("hidden_files_state.json")
            let newHidden = targetSupportDir.appendingPathComponent("hidden_files_state.json")
            if fm.fileExists(atPath: oldHidden.path), !fm.fileExists(atPath: newHidden.path) {
                if (try? fm.copyItem(at: oldHidden, to: newHidden)) != nil {
                    summary.migratedHiddenState = true
                }
            }

            let oldTemplates = sourceSupportDir.appendingPathComponent("Templates", isDirectory: true)
            let newTemplates = targetSupportDir.appendingPathComponent("Templates", isDirectory: true)
            if let items = try? fm.contentsOfDirectory(at: oldTemplates, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]),
               !items.isEmpty {
                try? fm.createDirectory(at: newTemplates, withIntermediateDirectories: true)
                for src in items {
                    let dst = newTemplates.appendingPathComponent(src.lastPathComponent)
                    if !fm.fileExists(atPath: dst.path), (try? fm.copyItem(at: src, to: dst)) != nil {
                        summary.migratedTemplatesCount += 1
                    }
                }
            }
        }

        // 2. 迁移 0600 私有 API Key（严格维持 0700 目录与 0600 文件权限，不删旧文件）
        let oldKeyFile = sourcePrivateDir.appendingPathComponent("ai_api_key.secret")
        let newKeyFile = targetPrivateDir.appendingPathComponent("ai_api_key.secret")
        if fm.fileExists(atPath: oldKeyFile.path), !fm.fileExists(atPath: newKeyFile.path) {
            do {
                try fm.createDirectory(at: targetPrivateDir, withIntermediateDirectories: true)
                try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: targetPrivateDir.path)
                try fm.copyItem(at: oldKeyFile, to: newKeyFile)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: newKeyFile.path)
                summary.migratedAPIKey = true
            } catch {
                // 保持静默，不阻塞启动
            }
        }

        // 3. 迁移开机自启 LaunchAgent（替换为新版指向 SparkDot，并移除旧 plist 防止开机拉起旧版）
        if fm.fileExists(atPath: legacyLaunchAgent.path) {
            if !fm.fileExists(atPath: newLaunchAgent.path) {
                let execPath = newExecutablePath
                    ?? Bundle.main.executablePath
                    ?? "/Applications/\(AppConfig.appName).app/Contents/MacOS/\(AppConfig.appName)"
                let plist: [String: Any] = [
                    "Label": AppConfig.launchAgentLabel,
                    "ProgramArguments": [execPath],
                    "RunAtLoad": true,
                    "KeepAlive": false
                ]
                try? fm.createDirectory(at: newLaunchAgent.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
                   (try? data.write(to: newLaunchAgent, options: .atomic)) != nil {
                    summary.migratedLaunchAgent = true
                }
            }
            try? fm.removeItem(at: legacyLaunchAgent)
        }

        return summary
    }
}

/// 宿主 App 与沙盒 FinderSync 扩展之间的共享随机鉴权令牌（防范任意外部网页/进程伪造 sparkdot:// 调用）
enum IPCAuthToken {
    /// 宿主启动时确保随机令牌已生成并落盘（仅当前用户 0600 可读，沙盒扩展通过 entitlements 只读访问）
    @discardableResult
    static func ensureToken() -> String {
        if let existing = loadToken(), existing.count >= 32 {
            return existing
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token: String
        if status == errSecSuccess {
            token = bytes.map { String(format: "%02x", $0) }.joined()
        } else {
            token = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        }
        let fm = FileManager.default
        let dir = AppConfig.appSupportDirectoryURL
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let url = AppConfig.ipcTokenFileURL
        try? Data(token.utf8).write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return token
    }

    /// 读取共享鉴权令牌（宿主和沙盒扩展通用）
    static func loadToken() -> String? {
        guard let raw = try? String(contentsOf: AppConfig.ipcTokenFileURL, encoding: .utf8) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 32 ? trimmed : nil
    }

    /// 常量时间比对令牌，防止外部未授权调用
    static func isValid(_ candidate: String?) -> Bool {
        guard let candidate = candidate, !candidate.isEmpty,
              let expected = loadToken() else {
            return false
        }
        let a = Array(candidate.utf8)
        let b = Array(expected.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[i] ^ b[i]
        }
        return diff == 0
    }
}

struct BuiltinFileType {
    let title: String
    let defaultBaseName: String
    let ext: String
    let initialContent: String
    let isExecutable: Bool
    let sfSymbol: String

    static var defaults: [BuiltinFileType] {
        [
            BuiltinFileType(
                title: L("文本文档 (.txt)", "Plain Text (.txt)"),
                defaultBaseName: "未命名",
                ext: "txt",
                initialContent: "",
                isExecutable: false,
                sfSymbol: "doc.text"
            ),
            BuiltinFileType(
                title: "Markdown (.md)",
                defaultBaseName: "未命名",
                ext: "md",
                initialContent: "# \n",
                isExecutable: false,
                sfSymbol: "number.square"
            ),
            BuiltinFileType(
                title: "JSON (.json)",
                defaultBaseName: "未命名",
                ext: "json",
                initialContent: "{\n  \n}\n",
                isExecutable: false,
                sfSymbol: "curlybraces"
            ),
            BuiltinFileType(
                title: L("Shell 脚本 (.sh)", "Shell Script (.sh)"),
                defaultBaseName: "未命名",
                ext: "sh",
                initialContent: "#!/bin/bash\n\n",
                isExecutable: true,
                sfSymbol: "terminal"
            )
        ]
    }
}

/// 内置 Office（Word / Excel / PPT）与可选 iWork（Pages / Numbers / Keynote）空白模板定义
enum OfficeTemplateKind: String, CaseIterable {
    case docx
    case xlsx
    case pptx
    case pages
    case numbers
    case key

    static let officeCases: [OfficeTemplateKind] = [.docx, .xlsx, .pptx]
    static let iWorkCases: [OfficeTemplateKind] = [.pages, .numbers, .key]

    var isIWork: Bool {
        switch self {
        case .pages, .numbers, .key: return true
        case .docx, .xlsx, .pptx: return false
        }
    }

    var title: String {
        switch self {
        case .docx:    return L("Word 文档", "Word Document")
        case .xlsx:    return L("Excel 表格", "Excel Spreadsheet")
        case .pptx:    return L("PPT 演示文稿", "PowerPoint Presentation")
        case .pages:   return L("Pages 文稿", "Pages Document")
        case .numbers: return L("Numbers 表格", "Numbers Spreadsheet")
        case .key:     return L("Keynote 演示文稿", "Keynote Presentation")
        }
    }

    var defaultBaseName: String {
        switch self {
        case .docx:    return L("未命名文档", "Untitled")
        case .xlsx:    return L("未命名表格", "Untitled")
        case .pptx:    return L("未命名演示文稿", "Untitled")
        case .pages:   return L("未命名文稿", "Untitled")
        case .numbers: return L("未命名表格", "Untitled")
        case .key:     return L("未命名演示文稿", "Untitled")
        }
    }

    var templateFileName: String {
        "Blank.\(rawValue)"
    }

    var sfSymbol: String {
        switch self {
        case .docx:    return "doc.richtext"
        case .xlsx:    return "tablecells"
        case .pptx:    return "rectangle.on.rectangle.angled"
        case .pages:   return "doc.text.image"
        case .numbers: return "chart.bar.doc.horizontal"
        case .key:     return "play.rectangle"
        }
    }

    var iWorkAppName: String? {
        switch self {
        case .pages:   return "Pages"
        case .numbers: return "Numbers"
        case .key:     return "Keynote"
        case .docx, .xlsx, .pptx: return nil
        }
    }

    /// 兼容新版 iWork v16（Creator Studio：`com.apple.*`）与传统版（`com.apple.iWork.*`）
    var iWorkBundleIDs: [String] {
        switch self {
        case .pages:   return ["com.apple.Pages", "com.apple.iWork.Pages"]
        case .numbers: return ["com.apple.Numbers", "com.apple.iWork.Numbers"]
        case .key:     return ["com.apple.Keynote", "com.apple.iWork.Keynote"]
        case .docx, .xlsx, .pptx: return []
        }
    }

    var iWorkBundleID: String? {
        iWorkBundleIDs.first
    }

    /// 依次检查新旧 Bundle ID，返回本机实际命中的首个 Bundle ID 及应用路径
    func resolveInstalledIWorkApp(
        lookup: (String) -> URL?
    ) -> (bundleID: String, appURL: URL)? {
        for bid in iWorkBundleIDs {
            if let url = lookup(bid) {
                return (bid, url)
            }
        }
        return nil
    }
}

enum FileValidationError: LocalizedError, Equatable {
    case empty
    case invalidPath(String)
    case alreadyExists
    case parentIsFile

    var errorDescription: String? {
        switch self {
        case .empty:
            return ""
        case .invalidPath(let reason):
            return reason
        case .alreadyExists:
            return "目标文件或文件夹已存在，请换一个名称"
        case .parentIsFile:
            return "父级路径中存在同名文件，无法创建子目录"
        }
    }
}

enum FileCreationHelper {
    /// 严格校验用户输入的相对文件名（支持 sub/a.txt，放行 a..b.txt，拦截非法字符与路径穿越）
    static func validateRelativeFileName(_ rawInput: String, in directory: URL) -> Result<URL, FileValidationError> {
        let raw = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            return .failure(.empty)
        }
        if raw.hasPrefix("/") || raw.hasSuffix("/") {
            return .failure(.invalidPath("文件名不能以 / 开头或结尾"))
        }
        if raw.contains(":") || raw.contains("\0") {
            return .failure(.invalidPath("文件名不能包含冒号 : 或空字符"))
        }
        if raw.contains("//") {
            return .failure(.invalidPath("路径中不能包含连续的 //"))
        }

        let segments = raw.split(separator: "/", omittingEmptySubsequences: false)
        for seg in segments {
            let s = String(seg)
            if s.isEmpty || s == "." || s == ".." {
                return .failure(.invalidPath("路径段不能为 . 或 .."))
            }
        }

        let fm = FileManager.default
        var current = directory
        for i in 0..<(segments.count - 1) {
            current = current.appendingPathComponent(String(segments[i]))
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: current.path, isDirectory: &isDir), !isDir.boolValue {
                return .failure(.parentIsFile)
            }
        }

        let targetURL = directory.appendingPathComponent(raw)
        if fm.fileExists(atPath: targetURL.path) {
            return .failure(.alreadyExists)
        }
        return .success(targetURL)
    }

    /// 生成不重名的目标文件路径
    static func uniqueURL(in directory: URL, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        var candidate = directory.appendingPathComponent("\(baseName)\(suffix)")
        var index = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName) \(index)\(suffix)")
            index += 1
        }
        return candidate
    }

    /// 创建指定内容的文件（支持自动创建中间目录，支持设置可执行权限）
    @discardableResult
    static func createFile(at targetURL: URL, content: Data, executable: Bool = false) throws -> URL {
        let fm = FileManager.default
        let parentDir = targetURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: parentDir.path) {
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }
        try content.write(to: targetURL, options: .withoutOverwriting)
        if executable {
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: targetURL.path)
        }
        return targetURL
    }

    /// 从用户模板目录列出自定义模板文件
    static func listUserTemplates() -> [URL] {
        let fm = FileManager.default
        let dir = AppConfig.templatesDirectoryURL
        guard let items = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return items
            .filter { url in
                (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// 确保模板目录存在
    static func ensureTemplatesDirectory() {
        let fm = FileManager.default
        let dir = AppConfig.templatesDirectoryURL
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// 构造唤起宿主 App 的 URL（自动附带内部共享鉴权令牌）
    static func makeActionURL(action: String, queryItems: [URLQueryItem], includeAuthToken: Bool = true) -> URL? {
        var components = URLComponents()
        components.scheme = AppConfig.urlScheme
        components.host = action
        var items = queryItems
        if includeAuthToken,
           !items.contains(where: { $0.name == "token" }),
           let token = IPCAuthToken.loadToken() {
            items.append(URLQueryItem(name: "token", value: token))
        }
        components.queryItems = items
        return components.url
    }
}

/// 纯本机快捷操作陪伴计数器（仅存本机 UserDefaults 整数，零联网零遥测，用于在关于页与侧栏自然呈现省时价值）
enum SparkUsageCounter {
    static let storageKey = "sparkdot.localHelpfulActionsCount"
    static let didChangeNotification = Notification.Name("SparkDot.UsageCountDidChange")

    static func count(in defaults: UserDefaults = .standard) -> Int {
        max(0, defaults.integer(forKey: storageKey))
    }

    @discardableResult
    static func increment(by delta: Int = 1, in defaults: UserDefaults = .standard) -> Int {
        guard delta > 0 else { return count(in: defaults) }
        let next = max(0, defaults.integer(forKey: storageKey)) + delta
        defaults.set(next, forKey: storageKey)
        if defaults === UserDefaults.standard {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: didChangeNotification, object: nil)
            }
        }
        return next
    }
}
