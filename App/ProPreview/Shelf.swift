import Cocoa
import SwiftUI
import Combine
import CryptoKit
import Security
import UniformTypeIdentifiers

enum ShelfCategory: Int, CaseIterable {
    case all, text, image, file, favorite

    var title: String {
        switch self {
        case .all:      return L("全部", "All")
        case .text:     return L("文字", "Text")
        case .image:    return L("图片", "Images")
        case .file:     return L("文件", "Files")
        case .favorite: return L("收藏", "Starred")
        }
    }
}

/// 超级剪贴板本机 AES-256-GCM 认证加密器（向前兼容旧版明文索引与明文 PNG 自动升级）
enum ShelfCrypto {
    static let magic = Data("SPKC1".utf8)

    static func isEncrypted(_ data: Data) -> Bool {
        data.starts(with: magic)
    }

    static func seal(_ plaintext: Data, using key: SymmetricKey) throws -> Data {
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else {
            throw CocoaError(.fileWriteUnknown)
        }
        var out = Data(capacity: magic.count + combined.count)
        out.append(magic)
        out.append(combined)
        return out
    }

    static func open(_ raw: Data, using key: SymmetricKey) throws -> (plaintext: Data, wasEncrypted: Bool) {
        if isEncrypted(raw) {
            let box = try AES.GCM.SealedBox(combined: raw.dropFirst(magic.count))
            let plain = try AES.GCM.open(box, using: key)
            return (plain, true)
        }
        return (raw, false)
    }

    static func generateRandomKeyData() -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess {
            return Data(bytes)
        }
        let fallback = SymmetricKey(size: .bits256)
        return fallback.withUnsafeBytes { Data($0) }
    }

    /// 生产环境将主密钥独立存放在 0700 私有目录 SparkDotPrivate；单元测试目录按 UserDefaults 隔离，不碰本机真实密钥
    static func resolveKey(for folder: URL, defaults: UserDefaults) -> SymmetricKey {
        let defaultFolder = AppConfig.appSupportDirectoryURL
            .appendingPathComponent("ClipboardPlus", isDirectory: true)
            .standardizedFileURL.path
        let currentFolder = folder.standardizedFileURL.path

        if currentFolder == defaultFolder {
            let privateDir = AppConfig.privateDirectoryURL
            let keyURL = privateDir.appendingPathComponent("clipboard_master.key")
            if let existing = try? Data(contentsOf: keyURL), existing.count == 32 {
                return SymmetricKey(data: existing)
            }
            let generated = generateRandomKeyData()
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: privateDir, withIntermediateDirectories: true,
                                       attributes: [.posixPermissions: 0o700])
                try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: privateDir.path)
                try generated.write(to: keyURL, options: .atomic)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyURL.path)
            } catch {
                // 若磁盘权限异常无法落盘，退回当次会话内存密钥
            }
            return SymmetricKey(data: generated)
        } else {
            let prefKey = "preview.shelfKey." + currentFolder
            if let b64 = defaults.string(forKey: prefKey),
               let raw = Data(base64Encoded: b64), raw.count == 32 {
                return SymmetricKey(data: raw)
            }
            let generated = generateRandomKeyData()
            defaults.set(generated.base64EncodedString(), forKey: prefKey)
            return SymmetricKey(data: generated)
        }
    }
}

struct ShelfItem: Identifiable, Codable {
    var id = UUID()
    var text: String?
    var image: Data?
    var paths: [String] = []
    var favorite = false
    var createdAt: Date?
    var sourceApp: String?
    var imageWidth: Int?
    var imageHeight: Int?
    var imageFile: String?
    var imageByteCount: Int?
    var sensitive: Bool = false
    var sensitiveTag: String?

    enum CodingKeys: String, CodingKey {
        case id, text, image, paths, favorite, createdAt, sourceApp
        case imageWidth, imageHeight, imageFile, imageByteCount
        case sensitive, sensitiveTag
    }

    init(
        id: UUID = UUID(),
        text: String? = nil,
        image: Data? = nil,
        paths: [String] = [],
        favorite: Bool = false,
        createdAt: Date? = nil,
        sourceApp: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        imageFile: String? = nil,
        imageByteCount: Int? = nil,
        sensitive: Bool = false,
        sensitiveTag: String? = nil
    ) {
        self.id = id
        self.text = text
        self.image = image
        self.paths = paths
        self.favorite = favorite
        self.createdAt = createdAt
        self.sourceApp = sourceApp
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.imageFile = imageFile
        self.imageByteCount = imageByteCount
        self.sensitive = sensitive
        self.sensitiveTag = sensitiveTag
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text)
        image = try c.decodeIfPresent(Data.self, forKey: .image)
        paths = try c.decodeIfPresent([String].self, forKey: .paths) ?? []
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        sourceApp = try c.decodeIfPresent(String.self, forKey: .sourceApp)
        imageWidth = try c.decodeIfPresent(Int.self, forKey: .imageWidth)
        imageHeight = try c.decodeIfPresent(Int.self, forKey: .imageHeight)
        imageFile = try c.decodeIfPresent(String.self, forKey: .imageFile)
        imageByteCount = try c.decodeIfPresent(Int.self, forKey: .imageByteCount)
        sensitive = try c.decodeIfPresent(Bool.self, forKey: .sensitive) ?? false
        sensitiveTag = try c.decodeIfPresent(String.self, forKey: .sensitiveTag)
    }

    enum Kind {
        case text, image, file
    }

    /// 为临时文字条目生成稳定 UUID，避免每次界面刷新时重建列表导致滚动跳动
    static func temporaryItem(text: String) -> ShelfItem {
        let digest = SHA256.hash(data: Data(text.utf8))
        var uuidBytes: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        withUnsafeMutableBytes(of: &uuidBytes) { dst in
            let prefix = Array(digest.prefix(16))
            for i in 0..<16 { dst[i] = prefix[i] }
        }
        let detected = ClipboardPrivacyGuard.detectSensitiveText(text)
        return ShelfItem(
            id: UUID(uuid: uuidBytes),
            text: text,
            sensitive: detected != nil,
            sensitiveTag: detected
        )
    }

    var kind: Kind {
        if image != nil || imageFile != nil { return .image }
        if !paths.isEmpty { return .file }
        return .text
    }

    var files: [URL] { paths.map { URL(fileURLWithPath: $0) } }

    var size: Int {
        (image?.count ?? imageByteCount ?? 0)
            + (text?.utf8.count ?? 0)
            + paths.reduce(0) { $0 + $1.utf8.count }
    }

    var title: String {
        if let text { return text }
        if kind == .image {
            if let w = imageWidth, let h = imageHeight, w > 0, h > 0 {
                let bytes = image?.count ?? imageByteCount ?? 0
                if bytes > 0 {
                    let kb = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary)
                    return L("图片 \(w) × \(h) · \(kb)", "Image \(w) × \(h) · \(kb)")
                }
                return L("图片 \(w) × \(h)", "Image \(w) × \(h)")
            }
            return L("图片", "Image")
        }
        return files.map(\.lastPathComponent).joined(separator: "  ·  ")
    }

    /// 脱敏展示标题（用于敏感条目或全局录屏防窥态）
    func displayTitle(shielded: Bool) -> String {
        if kind == .text, let text {
            if shielded && !sensitive {
                return ClipboardPrivacyGuard.maskedPreview(for: text, forceFullMask: true)
            }
            if sensitive {
                return ClipboardPrivacyGuard.maskedPreview(for: text)
            }
            return text
        }
        if kind == .file, (sensitive || shielded) {
            if shielded && !sensitive {
                return L("已隐藏 \(paths.count) 个文件", "\(paths.count) file(s) hidden")
            }
            return files.map(\.lastPathComponent).joined(separator: "  ·  ")
        }
        return title
    }

    /// 识别纯色值文字（如 #FF6B00 / #333）以便展示色块预览
    var hexColor: NSColor? {
        guard !sensitive,
              let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.hasPrefix("#") else { return nil }
        let hex = String(raw.dropFirst())
        guard hex.count == 6 || hex.count == 3,
              hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        let full = hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : hex
        guard let v = UInt32(full, radix: 16) else { return nil }
        let r = CGFloat((v >> 16) & 0xFF) / 255.0
        let g = CGFloat((v >> 8) & 0xFF) / 255.0
        let b = CGFloat(v & 0xFF) / 255.0
        return NSColor(calibratedRed: r, green: g, blue: b, alpha: 1.0)
    }

    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty { return true }
        if title.localizedStandardContains(term) { return true }
        if paths.contains(where: { $0.localizedStandardContains(term) }) { return true }
        if let sourceApp, sourceApp.localizedStandardContains(term) { return true }
        if let sensitiveTag, sensitiveTag.localizedStandardContains(term) { return true }
        return false
    }

    func matches(category: ShelfCategory) -> Bool {
        switch category {
        case .all:      return true
        case .text:     return kind == .text
        case .image:    return kind == .image
        case .file:     return kind == .file
        case .favorite: return favorite
        }
    }

    func relativeTimeText(now: Date = Date()) -> String {
        guard let createdAt else { return "" }
        let sec = Int(now.timeIntervalSince(createdAt))
        if sec < 45 { return L("刚刚", "Just now") }
        if sec < 3600 { return L("\(max(1, sec / 60)) 分钟前", "\(max(1, sec / 60))m ago") }
        if sec < 86400 { return L("\(sec / 3600) 小时前", "\(sec / 3600)h ago") }
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd HH:mm"
        return fmt.string(from: createdAt)
    }

    func copy(to board: NSPasteboard, resolvedImageData: Data? = nil, plainTextOnly: Bool = false) -> Bool {
        if plainTextOnly {
            if let text {
                let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
                board.clearContents()
                let ok = board.setString(normalized, forType: .string)
                if ok && sensitive { ClipboardPrivacyGuard.markPasteboardConcealed(board) }
                return ok
            }
            if !paths.isEmpty {
                let joined = paths.joined(separator: "\n")
                board.clearContents()
                let ok = board.setString(joined, forType: .string)
                if ok && sensitive { ClipboardPrivacyGuard.markPasteboardConcealed(board) }
                return ok
            }
        }
        if let text {
            board.clearContents()
            let ok = board.setString(text, forType: .string)
            if ok && sensitive { ClipboardPrivacyGuard.markPasteboardConcealed(board) }
            return ok
        }
        if let imgData = resolvedImageData ?? image {
            board.clearContents()
            let ok: Bool
            if board.setData(imgData, forType: .png) {
                ok = true
            } else if let picture = NSImage(data: imgData) {
                ok = board.writeObjects([picture])
            } else {
                ok = false
            }
            if ok && sensitive { ClipboardPrivacyGuard.markPasteboardConcealed(board) }
            return ok
        }
        guard !paths.isEmpty else { return false }
        let existing = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return false }
        board.clearContents()
        let ok = board.writeObjects(existing as [NSURL])
        if ok && sensitive { ClipboardPrivacyGuard.markPasteboardConcealed(board) }
        return ok
    }
}

/// 异步缩略图缓存：避免列表滚动时在主线程反复解码数 MB 原图 PNG
final class ShelfThumbnailCache {
    static let shared = ShelfThumbnailCache()
    private let cache = NSCache<NSUUID, NSImage>()
    private let queue = DispatchQueue(label: "SparkDot.shelf.thumb", qos: .userInitiated)

    private init() {
        cache.countLimit = 120
    }

    func cached(for id: UUID) -> NSImage? {
        cache.object(forKey: id as NSUUID)
    }

    func load(id: UUID, dataProvider: @escaping () -> Data?, maxPixel: Int = 180, completion: @escaping (NSImage?) -> Void) {
        if let hit = cache.object(forKey: id as NSUUID) {
            completion(hit)
            return
        }
        queue.async { [weak self] in
            guard let data = dataProvider(),
                  let src = CGImageSourceCreateWithData(data as CFData, nil) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            let img: NSImage?
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            } else {
                img = NSImage(data: data)
            }
            if let img {
                self?.cache.setObject(img, forKey: id as NSUUID)
            }
            DispatchQueue.main.async { completion(img) }
        }
    }

    func remove(for id: UUID) {
        cache.removeObject(forKey: id as NSUUID)
    }

    func clear() {
        cache.removeAllObjects()
    }
}

final class ProShelf: ObservableObject {
    static let shared = ProShelf(board: .general, defaults: .standard,
        folder: AppConfig.appSupportDirectoryURL.appendingPathComponent("ClipboardPlus", isDirectory: true),
        recording: .shared, gate: .shared)

    private static let jpegType = NSPasteboard.PasteboardType("public.jpeg")
    private static let heicType = NSPasteboard.PasteboardType("public.heic")
    private static let webpType = NSPasteboard.PasteboardType("org.webmproject.webp")
    private static let publicWebpType = NSPasteboard.PasteboardType("public.webp")
    private static let icnsType = NSPasteboard.PasteboardType("com.apple.icns")
    private static let fileManagerBundlePrefixes: [String] = [
        "com.apple.finder", "com.cocoatech.pathfinder", "com.binarynights.forklift",
        "com.eltima.cmd1", "com.jinghaoshe.qspace"
    ]
    private static let chatAppBundleMarkers: [String] = [
        "com.tencent.xinwechat", "com.tencent.qq", "feishu",
        "lark", "ru.keepcoder.telegram"
    ]
    private static let chatEphemeralPathMarkers: [String] = [
        "/messagetemp/", "/imagetemp/", "/xwechat_files/",
        "com.tencent.xinwechat", "feishu", "lark"
    ]
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp"
    ]

    let recording: ClipboardRecording
    private var pauseObserver: AnyCancellable?
    private let board: NSPasteboard
    private let defaults: UserDefaults
    private let folder: URL
    private let encryptionKey: SymmetricKey
    private let gate: ProGate?
    private let writer = DispatchQueue(label: "SparkDot.shelf.writer", qos: .utility)
    private let key = "preview.shelfEnabled"
    private var last = 0
    private var timer: Timer?
    private var saveWork: DispatchWorkItem?
    @Published private(set) var enabled: Bool
    @Published private(set) var entries: [ShelfItem] = []
    @Published var notice = ""
    private var store: URL { folder.appendingPathComponent("history.bin") }
    private var imagesFolder: URL { folder.appendingPathComponent("images", isDirectory: true) }
    private static var dragStagingFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("SparkDotClipboardDrag", isDirectory: true)
    }

    init(board: NSPasteboard, defaults: UserDefaults, folder: URL,
         recording: ClipboardRecording? = nil, encryptionKey: SymmetricKey? = nil,
         gate: ProGate? = nil) {
        self.recording = recording ?? ClipboardRecording(defaults: defaults)
        self.board = board
        self.defaults = defaults
        self.folder = folder
        self.gate = gate
        let resolvedKey = encryptionKey ?? ShelfCrypto.resolveKey(for: folder, defaults: defaults)
        self.encryptionKey = resolvedKey
        enabled = defaults.bool(forKey: key)
        Self.cleanDragStagingFolder()

        if FileManager.default.fileExists(atPath: store.path) {
            do {
                let rawStore = try Data(contentsOf: store)
                let openedStore = try ShelfCrypto.open(rawStore, using: resolvedKey)
                var needsUpgrade = !openedStore.wasEncrypted
                var loaded = try PropertyListDecoder().decode([ShelfItem].self, from: openedStore.plaintext)
                let imgDir = folder.appendingPathComponent("images", isDirectory: true)
                for i in loaded.indices {
                    if loaded[i].image == nil, let file = loaded[i].imageFile {
                        let url = imgDir.appendingPathComponent(file)
                        if let rawImg = try? Data(contentsOf: url),
                           let openedImg = try? ShelfCrypto.open(rawImg, using: resolvedKey) {
                            if !openedImg.wasEncrypted { needsUpgrade = true }
                            loaded[i].image = openedImg.plaintext
                            loaded[i].imageByteCount = openedImg.plaintext.count
                        }
                    }
                    if let data = loaded[i].image, loaded[i].imageWidth == nil {
                        if let dims = Self.imageDimensions(from: data) {
                            loaded[i].imageWidth = dims.width
                            loaded[i].imageHeight = dims.height
                        }
                        loaded[i].imageByteCount = data.count
                    }
                }
                entries = loaded.filter { $0.text != nil || $0.image != nil || !$0.paths.isEmpty }
                pruneExpiredEntries(saveImmediately: false)
                if needsUpgrade && !entries.isEmpty {
                    enqueueWrite(entries)
                }
            } catch {
                enabled = false
                notice = L("历史读取或解密失败，请先备份或清空记录。", "History unreadable or key mismatch. Back it up or clear it first.")
            }
        }
        pauseObserver = self.recording.$paused.sink { [weak self] paused in
            self?.updateTimer(paused: paused)
        }
    }

    private static func cleanDragStagingFolder() {
        try? FileManager.default.removeItem(at: dragStagingFolder)
    }

    private static func imageDimensions(from data: Data) -> (width: Int, height: Int)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = meta[kCGImagePropertyPixelWidth] as? Int,
              let h = meta[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { return nil }
        return (w, h)
    }

    /// 区分访达复制真实文件与微信 / 飞书 / 网页复制聊天图片（后者常附带易失效的沙盒临时路径）
    static func shouldPreferImageOverFile(
        files: [URL],
        sourceBundleID: String?,
        types: [NSPasteboard.PasteboardType]
    ) -> Bool {
        guard files.count == 1, let only = files.first else { return false }
        let bid = sourceBundleID?.lowercased() ?? ""
        if fileManagerBundlePrefixes.contains(where: { bid.hasPrefix($0) }) {
            return false
        }
        let lowerName = only.lastPathComponent.lowercased()
        let ext = only.pathExtension.lowercased()
        let isImageFile = imageExtensions.contains(ext) || lowerName.contains(".pic")
        guard isImageFile else { return false }

        let hasImageBitmap = types.contains(.png) || types.contains(.tiff) ||
            types.contains(jpegType) || types.contains(heicType) ||
            types.contains(webpType) || types.contains(publicWebpType)
        let hasFinderIconHint = types.contains(icnsType)

        if hasImageBitmap && !hasFinderIconHint {
            return true
        }
        let lowerPath = only.path.lowercased()
        if chatAppBundleMarkers.contains(where: { bid.hasPrefix($0) || bid.contains($0) }) {
            return true
        }
        if chatEphemeralPathMarkers.contains(where: { lowerPath.contains($0) }) {
            return true
        }
        return false
    }

    private static func decodeAndNormalizePNG(from rawData: Data) -> (png: Data, width: Int, height: Int, oversizeReason: String?)? {
        guard rawData.count <= 48 * 1024 * 1024,
              let sourceImg = CGImageSourceCreateWithData(rawData as CFData, nil),
              let meta = CGImageSourceCopyPropertiesAtIndex(sourceImg, 0, nil) as? [CFString: Any],
              let w = meta[kCGImagePropertyPixelWidth] as? Int,
              let h = meta[kCGImagePropertyPixelHeight] as? Int,
              h > 0, w <= 16_000_000 / h else {
            return nil
        }
        let uti = (CGImageSourceGetType(sourceImg) as String?)?.lowercased() ?? ""
        let pngData: Data?
        if uti == UTType.png.identifier.lowercased() {
            pngData = rawData
        } else if let cg = CGImageSourceCreateImageAtIndex(sourceImg, 0, nil) {
            pngData = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        } else {
            pngData = nil
        }
        guard let finalPNG = pngData else { return nil }
        if finalPNG.count > 8 * 1024 * 1024 {
            return (Data(), w, h, L("已跳过超过 8 MB 的图片", "Skipped an image over 8 MB"))
        }
        return (finalPNG, w, h, nil)
    }

    func imageData(for item: ShelfItem) -> Data? {
        if let data = item.image { return data }
        guard let file = item.imageFile,
              let raw = try? Data(contentsOf: imagesFolder.appendingPathComponent(file)),
              let opened = try? ShelfCrypto.open(raw, using: encryptionKey) else { return nil }
        return opened.plaintext
    }

    func imageFileURL(for item: ShelfItem) -> URL? {
        guard let data = imageData(for: item) else { return nil }
        let fm = FileManager.default
        let dir = Self.dragStagingFolder
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        let temp = dir.appendingPathComponent("SparkDot-Clip-\(item.id.uuidString.prefix(8)).png")
        try? data.write(to: temp, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path)
        return temp
    }

    private func updateTimer(paused: Bool) {
        timer?.invalidate()
        timer = nil
        guard enabled, !paused else { return }
        last = board.changeCount
        let poller = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in self?.poll() }
        poller.tolerance = 0.08
        RunLoop.main.add(poller, forMode: .common)
        timer = poller
    }
    deinit {
        timer?.invalidate()
        saveWork?.cancel()
    }
    /// 供内部回写剪贴板时同步 changeCount，避免同一条记录被重复回采或临时文字越界落盘。
    func ignoreCurrentChange() {
        last = board.changeCount
    }
    private var isProAllowed: Bool {
        gate?.isUnlocked ?? true
    }

    func enable(_ value: Bool) {
        if value && !isProAllowed { return }
        guard value != enabled else {
            updateTimer(paused: recording.paused)
            return
        }
        enabled = value
        defaults.set(value, forKey: key)
        updateTimer(paused: recording.paused)
    }

    /// 按保留时长策略清理过期的未收藏条目（收藏条目始终保留）
    func pruneExpiredEntries(now: Date = Date(), saveImmediately: Bool = true) {
        let hours = recording.retentionPolicy.rawValue
        guard hours > 0, !entries.isEmpty else { return }
        let cutoff = now.addingTimeInterval(-Double(hours) * 3600)
        var removedIDs: [UUID] = []
        let kept = entries.filter { entry in
            if entry.favorite { return true }
            guard let created = entry.createdAt else { return true }
            if created < cutoff {
                removedIDs.append(entry.id)
                return false
            }
            return true
        }
        guard removedIDs.count > 0 else { return }
        for id in removedIDs { ShelfThumbnailCache.shared.remove(for: id) }
        entries = kept
        if saveImmediately { save() }
    }

    private func rawImageFromPasteboard(types: [NSPasteboard.PasteboardType]) -> Data? {
        for candidate in [.png, Self.jpegType, Self.heicType, Self.webpType, Self.publicWebpType, .tiff] {
            if types.contains(candidate), let data = board.data(forType: candidate), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    func poll() {
        guard enabled, isProAllowed, !recording.paused, board.changeCount != last else { return }
        last = board.changeCount
        pruneExpiredEntries(saveImmediately: false)

        let frontApp = board === NSPasteboard.general ? NSWorkspace.shared.frontmostApplication : nil
        let sourceBundleID = frontApp?.bundleIdentifier
        guard !ClipboardPrivacyGuard.isProtectedSourceApp(sourceBundleID),
              let types = board.types,
              !ClipboardPrivacyGuard.hasProtectedPasteboardType(types) else { return }

        let policy = recording.sensitivePolicy
        var item = ShelfItem(createdAt: Date(), sourceApp: frontApp?.localizedName)

        let fileURLs: [URL] = types.contains(.fileURL)
            ? ((board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? [])
            : []
        let preferImage = !fileURLs.isEmpty && Self.shouldPreferImageOverFile(
            files: fileURLs,
            sourceBundleID: sourceBundleID,
            types: types
        )

        if !fileURLs.isEmpty && !preferImage {
            guard fileURLs.count <= 200 else { return }
            if let secretFileTag = ClipboardPrivacyGuard.detectSensitiveFiles(fileURLs) {
                if policy == .skip {
                    notice = L("已自动跳过敏感密钥文件（可在设置调整）", "Skipped a sensitive credential file")
                    return
                } else if policy == .mask {
                    item.sensitive = true
                    item.sensitiveTag = secretFileTag
                }
            }
            item.paths = fileURLs.map(\.path)
        } else if let rawImg = rawImageFromPasteboard(types: types) ?? (preferImage ? (try? Data(contentsOf: fileURLs[0])) : nil) {
            guard let normalized = Self.decodeAndNormalizePNG(from: rawImg) else {
                notice = L("已跳过过大的图片", "Large image skipped")
                return
            }
            if let reason = normalized.oversizeReason {
                notice = reason
                return
            }
            item.image = normalized.png
            item.imageWidth = normalized.width
            item.imageHeight = normalized.height
            item.imageByteCount = normalized.png.count
            item.imageFile = "\(item.id.uuidString).png"
        } else if types.contains(.string), let text = board.string(forType: .string), ClipboardHistory.eligible(text) {
            if let detectedTag = ClipboardPrivacyGuard.detectSensitiveText(text) {
                if policy == .skip {
                    notice = L("已自动跳过含 \(detectedTag) 的敏感内容", "Skipped sensitive \(detectedTag)")
                    return
                } else if policy == .mask {
                    item.sensitive = true
                    item.sensitiveTag = detectedTag
                }
            }
            item.text = text
        } else {
            return
        }

        guard board.changeCount == last else { return }
        var next = entries
        if let i = next.firstIndex(where: { $0.paths == item.paths && $0.text == item.text && $0.image == item.image }) {
            var existing = next.remove(at: i)
            existing.createdAt = Date()
            if existing.sourceApp == nil { existing.sourceApp = item.sourceApp }
            if item.sensitive {
                existing.sensitive = true
                if existing.sensitiveTag == nil { existing.sensitiveTag = item.sensitiveTag }
            }
            item = existing
        }
        next.insert(item, at: 0)
        var bytes = next.reduce(0) { $0 + $1.size }
        while next.count > 300 || bytes > 32 * 1024 * 1024 {
            guard let i = next.lastIndex(where: { !$0.favorite }), i != 0 else {
                notice = L("收藏已满，请移除一些收藏。", "Favorites full."); return
            }
            let evicted = next.remove(at: i)
            bytes -= evicted.size
            ShelfThumbnailCache.shared.remove(for: evicted.id)
        }
        entries = next
        notice = ""
        save()
    }

    func favorite(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].favorite.toggle()
        save()
    }

    /// 手动为单条记录加锁打码或解除打码
    func toggleSensitive(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].sensitive.toggle()
        if entries[i].sensitive {
            if entries[i].sensitiveTag == nil {
                entries[i].sensitiveTag = L("隐私遮罩", "Locked")
            }
        } else {
            entries[i].sensitiveTag = nil
        }
        save()
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        ShelfThumbnailCache.shared.remove(for: id)
        let staged = Self.dragStagingFolder.appendingPathComponent("SparkDot-Clip-\(id.uuidString.prefix(8)).png")
        try? FileManager.default.removeItem(at: staged)
        save()
    }

    func clear() {
        last = board.changeCount
        entries = []
        ShelfThumbnailCache.shared.clear()
        Self.cleanDragStagingFolder()
        notice = ""
        save(immediate: true)
        flush()
    }

    func flush() {
        if let pending = saveWork {
            pending.cancel()
            saveWork = nil
            enqueueWrite(entries)
        }
        writer.sync {}
    }

    private func save(immediate: Bool = false) {
        saveWork?.cancel()
        saveWork = nil
        if immediate {
            enqueueWrite(entries)
            return
        }
        let snapshot = entries
        let work = DispatchWorkItem { [weak self] in
            self?.saveWork = nil
            self?.enqueueWrite(snapshot)
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// 增量加密落盘：图片与索引全部以 AES-256-GCM 密文存储（旧明文文件会自动原地升级重写为密文）
    private func enqueueWrite(_ snapshot: [ShelfItem]) {
        let key = encryptionKey
        writer.async { [weak self, snapshot, store, folder, imagesFolder, key] in
            do {
                let fm = FileManager.default
                if snapshot.isEmpty {
                    if fm.fileExists(atPath: store.path) { try fm.removeItem(at: store) }
                    if fm.fileExists(atPath: imagesFolder.path) { try fm.removeItem(at: imagesFolder) }
                    return
                }
                try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
                var liveFiles = Set<String>()
                var indexEntries: [ShelfItem] = []
                indexEntries.reserveCapacity(snapshot.count)

                for var entry in snapshot {
                    if let imgData = entry.image {
                        try fm.createDirectory(at: imagesFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: imagesFolder.path)
                        let filename = entry.imageFile ?? "\(entry.id.uuidString).png"
                        let fileURL = imagesFolder.appendingPathComponent(filename)
                        let alreadyEncrypted: Bool = {
                            guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return false }
                            defer { try? handle.close() }
                            let head = (try? handle.read(upToCount: ShelfCrypto.magic.count)) ?? Data()
                            return head == ShelfCrypto.magic
                        }()
                        if !alreadyEncrypted {
                            let encryptedImg = try ShelfCrypto.seal(imgData, using: key)
                            try encryptedImg.write(to: fileURL, options: .atomic)
                            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
                        }
                        entry.imageFile = filename
                        entry.imageByteCount = imgData.count
                        entry.image = nil
                        liveFiles.insert(filename)
                    } else if let filename = entry.imageFile {
                        liveFiles.insert(filename)
                    }
                    indexEntries.append(entry)
                }

                // 清理已被移除或淘汰的孤儿图片文件
                if let existing = try? fm.contentsOfDirectory(atPath: imagesFolder.path) {
                    for name in existing where !liveFiles.contains(name) {
                        try? fm.removeItem(at: imagesFolder.appendingPathComponent(name))
                    }
                    if liveFiles.isEmpty {
                        try? fm.removeItem(at: imagesFolder)
                    }
                }

                let plainPlist = try PropertyListEncoder().encode(indexEntries)
                let encryptedStore = try ShelfCrypto.seal(plainPlist, using: key)
                try encryptedStore.write(to: store, options: .atomic)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: store.path)
            } catch {
                DispatchQueue.main.async { self?.notice = L("历史写入失败，请检查磁盘。", "History could not be saved.") }
            }
        }
    }
}

/// 异步缩略图视图：滚动时不阻塞主线程；敏感或防窥遮罩态自动隐藏画面
private struct ShelfThumbView: View {
    let item: ShelfItem
    let shelf: ProShelf
    let masked: Bool
    @State private var thumb: NSImage?

    var body: some View {
        Group {
            if masked {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.12))
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(.orange)
                }
            } else if let thumb {
                Image(nsImage: thumb).resizable().scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06))
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 72, height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onAppear {
            guard !masked else { return }
            loadThumbIfNeeded()
        }
        .onChange(of: masked) { hidden in
            if !hidden && thumb == nil { loadThumbIfNeeded() }
        }
    }

    private func loadThumbIfNeeded() {
        if let hit = ShelfThumbnailCache.shared.cached(for: item.id) {
            thumb = hit
        } else {
            ShelfThumbnailCache.shared.load(id: item.id, dataProvider: { shelf.imageData(for: item) }) { img in
                thumb = img
            }
        }
    }
}

/// 面板内联内容预览层（避免弹出独立 sheet 抢走微信 / Chrome / Cursor 焦点；支持 ↑↓ 连续切图、空格与 Esc 秒关、敏感遮罩临时查看）
private struct ShelfInlinePreviewCard: View {
    let item: ShelfItem
    let shelf: ProShelf
    let shielded: Bool
    let canPaste: Bool
    let destName: String
    @Binding var revealSecret: Bool
    let onPaste: () -> Void
    let onCopy: () -> Void
    let onDismissPanel: () -> Void
    let onClose: () -> Void

    private var isHidden: Bool {
        (item.sensitive || shielded) && !revealSecret
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                if item.sensitive || shielded {
                    Label(item.sensitiveTag ?? L("防窥保护中", "Privacy Shield"), systemImage: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                }
                Text(item.kind == .image ? item.title : (item.sourceApp ?? L("内容预览", "Preview")))
                    .font(.headline).lineLimit(1)
                Spacer()
                if item.createdAt != nil {
                    Text(item.relativeTimeText(now: Date())).font(.caption).foregroundStyle(.secondary)
                }
                if item.sensitive || shielded {
                    Button(revealSecret ? L("隐藏原文", "Mask") : L("显示原文", "Reveal")) {
                        revealSecret.toggle()
                    }
                    .controlSize(.small)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L("返回列表（空格或 Esc）", "Back to list (Space or Esc)"))
            }
            Divider()

            if isHidden {
                VStack(spacing: 10) {
                    Image(systemName: "lock.shield").font(.system(size: 30, weight: .light)).foregroundStyle(.orange)
                    if item.text != nil {
                        Text(verbatim: item.displayTitle(shielded: shielded))
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .padding(.horizontal, 16)
                    } else {
                        Text(L("敏感内容已自动隐藏，避免录屏或旁人窥视。", "Content masked for screen-recording and shoulder-surfing protection."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Button(L("临时查看完整内容", "Temporarily Reveal")) {
                        revealSecret = true
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            } else if item.kind == .image, let data = shelf.imageData(for: item), let img = NSImage(data: data) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(6)
                    .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            } else if let text = item.text {
                ScrollView {
                    Text(verbatim: text)
                        .font(.system(.body, design: text.contains("\n") ? .monospaced : .default))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(item.files, id: \.self) { url in
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: url.lastPathComponent).fontWeight(.medium)
                                    Text(verbatim: url.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                            }
                        }
                    }.padding(10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack(spacing: 8) {
                if item.kind == .image, let data = shelf.imageData(for: item), let img = NSImage(data: data) {
                    if PreviewTools.shared.onOCRImage != nil {
                        Button(L("识别文字", "Extract Text")) {
                            onDismissPanel()
                            PreviewTools.shared.runShelfOCR(img)
                        }
                    }
                    if PreviewTools.shared.onTranslateImage != nil {
                        Button(L("原位翻译", "Translate")) {
                            onDismissPanel()
                            PreviewTools.shared.runShelfTranslateImage(img)
                        }
                    }
                    Button(L("自动打码", "Redact")) {
                        onDismissPanel()
                        PreviewTools.shared.review(img, redact: true)
                    }
                    Button(L("另存 PNG…", "Save PNG…")) {
                        PreviewTools.shared.saveShelfPNG(data)
                    }
                } else if let text = item.text, PreviewTools.shared.onTranslateText != nil {
                    Button(L("快捷翻译", "Translate")) {
                        onDismissPanel()
                        PreviewTools.shared.runShelfTranslateText(text)
                    }
                } else if !item.files.isEmpty {
                    Button(L("在访达中显示", "Reveal in Finder")) {
                        let valid = item.files.filter { FileManager.default.fileExists(atPath: $0.path) }
                        if !valid.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(valid) }
                    }
                }
                Spacer()
                Button(L("返回", "Back"), action: onClose)
                Button(L("复制", "Copy"), action: onCopy)
                if canPaste {
                    Button(destName.isEmpty ? L("粘贴", "Paste") : L("粘贴到 \(destName)", "Paste to \(destName)"),
                           action: onPaste)
                        .buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ShelfView: View {
    @ObservedObject var shelf: ProShelf
    @ObservedObject var temporary: ClipboardHistory
    @ObservedObject var recording: ClipboardRecording
    @ObservedObject private var proGate = ProGate.shared
    let panel: QuickPanel
    let destination: PasteDestination?
    @State var persistent: Bool
    @State private var query = ""
    @State private var category: ShelfCategory = .all
    @State private var error = ""
    @State private var selection = QuickSelection()
    @State private var previewing = false
    @State private var revealSecret = false
    @State private var revealedRowID: UUID?
    @FocusState private var focus: Bool

    private var rows: [ShelfItem] {
        if !persistent {
            return temporary.matches(query).map { ShelfItem.temporaryItem(text: $0) }
        }
        return shelf.entries.filter { $0.matches(category: category) && $0.matches(query) }
    }

    private func use(_ row: ShelfItem, paste: Bool, plainTextOnly: Bool = false) {
        let imgData = row.kind == .image ? shelf.imageData(for: row) : nil
        guard row.copy(to: .general, resolvedImageData: imgData, plainTextOnly: plainTextOnly) else {
            error = L("复制失败，请检查原文件是否还在。", "Copy failed. Check the original file.")
            return
        }
        // 同步两套剪贴板计数，避免原图复用多出一条重复记录，也避免临时文字被超级剪贴板扫走落盘
        SparkUsageCounter.increment()
        shelf.ignoreCurrentChange()
        temporary.ignoreCurrentChange()
        let change = NSPasteboard.general.changeCount
        panel.hide()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [destination] in
            if paste && destination?.paste(change: change) == true { return }
            let msg = plainTextOnly && row.kind == .file
                ? L("已复制文件路径", "Path Copied")
                : L("已复制", "Copied")
            ToastHUD.shared.show(message: msg, symbol: "doc.on.doc")
        }
    }

    private var emptyMessage: String {
        if !query.isEmpty || (persistent && category != .all) { return L("没有匹配的记录", "No matching items") }
        if recording.paused { return L("已暂停记录，期间复制的内容不会被保存", "Recording paused. Copies won’t be saved.") }
        if persistent ? shelf.enabled : temporary.enabled {
            return L("新复制的内容会出现在这里", "New copies will appear here")
        }
        return L("打开「记录本栏」后，再复制内容。", "Turn on Record tab, then copy something.")
    }

    private func metadataLine(for item: ShelfItem) -> String {
        var parts: [String] = []
        if let app = item.sourceApp, !app.isEmpty { parts.append(app) }
        let rel = item.relativeTimeText()
        if !rel.isEmpty { parts.append(rel) }
        if let text = item.text {
            parts.append(L("\(text.count) 字", "\(text.count) chars"))
        } else if !item.paths.isEmpty {
            let parent = item.files.first?.deletingLastPathComponent().lastPathComponent ?? ""
            if item.paths.count > 1 {
                parts.append(L("\(item.paths.count) 项", "\(item.paths.count) items"))
            } else if !parent.isEmpty && !recording.privacyShield {
                parts.append(parent)
            }
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func leadingIcon(for item: ShelfItem, masked: Bool) -> some View {
        if item.kind == .image {
            ShelfThumbView(item: item, shelf: shelf, masked: masked)
        } else if masked {
            Image(systemName: "lock.fill")
                .foregroundStyle(.orange)
                .frame(width: 22)
        } else if let color = item.hexColor {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: color))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.2), lineWidth: 1))
                .frame(width: 24, height: 24)
        } else if let first = item.files.first {
            Image(nsImage: NSWorkspace.shared.icon(forFile: first.path))
                .resizable().frame(width: 26, height: 26)
        } else {
            Image(systemName: "text.alignleft")
                .foregroundStyle(.secondary)
                .frame(width: 22)
        }
    }

    private func dragProvider(for item: ShelfItem) -> NSItemProvider {
        if item.kind == .file, let first = item.files.first, FileManager.default.fileExists(atPath: first.path) {
            return NSItemProvider(object: first as NSURL)
        }
        if item.kind == .image, let url = shelf.imageFileURL(for: item) {
            return NSItemProvider(object: url as NSURL)
        }
        return NSItemProvider(object: (item.text ?? item.title) as NSString)
    }

    private func isRowMasked(_ item: ShelfItem) -> Bool {
        (item.sensitive || recording.privacyShield) && revealedRowID != item.id
    }

    private func entry(_ item: ShelfItem, _ index: Int) -> some View {
        let meta = metadataLine(for: item)
        let masked = isRowMasked(item)
        let shownText = masked ? item.displayTitle(shielded: recording.privacyShield) : item.title
        return HStack(spacing: 8) {
            if index < 9 {
                Text("\(index + 1)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
            }
            Button { use(item, paste: false) } label: {
                HStack(spacing: 10) {
                    leadingIcon(for: item, masked: masked)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            if item.sensitive {
                                Text(item.sensitiveTag ?? L("已打码", "Masked"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                            }
                            Text(verbatim: String(shownText.prefix(180)))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .foregroundStyle(masked ? .secondary : .primary)
                        }
                        if !meta.isEmpty {
                            Text(verbatim: meta)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if index == selection.index {
                        Image(systemName: "return").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onDrag { dragProvider(for: item) }

            // 快捷动作按钮（预览 / 图片提字或打码 / 隐私锁 / 收藏 / 删除）
            HStack(spacing: 4) {
                if item.sensitive || recording.privacyShield {
                    Button {
                        revealedRowID = (revealedRowID == item.id) ? nil : item.id
                    } label: {
                        Image(systemName: revealedRowID == item.id ? "eye.slash" : "eye")
                            .foregroundStyle(.orange)
                    }
                    .help(revealedRowID == item.id ? L("重新隐藏", "Hide secret") : L("临时查看原文", "Temporarily reveal"))
                    .accessibilityLabel(L("临时查看", "Reveal"))
                } else {
                    Button {
                        selection.index = index
                        revealSecret = false
                        previewing = true
                    } label: {
                        Image(systemName: "eye").foregroundStyle(.secondary)
                    }
                    .help(L("预览（空格）", "Preview (Space)"))
                    .accessibilityLabel(L("预览", "Preview"))
                }

                if item.kind == .image, let data = shelf.imageData(for: item), let img = NSImage(data: data),
                   PreviewTools.shared.onOCRImage != nil {
                    Button {
                        panel.hide()
                        PreviewTools.shared.runShelfOCR(img)
                    } label: {
                        Image(systemName: "text.viewfinder").foregroundStyle(.secondary)
                    }
                    .help(L("识别图片文字", "Extract Text"))
                    .accessibilityLabel(L("识别图片文字", "Extract Text"))
                }

                if persistent {
                    Button {
                        if revealedRowID == item.id { revealedRowID = nil }
                        shelf.toggleSensitive(item.id)
                    } label: {
                        Image(systemName: item.sensitive ? "lock.fill" : "lock.open")
                            .foregroundStyle(item.sensitive ? Color.orange : .secondary.opacity(0.75))
                    }
                    .help(item.sensitive ? L("取消隐私遮罩", "Remove privacy mask") : L("一键打码隐藏此条", "Mask this item"))
                    .accessibilityLabel(L("隐私遮罩", "Privacy mask"))

                    Button { shelf.favorite(item.id) } label: {
                        Image(systemName: item.favorite ? "star.fill" : "star")
                            .foregroundStyle(item.favorite ? Color.orange : .secondary)
                    }
                    .help(L("收藏或取消收藏", "Toggle star"))
                    .accessibilityLabel(L("收藏", "Star"))
                }

                Button {
                    if persistent { shelf.remove(item.id) } else if let text = item.text { temporary.remove(text) }
                } label: {
                    Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                }
                .help(L("删除", "Delete"))
                .accessibilityLabel(L("删除", "Delete"))
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(index == selection.index ? Color.accentColor.opacity(0.19) : Color.primary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 9))
        .contextMenu {
            if destination != nil {
                Button(L("粘贴到当前应用", "Paste to Active App")) { use(item, paste: true) }
                if item.kind != .image {
                    Button(item.kind == .file ? L("粘贴文件路径（⇧↩）", "Paste File Path (⇧↩)") : L("纯文本粘贴（⇧↩）", "Paste Plain Text (⇧↩)")) {
                        use(item, paste: true, plainTextOnly: true)
                    }
                }
            }
            Button(L("复制", "Copy")) { use(item, paste: false) }
            if item.kind == .file {
                Button(L("复制文件路径", "Copy File Path")) { use(item, paste: false, plainTextOnly: true) }
            }
            Button(L("预览（空格）", "Preview (Space)")) {
                selection.index = index
                revealSecret = false
                previewing = true
            }
            if item.sensitive || recording.privacyShield {
                Button(revealedRowID == item.id ? L("隐藏此条内容", "Mask Again") : L("临时查看原文", "Temporarily Reveal")) {
                    revealedRowID = (revealedRowID == item.id) ? nil : item.id
                }
            }
            Divider()
            if item.kind == .image, let data = shelf.imageData(for: item), let img = NSImage(data: data) {
                if PreviewTools.shared.onOCRImage != nil {
                    Button(L("识别图片文字", "Extract Text")) {
                        panel.hide()
                        PreviewTools.shared.runShelfOCR(img)
                    }
                }
                if PreviewTools.shared.onTranslateImage != nil {
                    Button(L("原位翻译图片", "Translate Image")) {
                        panel.hide()
                        PreviewTools.shared.runShelfTranslateImage(img)
                    }
                }
                Button(L("自动打码图片", "Redact Image")) {
                    panel.hide()
                    PreviewTools.shared.review(img, redact: true)
                }
                Button(L("另存为 PNG…", "Save as PNG…")) {
                    PreviewTools.shared.saveShelfPNG(data)
                }
            } else if let text = item.text, PreviewTools.shared.onTranslateText != nil {
                Button(L("快捷翻译文字", "Translate Text")) {
                    panel.hide()
                    PreviewTools.shared.runShelfTranslateText(text)
                }
            } else if !item.files.isEmpty {
                Button(L("在访达中显示", "Reveal in Finder")) {
                    let valid = item.files.filter { FileManager.default.fileExists(atPath: $0.path) }
                    if !valid.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(valid) }
                }
            }
            if persistent {
                Divider()
                Button(item.sensitive ? L("取消隐私遮罩", "Remove Privacy Mask") : L("设为隐私遮罩", "Mask Sensitive Item")) {
                    if revealedRowID == item.id { revealedRowID = nil }
                    shelf.toggleSensitive(item.id)
                }
                Button(item.favorite ? L("取消收藏", "Unstar") : L("收藏", "Star")) { shelf.favorite(item.id) }
            }
            Button(L("删除", "Delete"), role: .destructive) {
                if persistent { shelf.remove(item.id) } else if let text = item.text { temporary.remove(text) }
            }
        }
    }

    private var footerHint: String {
        if let dest = destination {
            if !dest.appName.isEmpty {
                return L("回车粘贴到 \(dest.appName) · ⇧回车纯文本 · ⌘1-9 直贴 · 空格预览",
                         "Return pastes to \(dest.appName) · ⇧Return plain · ⌘1-9 · Space preview")
            }
            return L("回车粘贴 · ⇧回车纯文本 · ⌘1-9 直贴 · 空格预览",
                     "Return pastes · ⇧Return plain · ⌘1-9 · Space preview")
        }
        return L("↑ ↓ 选择 · 回车复制 · ⌘1-9 复制 · 空格预览 · Esc 退出",
                 "↑ ↓ Select · Return copies · ⌘1-9 copies · Space preview · Esc")
    }

    private var privacyBadgeText: String {
        if !persistent {
            return L("仅存内存", "RAM Only")
        }
        switch recording.sensitivePolicy {
        case .mask:  return L("AES-256 加密 · 密钥自动遮罩", "AES-256 · Auto-mask")
        case .skip:  return L("AES-256 加密 · 自动跳过密钥", "AES-256 · Skip secrets")
        case .allow: return L("AES-256 加密", "AES-256")
        }
    }

    var body: some View {
        let items = rows
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                Picker("", selection: $persistent) {
                    Text(L("临时文字", "Text")).tag(false)
                    Text(ProGate.shared.showsProBadge ? L("超级剪贴板", "Clipboard Plus") + " · PRO" : L("超级剪贴板", "Clipboard Plus")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 260)
                Spacer()
                Button {
                    revealedRowID = nil
                    revealSecret = false
                    recording.setPrivacyShield(!recording.privacyShield)
                } label: {
                    Image(systemName: recording.privacyShield ? "lock.shield.fill" : "lock.shield")
                        .foregroundStyle(recording.privacyShield ? Color.orange : .secondary)
                }
                .buttonStyle(.plain)
                .help(recording.privacyShield
                      ? L("已开启防窥遮罩（点击恢复显示）", "Privacy shield ON (click to unmask)")
                      : L("一键防窥遮罩（录屏或投屏时隐藏列表全部内容）", "Privacy shield (mask all items for screen sharing)"))
                .accessibilityLabel(L("防窥遮罩", "Privacy Shield"))

                if recording.paused {
                    ClipboardPauseButton(recording: recording, history: temporary, shelf: shelf)
                        .controlSize(.small)
                } else {
                    ClipboardSourceSwitch(persistent: persistent, history: temporary, shelf: shelf,
                                          recording: recording, compact: true)
                        .id(persistent)
                }
                Button { panel.hide() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel(L("关闭", "Close"))
            }

            HStack(spacing: 8) {
                TextField(persistent ? L("搜索文字、文件名或来源应用", "Find text, filename or app") : L("搜索临时文字", "Find temporary text"), text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus)
                    .onSubmit {
                        if let item = selection.selected(rows) { use(item, paste: true) }
                    }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }

            if persistent {
                Picker("", selection: $category) {
                    ForEach(ShelfCategory.allCases, id: \.rawValue) { cat in
                        Text(cat.title).tag(cat)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            if destination == nil && !PasteDestination.isAccessibilityTrusted {
                HStack(spacing: 6) {
                    Image(systemName: "hand.tap").foregroundStyle(.orange)
                    Text(L("开启辅助功能权限后，按回车可直接粘贴到微信、飞书、Chrome、Cursor",
                           "Grant Accessibility to paste directly into apps on Return"))
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    Button(L("去开启", "Enable")) {
                        panel.hide()
                        PasteDestination.openAccessibilitySettings()
                    }
                    .controlSize(.mini)
                }
                .font(.caption)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
            }

            if recording.privacyShield {
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill").foregroundStyle(.orange)
                    Text(L("防窥遮罩已开启，列表正文与图片已隐藏，回车仍可正常粘贴。",
                           "Privacy shield active. Previews are masked; Return still pastes normally."))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button(L("退出防窥", "Unmask")) { recording.setPrivacyShield(false) }
                        .controlSize(.mini)
                }
                .font(.caption)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
            }

            if persistent && !shelf.notice.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "shield.lefthalf.filled").foregroundStyle(.orange)
                    Text(shelf.notice).lineLimit(1)
                    Spacer()
                    Button { shelf.notice = "" } label: { Image(systemName: "xmark").font(.caption2) }
                        .buttonStyle(.plain)
                }
                .font(.caption).foregroundStyle(.orange)
            }
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.orange) }

            if persistent && !proGate.isUnlocked && !items.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "lock.circle.fill").foregroundStyle(.orange)
                    Text(L("试用已结束，原有记录已保留，解锁后可继续记录新内容",
                           "Trial ended. Existing items are kept; unlock to resume recording."))
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    Button(L("去解锁", "Unlock")) {
                        ProUnlockWindowController.shared.present(for: .superClipboard) {
                            shelf.enable(true)
                        }
                    }
                    .controlSize(.mini)
                }
                .font(.caption)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
            }

            if previewing, let activeItem = selection.selected(items) {
                ShelfInlinePreviewCard(
                    item: activeItem,
                    shelf: shelf,
                    shielded: recording.privacyShield,
                    canPaste: destination != nil,
                    destName: destination?.appName ?? "",
                    revealSecret: $revealSecret,
                    onPaste: { use(activeItem, paste: true) },
                    onCopy: { use(activeItem, paste: false) },
                    onDismissPanel: { panel.hide() },
                    onClose: { previewing = false; revealSecret = false; focus = true }
                )
            } else if persistent && !proGate.isUnlocked && items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 28, weight: .regular))
                        .foregroundStyle(Color.accentColor)
                    Text(L("超级剪贴板支持本机 AES-256 加密保存图文与文件历史，并可直接联动提字、原位翻译与自动打码。",
                           "Clipboard Plus saves encrypted text, image and file history locally with instant paste, OCR and redaction."))
                        .multilineTextAlignment(.center)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 340)
                    Button(proGate.canStartTrial ? L("免费试用 7 天 / 输入激活码", "Start 7-Day Trial / Activate") : L("输入离线激活码解锁", "Activate with Offline Code")) {
                        ProUnlockWindowController.shared.present(for: .superClipboard) {
                            shelf.enable(true)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                ClipboardHint(icon: "doc.on.clipboard", text: emptyMessage)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                entry(item, index).id(index)
                            }
                        }
                    }.onChange(of: selection.index) { scroll.scrollTo($0) }
                }
            }

            Divider()
            HStack(spacing: 8) {
                Label(privacyBadgeText, systemImage: persistent ? "lock.fill" : "memorychip")
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Text("·").foregroundStyle(.quaternary)
                Text(footerHint).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                ClipboardClearButton(persistent: persistent, history: temporary, shelf: shelf)
                    .id(persistent)
                    .fixedSize()
            }.font(.caption).foregroundStyle(.secondary)
        }
        .padding(15)
        .onAppear {
            focus = true
            panel.arrow = { delta in
                let current = rows
                if delta == 0 {
                    if let item = selection.selected(current) { use(item, paste: true) }
                } else {
                    revealSecret = false
                    selection.move(delta, count: current.count)
                }
            }
            panel.plainPaste = {
                if let item = selection.selected(rows) {
                    use(item, paste: true, plainTextOnly: true)
                }
            }
            panel.quickPick = { idx in
                let current = rows
                if current.indices.contains(idx) {
                    use(current[idx], paste: true)
                }
            }
            panel.spacePreview = {
                if previewing {
                    previewing = false
                    revealSecret = false
                    focus = true
                    return true
                }
                // 搜索框为空时按空格打开内联预览，不影响正常输入含空格的搜索词
                guard query.isEmpty, selection.selected(rows) != nil else { return false }
                revealSecret = false
                previewing = true
                return true
            }
            panel.escapeOverride = {
                if previewing {
                    previewing = false
                    revealSecret = false
                    focus = true
                    return true
                }
                return false
            }
        }
        .onChange(of: query) { _ in selection.index = 0; previewing = false; revealSecret = false }
        .onChange(of: category) { _ in selection.index = 0; previewing = false; revealSecret = false }
        .onChange(of: persistent) { _ in selection.index = 0; query = ""; previewing = false; revealSecret = false; revealedRowID = nil; focus = true }
        .onChange(of: items.count) { n in
            selection.move(0, count: n)
            if n == 0 { previewing = false }
        }
    }
}
