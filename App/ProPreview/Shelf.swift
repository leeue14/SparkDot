import Cocoa
import SwiftUI
import Combine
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

    enum Kind {
        case text, image, file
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

    /// 识别纯色值文字（如 #FF6B00 / #333）以便展示色块预览
    var hexColor: NSColor? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines),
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

    func copy(to board: NSPasteboard, resolvedImageData: Data? = nil) -> Bool {
        if let text {
            board.clearContents()
            return board.setString(text, forType: .string)
        }
        if let imgData = resolvedImageData ?? image {
            board.clearContents()
            if board.setData(imgData, forType: .png) { return true }
            if let picture = NSImage(data: imgData) {
                return board.writeObjects([picture])
            }
            return false
        }
        guard !paths.isEmpty else { return false }
        let existing = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return false }
        board.clearContents()
        return board.writeObjects(existing as [NSURL])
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
        recording: .shared)
    let recording: ClipboardRecording
    private var pauseObserver: AnyCancellable?
    private let board: NSPasteboard
    private let defaults: UserDefaults
    private let folder: URL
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

    init(board: NSPasteboard, defaults: UserDefaults, folder: URL, recording: ClipboardRecording? = nil) {
        self.recording = recording ?? ClipboardRecording(defaults: defaults)
        self.board = board
        self.defaults = defaults
        self.folder = folder
        enabled = defaults.bool(forKey: key)
        if FileManager.default.fileExists(atPath: store.path) {
            do {
                var loaded = try PropertyListDecoder().decode([ShelfItem].self, from: Data(contentsOf: store))
                // 兼容独立图片文件与旧版内联图片数据，并补齐尺寸字段
                let imgDir = folder.appendingPathComponent("images", isDirectory: true)
                for i in loaded.indices {
                    if loaded[i].image == nil, let file = loaded[i].imageFile {
                        let url = imgDir.appendingPathComponent(file)
                        if let data = try? Data(contentsOf: url) {
                            loaded[i].image = data
                            loaded[i].imageByteCount = data.count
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
                // 过滤掉独立图片文件意外丢失的空条目
                entries = loaded.filter { $0.text != nil || $0.image != nil || !$0.paths.isEmpty }
            } catch {
                enabled = false
                notice = L("历史读取失败，请先备份或清空记录。", "History unreadable. Back it up or clear it first.")
            }
        }
        pauseObserver = self.recording.$paused.sink { [weak self] paused in
            self?.updateTimer(paused: paused)
        }
    }

    private static func imageDimensions(from data: Data) -> (width: Int, height: Int)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = meta[kCGImagePropertyPixelWidth] as? Int,
              let h = meta[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { return nil }
        return (w, h)
    }

    func imageData(for item: ShelfItem) -> Data? {
        if let data = item.image { return data }
        guard let file = item.imageFile else { return nil }
        return try? Data(contentsOf: imagesFolder.appendingPathComponent(file))
    }

    func imageFileURL(for item: ShelfItem) -> URL? {
        if let file = item.imageFile {
            let url = imagesFolder.appendingPathComponent(file)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        guard let data = item.image else { return nil }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SparkDot-Clip-\(item.id.uuidString.prefix(8)).png")
        try? data.write(to: temp, options: .atomic)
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
    func enable(_ value: Bool) {
        guard value != enabled else { return }
        if value && !ProGate.isAvailable(.superClipboard) { return }
        enabled = value
        defaults.set(value, forKey: key)
        updateTimer(paused: recording.paused)
    }

    func poll() {
        guard enabled, !recording.paused, board.changeCount != last else { return }
        last = board.changeCount
        let frontApp = board === NSPasteboard.general ? NSWorkspace.shared.frontmostApplication : nil
        let source = frontApp?.bundleIdentifier?.lowercased() ?? ""
        guard !["com.apple.passwords", "com.apple.keychainaccess", "com.agilebits.", "com.1password.",
                "com.bitwarden.", "org.keepassxc.", "com.keepassium.", "com.dashlane."].contains(where: source.hasPrefix),
              let types = board.types,
              !types.contains(where: { type in
                  ["concealed", "transient", "autogenerated", "onepassword", "typeit4me"].contains { type.rawValue.lowercased().contains($0) }
              }) else { return }

        var item = ShelfItem(createdAt: Date(), sourceApp: frontApp?.localizedName)
        if types.contains(.fileURL) {
            guard let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
                  !files.isEmpty, files.count <= 200 else { return }
            item.paths = files.map(\.path)
        } else if types.contains(.png) || types.contains(.tiff) {
            guard let data = board.data(forType: types.contains(.png) ? .png : .tiff),
                  data.count <= 48 * 1024 * 1024,
                  let sourceImg = CGImageSourceCreateWithData(data as CFData, nil),
                  let meta = CGImageSourceCopyPropertiesAtIndex(sourceImg, 0, nil) as? [CFString: Any],
                  let w = meta[kCGImagePropertyPixelWidth] as? Int, let h = meta[kCGImagePropertyPixelHeight] as? Int,
                  h > 0, w <= 16_000_000 / h else { notice = L("已跳过过大的图片", "Large image skipped"); return }
            if types.contains(.png) { item.image = data }
            else if let cg = CGImageSourceCreateImageAtIndex(sourceImg, 0, nil) {
                item.image = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
            }
            guard let finalData = item.image, finalData.count <= 8 * 1024 * 1024 else {
                notice = L("已跳过超过 8 MB 的图片", "Skipped an image over 8 MB"); return
            }
            item.imageWidth = w
            item.imageHeight = h
            item.imageByteCount = finalData.count
            item.imageFile = "\(item.id.uuidString).png"
        } else if types.contains(.string), let text = board.string(forType: .string), ClipboardHistory.eligible(text) {
            item.text = text
        } else { return }
        guard board.changeCount == last else { return }
        var next = entries
        if let i = next.firstIndex(where: { $0.paths == item.paths && $0.text == item.text && $0.image == item.image }) {
            var existing = next.remove(at: i)
            existing.createdAt = Date()
            if existing.sourceApp == nil { existing.sourceApp = item.sourceApp }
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
    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        ShelfThumbnailCache.shared.remove(for: id)
        save()
    }
    func clear() {
        last = board.changeCount
        entries = []
        ShelfThumbnailCache.shared.clear()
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

    /// 增量落盘：图片按独立 PNG 文件存放在 images/ 下（已落盘的不重复写），history.bin 仅存轻量索引
    private func enqueueWrite(_ snapshot: [ShelfItem]) {
        writer.async { [weak self, snapshot, store, folder, imagesFolder] in
            do {
                let fm = FileManager.default
                if snapshot.isEmpty {
                    if fm.fileExists(atPath: store.path) { try fm.removeItem(at: store) }
                    if fm.fileExists(atPath: imagesFolder.path) { try fm.removeItem(at: imagesFolder) }
                    return
                }
                try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                var liveFiles = Set<String>()
                var indexEntries: [ShelfItem] = []
                indexEntries.reserveCapacity(snapshot.count)

                for var entry in snapshot {
                    if let imgData = entry.image {
                        try fm.createDirectory(at: imagesFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                        let filename = entry.imageFile ?? "\(entry.id.uuidString).png"
                        let fileURL = imagesFolder.appendingPathComponent(filename)
                        if !fm.fileExists(atPath: fileURL.path) {
                            try imgData.write(to: fileURL, options: .atomic)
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

                let data = try PropertyListEncoder().encode(indexEntries)
                try data.write(to: store, options: .atomic)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: store.path)
            } catch {
                DispatchQueue.main.async { self?.notice = L("历史写入失败，请检查磁盘。", "History could not be saved.") }
            }
        }
    }
}

/// 异步缩略图视图：滚动时不阻塞主线程
private struct ShelfThumbView: View {
    let item: ShelfItem
    let shelf: ProShelf
    @State private var thumb: NSImage?

    var body: some View {
        Group {
            if let thumb {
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
            if let hit = ShelfThumbnailCache.shared.cached(for: item.id) {
                thumb = hit
            } else {
                ShelfThumbnailCache.shared.load(id: item.id, dataProvider: { shelf.imageData(for: item) }) { img in
                    thumb = img
                }
            }
        }
    }
}

/// 轻量内容预览浮层（支持大图查看、全文浏览、一键提字/翻译/保存）
private struct ShelfPreviewSheet: View {
    let item: ShelfItem
    let shelf: ProShelf
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(item.kind == .image ? item.title : (item.sourceApp ?? L("内容预览", "Preview")))
                    .font(.headline).lineLimit(1)
                Spacer()
                if let created = item.createdAt {
                    Text(item.relativeTimeText(now: Date())).font(.caption).foregroundStyle(.secondary)
                    let _ = created
                }
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
            Divider()
            if item.kind == .image, let data = shelf.imageData(for: item), let img = NSImage(data: data) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 310)
                    .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            } else if let text = item.text {
                ScrollView {
                    Text(verbatim: text)
                        .font(.system(.body, design: text.contains("\n") ? .monospaced : .default))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(maxHeight: 310)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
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
                    }.padding(8)
                }
                .frame(maxHeight: 310)
            }
            HStack(spacing: 8) {
                if item.kind == .image, let data = shelf.imageData(for: item), let img = NSImage(data: data) {
                    if PreviewTools.shared.onOCRImage != nil {
                        Button(L("识别文字", "Extract Text")) {
                            onClose()
                            PreviewTools.shared.runShelfOCR(img)
                        }
                    }
                    if PreviewTools.shared.onTranslateImage != nil {
                        Button(L("原位翻译", "Translate")) {
                            onClose()
                            PreviewTools.shared.runShelfTranslateImage(img)
                        }
                    }
                    Button(L("另存 PNG…", "Save PNG…")) {
                        PreviewTools.shared.saveShelfPNG(data)
                    }
                } else if let text = item.text, PreviewTools.shared.onTranslateText != nil {
                    Button(L("快捷翻译", "Translate")) {
                        onClose()
                        PreviewTools.shared.runShelfTranslateText(text)
                    }
                } else if !item.files.isEmpty {
                    Button(L("在访达中显示", "Reveal in Finder")) {
                        let valid = item.files.filter { FileManager.default.fileExists(atPath: $0.path) }
                        if !valid.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(valid) }
                    }
                }
                Spacer()
                Button(L("关闭", "Close"), action: onClose)
                Button(L("复制", "Copy"), action: onCopy).buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 520)
    }
}

struct ShelfView: View {
    @ObservedObject var shelf: ProShelf
    @ObservedObject var temporary: ClipboardHistory
    @ObservedObject var recording: ClipboardRecording
    let panel: QuickPanel
    let destination: PasteDestination?
    @State var persistent: Bool
    @State private var query = ""
    @State private var category: ShelfCategory = .all
    @State private var error = ""
    @State private var selection = QuickSelection()
    @State private var previewItem: ShelfItem?
    @FocusState private var focus: Bool

    private var rows: [ShelfItem] {
        if !persistent { return temporary.matches(query).map { ShelfItem(text: $0) } }
        return shelf.entries.filter { $0.matches(category: category) && $0.matches(query) }
    }

    private func use(_ row: ShelfItem, paste: Bool) {
        let imgData = row.kind == .image ? shelf.imageData(for: row) : nil
        guard row.copy(to: .general, resolvedImageData: imgData) else {
            error = L("复制失败，请检查原文件是否还在。", "Copy failed. Check the original file.")
            return
        }
        // 同步两套剪贴板计数，避免原图复用多出一条重复记录，也避免临时文字被超级剪贴板扫走落盘
        shelf.ignoreCurrentChange()
        temporary.ignoreCurrentChange()
        let change = NSPasteboard.general.changeCount
        panel.hide()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [destination] in
            if paste && destination?.paste(change: change) == true { return }
            ToastHUD.shared.show(message: L("已复制", "Copied"), symbol: "doc.on.doc")
        }
    }

    private var emptyMessage: String {
        if !query.isEmpty || (persistent && category != .all) { return L("没有匹配的记录", "No matching items") }
        if recording.paused { return L("已暂停记录", "Recording paused") }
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
            } else if !parent.isEmpty {
                parts.append(parent)
            }
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func leadingIcon(for item: ShelfItem) -> some View {
        if item.kind == .image {
            ShelfThumbView(item: item, shelf: shelf)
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

    private func entry(_ item: ShelfItem, _ index: Int) -> some View {
        let meta = metadataLine(for: item)
        return HStack(spacing: 8) {
            if index < 9 {
                Text("\(index + 1)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
            }
            Button { use(item, paste: false) } label: {
                HStack(spacing: 10) {
                    leadingIcon(for: item)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: String(item.title.prefix(180)))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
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

            // 快捷动作按钮（预览 / 图片一键提字 / 翻译 / 收藏 / 删除）
            HStack(spacing: 4) {
                Button { previewItem = item } label: {
                    Image(systemName: "eye").foregroundStyle(.secondary)
                }
                .help(L("预览（空格）", "Preview (Space)"))
                .accessibilityLabel(L("预览", "Preview"))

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
            }
            Button(L("复制", "Copy")) { use(item, paste: false) }
            Button(L("预览", "Preview")) { previewItem = item }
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
                return L("↑ ↓ 选择 · 回车粘贴到 \(dest.appName) · ⌘1 到 9 直贴", "↑ ↓ Select · Return pastes to \(dest.appName) · ⌘1-9 quick paste")
            }
            return L("↑ ↓ 选择 · 回车粘贴 · ⌘1 到 9 直贴 · 空格预览", "↑ ↓ Select · Return pastes · ⌘1-9 quick paste")
        }
        return L("↑ ↓ 选择 · 回车复制 · ⌘1 到 9 复制 · Esc 退出", "↑ ↓ Select · Return copies · ⌘1-9 copies · Esc closes")
    }

    var body: some View {
        let items = rows
        VStack(spacing: 10) {
            HStack {
                Picker("", selection: $persistent) {
                    Text(L("临时文字", "Text")).tag(false)
                    Text(ProGate.shared.showsProBadge ? L("超级剪贴板", "Clipboard Plus") + " · PRO" : L("超级剪贴板", "Clipboard Plus")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 265)
                Spacer()
                if recording.paused {
                    ClipboardPauseButton(recording: recording, history: temporary, shelf: shelf)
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
            if persistent && !shelf.notice.isEmpty { Text(shelf.notice).font(.caption).foregroundStyle(.orange) }
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.orange) }
            if items.isEmpty {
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
            HStack {
                Text(footerHint).lineLimit(1).truncationMode(.tail)
                Spacer()
                ClipboardClearButton(persistent: persistent, history: temporary, shelf: shelf)
                    .id(persistent)
                    .fixedSize()
            }.font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .sheet(item: $previewItem) { item in
            ShelfPreviewSheet(
                item: item,
                shelf: shelf,
                onCopy: {
                    previewItem = nil
                    use(item, paste: false)
                },
                onClose: { previewItem = nil }
            )
        }
        .onAppear {
            focus = true
            panel.arrow = { delta in
                let current = rows
                if delta == 0 {
                    if let item = selection.selected(current) { use(item, paste: true) }
                } else { selection.move(delta, count: current.count) }
            }
            panel.quickPick = { idx in
                let current = rows
                if current.indices.contains(idx) {
                    use(current[idx], paste: true)
                }
            }
            panel.spacePreview = {
                // 仅当搜索框为空时按空格打开预览，不影响正常输入含空格的搜索词
                guard query.isEmpty, previewItem == nil, let item = selection.selected(rows) else { return false }
                previewItem = item
                return true
            }
        }
        .onChange(of: query) { _ in selection.index = 0 }
        .onChange(of: category) { _ in selection.index = 0 }
        .onChange(of: persistent) { _ in selection.index = 0; query = ""; focus = true }
        .onChange(of: items.count) { n in selection.move(0, count: n) }
    }
}
