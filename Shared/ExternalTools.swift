import Cocoa
import Foundation

enum ExternalToolCategory: String, Codable {
    case terminal
    case editor
    case aiCLI
}

enum ExternalToolKind: String, Codable {
    case app
    case terminalCLI
}

struct ExternalTool: Codable, Equatable {
    let id: String
    let name: String
    let category: ExternalToolCategory
    let kind: ExternalToolKind
    let targetPath: String
    let sfSymbol: String
    let cliCommand: String?
    let isCustom: Bool

    init(
        id: String,
        name: String,
        category: ExternalToolCategory,
        kind: ExternalToolKind,
        targetPath: String,
        sfSymbol: String,
        cliCommand: String? = nil,
        isCustom: Bool = false
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.kind = kind
        self.targetPath = targetPath
        self.sfSymbol = sfSymbol
        self.cliCommand = cliCommand
        self.isCustom = isCustom
    }
}

struct CustomAppEntry: Codable, Equatable {
    let id: String
    let name: String
    let category: ExternalToolCategory
    let appPath: String
}

struct FavoriteFolderEntry: Codable, Equatable, Identifiable {
    let id: String
    var name: String
    var path: String

    init(id: String = UUID().uuidString, name: String? = nil, path: String) {
        let normalized = FavoriteFolderManager.normalizePath(path)
        self.id = id
        self.path = normalized
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            self.name = trimmed
        } else {
            let localized = FileManager.default.displayName(atPath: normalized)
            let last = URL(fileURLWithPath: normalized).lastPathComponent
            if !localized.isEmpty && localized != "/" {
                self.name = localized
            } else {
                self.name = last.isEmpty || last == "/" ? normalized : last
            }
        }
    }

    /// 将家目录前缀缩写为 ~，用于设置页副标题展示
    var abbreviatedPath: String {
        let home = AppConfig.realHomeDirectoryURL.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}

enum FavoriteFolderManager {
    static let maxCount = 20

    static func normalizePath(_ rawPath: String) -> String {
        let expanded = (rawPath as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        var path = url.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    static func isFavorite(_ rawPath: String, in list: [FavoriteFolderEntry]) -> Bool {
        let norm = normalizePath(rawPath)
        return list.contains { normalizePath($0.path) == norm }
    }

    static func directoryExists(atPath rawPath: String, fileManager: FileManager = .default) -> Bool {
        let norm = normalizePath(rawPath)
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: norm, isDirectory: &isDir) && isDir.boolValue
    }

    /// 生成展示标题：当收藏列表中出现同名目录时，自动附带上一级父目录名避免混淆
    static func displayTitle(for entry: FavoriteFolderEntry, in list: [FavoriteFolderEntry]) -> String {
        let duplicateCount = list.filter { $0.name == entry.name }.count
        guard duplicateCount > 1 else { return entry.name }
        let parent = URL(fileURLWithPath: entry.path).deletingLastPathComponent().lastPathComponent
        if parent.isEmpty || parent == "/" {
            return entry.name
        }
        return "\(entry.name) (\(parent))"
    }

    /// 校验能否安全地将 source 移动/复制到 destinationDir（防止把父目录移入/复制到自身或其子目录造成无限递归）
    static func canTransfer(sourceURL: URL, toDestinationDir destDir: URL, isMove: Bool) -> (allowed: Bool, sameParent: Bool) {
        let srcPath = normalizePath(sourceURL.resolvingSymlinksInPath().path)
        let dstPath = normalizePath(destDir.resolvingSymlinksInPath().path)
        let srcParent = normalizePath(URL(fileURLWithPath: srcPath).deletingLastPathComponent().path)

        if srcPath == dstPath {
            return (false, true)
        }
        if dstPath.hasPrefix(srcPath + "/") {
            return (false, false)
        }
        if isMove && srcParent == dstPath {
            return (false, true)
        }
        return (true, srcParent == dstPath)
    }

    /// 若目标目录已存在同名项，自动生成「文件名 (2).ext」或「目录名 (2)」，绝不覆盖已有文件
    static func uniqueDestinationURL(in dirURL: URL, preferredName: String, fileManager: FileManager = .default) -> URL {
        let direct = dirURL.appendingPathComponent(preferredName)
        if !fileManager.fileExists(atPath: direct.path) {
            return direct
        }
        let nsName = preferredName as NSString
        let ext = nsName.pathExtension
        let stem = ext.isEmpty ? preferredName : nsName.deletingPathExtension
        for idx in 2...9999 {
            let candidateName = ext.isEmpty ? "\(stem) (\(idx))" : "\(stem) (\(idx)).\(ext)"
            let candidate = dirURL.appendingPathComponent(candidateName)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        let fallback = ext.isEmpty ? "\(stem)_\(Int(Date().timeIntervalSince1970))" : "\(stem)_\(Int(Date().timeIntervalSince1970)).\(ext)"
        return dirURL.appendingPathComponent(fallback)
    }

    @discardableResult
    static func addFolder(path rawPath: String, name: String? = nil, to list: inout [FavoriteFolderEntry]) -> (added: Bool, entry: FavoriteFolderEntry?, limitReached: Bool) {
        let norm = normalizePath(rawPath)
        guard !norm.isEmpty else { return (false, nil, false) }
        if let existing = list.first(where: { normalizePath($0.path) == norm }) {
            return (false, existing, false)
        }
        guard list.count < maxCount else {
            return (false, nil, true)
        }
        let entry = FavoriteFolderEntry(name: name, path: norm)
        list.append(entry)
        return (true, entry, false)
    }

    @discardableResult
    static func removeFolder(path rawPath: String, from list: inout [FavoriteFolderEntry]) -> Bool {
        let norm = normalizePath(rawPath)
        let before = list.count
        list.removeAll { normalizePath($0.path) == norm }
        return list.count != before
    }

    static func moveFolder(id: String, offset: Int, in list: inout [FavoriteFolderEntry]) -> Bool {
        guard let idx = list.firstIndex(where: { $0.id == id }) else { return false }
        let target = idx + offset
        guard target >= 0 && target < list.count && target != idx else { return false }
        let item = list.remove(at: idx)
        list.insert(item, at: target)
        return true
    }
}

/// 访达右键「剪切 / 移动粘贴到此处」跨沙盒暂存队列（自动过滤过期与已不存在的路径）
enum FinderCutBuffer {
    struct Payload: Codable, Equatable {
        let paths: [String]
        let createdAt: Double
    }

    static let expirationSeconds: TimeInterval = 30 * 60

    static var fileURL: URL {
        AppConfig.appSupportDirectoryURL.appendingPathComponent("cut_buffer.json")
    }

    static func save(paths: [String], to url: URL = fileURL, now: TimeInterval = Date().timeIntervalSince1970) {
        let normalized = Array(NSOrderedSet(array: paths.map { FavoriteFolderManager.normalizePath($0) }).compactMap { $0 as? String })
        guard !normalized.isEmpty else {
            clear(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let payload = Payload(paths: normalized, createdAt: now)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func loadPayload(
        from url: URL = fileURL,
        now: TimeInterval = Date().timeIntervalSince1970,
        fileManager: FileManager = .default
    ) -> Payload? {
        guard let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            return nil
        }
        if now - payload.createdAt > expirationSeconds {
            return nil
        }
        let valid = payload.paths.filter { fileManager.fileExists(atPath: $0) }
        guard !valid.isEmpty else { return nil }
        return Payload(paths: valid, createdAt: payload.createdAt)
    }

    static func loadValidPaths(
        from url: URL = fileURL,
        now: TimeInterval = Date().timeIntervalSince1970,
        fileManager: FileManager = .default
    ) -> [String] {
        return loadPayload(from: url, now: now, fileManager: fileManager)?.paths ?? []
    }

    /// 移动粘贴完成后按结果结算暂存队列：全部成功则清空，若有失败项则仅保留失败项供重试；若期间已被新剪切覆盖则不动新队列
    static func reconcileAfterMove(
        expectedCreatedAt: Double,
        remainingFailedPaths: [String],
        at url: URL = fileURL
    ) {
        if let data = try? Data(contentsOf: url),
           let current = try? JSONDecoder().decode(Payload.self, from: data),
           abs(current.createdAt - expectedCreatedAt) > 0.001 {
            return
        }
        let normalized = Array(
            NSOrderedSet(array: remainingFailedPaths.map { FavoriteFolderManager.normalizePath($0) })
                .compactMap { $0 as? String }
        )
        if normalized.isEmpty {
            clear(at: url)
        } else {
            save(paths: normalized, to: url, now: expectedCreatedAt)
        }
    }

    static func clear(at url: URL = fileURL) {
        try? FileManager.default.removeItem(at: url)
    }
}

/// 打包「干净 ZIP」（自动排除 .DS_Store 与 __MACOSX，保留相对路径结构、绝不覆盖已有同名包）
enum CleanZipHelper {
    enum BatchPlan: Equatable {
        case ready(workingDirectory: URL, relativePaths: [String], baseName: String)
        case tooSpreadOut
        case empty
    }

    static func preferredArchiveBaseName(for urls: [URL]) -> String {
        if urls.count == 1, let only = urls.first {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: only.path, isDirectory: &isDir), isDir.boolValue {
                return only.lastPathComponent
            }
            let stem = only.deletingPathExtension().lastPathComponent
            return stem.isEmpty ? only.lastPathComponent : stem
        }
        return L("归档", "Archive")
    }

    /// 规划多选打包方案：
    /// - 同目录单选/多选：直接在该目录打包
    /// - 跨目录多选（如列表视图展开子目录）：仅当共同父目录非根目录/主目录且比所有选中项父目录最多高 1 层时保留相对路径打包；
    ///   否则返回 .tooSpreadOut 提示用户，绝不静默漏文件也不把 ZIP 偷偷打到主目录
    static func resolveBatchPlan(
        for urls: [URL],
        homeDirectoryPath: String = AppConfig.realHomeDirectoryURL.path
    ) -> BatchPlan {
        // 规范化并去重（保持顺序）
        var uniqueNormalized: [String] = []
        var seen = Set<String>()
        for u in urls {
            let norm = FavoriteFolderManager.normalizePath(u.path)
            if !norm.isEmpty && seen.insert(norm).inserted {
                uniqueNormalized.append(norm)
            }
        }
        guard !uniqueNormalized.isEmpty else { return .empty }

        // 过滤已被选中父目录包含的子项（例如列表视图同时勾选 folder 和 folder/a.txt）
        let prunedPaths = uniqueNormalized.filter { candidate in
            !uniqueNormalized.contains { other in
                other != candidate && candidate.hasPrefix(other == "/" ? "/" : other + "/")
            }
        }
        let targetURLs = prunedPaths.map { URL(fileURLWithPath: $0) }
        if targetURLs.count == 1, let only = targetURLs.first {
            return .ready(
                workingDirectory: only.deletingLastPathComponent(),
                relativePaths: [only.lastPathComponent],
                baseName: preferredArchiveBaseName(for: [only])
            )
        }

        let parentPaths = targetURLs.map { FavoriteFolderManager.normalizePath($0.deletingLastPathComponent().path) }
        if Set(parentPaths).count == 1, let sameParent = parentPaths.first {
            return .ready(
                workingDirectory: URL(fileURLWithPath: sameParent, isDirectory: true),
                relativePaths: targetURLs.map(\.lastPathComponent),
                baseName: preferredArchiveBaseName(for: targetURLs)
            )
        }

        // 跨目录多选：求最长共同父目录
        let parentComponentsList = parentPaths.map { URL(fileURLWithPath: $0).pathComponents }
        guard var commonComponents = parentComponentsList.first else { return .empty }
        for comps in parentComponentsList.dropFirst() {
            var matched: [String] = []
            for (a, b) in zip(commonComponents, comps) {
                if a == b { matched.append(a) } else { break }
            }
            commonComponents = matched
        }
        guard !commonComponents.isEmpty else { return .tooSpreadOut }

        let commonURL = NSURL.fileURL(withPathComponents: commonComponents) ?? URL(fileURLWithPath: "/")
        let commonPath = FavoriteFolderManager.normalizePath(commonURL.path)
        let normHome = FavoriteFolderManager.normalizePath(homeDirectoryPath)
        let forbiddenCommonDirs: Set<String> = ["/", "/Users", "/Volumes", normHome]
        if forbiddenCommonDirs.contains(commonPath) {
            return .tooSpreadOut
        }

        // 共同父目录比任意选中项的父目录高出两层及以上时，不硬打
        let maxParentDepthDiff = parentComponentsList.map { $0.count - commonComponents.count }.max() ?? 0
        if maxParentDepthDiff >= 2 {
            return .tooSpreadOut
        }

        let prefix = commonPath + "/"
        var relPaths: [String] = []
        for path in prunedPaths {
            guard path.hasPrefix(prefix) else { return .tooSpreadOut }
            relPaths.append(String(path.dropFirst(prefix.count)))
        }
        return .ready(
            workingDirectory: URL(fileURLWithPath: commonPath, isDirectory: true),
            relativePaths: relPaths,
            baseName: preferredArchiveBaseName(for: targetURLs)
        )
    }

    static func zipArguments(outputZipPath: String, relativeNames: [String]) -> [String] {
        // 系统 bsdtar 显式设置 UTF-8 标记，避免其他解压工具按旧编码显示中文名。
        // ./ 也防止以 @ 开头的文件被当成已有归档展开。只去掉条目名的前缀，保留链接目标。
        let args = [
            "--format", "zip", "--options", "zip:hdrcharset=UTF-8",
            "--no-mac-metadata", "--no-xattrs", "--no-acls", "--no-fflags",
            "--exclude", ".DS_Store", "--exclude", "__MACOSX",
            "-s", #",^\./,,S"#, "-cf", outputZipPath, "--"
        ]
        return args + relativeNames.map { $0.hasPrefix("./") ? $0 : "./" + $0 }
    }

    static func createArchive(in directory: URL, relativeNames: [String], output: URL) throws {
        let fm = FileManager.default
        let staging = directory.appendingPathComponent(".sparkdot-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }
        let temp = staging.appendingPathComponent("archive.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.currentDirectoryURL = directory
        process.arguments = zipArguments(outputZipPath: temp.path, relativeNames: relativeNames)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        // 边压缩边读，防止大量报错填满管道导致进程无法退出。
        var detail = Data()
        while true {
            let bytes = errors.fileHandleForReading.availableData
            if bytes.isEmpty { break }
            if detail.count < 2048 { detail.append(bytes.prefix(2048 - detail.count)) }
        }
        process.waitUntilExit()
        let size = try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard process.terminationStatus == 0, (size ?? 0) > 22 else {
            let fallback = L("没有可打包的文件，请检查所选文件和读取权限。", "No files archived. Check your selection and read permissions.")
            throw NSError(domain: "SparkDot.Archive", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: detail.isEmpty ? fallback : String(decoding: detail, as: UTF8.self)])
        }
        try fm.moveItem(at: temp, to: output)
    }
}

/// 检测同时处于启用状态（+）的其他第三方 FinderSync 扩展，帮助排查访达右键菜单互相顶掉的问题
enum FinderExtensionConflictDetector {
    static func parseConflictingExtensions(from pluginkitOutput: String) -> [String] {
        var names: [String] = []
        var seen = Set<String>()

        for rawLine in pluginkitOutput.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("+") else { continue }
            let rest = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
            let columns = rest.components(separatedBy: "\t").filter { !$0.isEmpty }
            guard let idCol = columns.first else { continue }

            let bundleID = idCol.components(separatedBy: "(").first?.trimmingCharacters(in: .whitespaces) ?? idCol
            if bundleID == AppConfig.extensionBundleID
                || bundleID == AppConfig.legacyExtensionBundleID
                || bundleID.hasPrefix("com.apple.") {
                continue
            }

            var displayName = bundleID
            if let pathCol = columns.last, pathCol.hasPrefix("/") {
                let components = URL(fileURLWithPath: pathCol).pathComponents
                if let appComponent = components.last(where: { $0.hasSuffix(".app") }) {
                    let appName = String(appComponent.dropLast(4))
                    if !appName.isEmpty {
                        displayName = appName
                    }
                }
            }
            if seen.insert(displayName).inserted {
                names.append(displayName)
            }
        }
        return names
    }
}

// 预览和访达扩展共享同一份顺序。持久化字符串便于旧版本忽略新增条目。
enum FinderCommand: String, Hashable {
    case path, create, open, favorites, ai, capture, windows, copy, inspect, hidden, ocr, batchImages, cut, zip

    var option: WritableKeyPath<MenuVisibility, Bool> {
        switch self {
        case .path: return \.showCopyPath
        case .create: return \.showNewFile
        case .open: return \.showOpenWith
        case .favorites: return \.showFavoriteFolders
        case .ai: return \.showAIAssistant
        case .capture: return \.showSmartCapture
        case .windows: return \.showWindowArrange
        case .copy: return \.showMoreCopy
        case .inspect: return \.showFileInspector
        case .hidden: return \.showToggleHiddenFiles
        case .ocr: return \.showOCR
        case .batchImages: return \.showBatchImages
        case .cut: return \.showCutAndMove
        case .zip: return \.showCleanZip
        }
    }
}

enum FinderGroup: String, CaseIterable {
    case background, backgroundMore, selection, selectionMore
    var commands: [FinderCommand] {
        switch self {
        case .background: return [.path, .create, .open, .favorites, .ai, .capture]
        case .backgroundMore: return [.windows, .copy, .inspect, .hidden]
        case .selection: return [.path, .create, .ocr, .copy, .open, .favorites, .ai, .batchImages]
        case .selectionMore: return [.cut, .zip, .inspect]
        }
    }
}

struct MenuVisibility: Codable, Equatable {
    var showSmartCapture: Bool
    var finderOrder: [String: [String]]?

    func ordered(_ group: FinderGroup) -> [FinderCommand] {
        var remaining = group.commands
        var result: [FinderCommand] = []
        for name in finderOrder?[group.rawValue] ?? [] {
            if let i = remaining.firstIndex(where: { $0.rawValue == name }) {
                result.append(remaining.remove(at: i))
            }
        }
        return result + remaining
    }

    func visible(_ group: FinderGroup, image: Bool, ai: Bool, tools: Bool) -> [FinderCommand] {
        ordered(group).filter {
            guard self[keyPath: $0.option] else { return false }
            switch $0 {
            case .ocr, .batchImages: return image
            case .ai: return ai
            case .open: return tools
            default: return true
            }
        }
    }

    // 只重排当前显示的项，不改变暂时隐藏的项目在原菜单中的位置。
    mutating func reorder(_ group: FinderGroup, visible: [FinderCommand]) {
        let before = ordered(group)
        let set = Set(visible)
        guard visible.count == set.count, set.isSubset(of: before) else { return }
        var i = 0
        let next = before.map { item -> String in
            guard set.contains(item) else { return item.rawValue }
            defer { i += 1 }
            return visible[i].rawValue
        }
        var order = finderOrder ?? [:]
        order[group.rawValue] = next
        finderOrder = order
    }

    var showCopyPath: Bool
    var showNewFile: Bool
    var showOCR: Bool
    var showBatchImages: Bool
    var showMoreCopy: Bool
    var showOpenWith: Bool
    var showWindowArrange: Bool
    var showToggleHiddenFiles: Bool
    var showAIAssistant: Bool
    var showFileInspector: Bool
    var showFavoriteFolders: Bool
    var showCutAndMove: Bool
    var showCleanZip: Bool

    init(
        showCopyPath: Bool = true,
        showNewFile: Bool = true,
        showOCR: Bool = true,
        showBatchImages: Bool = true,
        showMoreCopy: Bool = true,
        showOpenWith: Bool = true,
        showWindowArrange: Bool = true,
        showToggleHiddenFiles: Bool = true,
        showAIAssistant: Bool = true,
        showFileInspector: Bool = true,
        showFavoriteFolders: Bool = true,
        showCutAndMove: Bool = true,
        showCleanZip: Bool = true
    ) {
        self.showCopyPath = showCopyPath
        self.showNewFile = showNewFile
        self.showSmartCapture = showOCR
        self.showOCR = showOCR
        self.showBatchImages = showBatchImages
        self.showMoreCopy = showMoreCopy
        self.showOpenWith = showOpenWith
        self.showWindowArrange = showWindowArrange
        self.showToggleHiddenFiles = showToggleHiddenFiles
        self.showAIAssistant = showAIAssistant
        self.showFileInspector = showFileInspector
        self.showFavoriteFolders = showFavoriteFolders
        self.showCutAndMove = showCutAndMove
        self.showCleanZip = showCleanZip
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showCopyPath = try c.decodeIfPresent(Bool.self, forKey: .showCopyPath) ?? true
        showNewFile = try c.decodeIfPresent(Bool.self, forKey: .showNewFile) ?? true
        showOCR = try c.decodeIfPresent(Bool.self, forKey: .showOCR) ?? true
        showBatchImages = try c.decodeIfPresent(Bool.self, forKey: .showBatchImages) ?? true
        showSmartCapture = try c.decodeIfPresent(Bool.self, forKey: .showSmartCapture) ?? showOCR
        finderOrder = try c.decodeIfPresent([String: [String]].self, forKey: .finderOrder)
        showMoreCopy = try c.decodeIfPresent(Bool.self, forKey: .showMoreCopy) ?? true
        showOpenWith = try c.decodeIfPresent(Bool.self, forKey: .showOpenWith) ?? true
        showWindowArrange = try c.decodeIfPresent(Bool.self, forKey: .showWindowArrange) ?? true
        showToggleHiddenFiles = try c.decodeIfPresent(Bool.self, forKey: .showToggleHiddenFiles) ?? true
        showAIAssistant = try c.decodeIfPresent(Bool.self, forKey: .showAIAssistant) ?? true
        showFileInspector = try c.decodeIfPresent(Bool.self, forKey: .showFileInspector) ?? true
        showFavoriteFolders = try c.decodeIfPresent(Bool.self, forKey: .showFavoriteFolders) ?? true
        showCutAndMove = try c.decodeIfPresent(Bool.self, forKey: .showCutAndMove) ?? true
        showCleanZip = try c.decodeIfPresent(Bool.self, forKey: .showCleanZip) ?? true
    }

    static let allEnabled = MenuVisibility()
}

/// 访达隐藏文件（AppleShowAllFiles）读写与跨沙盒状态同步工具
enum FinderHiddenFilesHelper {
    private static let finderDomain = "com.apple.finder" as CFString
    private static let key = "AppleShowAllFiles" as CFString

    static var stateFileURL: URL {
        AppConfig.appSupportDirectoryURL.appendingPathComponent("hidden_files_state.json")
    }

    static func parsePreferenceValue(_ raw: Any?) -> Bool? {
        guard let raw = raw else { return nil }
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        if let s = raw as? String {
            switch s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        }
        return nil
    }

    /// 宿主 App 读取系统真实状态，并同步缓存供沙盒扩展读取
    static func readSystemStateAndSyncCache() -> Bool {
        CFPreferencesAppSynchronize(finderDomain)
        let raw = CFPreferencesCopyAppValue(key, finderDomain)
        let shown = parsePreferenceValue(raw) ?? false
        saveCachedState(shown)
        return shown
    }

    /// 沙盒扩展读取当前状态：优先尝试读取系统实时偏好，失败或为空时回退共享缓存
    static func readStateForExtension() -> Bool {
        CFPreferencesAppSynchronize(finderDomain)
        if let raw = CFPreferencesCopyAppValue(key, finderDomain),
           let parsed = parsePreferenceValue(raw) {
            return parsed
        }
        return loadCachedState()
    }

    static func saveCachedState(_ shown: Bool) {
        try? FileManager.default.createDirectory(at: AppConfig.appSupportDirectoryURL, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: ["showHiddenFiles": shown]) {
            try? data.write(to: stateFileURL, options: .atomic)
        }
    }

    static func loadCachedState() -> Bool {
        guard let data = try? Data(contentsOf: stateFileURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let shown = obj["showHiddenFiles"] as? Bool else {
            return false
        }
        return shown
    }
}

/// 老版本的截图快捷键选项（只用来读老用户的设置，新设置存在 customHotkeys 里）
enum CaptureShortcutPreset: String, Codable, CaseIterable {
    case optionS = "optionS"
    case ctrlCmdA = "ctrlCmdA"
    case ctrlOptionS = "ctrlOptionS"
    case shiftCmd2 = "shiftCmd2"
    case disabled = "disabled"

    var combo: HotkeyCombo? {
        switch self {
        case .optionS:     return HotkeyCombo(keyCode: 1, modifiers: HotkeyCombo.option)
        case .ctrlCmdA:    return HotkeyCombo(keyCode: 0, modifiers: HotkeyCombo.control | HotkeyCombo.command)
        case .ctrlOptionS: return HotkeyCombo(keyCode: 1, modifiers: HotkeyCombo.control | HotkeyCombo.option)
        case .shiftCmd2:   return HotkeyCombo(keyCode: 19, modifiers: HotkeyCombo.shift | HotkeyCombo.command)
        case .disabled:    return nil
        }
    }
}

enum AIProviderPreset: String, Codable, CaseIterable {
    case deepseek = "deepseek"
    case openai = "openai"
    case volcengineArk = "volcengineArk"
    case qwen = "qwen"
    case gemini = "gemini"
    case ollama = "ollama"
    case custom = "custom"

    var displayTitle: String {
        switch self {
        case .deepseek:      return L("DeepSeek（推荐 · V4.1-Flash 原生多模态）", "DeepSeek (Recommended · Native Vision)")
        case .openai:        return L("OpenAI（GPT-5 / GPT-6 系列）", "OpenAI (GPT-5 / GPT-6)")
        case .volcengineArk: return L("火山方舟（豆包 Doubao-Seed 2.0）", "Volcengine Ark (Doubao-Seed 2.0)")
        case .qwen:          return L("阿里云百炼（通义千问 Qwen3 / Qwen4）", "Alibaba DashScope (Qwen3 / Qwen4)")
        case .gemini:        return L("Google Gemini（OpenAI 兼容端点）", "Google Gemini (OpenAI Compatible)")
        case .ollama:        return L("本地 Ollama（免费离线 · 免 Key）", "Local Ollama (Free Offline · No Key)")
        case .custom:        return L("自定义 OpenAI 兼容接口（中转站 / OpenRouter）", "Custom OpenAI-Compatible Endpoint")
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .deepseek:      return "https://api.deepseek.com"
        case .openai:        return "https://api.openai.com/v1"
        case .volcengineArk: return "https://ark.cn-beijing.volces.com/api/v3"
        case .qwen:          return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .gemini:        return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .ollama:        return "http://localhost:11434/v1"
        case .custom:        return ""
        }
    }

    var recommendedModels: [String] {
        switch self {
        case .deepseek:      return ["deepseek-flash", "deepseek-v4-pro"]
        case .openai:        return ["gpt-6-luna", "gpt-5-mini", "gpt-6.2-sol"]
        case .volcengineArk: return ["doubao-seed-2.0-lite", "doubao-seed-2.0-pro", "doubao-seed-2.1-turbo"]
        case .qwen:          return ["qwen-plus", "qwen3.8-flash", "qwen4-max"]
        case .gemini:        return ["gemini-2.5-flash", "gemini-2.5-pro"]
        case .ollama:        return ["qwen3:8b", "qwen2.5:7b", "llama3.2"]
        case .custom:        return []
        }
    }

    var defaultModel: String {
        recommendedModels.first ?? ""
    }

    var requiresAPIKey: Bool {
        self != .ollama
    }

    var modelPlaceholder: String {
        switch self {
        case .volcengineArk: return L("选择模型或填入推理接入点 ID（ep-...）", "Pick a model or enter Endpoint ID (ep-...)")
        case .ollama:        return L("例如 qwen3:8b / qwen2.5:7b", "e.g. qwen3:8b / qwen2.5:7b")
        default:             return L(
            "可下拉选择或手输任意模型名（如 \(defaultModel.isEmpty ? "deepseek-flash" : defaultModel)）",
            "Select or type any model ID (e.g. \(defaultModel.isEmpty ? "deepseek-flash" : defaultModel))"
        )
        }
    }
}

enum AIEngineMode: String, Codable, CaseIterable {
    case api = "api"
    case localCLI = "localCLI"

    var displayTitle: String {
        switch self {
        case .api:      return L("自己填 API Key", "API Key")
        case .localCLI: return L("本机命令行工具（免 Key）", "Local CLI (No Key)")
        }
    }
}

enum LocalAICLIProvider: String, Codable, CaseIterable {
    case agy = "agy"
    case claude = "claude"
    case codex = "codex"
    case gemini = "gemini"

    var displayTitle: String {
        switch self {
        case .agy:    return L("Antigravity CLI (agy · 反重力订阅)", "Antigravity CLI (agy)")
        case .claude: return L("Claude Code CLI (claude · Claude 订阅)", "Claude Code CLI (claude)")
        case .codex:  return L("Codex CLI (codex · ChatGPT/Codex 订阅)", "Codex CLI (codex)")
        case .gemini: return L("Gemini CLI (gemini · Google 账号)", "Gemini CLI (gemini)")
        }
    }

    var shortName: String {
        switch self {
        case .agy:    return "Antigravity (agy)"
        case .claude: return "Claude Code"
        case .codex:  return "Codex CLI"
        case .gemini: return "Gemini CLI"
        }
    }

    var binaryName: String { rawValue }
}

struct AIConfig: Codable, Equatable {
    var enabled: Bool
    var mode: AIEngineMode
    var preset: AIProviderPreset
    var baseURL: String
    var model: String
    var visionEnabled: Bool
    /// 仅存储“是否已保存 Key”的布尔状态供 UI 与沙盒扩展判断，真实密钥独立存于 0600 私有凭据库
    var hasAPIKey: Bool
    /// 本机官方 CLI 订阅模式配置
    var localCLI: LocalAICLIProvider
    var localCLIPath: String?

    init(
        enabled: Bool = false,
        mode: AIEngineMode = .api,
        preset: AIProviderPreset = .deepseek,
        baseURL: String = AIProviderPreset.deepseek.defaultBaseURL,
        model: String = AIProviderPreset.deepseek.defaultModel,
        visionEnabled: Bool = false,
        hasAPIKey: Bool = false,
        localCLI: LocalAICLIProvider = .agy,
        localCLIPath: String? = nil
    ) {
        self.enabled = enabled
        self.mode = mode
        self.preset = preset
        self.baseURL = baseURL
        self.model = model
        self.visionEnabled = visionEnabled
        self.hasAPIKey = hasAPIKey
        self.localCLI = localCLI
        self.localCLIPath = localCLIPath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        mode = try c.decodeIfPresent(AIEngineMode.self, forKey: .mode) ?? .api
        preset = try c.decodeIfPresent(AIProviderPreset.self, forKey: .preset) ?? .deepseek
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? preset.defaultBaseURL
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? preset.defaultModel
        visionEnabled = try c.decodeIfPresent(Bool.self, forKey: .visionEnabled) ?? false
        hasAPIKey = try c.decodeIfPresent(Bool.self, forKey: .hasAPIKey) ?? false
        localCLI = try c.decodeIfPresent(LocalAICLIProvider.self, forKey: .localCLI) ?? .agy
        localCLIPath = try c.decodeIfPresent(String.self, forKey: .localCLIPath)
    }

    var isReady: Bool {
        guard enabled else { return false }
        switch mode {
        case .api:
            let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedURL.isEmpty, !trimmedModel.isEmpty else { return false }
            return !preset.requiresAPIKey || hasAPIKey
        case .localCLI:
            let path = (localCLIPath ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return !path.isEmpty
        }
    }

    var activeDisplayName: String {
        switch mode {
        case .api:      return model.isEmpty ? preset.rawValue : model
        case .localCLI: return localCLI.shortName
        }
    }

    static let `default` = AIConfig()
}

struct UserPreferences: Codable, Equatable {
    var preferredTerminalID: String?
    var customApps: [CustomAppEntry]
    var windowHotkeysEnabled: Bool?
    var windowGap: Double?
    var menuVisibility: MenuVisibility?
    var captureShortcut: CaptureShortcutPreset?
    var autoCheckUpdates: Bool?
    var lastNotifiedVersion: String?
    var lastUpdateCheckTimestamp: Double?
    var aiConfig: AIConfig?
    var appLanguage: AppLanguage?
    var autoCopyOCRResult: Bool?
    /// 用户自己录的截图 / 提字 / 翻译快捷键，键是 HotkeyAction.rawValue（没有记录就用默认值）
    var customHotkeys: [String: HotkeyBinding]?
    /// 快捷键 / 菜单框选提字后只复制文字、不弹编辑窗（nil 表示默认开启，直接复制不弹窗）
    var ocrCopyOnly: Bool?
    /// 右键「在此处打开」勾选的软件 ID 列表（nil 表示默认只勾 1 个终端 + 1 个编辑器，最多 5 个）
    var enabledOpenWithToolIDs: [String]?
    /// 「新建文件」是否显示 Pages / Numbers / Keynote（默认关闭，设置中可开）
    var showIWorkTemplates: Bool?
    /// 常用文件夹收藏列表（支持在访达右键直达打开、快速移动/复制与菜单栏快捷打开）
    var favoriteFolders: [FavoriteFolderEntry]?
    /// 刘海屏第二排毛玻璃胶囊菜单栏收纳配置
    var menuBarOrganizer: MenuBarOrganizerConfig?

    init(
        preferredTerminalID: String? = nil,
        customApps: [CustomAppEntry] = [],
        windowHotkeysEnabled: Bool? = false,
        windowGap: Double? = 8.0,
        menuVisibility: MenuVisibility? = .allEnabled,
        captureShortcut: CaptureShortcutPreset? = .ctrlCmdA,
        autoCheckUpdates: Bool? = true,
        lastNotifiedVersion: String? = nil,
        lastUpdateCheckTimestamp: Double? = nil,
        aiConfig: AIConfig? = nil,
        appLanguage: AppLanguage? = nil,
        autoCopyOCRResult: Bool? = false,
        customHotkeys: [String: HotkeyBinding]? = nil,
        ocrCopyOnly: Bool? = nil,
        enabledOpenWithToolIDs: [String]? = nil,
        showIWorkTemplates: Bool? = false,
        favoriteFolders: [FavoriteFolderEntry]? = nil,
        menuBarOrganizer: MenuBarOrganizerConfig? = nil
    ) {
        self.preferredTerminalID = preferredTerminalID
        self.customApps = customApps
        self.windowHotkeysEnabled = windowHotkeysEnabled
        self.windowGap = windowGap
        self.menuVisibility = menuVisibility
        self.captureShortcut = captureShortcut
        self.autoCheckUpdates = autoCheckUpdates
        self.lastNotifiedVersion = lastNotifiedVersion
        self.lastUpdateCheckTimestamp = lastUpdateCheckTimestamp
        self.aiConfig = aiConfig
        self.appLanguage = appLanguage
        self.autoCopyOCRResult = autoCopyOCRResult
        self.customHotkeys = customHotkeys
        self.ocrCopyOnly = ocrCopyOnly
        self.enabledOpenWithToolIDs = enabledOpenWithToolIDs
        self.showIWorkTemplates = showIWorkTemplates
        self.favoriteFolders = favoriteFolders
        self.menuBarOrganizer = menuBarOrganizer
    }

    var effectiveWindowGap: CGFloat {
        let raw = windowGap ?? 8.0
        return CGFloat(min(max(raw, 0.0), 24.0))
    }

    var effectiveMenuVisibility: MenuVisibility {
        menuVisibility ?? .allEnabled
    }

    var effectiveCaptureShortcut: CaptureShortcutPreset {
        captureShortcut ?? .ctrlCmdA
    }

    var effectiveAutoCheckUpdates: Bool {
        autoCheckUpdates ?? true
    }

    var effectiveAIConfig: AIConfig {
        aiConfig ?? .default
    }

    var effectiveAppLanguage: AppLanguage {
        appLanguage ?? .system
    }

    var effectiveAutoCopyOCRResult: Bool {
        autoCopyOCRResult ?? false
    }

    /// 某个功能当前生效的快捷键；nil 表示被关闭
    func effectiveHotkey(_ action: HotkeyAction) -> HotkeyCombo? {
        if let binding = customHotkeys?[action.rawValue] { return binding.combo }
        // 只有主动指定后才占用剪贴板快捷键。
        if action == .clipboard { return nil }
        // 菜单栏收纳开启时默认启用 ⌃⌘B 一键呼出，未开启收纳时不额外占用全局热键
        if action == .menuBar {
            return effectiveMenuBarOrganizer.enabled ? action.defaultCombo : nil
        }
        // 老用户在旧版下拉框里选过的截图快捷键继续有效
        if action == .capture { return effectiveCaptureShortcut.combo }
        // 旧版选“关闭”会把提字、翻译一起关掉，升级后不能偷偷重新占用 ⌃⌘S / ⌃⌥T
        if captureShortcut == .disabled { return nil }
        return action.defaultCombo
    }

    /// 第一次在新设置页改快捷键时，把旧版下拉框的选择原样写进 customHotkeys，之后只看新格式
    private mutating func migrateLegacyCaptureShortcut() {
        guard captureShortcut != nil else { return }
        var all = customHotkeys ?? [:]
        for action in HotkeyAction.allCases where all[action.rawValue] == nil {
            all[action.rawValue] = HotkeyBinding(combo: effectiveHotkey(action))
        }
        customHotkeys = all
        captureShortcut = nil
    }

    /// 所有开着的快捷键
    var effectiveHotkeys: [HotkeyAction: HotkeyCombo] {
        var result: [HotkeyAction: HotkeyCombo] = [:]
        for action in HotkeyAction.allCases {
            if let combo = effectiveHotkey(action) { result[action] = combo }
        }
        return result
    }

    mutating func setHotkey(_ combo: HotkeyCombo?, for action: HotkeyAction) {
        migrateLegacyCaptureShortcut()
        var all = customHotkeys ?? [:]
        all[action.rawValue] = HotkeyBinding(combo: combo)
        customHotkeys = all
    }

    mutating func resetHotkey(_ action: HotkeyAction) {
        migrateLegacyCaptureShortcut()
        customHotkeys?[action.rawValue] = nil
        if action == .capture { captureShortcut = nil }
    }

    var effectiveOCRCopyOnly: Bool {
        ocrCopyOnly ?? true
    }

    var effectiveShowIWorkTemplates: Bool {
        showIWorkTemplates ?? false
    }

    var effectiveFavoriteFolders: [FavoriteFolderEntry] {
        favoriteFolders ?? []
    }

    var effectiveMenuBarOrganizer: MenuBarOrganizerConfig {
        menuBarOrganizer ?? .default
    }

    static let empty = UserPreferences()
}

enum ExternalToolManager {
    static let maxOpenWithMenuTools = 5

    /// 当用户尚未手动挑选「在此处打开」软件时，默认选中本机已安装的 1 个终端 + 1 个主力编辑器
    static func defaultSelectedOpenWithToolIDs(from tools: [ExternalTool], preferences: UserPreferences) -> [String] {
        var ids: [String] = []
        if let term = resolvePreferredTerminal(from: tools, prefs: preferences) {
            ids.append(term.id)
        } else if let firstTerm = tools.first(where: { $0.category == .terminal }) {
            ids.append(firstTerm.id)
        }
        if let editor = rankedEditors(from: tools).first {
            ids.append(editor.id)
        }
        return Array(ids.prefix(maxOpenWithMenuTools))
    }

    /// 默认挑编辑器时的常用程度排序（只影响默认勾选，不改设置页里的列表顺序）
    static let editorDefaultPriority: [String] = [
        "vscode", "cursor", "zed", "sublime", "windsurf", "trae", "antigravity",
        "idea", "pycharm", "goland", "webstorm", "rubymine", "obsidian", "typora"
    ]

    static func rankedEditors(from tools: [ExternalTool]) -> [ExternalTool] {
        let editors = tools.filter { $0.category == .editor }
        func rank(_ t: ExternalTool) -> Int {
            editorDefaultPriority.firstIndex(of: t.id) ?? (t.isCustom ? -1 : editorDefaultPriority.count)
        }
        return editors.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// 1.3.1 及以前右键会列出全部工具。老用户升级后第一次启动时，按原来的样子挑 5 个勾上，
    /// 终端、AI 命令行、编辑器都留到，免得升级后发现常用的软件不见了。
    static func legacyUpgradeOpenWithToolIDs(from tools: [ExternalTool], preferences: UserPreferences) -> [String] {
        var ids: [String] = []
        func add(_ t: ExternalTool?) {
            guard let t = t, !ids.contains(t.id), ids.count < maxOpenWithMenuTools else { return }
            ids.append(t.id)
        }
        let terminals = tools.filter { $0.category == .terminal }
        let aiCLIs = tools.filter { $0.category == .aiCLI }
        let editors = rankedEditors(from: tools)
        add(resolvePreferredTerminal(from: tools, prefs: preferences) ?? terminals.first)
        aiCLIs.prefix(2).forEach { add($0) }
        editors.prefix(2).forEach { add($0) }
        terminals.forEach { add($0) }
        aiCLIs.forEach { add($0) }
        editors.forEach { add($0) }
        // 按检测列表的自然顺序存，跟设置页保持一致
        return tools.map(\.id).filter { ids.contains($0) }
    }

    /// 还没有勾选记录时写一份明确的勾选：老用户按原来的样子挑 5 个，新用户 1 个终端加 1 个编辑器。
    /// 只在主程序拿到最新工具列表后调用一次，之后以用户在设置里的勾选为准。
    @discardableResult
    static func settleOpenWithSelectionIfNeeded(tools: [ExternalTool], isUpgradeFromOlderVersion: Bool) -> Bool {
        var prefs = loadPreferences()
        guard prefs.enabledOpenWithToolIDs == nil, !tools.isEmpty else { return false }
        prefs.enabledOpenWithToolIDs = isUpgradeFromOlderVersion
            ? legacyUpgradeOpenWithToolIDs(from: tools, preferences: prefs)
            : defaultSelectedOpenWithToolIDs(from: tools, preferences: prefs)
        savePreferences(prefs)
        return true
    }

    /// 返回当前应在右键「在此处打开」中展示的软件列表（严格遵循设置勾选，最多 5 个）
    static func resolveMenuOpenWithTools(from tools: [ExternalTool], preferences: UserPreferences) -> [ExternalTool] {
        let selectedIDs: Set<String>
        if let explicit = preferences.enabledOpenWithToolIDs {
            selectedIDs = Set(explicit)
        } else {
            selectedIDs = Set(defaultSelectedOpenWithToolIDs(from: tools, preferences: preferences))
        }
        guard !selectedIDs.isEmpty else { return [] }

        let preferredTermID = resolvePreferredTerminal(from: tools, prefs: preferences)?.id
        var terminals = tools.filter { $0.category == .terminal && selectedIDs.contains($0.id) }
        if let pid = preferredTermID, let idx = terminals.firstIndex(where: { $0.id == pid }), idx > 0 {
            let pref = terminals.remove(at: idx)
            terminals.insert(pref, at: 0)
        }
        let aiCLIs = tools.filter { $0.category == .aiCLI && selectedIDs.contains($0.id) }
        let editors = tools.filter { $0.category == .editor && selectedIDs.contains($0.id) }
        return Array((terminals + aiCLIs + editors).prefix(maxOpenWithMenuTools))
    }
    static var cacheFileURL: URL {
        AppConfig.appSupportDirectoryURL.appendingPathComponent("tools.json")
    }

    static var iconsDirectoryURL: URL {
        AppConfig.appSupportDirectoryURL.appendingPathComponent("icons", isDirectory: true)
    }

    static var preferencesFileURL: URL {
        AppConfig.appSupportDirectoryURL.appendingPathComponent("preferences.json")
    }

    static func cachedIconURL(for toolID: String) -> URL {
        iconsDirectoryURL.appendingPathComponent("\(toolID).png")
    }

    /// 探测本机已安装的官方 AI CLI 路径（用于免 Key 订阅额度模式）
    /// 仅检查常见固定安装路径（纯文件系统 stat，< 0.1ms，绝不启动登录 Shell，安全用于主线程首帧展示）
    static func resolveLocalAICLIPathFast(for provider: LocalAICLIProvider) -> String? {
        let home = AppConfig.realHomeDirectoryURL.path
        let candidates = [
            "\(home)/.local/bin/\(provider.binaryName)",
            "/opt/homebrew/bin/\(provider.binaryName)",
            "/usr/local/bin/\(provider.binaryName)",
            "\(home)/.npm-global/bin/\(provider.binaryName)",
            "\(home)/.volta/bin/\(provider.binaryName)",
            "\(home)/.bun/bin/\(provider.binaryName)"
        ]
        let fm = FileManager.default
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    static func resolveLocalAICLIPath(for provider: LocalAICLIProvider) -> String? {
        if let fast = resolveLocalAICLIPathFast(for: provider) {
            return fast
        }
        let fm = FileManager.default
        // 登录 Shell 兜底（覆盖 nvm / mise / asdf 等版本管理器路径，建议仅在后台队列调用）
        let task = Process()
        let outPipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-lc", "command -v \(provider.binaryName) 2>/dev/null || true"]
        task.standardOutput = outPipe
        task.standardError = Pipe()
        if (try? task.run()) != nil {
            task.waitUntilExit()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            if let resolved = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !resolved.isEmpty,
               fm.isExecutableFile(atPath: resolved) {
                return resolved
            }
        }
        return nil
    }

    /// 第三方终端默认优先级（用户未手动选择时按此顺序选首款已安装的终端）
    static let terminalPriorityOrder: [String] = [
        "cmux", "ghostty", "iterm", "warp", "wezterm", "kitty", "alacritty",
        "wave", "tabby", "hyper", "orcaterm", "xterminal", "terminal"
    ]

    private struct AppSpec {
        let id: String
        let name: String
        let bundleIDs: [String]
        let fallbackPaths: [String]
        let symbol: String
    }

    private struct CLISpec {
        let id: String
        let baseName: String
        let binary: String
        let symbol: String
    }

    // MARK: - Preferences

    static func loadPreferences() -> UserPreferences {
        if let data = try? Data(contentsOf: preferencesFileURL),
           let prefs = try? JSONDecoder().decode(UserPreferences.self, from: data) {
            return prefs
        }
        return .empty
    }

    static func savePreferences(_ prefs: UserPreferences) {
        let dir = AppConfig.appSupportDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(prefs) {
            try? data.write(to: preferencesFileURL, options: .atomic)
        }
    }

    /// 解析当前生效的默认终端（优先用户配置，其次自动选择已安装的第三方主力终端，最后兜底系统 Terminal）
    static func resolvePreferredTerminal(from tools: [ExternalTool], prefs: UserPreferences? = nil) -> ExternalTool? {
        let terminals = tools.filter { $0.category == .terminal }
        let p = prefs ?? loadPreferences()

        if let preferredID = p.preferredTerminalID,
           let match = terminals.first(where: { $0.id == preferredID }) {
            return match
        }
        for id in terminalPriorityOrder {
            if let match = terminals.first(where: { $0.id == id }) {
                return match
            }
        }
        return terminals.first
    }

    // MARK: - Detection

    static func detectInstalledTools(preferences: UserPreferences? = nil) -> [ExternalTool] {
        let fm = FileManager.default
        let home = AppConfig.realHomeDirectoryURL.path
        let prefs = preferences ?? loadPreferences()
        var results: [ExternalTool] = []
        var seenPaths: Set<String> = []

        func findApp(_ spec: AppSpec) -> String? {
            for bid in spec.bundleIDs {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid),
                   fm.fileExists(atPath: url.path) {
                    return url.path
                }
            }
            for path in spec.fallbackPaths {
                if fm.fileExists(atPath: path) {
                    return path
                }
            }
            return nil
        }

        // 1. 主流终端探测
        let terminals: [AppSpec] = [
            AppSpec(id: "cmux", name: "cmux", bundleIDs: ["com.cmuxterm.app"], fallbackPaths: ["/Applications/cmux.app", "\(home)/Applications/cmux.app"], symbol: "terminal"),
            AppSpec(id: "ghostty", name: "Ghostty", bundleIDs: ["com.mitchellh.ghostty"], fallbackPaths: ["/Applications/Ghostty.app", "\(home)/Applications/Ghostty.app"], symbol: "terminal"),
            AppSpec(id: "iterm", name: "iTerm2", bundleIDs: ["com.googlecode.iterm2"], fallbackPaths: ["/Applications/iTerm.app", "\(home)/Applications/iTerm.app"], symbol: "terminal"),
            AppSpec(id: "warp", name: "Warp", bundleIDs: ["dev.warp.Warp-Stable"], fallbackPaths: ["/Applications/Warp.app", "\(home)/Applications/Warp.app"], symbol: "terminal"),
            AppSpec(id: "wezterm", name: "WezTerm", bundleIDs: ["com.github.wez.wezterm"], fallbackPaths: ["/Applications/WezTerm.app", "\(home)/Applications/WezTerm.app"], symbol: "terminal"),
            AppSpec(id: "kitty", name: "Kitty", bundleIDs: ["net.kovidgoyal.kitty"], fallbackPaths: ["/Applications/kitty.app", "\(home)/Applications/kitty.app"], symbol: "terminal"),
            AppSpec(id: "alacritty", name: "Alacritty", bundleIDs: ["org.alacritty"], fallbackPaths: ["/Applications/Alacritty.app", "\(home)/Applications/Alacritty.app"], symbol: "terminal"),
            AppSpec(id: "wave", name: "Wave", bundleIDs: ["dev.commandline.waveterm"], fallbackPaths: ["/Applications/Wave.app", "\(home)/Applications/Wave.app"], symbol: "terminal"),
            AppSpec(id: "tabby", name: "Tabby", bundleIDs: ["org.tabby"], fallbackPaths: ["/Applications/Tabby.app", "\(home)/Applications/Tabby.app"], symbol: "terminal"),
            AppSpec(id: "hyper", name: "Hyper", bundleIDs: ["co.zeit.hyper"], fallbackPaths: ["/Applications/Hyper.app", "\(home)/Applications/Hyper.app"], symbol: "terminal"),
            AppSpec(id: "orcaterm", name: "OrcaTerm", bundleIDs: ["com.orcaterm.app"], fallbackPaths: ["/Applications/OrcaTerm.app", "\(home)/Applications/OrcaTerm.app"], symbol: "terminal"),
            AppSpec(id: "xterminal", name: "XTerminal", bundleIDs: ["cn.xterminal.www"], fallbackPaths: ["/Applications/XTerminal.app", "\(home)/Applications/XTerminal.app"], symbol: "terminal"),
            AppSpec(id: "terminal", name: "终端 (Terminal)", bundleIDs: ["com.apple.Terminal"], fallbackPaths: ["/System/Applications/Utilities/Terminal.app"], symbol: "terminal")
        ]
        for t in terminals {
            if let path = findApp(t), seenPaths.insert(path).inserted {
                results.append(ExternalTool(id: t.id, name: t.name, category: .terminal, kind: .app, targetPath: path, sfSymbol: t.symbol))
            }
        }

        // 用户自定义的终端
        for custom in prefs.customApps where custom.category == .terminal {
            if fm.fileExists(atPath: custom.appPath), seenPaths.insert(custom.appPath).inserted {
                results.append(ExternalTool(
                    id: custom.id,
                    name: custom.name,
                    category: .terminal,
                    kind: .app,
                    targetPath: custom.appPath,
                    sfSymbol: "terminal",
                    isCustom: true
                ))
            }
        }

        // 2. 编辑器 / AI IDE / JetBrains 全家桶
        let editors: [AppSpec] = [
            AppSpec(id: "antigravity", name: "Antigravity", bundleIDs: ["com.google.antigravity"], fallbackPaths: ["/Applications/Antigravity.app", "\(home)/Applications/Antigravity.app"], symbol: "sparkles"),
            AppSpec(id: "cursor", name: "Cursor", bundleIDs: ["com.todesktop.230313mzl4w4u92"], fallbackPaths: ["/Applications/Cursor.app", "\(home)/Applications/Cursor.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "vscode", name: "VS Code", bundleIDs: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"], fallbackPaths: ["/Applications/Visual Studio Code.app", "\(home)/Applications/Visual Studio Code.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "windsurf", name: "Windsurf", bundleIDs: ["com.exafunction.windsurf"], fallbackPaths: ["/Applications/Windsurf.app", "\(home)/Applications/Windsurf.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "zed", name: "Zed", bundleIDs: ["dev.zed.Zed"], fallbackPaths: ["/Applications/Zed.app", "\(home)/Applications/Zed.app"], symbol: "bolt.fill"),
            AppSpec(id: "trae", name: "Trae", bundleIDs: ["com.trae.app", "cn.trae.app"], fallbackPaths: ["/Applications/Trae.app", "\(home)/Applications/Trae.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "goland", name: "GoLand", bundleIDs: ["com.jetbrains.goland"], fallbackPaths: ["/Applications/GoLand.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "idea", name: "IntelliJ IDEA", bundleIDs: ["com.jetbrains.intellij", "com.jetbrains.intellij.ce"], fallbackPaths: ["/Applications/IntelliJ IDEA.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "pycharm", name: "PyCharm", bundleIDs: ["com.jetbrains.pycharm", "com.jetbrains.pycharm.ce"], fallbackPaths: ["/Applications/PyCharm.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "webstorm", name: "WebStorm", bundleIDs: ["com.jetbrains.WebStorm"], fallbackPaths: ["/Applications/WebStorm.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "rubymine", name: "RubyMine", bundleIDs: ["com.jetbrains.rubymine"], fallbackPaths: ["/Applications/RubyMine.app"], symbol: "chevron.left.forwardslash.chevron.right"),
            AppSpec(id: "sublime", name: "Sublime Text", bundleIDs: ["com.sublimetext.4", "com.sublimetext.3"], fallbackPaths: ["/Applications/Sublime Text.app"], symbol: "doc.plaintext"),
            AppSpec(id: "obsidian", name: "Obsidian", bundleIDs: ["md.obsidian"], fallbackPaths: ["/Applications/Obsidian.app", "\(home)/Applications/Obsidian.app"], symbol: "book.closed"),
            AppSpec(id: "typora", name: "Typora", bundleIDs: ["abnerworks.Typora"], fallbackPaths: ["/Applications/Typora.app"], symbol: "doc.richtext")
        ]
        for e in editors {
            if let path = findApp(e), seenPaths.insert(path).inserted {
                results.append(ExternalTool(id: e.id, name: e.name, category: .editor, kind: .app, targetPath: path, sfSymbol: e.symbol))
            }
        }

        // 用户自定义的编辑器/应用
        for custom in prefs.customApps where custom.category == .editor {
            if fm.fileExists(atPath: custom.appPath), seenPaths.insert(custom.appPath).inserted {
                results.append(ExternalTool(
                    id: custom.id,
                    name: custom.name,
                    category: .editor,
                    kind: .app,
                    targetPath: custom.appPath,
                    sfSymbol: "app.badge",
                    isCustom: true
                ))
            }
        }

        // 3. AI CLI 探测，名称中标明当前默认使用的终端
        let preferredTermName = resolvePreferredTerminal(from: results, prefs: prefs)?.name ?? "Terminal"
        let cliSearchDirs = buildCLISearchDirs(home: home)
        let shellResolvedMap = resolveCLIsViaLoginShell(["claude", "codex", "gemini", "aider"])

        func findCLI(_ name: String) -> String? {
            if let fromShell = shellResolvedMap[name], fm.isExecutableFile(atPath: fromShell) {
                return fromShell
            }
            for dir in cliSearchDirs {
                let full = "\(dir)/\(name)"
                if fm.isExecutableFile(atPath: full) {
                    return full
                }
            }
            return nil
        }

        let clis: [CLISpec] = [
            CLISpec(id: "cli-claude", baseName: "Claude Code", binary: "claude", symbol: "wand.and.stars"),
            CLISpec(id: "cli-codex", baseName: "Codex CLI", binary: "codex", symbol: "cpu"),
            CLISpec(id: "cli-gemini", baseName: "Gemini CLI", binary: "gemini", symbol: "sparkles"),
            CLISpec(id: "cli-aider", baseName: "Aider", binary: "aider", symbol: "terminal.fill")
        ]
        for c in clis {
            if let path = findCLI(c.binary) {
                results.append(ExternalTool(
                    id: c.id,
                    name: "\(c.baseName) (\(preferredTermName))",
                    category: .aiCLI,
                    kind: .terminalCLI,
                    targetPath: path,
                    sfSymbol: c.symbol,
                    cliCommand: path
                ))
            }
        }

        return results
    }

    private static func buildCLISearchDirs(home: String) -> [String] {
        var dirs = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.volta/bin",
            "\(home)/.asdf/shims",
            "\(home)/.local/share/mise/shims",
            "\(home)/.npm-global/bin",
            "\(home)/Library/pnpm",
            "\(home)/.bun/bin",
            "\(home)/.cargo/bin",
            "/usr/bin"
        ]
        let nvmDir = "\(home)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmDir) {
            let sorted = versions.sorted { $0.localizedStandardCompare($1) == .orderedDescending }
            for ver in sorted.prefix(3) {
                dirs.append("\(nvmDir)/\(ver)/bin")
            }
        }
        return dirs
    }

    private static func resolveCLIsViaLoginShell(_ names: [String]) -> [String: String] {
        let cmd = names.map { name in
            "p=$(command -v \(name) 2>/dev/null || true); [ -n \"$p\" ] && printf '%s=%s\\n' '\(name)' \"$p\""
        }.joined(separator: "; ")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", cmd]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            let deadline = Date().addingTimeInterval(2.0)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if process.isRunning {
                process.terminate()
                return [:]
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return [:] }
            var map: [String: String] = [:]
            for line in output.components(separatedBy: .newlines) {
                let parts = line.split(separator: "=", maxSplits: 1)
                if parts.count == 2 {
                    let key = String(parts[0]).trimmingCharacters(in: .whitespaces)
                    let val = String(parts[1]).trimmingCharacters(in: .whitespaces)
                    if val.hasPrefix("/") {
                        map[key] = val
                    }
                }
            }
            return map
        } catch {
            return [:]
        }
    }

    @discardableResult
    static func refreshAndSaveCache() -> [ExternalTool] {
        let tools = detectInstalledTools()
        let dir = AppConfig.appSupportDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: iconsDirectoryURL, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(tools) {
            try? data.write(to: cacheFileURL, options: .atomic)
        }
        cacheAppIcons(for: tools)
        return tools
    }

    /// 在非沙盒宿主 App 中提取各软件的真实高清图标（32x32 @2x）缓存成 PNG，供沙盒 FinderSync 扩展零延迟加载
    private static func cacheAppIcons(for tools: [ExternalTool]) {
        let fm = FileManager.default
        let claudeDesktopPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")?.path
            ?? (fm.fileExists(atPath: "/Applications/Claude.app") ? "/Applications/Claude.app" : nil)

        for tool in tools {
            let sourceAppPath: String?
            if tool.kind == .app && fm.fileExists(atPath: tool.targetPath) {
                sourceAppPath = tool.targetPath
            } else if tool.id == "cli-claude", let claudeApp = claudeDesktopPath {
                sourceAppPath = claudeApp
            } else {
                sourceAppPath = nil
            }

            let outURL = cachedIconURL(for: tool.id)
            guard let appPath = sourceAppPath else {
                try? fm.removeItem(at: outURL)
                continue
            }

            let icon = NSWorkspace.shared.icon(forFile: appPath)
            guard let pngData = renderIconPNG(icon, pixelSize: 32) else { continue }
            try? pngData.write(to: outURL, options: .atomic)
        }
    }

    private static func renderIconPNG(_ image: NSImage, pixelSize: Int) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize),
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    static func loadCachedTools() -> [ExternalTool] {
        if let data = try? Data(contentsOf: cacheFileURL),
           let tools = try? JSONDecoder().decode([ExternalTool].self, from: data),
           !tools.isEmpty {
            return tools
        }
        return [
            ExternalTool(
                id: "terminal",
                name: "终端 (Terminal)",
                category: .terminal,
                kind: .app,
                targetPath: "/System/Applications/Utilities/Terminal.app",
                sfSymbol: "terminal"
            )
        ]
    }

    static func shellEscape(_ raw: String) -> String {
        return "'" + raw.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptEscape(_ raw: String) -> String {
        return raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
