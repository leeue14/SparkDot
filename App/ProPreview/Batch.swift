import Cocoa
import SwiftUI
import UniformTypeIdentifiers

enum ImageWorkError: LocalizedError {
    case unreadable, multipleFrames, tooLarge, encoding, target
    var errorDescription: String? {
        switch self {
        case .unreadable: return L("无法读取", "Unreadable")
        case .multipleFrames: return L("已跳过动图或多页图片", "Animation or multiple frames")
        case .tooLarge: return L("图片过大，请缩小最长边", "Image too large. Reduce the long edge.")
        case .encoding: return L("导出失败", "Encoding failed")
        case .target: return L("目标太小，无法生成可读图片", "Size limit not met. Reduce dimensions.")
        }
    }
}

struct BatchImportReport: Equatable {
    var urls: [URL]
    var addedCount: Int
    var skippedNonImages: Int
    var truncatedCount: Int
}

enum BatchInputResolver {
    static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "heic", "heif", "avif", "tiff", "tif", "bmp", "gif"
    ]
    private static let temporaryExtensions: Set<String> = [
        "part", "download", "crdownload", "tmp"
    ]
    private static let skippedFolders: Set<String> = [
        "node_modules", "DerivedData", "Pods", "__pycache__", ".git", "target", "build", ".build"
    ]

    static func isSupportedImageFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard !name.hasPrefix(".") else { return false }
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, !temporaryExtensions.contains(ext) else { return false }
        if supportedExtensions.contains(ext) { return true }
        if let ut = UTType(filenameExtension: ext), ut.conforms(to: .image) {
            return true
        }
        return false
    }

    private static func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// 接收混合的文件与文件夹 URL（含嵌套目录），过滤非图片、去重保序并遵守单批上限
    static func collectImages(
        from incoming: [URL],
        existing: [URL] = [],
        limit: Int = AppConfig.maxBatchActionFiles
    ) -> BatchImportReport {
        var seen = Set<String>()
        var result: [URL] = []
        result.reserveCapacity(min(limit, existing.count + incoming.count))

        for item in existing {
            let key = canonicalPath(item)
            if seen.insert(key).inserted {
                if result.count < limit {
                    result.append(item)
                }
            }
        }
        let initialCount = result.count
        var skippedNonImages = 0
        var truncatedCount = 0

        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isPackageKey, .isSymbolicLinkKey]

        func appendCandidate(_ fileURL: URL) {
            let key = canonicalPath(fileURL)
            guard !seen.contains(key) else { return }
            if result.count >= limit {
                seen.insert(key)
                truncatedCount += 1
                return
            }
            seen.insert(key)
            result.append(fileURL)
        }

        for rawURL in incoming {
            let url = rawURL.standardizedFileURL
            guard let values = try? url.resourceValues(forKeys: keys) else {
                skippedNonImages += 1
                continue
            }
            if values.isDirectory == true && values.isPackage != true {
                guard let enumerator = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: Array(keys),
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else { continue }

                var folderImages: [URL] = []
                var scanned = 0
                let maxScan = 15_000
                for case let child as URL in enumerator {
                    scanned += 1
                    if scanned > maxScan { break }
                    guard let cv = try? child.resourceValues(forKeys: keys) else { continue }
                    if cv.isDirectory == true {
                        if skippedFolders.contains(child.lastPathComponent) {
                            enumerator.skipDescendants()
                        }
                        continue
                    }
                    guard cv.isRegularFile == true || cv.isSymbolicLink == true else { continue }
                    if isSupportedImageFile(child) {
                        folderImages.append(child)
                    }
                }
                folderImages.sort {
                    $0.path.localizedStandardCompare($1.path) == .orderedAscending
                }
                for img in folderImages {
                    appendCandidate(img)
                }
            } else {
                if isSupportedImageFile(url) {
                    appendCandidate(url)
                } else {
                    skippedNonImages += 1
                }
            }
        }

        return BatchImportReport(
            urls: result,
            addedCount: max(0, result.count - initialCount),
            skippedNonImages: skippedNonImages,
            truncatedCount: truncatedCount
        )
    }
}

struct BatchRecipe: Equatable {
    var jpeg = true
    var edge = 0
    var quality = 0.85
    var maxKB = 0

    static func encode(_ image: CGImage, jpeg: Bool, quality: Double = 1) throws -> Data {
        let type = jpeg ? UTType.jpeg : .png
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw ImageWorkError.encoding }
        let props: [CFString: Any] = jpeg ? [kCGImageDestinationLossyCompressionQuality: quality] : [:]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ImageWorkError.encoding }
        return data as Data
    }

    struct Output {
        let data: Data
        let width: Int
        let height: Int
    }

    struct PreviewComparison {
        let beforeImage: CGImage
        let afterImage: CGImage
        let beforeBytes: Int
        let afterBytes: Int
        let beforeWidth: Int
        let beforeHeight: Int
        let afterWidth: Int
        let afterHeight: Int
    }

    func prepare(_ url: URL) throws -> Output {
        var size = edge
        for _ in 0..<15 {
            try Task.checkCancellation()
            let attempt = try autoreleasepool { try render(url, edge: size) }
            if !jpeg || maxKB == 0 || attempt.data.count <= maxKB * 1024 { return attempt }
            let longest = max(attempt.width, attempt.height)
            guard longest > 64 else { throw ImageWorkError.target }
            let ratio = sqrt(Double(maxKB * 1024) / Double(attempt.data.count))
            size = max(64, Int(Double(longest) * min(0.85, ratio * 0.92)))
        }
        throw ImageWorkError.target
    }

    /// 生成真实编码后再解码的原位前后对比图像与尺寸统计（如实呈现 JPEG 压缩伪影、透明底填白与缩图清晰度）
    func makePreviewComparison(_ url: URL, maxDisplayEdge: Int = 3840) throws -> PreviewComparison {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let origW = props[kCGImagePropertyPixelWidth] as? Int,
              let origH = props[kCGImagePropertyPixelHeight] as? Int,
              origW > 0, origH > 0 else {
            throw ImageWorkError.unreadable
        }
        guard CGImageSourceGetCount(src) == 1 else { throw ImageWorkError.multipleFrames }

        let origLimit = min(max(origW, origH), max(512, maxDisplayEdge))
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: origLimit,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let beforeCG = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
            throw ImageWorkError.unreadable
        }
        // orient 后的真实宽高（兼容竖拍带 EXIF Orientation 的照片）
        let orientedBeforeW: Int
        let orientedBeforeH: Int
        if let orient = props[kCGImagePropertyOrientation] as? Int, (5...8).contains(orient) {
            orientedBeforeW = origH
            orientedBeforeH = origW
        } else {
            orientedBeforeW = origW
            orientedBeforeH = origH
        }

        let prepared = try prepare(url)
        guard let outSrc = CGImageSourceCreateWithData(prepared.data as CFData, nil) else {
            throw ImageWorkError.encoding
        }
        let afterLimit = min(max(prepared.width, prepared.height), max(512, maxDisplayEdge))
        let afterOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: afterLimit,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let afterCG = CGImageSourceCreateThumbnailAtIndex(outSrc, 0, afterOpts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(outSrc, 0, nil) else {
            throw ImageWorkError.encoding
        }
        let beforeBytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return PreviewComparison(
            beforeImage: beforeCG,
            afterImage: afterCG,
            beforeBytes: beforeBytes,
            afterBytes: prepared.data.count,
            beforeWidth: orientedBeforeW,
            beforeHeight: orientedBeforeH,
            afterWidth: prepared.width,
            afterHeight: prepared.height
        )
    }

    private func render(_ url: URL, edge: Int) throws -> Output {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { throw ImageWorkError.unreadable }
        guard CGImageSourceGetCount(src) == 1 else { throw ImageWorkError.multipleFrames }
        let limit = edge > 0 ? min(edge, max(w, h)) : max(w, h)
        guard limit <= 16000, Double(w) * Double(h) * pow(Double(limit) / Double(max(w, h)), 2) <= 50_000_000 else { throw ImageWorkError.tooLarge }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let raw = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
              let ctx = CGContext(
                data: nil,
                width: raw.width,
                height: raw.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { throw ImageWorkError.unreadable }
        let bounds = CGRect(x: 0, y: 0, width: raw.width, height: raw.height)
        if jpeg { ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(bounds) }
        ctx.draw(raw, in: bounds)
        // Only the transformed pixels reach the output. No GPS, source thumbnail or EXIF.
        guard let image = ctx.makeImage() else { throw ImageWorkError.encoding }
        var result = try Self.encode(image, jpeg: jpeg, quality: quality)
        if jpeg && maxKB > 0 && result.count > maxKB * 1024 {
            var low = min(0.53, quality), high = quality
            result = try Self.encode(image, jpeg: true, quality: low)
            if result.count > maxKB * 1024 {
                return Output(data: result, width: image.width, height: image.height)
            }
            for _ in 0..<7 {
                try Task.checkCancellation()
                let mid = (low + high) / 2
                let attempt = try Self.encode(image, jpeg: true, quality: mid)
                if attempt.count <= maxKB * 1024 { low = mid; result = attempt } else { high = mid }
            }
        }
        return Output(data: result, width: image.width, height: image.height)
    }

    func convert(_ url: URL, to directory: URL) throws -> URL {
        let result = try prepare(url).data
        let dest = FileCreationHelper.uniqueURL(
            in: directory,
            baseName: url.deletingPathExtension().lastPathComponent + "-SparkDot",
            ext: jpeg ? "jpg" : "png"
        )
        try result.write(to: dest, options: .withoutOverwriting)
        return dest
    }
}

private struct BatchEstimateStat: Equatable {
    var beforeBytes: Int
    var afterBytes: Int
    var width: Int
    var height: Int
    var errorMessage: String?

    var summaryLabel: String {
        if let errorMessage { return errorMessage }
        let before = ByteCountFormatter.string(fromByteCount: Int64(beforeBytes), countStyle: .binary)
        let after = ByteCountFormatter.string(fromByteCount: Int64(afterBytes), countStyle: .binary)
        let warning = afterBytes > beforeBytes ? L("变大 · ", "Larger · ") : ""
        return "\(warning)\(before) → \(after)  ·  \(width) × \(height)"
    }
}

private enum BatchPreviewMode: Int, CaseIterable {
    case split
    case afterOnly
    case beforeOnly

    var title: String {
        switch self {
        case .split:      return L("对比帘", "Split")
        case .afterOnly:  return L("处理后", "After")
        case .beforeOnly: return L("原图", "Before")
        }
    }
}

private struct CheckerboardBackground: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 10
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(nsColor: .controlBackgroundColor).opacity(0.65)))
            let cols = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            var darkPath = Path()
            for r in 0..<rows {
                for c in 0..<cols where (r + c).isMultiple(of: 2) {
                    darkPath.addRect(CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell))
                }
            }
            context.fill(darkPath, with: .color(Color.primary.opacity(0.06)))
        }
    }
}

struct BatchView: View {
    @State var files: [URL]
    @State private var selectedFile: URL?
    @State private var recipe = BatchRecipe()
    @State private var target = ""
    @State private var preset = 4
    @State private var stats: [URL: BatchEstimateStat] = [:]
    @State private var comparison: BatchRecipe.PreviewComparison?
    @State private var comparisonError: String?
    @State private var loadingComparison = false
    @State private var previewMode: BatchPreviewMode = .split
    @State private var actualPixelZoom = false
    @State private var splitRatio: CGFloat = 0.5
    @State private var isDropTargeted = false
    @State private var progress = 0
    @State private var busy = false
    @State private var info = ""
    @State private var output: [URL] = []
    @State private var problems: [String] = []
    @State private var normalizedInitial = false

    private struct EstimateRequest: Equatable {
        var files: [URL]
        var recipe: BatchRecipe
        var target: String
        var busy: Bool
    }

    private struct PreviewRequest: Equatable {
        var selected: URL?
        var recipe: BatchRecipe
        var target: String
        var busy: Bool
    }

    private var estimateRequest: EstimateRequest {
        EstimateRequest(files: files, recipe: recipe, target: target, busy: busy)
    }

    private var previewRequest: PreviewRequest {
        PreviewRequest(selected: selectedFile, recipe: recipe, target: target, busy: busy)
    }

    private var valid: Bool {
        !files.isEmpty && files.count <= AppConfig.maxBatchActionFiles &&
        (!recipe.jpeg || target.isEmpty || (1...102400).contains(Int(target) ?? 0))
    }

    private var effectiveRecipe: BatchRecipe {
        var options = recipe
        options.maxKB = options.jpeg ? (Int(target) ?? 0) : 0
        return options
    }

    private var totalSummaryText: String? {
        guard !files.isEmpty else { return nil }
        var totalBefore: Int64 = 0
        var totalAfter: Int64 = 0
        var readyCount = 0
        for file in files {
            if let s = stats[file], s.errorMessage == nil {
                totalBefore += Int64(s.beforeBytes)
                totalAfter += Int64(s.afterBytes)
                readyCount += 1
            }
        }
        guard readyCount > 0, totalBefore > 0 else { return nil }
        let beforeStr = ByteCountFormatter.string(fromByteCount: totalBefore, countStyle: .binary)
        let afterStr = ByteCountFormatter.string(fromByteCount: totalAfter, countStyle: .binary)
        let deltaPct = Int(round((Double(totalAfter - totalBefore) / Double(totalBefore)) * 100.0))
        let pctStr = deltaPct <= 0
            ? L("省 \(-deltaPct)%", "\(-deltaPct)% smaller")
            : L("增 +\(deltaPct)%", "+\(deltaPct)% larger")
        return "\(beforeStr) → \(afterStr)（\(pctStr)）"
    }

    private func mergeIncomingURLs(_ urls: [URL], replace: Bool = false) {
        let base = replace ? [] : files
        let report = BatchInputResolver.collectImages(from: urls, existing: base)
        files = report.urls
        output = []
        problems = []

        if let current = selectedFile, files.contains(current) {
            // 保持当前选中项
        } else {
            selectedFile = files.first
        }

        if report.addedCount == 0 && !urls.isEmpty {
            if report.truncatedCount > 0 {
                info = L("已达单批 100 张上限，超出图片已略过", "Limit of 100 images reached; extras skipped")
            } else if report.skippedNonImages > 0 {
                info = L("未在所选项中找到支持的图片文件", "No supported images found")
            } else {
                info = L("所选图片已在列表中", "Images already in list")
            }
        } else if report.truncatedCount > 0 {
            info = L("已导入 \(report.addedCount) 张（单次上限 100 张，超出 \(report.truncatedCount) 张已略过）",
                     "Added \(report.addedCount) images (limit 100, skipped \(report.truncatedCount) extra)")
        } else {
            info = ""
        }
    }

    private func removeFile(_ url: URL) {
        guard let idx = files.firstIndex(of: url) else { return }
        files.remove(at: idx)
        stats.removeValue(forKey: url)
        if selectedFile == url {
            if files.isEmpty {
                selectedFile = nil
            } else {
                selectedFile = files[min(idx, files.count - 1)]
            }
        }
    }

    private func clearAll() {
        files = []
        selectedFile = nil
        stats = [:]
        comparison = nil
        comparisonError = nil
        output = []
        problems = []
        info = ""
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !busy, !providers.isEmpty else { return false }
        let typeID = UTType.fileURL.identifier
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(typeID) }
        guard !matching.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var droppedURLs: [URL] = []

        for provider in matching {
            group.enter()
            provider.loadItem(forTypeIdentifier: typeID, options: nil) { item, _ in
                defer { group.leave() }
                var resolved: URL?
                if let url = item as? URL {
                    resolved = url
                } else if let nsurl = item as? NSURL {
                    resolved = nsurl as URL
                } else if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let str = item as? String {
                    resolved = URL(string: str)
                }
                if let fileURL = resolved, fileURL.isFileURL {
                    lock.lock()
                    droppedURLs.append(fileURL)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            if !droppedURLs.isEmpty {
                mergeIncomingURLs(droppedURLs, replace: false)
            }
        }
        return true
    }

    func estimate() async {
        stats = [:]
        guard valid, !busy else { return }
        try? await Task.sleep(nanoseconds: 220_000_000)
        if Task.isCancelled { return }
        let options = effectiveRecipe
        for file in files {
            if Task.isCancelled { return }
            let worker = Task.detached(priority: .utility) { [options] () -> BatchEstimateStat in
                let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                do {
                    let result = try options.prepare(file)
                    return BatchEstimateStat(
                        beforeBytes: bytes,
                        afterBytes: result.data.count,
                        width: result.width,
                        height: result.height,
                        errorMessage: nil
                    )
                } catch {
                    return BatchEstimateStat(
                        beforeBytes: bytes,
                        afterBytes: 0,
                        width: 0,
                        height: 0,
                        errorMessage: error.localizedDescription
                    )
                }
            }
            let stat = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            if Task.isCancelled { return }
            stats[file] = stat
        }
    }

    func refreshSelectedPreview() async {
        guard let targetFile = selectedFile, files.contains(targetFile), valid, !busy else {
            comparison = nil
            comparisonError = nil
            loadingComparison = false
            return
        }
        loadingComparison = true
        comparisonError = nil
        try? await Task.sleep(nanoseconds: 140_000_000)
        if Task.isCancelled { return }
        let options = effectiveRecipe
        let worker = Task.detached(priority: .userInitiated) { [options] in
            Result { try options.makePreviewComparison(targetFile) }
        }
        let outcome = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
        if Task.isCancelled { return }
        loadingComparison = false
        switch outcome {
        case .success(let pair):
            comparison = pair
            comparisonError = nil
            stats[targetFile] = BatchEstimateStat(
                beforeBytes: pair.beforeBytes,
                afterBytes: pair.afterBytes,
                width: pair.afterWidth,
                height: pair.afterHeight,
                errorMessage: nil
            )
        case .failure(let err):
            comparison = nil
            comparisonError = err.localizedDescription
        }
    }

    // 跟随发起操作的批处理窗口，避免文件选择器跑到另一块屏幕。
    private func choose(_ panel: NSOpenPanel, onSelection: @escaping ([URL]) -> Void) {
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK { onSelection(panel.urls) }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }

    func select() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .folder]
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("添加", "Add")
        choose(panel) { urls in
            mergeIncomingURLs(urls, replace: false)
        }
    }

    func export() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = L("另存到这里", "Save copies here")
        choose(panel) { urls in
            if let folder = urls.first { exportCopies(to: folder) }
        }
    }

    private func exportCopies(to folder: URL) {
        busy = true; progress = 0; info = ""; output = []; problems = []
        let plan = effectiveRecipe
        let currentFiles = files
        DispatchQueue.global(qos: .userInitiated).async {
            for (i, file) in currentFiles.enumerated() {
                let result = autoreleasepool { Result { try plan.convert(file, to: folder) } }
                DispatchQueue.main.async {
                    switch result {
                    case .success(let url): output.append(url)
                    case .failure(let error): problems.append(file.lastPathComponent + " · " + error.localizedDescription)
                    }
                    progress = i + 1
                    if progress == currentFiles.count {
                        busy = false
                        if !output.isEmpty { SparkUsageCounter.increment() }
                        info = L("已导出 \(output.count) 张，跳过 \(problems.count) 张", "Saved \(output.count), skipped \(problems.count)")
                    }
                }
            }
        }
    }

    private var emptyDropZone: some View {
        VStack(spacing: 12) {
            Image(systemName: isDropTargeted ? "tray.and.arrow.down.fill" : "photo.on.rectangle.angled")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
            Text(L("拖入图片或整个文件夹", "Drop images or folders here"))
                .font(.headline)
            Text(L("支持 PNG、JPEG、WebP、HEIC、TIFF 等格式，自动递归提取文件夹内图片（单批最多 100 张）",
                   "Supports PNG, JPEG, WebP, HEIC, TIFF and folders recursively (up to 100 images per batch)"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button(L("添加图片或文件夹…", "Add Images or Folder…"), action: select)
                .controlSize(.regular)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: 158)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor).opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.28),
                    style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1.2, dash: [6, 4])
                )
        )
    }

    private var fileListColumn: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(files, id: \.self) { file in
                    let isSelected = (file == selectedFile)
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                            .resizable()
                            .frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: file.lastPathComponent)
                                .font(.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let stat = stats[file] {
                                Text(stat.summaryLabel)
                                    .font(.caption2)
                                    .foregroundStyle(
                                        stat.errorMessage != nil ? Color.orange :
                                            (stat.afterBytes > stat.beforeBytes ? Color.orange : Color.secondary)
                                    )
                                    .lineLimit(1)
                            } else if valid && !busy {
                                Text(L("试算中…", "Estimating…"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        Button {
                            removeFile(file)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(L("移除此图", "Remove"))
                        .disabled(busy)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedFile = file
                    }
                    .help(file.path)
                }
            }
            .padding(6)
        }
        .frame(width: 285)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.16), lineWidth: isDropTargeted ? 2 : 1)
        )
    }

    @ViewBuilder
    private func compareStage(_ pair: BatchRecipe.PreviewComparison, availableSize: CGSize) -> some View {
        let refW = CGFloat(max(1, previewMode == .afterOnly && actualPixelZoom ? pair.afterWidth : pair.beforeWidth))
        let refH = CGFloat(max(1, previewMode == .afterOnly && actualPixelZoom ? pair.afterHeight : pair.beforeHeight))
        let padW = max(40, availableSize.width - 16)
        let padH = max(40, availableSize.height - 16)
        let fitScale = min(padW / refW, padH / refH, 1.0)
        let scale = actualPixelZoom ? 1.0 : fitScale
        let drawSize = CGSize(width: max(1, round(refW * scale)), height: max(1, round(refH * scale)))

        let content = ZStack(alignment: .topLeading) {
            CheckerboardBackground()
                .frame(width: drawSize.width, height: drawSize.height)

            switch previewMode {
            case .afterOnly:
                Image(decorative: pair.afterImage, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: drawSize.width, height: drawSize.height)

            case .beforeOnly:
                Image(decorative: pair.beforeImage, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: drawSize.width, height: drawSize.height)

            case .split:
                let splitX = min(max(drawSize.width * splitRatio, 0), drawSize.width)
                Image(decorative: pair.afterImage, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: drawSize.width, height: drawSize.height)

                Image(decorative: pair.beforeImage, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: drawSize.width, height: drawSize.height)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: splitX, height: drawSize.height)
                    }

                // 分割竖线与拖拽手柄
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: drawSize.height)
                    .shadow(color: .black.opacity(0.45), radius: 2)
                    .offset(x: max(0, splitX - 1))

                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 26, height: 26)
                        .shadow(color: .black.opacity(0.32), radius: 3, y: 1)
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.78))
                }
                .offset(x: splitX - 13, y: max(0, drawSize.height / 2 - 13))
            }
        }
        .frame(width: drawSize.width, height: drawSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard previewMode == .split, drawSize.width > 1 else { return }
                    splitRatio = min(max(value.location.x / drawSize.width, 0.02), 0.98)
                },
            including: previewMode == .split ? .all : .none
        )

        if actualPixelZoom {
            ScrollView([.horizontal, .vertical]) {
                content
                    .padding(8)
                    .frame(minWidth: availableSize.width, minHeight: availableSize.height)
            }
        } else {
            ZStack {
                content
            }
            .frame(width: availableSize.width, height: availableSize.height)
        }
    }

    private var previewColumn: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if let pair = comparison {
                        let beforeStr = ByteCountFormatter.string(fromByteCount: Int64(pair.beforeBytes), countStyle: .binary)
                        let afterStr = ByteCountFormatter.string(fromByteCount: Int64(pair.afterBytes), countStyle: .binary)
                        let pct = pair.beforeBytes > 0
                            ? Int(round((Double(pair.afterBytes - pair.beforeBytes) / Double(pair.beforeBytes)) * 100.0))
                            : 0
                        let badge = pct <= 0 ? "-\(-pct)%" : "+\(pct)%"
                        Text("\(beforeStr) → \(afterStr) (\(badge))")
                            .font(.caption.monospacedDigit())
                            .lineLimit(1)
                            .fontWeight(.medium)
                            .foregroundStyle(pair.afterBytes > pair.beforeBytes ? Color.orange : Color.primary)
                        Text(pair.beforeWidth == pair.afterWidth && pair.beforeHeight == pair.afterHeight
                             ? "\(pair.afterWidth) × \(pair.afterHeight)"
                             : "\(pair.beforeWidth)×\(pair.beforeHeight) → \(pair.afterWidth)×\(pair.afterHeight)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if let selectedFile {
                        Text(verbatim: selectedFile.lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Picker("", selection: $previewMode) {
                    ForEach(BatchPreviewMode.allCases, id: \.rawValue) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 168)

                Toggle("1:1", isOn: $actualPixelZoom)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .fixedSize()
                    .help(L("切换 100% 原始像素细节与适应窗口", "Toggle 100% actual pixels vs fit"))
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            ZStack {
                GeometryReader { geo in
                    if let pair = comparison {
                        ZStack(alignment: .top) {
                            compareStage(pair, availableSize: geo.size)
                            if previewMode == .split {
                                HStack {
                                    Text(L("原图", "Before"))
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(.ultraThinMaterial, in: Capsule())
                                    Spacer()
                                    Text(L("处理后", "After"))
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(.ultraThinMaterial, in: Capsule())
                                }
                                .padding(.horizontal, 12)
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                            }
                        }
                    } else if loadingComparison {
                        VStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(L("正在生成真实压缩预览…", "Rendering live preview…"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                    } else if let comparisonError {
                        VStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.title3)
                                .foregroundStyle(.orange)
                            Text(comparisonError)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        Text(L("点击左侧图片查看前后画质对比", "Select an image to compare before & after"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.secondary.opacity(0.16), lineWidth: 1)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button(L("添加图片或文件夹…", "Add Images or Folder…"), action: select)
                    .disabled(busy)
                if !files.isEmpty {
                    Button(L("清空", "Clear"), action: clearAll)
                        .disabled(busy)
                }
                Text(L("已选 \(files.count) 张 · 最多 100 张", "\(files.count) selected · Limit 100"))
                    .font(.callout)
                    .foregroundStyle(files.count > AppConfig.maxBatchActionFiles ? Color.orange : .secondary)
                Spacer()
                if let summary = totalSummaryText {
                    Text(summary)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if files.isEmpty {
                emptyDropZone
            } else {
                HStack(spacing: 12) {
                    fileListColumn
                    previewColumn
                }
                .frame(minHeight: 170, maxHeight: .infinity)
            }

            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: $preset) {
                    Text("200 KB").tag(0)
                    Text("1 MB").tag(1)
                    Text(L("转 JPG", "To JPG")).tag(2)
                    Text(L("转 PNG", "To PNG")).tag(3)
                    Text(L("自定义", "Custom")).tag(4)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: preset) { p in
                    guard p != 4 else { return }
                    recipe = BatchRecipe(jpeg: p != 3)
                    target = p == 0 ? "200" : p == 1 ? "1024" : ""
                }

                if preset == 4 {
                    HStack {
                        Picker(L("格式", "Format"), selection: $recipe.jpeg) {
                            Text("JPEG").tag(true)
                            Text("PNG").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 200)
                        Spacer()
                        Picker(L("最长边", "Long edge"), selection: $recipe.edge) {
                            Text(L("原尺寸", "Original")).tag(0)
                            ForEach([640, 1024, 1280, 1920, 2560, 3840], id: \.self) { Text("\($0) px").tag($0) }
                        }
                        .frame(width: 210)
                    }
                    if recipe.jpeg {
                        HStack {
                            Text(L("质量", "Quality"))
                            Slider(value: $recipe.quality, in: 0.1...1)
                            Text("\(Int(recipe.quality * 100))%").monospacedDigit().frame(width: 42, alignment: .trailing)
                            TextField(L("不限大小", "No limit"), text: $target).frame(width: 90)
                            Text("KB")
                        }
                    }
                }
                if recipe.jpeg && !target.isEmpty {
                    Text(valid || files.isEmpty
                         ? L("超过上限时会等比缩小，可在上方对比帘实时查看清晰度。", "Oversized images shrink to fit. Drag the split slider above to inspect clarity.")
                         : L("请输入 1 到 102400 的整数", "Enter an integer from 1 to 102400"))
                        .font(.caption)
                        .foregroundStyle(valid || files.isEmpty ? Color.secondary : Color.orange)
                }
                Text(L("可直接拖入图片或文件夹。另存副本会去除定位信息，JPEG 透明处填白，动图和多页图自动跳过。",
                       "Drag images or folders directly into this window. Copies omit GPS metadata, fill JPEG transparency with white, and skip animated/multi-page files."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(busy)

            if busy {
                ProgressView(value: Double(progress), total: Double(max(1, files.count)))
            }
            if !problems.isEmpty {
                ScrollView {
                    Text(problems.joined(separator: "\n"))
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 52)
            }
            Divider()
            HStack {
                Text(info)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if !output.isEmpty {
                    Button(L("查看结果", "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting(output)
                    }
                }
                Button(L("另存副本…", "Export copies…"), action: export)
                    .buttonStyle(.borderedProminent)
                    .disabled(!valid || busy)
            }
        }
        .padding(18)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop(providers:))
        .onAppear {
            if !normalizedInitial {
                normalizedInitial = true
                if !files.isEmpty {
                    let initial = files
                    files = []
                    mergeIncomingURLs(initial, replace: true)
                }
            }
        }
        .task(id: estimateRequest) { await estimate() }
        .task(id: previewRequest) { await refreshSelectedPreview() }
    }
}
