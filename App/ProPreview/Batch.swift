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
    func prepare(_ url: URL) throws -> Output {
        var size = edge
        for _ in 0..<15 {
            try Task.checkCancellation()
            let attempt = try autoreleasepool { try render(url, edge:size) }
            if !jpeg || maxKB == 0 || attempt.data.count <= maxKB*1024 { return attempt }
            let longest = max(attempt.width,attempt.height)
            guard longest > 64 else { throw ImageWorkError.target }
            let ratio = sqrt(Double(maxKB*1024) / Double(attempt.data.count))
            size = max(64,Int(Double(longest)*min(0.85,ratio*0.92)))
        }
        throw ImageWorkError.target
    }
    private func render(_ url: URL, edge: Int) throws -> Output {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { throw ImageWorkError.unreadable }
        guard CGImageSourceGetCount(src) == 1 else { throw ImageWorkError.multipleFrames }
        let limit = edge > 0 ? min(edge, max(w,h)) : max(w,h)
        guard limit <= 16000, Double(w)*Double(h)*pow(Double(limit)/Double(max(w,h)),2) <= 50_000_000 else { throw ImageWorkError.tooLarge }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: limit, kCGImageSourceCreateThumbnailWithTransform: true]
        guard let raw = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
              let ctx = CGContext(data: nil, width: raw.width, height: raw.height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw ImageWorkError.unreadable }
        let bounds = CGRect(x: 0, y: 0, width: raw.width, height: raw.height)
        if jpeg { ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(bounds) }
        ctx.draw(raw, in: bounds)
        // Only the transformed pixels reach the output. No GPS, source thumbnail or EXIF.
        guard let image = ctx.makeImage() else { throw ImageWorkError.encoding }
        var result = try Self.encode(image, jpeg: jpeg, quality: quality)
        if jpeg && maxKB > 0 && result.count > maxKB * 1024 {
            var low = min(0.53,quality), high = quality
            result = try Self.encode(image, jpeg: true, quality: low)
            if result.count > maxKB * 1024 {
                return Output(data:result,width:image.width,height:image.height)
            }
            for _ in 0..<7 {
                try Task.checkCancellation()
                let mid = (low + high) / 2
                let attempt = try Self.encode(image, jpeg: true, quality: mid)
                if attempt.count <= maxKB * 1024 { low = mid; result = attempt } else { high = mid }
            }
        }
        return Output(data:result,width:image.width,height:image.height)
    }
    func convert(_ url: URL, to directory: URL) throws -> URL {
        let result = try prepare(url).data
        let dest = FileCreationHelper.uniqueURL(in: directory, baseName: url.deletingPathExtension().lastPathComponent + "-SparkDot", ext: jpeg ? "jpg" : "png")
        try result.write(to: dest, options: .withoutOverwriting)
        return dest
    }
}

struct BatchView: View {
    @State var files: [URL]
    @State private var recipe = BatchRecipe()
    @State private var target = ""
    @State private var preset = 4
    @State private var preview: [URL:String] = [:]
    private struct Request: Equatable {
        var files: [URL]
        var recipe: BatchRecipe
        var target: String
        var busy: Bool
    }
    private var request: Request {
        Request(files:files,recipe:recipe,target:target,busy:busy)
    }
    func estimate() async {
        preview = [:]
        guard valid, !busy else { return }
        try? await Task.sleep(nanoseconds:250_000_000)
        if Task.isCancelled { return }
        var options = recipe
        options.maxKB = Int(target) ?? 0
        for file in files {
            if Task.isCancelled { return }
            let worker = Task.detached(priority:.utility) { [options] in
                do {
                    let result = try options.prepare(file)
                    let bytes = try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                    let before = ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.binary)
                    let after = ByteCountFormatter.string(fromByteCount:Int64(result.data.count),countStyle:.binary)
                    let warning = result.data.count > bytes ? L("会变大 · ", "Larger · ") : ""
                    return warning + before + " → " + after + "  ·  " + String(result.width) + " × " + String(result.height)
                } catch { return error.localizedDescription }
            }
            let label = await withTaskCancellationHandler(operation:{ await worker.value },onCancel:{worker.cancel()})
            if Task.isCancelled { return }
            preview[file] = label
        }
    }
    @State private var progress = 0
    @State private var busy = false
    @State private var info = ""
    @State private var output: [URL] = []
    @State private var problems: [String] = []
    private var valid: Bool {
        !files.isEmpty && files.count <= AppConfig.maxBatchActionFiles &&
        (!recipe.jpeg || target.isEmpty || (1...102400).contains(Int(target) ?? 0))
    }
    func select() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            files = panel.urls
            output = []; problems = []; info = ""
        }
    }
    func export() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = L("另存到这里", "Save copies here")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        busy = true; progress = 0; info = ""; output = []; problems = []
        recipe.maxKB = recipe.jpeg ? Int(target) ?? 0 : 0
        DispatchQueue.global(qos: .userInitiated).async { [files, recipe] in
            for (i, file) in files.enumerated() {
                let result = autoreleasepool { Result { try recipe.convert(file, to: folder) } }
                DispatchQueue.main.async {
                    switch result {
                    case .success(let url): output.append(url)
                    case .failure(let error): problems.append(file.lastPathComponent + " · " + error.localizedDescription)
                    }
                    progress = i + 1
                    if progress == files.count {
                        busy = false
                        info = L("已导出 \(output.count) 张，跳过 \(problems.count) 张", "Saved \(output.count), skipped \(problems.count)")
                    }
                }
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(L("选择图片", "Choose images"), action: select).disabled(busy)
                Text(L("已选 \(files.count) 张 · 最多 100 张", "\(files.count) selected · Limit 100"))
                    .foregroundStyle(files.count > 100 ? Color.orange : .secondary)
                Spacer()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(files.indices, id: \.self) { i in
                        HStack {
                            Label(files[i].lastPathComponent, systemImage:"photo").lineLimit(1).truncationMode(.middle).help(files[i].path)
                            Spacer()
                            if let label = preview[files[i]] {
                                Text(label).font(.caption).foregroundStyle(.secondary)
                            } else if valid && !busy { Text(L("试算中…","Estimating…")).font(.caption) }
                        }
                    }
                    if files.isEmpty { Text(L("也可在访达里选中图片，右键批量处理。", "Or select up to 100 images in Finder.")).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(minHeight: 42).padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 12) {
                Picker("",selection:$preset) {
                    Text("200 KB").tag(0)
                    Text("1 MB").tag(1)
                    Text(L("转 JPG","To JPG")).tag(2)
                    Text(L("转 PNG","To PNG")).tag(3)
                    Text(L("自定义","Custom")).tag(4)
                }.pickerStyle(.segmented).labelsHidden().onChange(of:preset) { p in
                    guard p != 4 else { return }
                    recipe = BatchRecipe(jpeg:p != 3)
                    target = p == 0 ? "200" : p == 1 ? "1024" : ""
                }
                if preset == 4 {
                    HStack {
                        Picker(L("格式", "Format"), selection: $recipe.jpeg) {
                            Text("JPEG").tag(true); Text("PNG").tag(false)
                        }.pickerStyle(.segmented).frame(width: 200)
                        Spacer()
                        Picker(L("最长边", "Long edge"), selection: $recipe.edge) {
                            Text(L("原尺寸", "Original")).tag(0)
                            ForEach([640,1024,1280,1920,2560,3840], id: \.self) { Text("\($0) px").tag($0) }
                        }.frame(width: 200)
                    }
                    if recipe.jpeg {
                        HStack {
                            Text(L("质量", "Quality"))
                            Slider(value: $recipe.quality, in: 0.1...1)
                            Text("\(Int(recipe.quality * 100))%").monospacedDigit()
                            TextField(L("不限大小", "No limit"), text: $target).frame(width: 90)
                            Text("KB")
                        }
                    }
                }
                if recipe.jpeg && !target.isEmpty {
                    Text(valid || files.isEmpty ? L("超过上限时会等比缩小，请核对预估尺寸。","Oversized images will shrink to fit.") :
                        L("请输入 1 到 102400 的整数","Enter an integer from 1 to 102400")).font(.caption)
                }
                Text(L("另存副本，去除定位信息。JPEG 透明处填白，动图和多页图会跳过。", "Copies omit location. JPEG uses white for transparency. Animated or multi-page images are skipped."))
                    .font(.caption).foregroundStyle(.secondary)
            }.disabled(busy)
            if busy { ProgressView(value: Double(progress), total: Double(files.count)) }
            if !problems.isEmpty {
                ScrollView { Text(problems.joined(separator: "\n")).foregroundStyle(.orange).textSelection(.enabled) }.frame(height: 58)
            }
            Divider()
            HStack {
                Text(info)
                Spacer()
                if !output.isEmpty {
                    Button(L("查看结果", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(output) }
                }
                Button(L("另存副本…", "Export copies…"), action: export).buttonStyle(.borderedProminent).disabled(!valid || busy)
            }
        }.padding(20).task(id:request) { await estimate() }
    }
}
