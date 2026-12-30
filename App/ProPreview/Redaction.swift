import Cocoa
import SwiftUI
import Vision
import UniformTypeIdentifiers

enum PrivateRegions {
    static let phone = try! NSRegularExpression(pattern: #"(?<![0-9])(?:\+?86[\s-]*)?1[3-9](?:[\s-]*[0-9]){9}(?![0-9])"#)
    static let mail = try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+\-]+[@＠][A-Za-z0-9.\-]+\s*[.。]\s*[A-Za-z]{2,}"#)
    static func ranges(_ text: String) -> [Range<String.Index>] {
        let hits = [phone, mail].flatMap { pattern in
            pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
        }.sorted { $0.lowerBound < $1.lowerBound }
        var ranges: [Range<String.Index>] = []
        for hit in hits {
            if let last = ranges.last, last.overlaps(hit) {
                ranges[ranges.count-1] = last.lowerBound..<max(hit.upperBound, last.upperBound)
            } else { ranges.append(hit) }
        }
        return ranges
    }
    static func merged(_ boxes: [CGRect]) -> [CGRect] {
        var result: [CGRect] = []
        for box in boxes where !box.isEmpty {
            var mask = box
            while let i = result.firstIndex(where: { old in
                let overlap = old.intersection(mask)
                return !overlap.isEmpty && overlap.width * overlap.height >=
                    min(old.width * old.height, mask.width * mask.height) * 0.55
            }) { mask = mask.union(result.remove(at: i)) }
            result.append(mask)
        }
        return result
    }
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
    // Normalized top-left origin in the editor. Vision and CGContext use bottom-left.
    static func flip(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }
    static func scan(_ image: CGImage) throws -> [CGRect] {
        let text = VNRecognizeTextRequest()
        text.recognitionLanguages = ["en-US", "zh-Hans"]
        text.usesLanguageCorrection = false
        text.recognitionLevel = .accurate
        let codes = VNDetectBarcodesRequest()
        codes.symbologies = [.qr, .microQR]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([text,codes])
        var boxes = (codes.results ?? []).map(\.boundingBox)
        for observation in text.results ?? [] {
            guard let result = observation.topCandidates(1).first else { continue }
            for range in ranges(result.string) {
                boxes.append((try? result.boundingBox(for: range))?.boundingBox ?? observation.boundingBox)
            }
        }
        return merged(boxes.map {
            flip($0).insetBy(dx: -4 / CGFloat(image.width), dy: -4 / CGFloat(image.height)).intersection(unit)
        })
    }
    static func render(_ image: CGImage, boxes: [CGRect]) throws -> CGImage {
        let w = image.width, h = image.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw ImageWorkError.encoding }
        context.draw(image, in: CGRect(x: 0,y: 0,width: w,height: h))
        context.setFillColor(gray: 0, alpha: 1)
        for region in boxes {
            context.fill(flip(region).applying(CGAffineTransform(scaleX: CGFloat(w), y: CGFloat(h))).integral)
        }
        guard let result = context.makeImage() else { throw ImageWorkError.encoding }
        return result
    }
}

enum ScrollCrop {
    static func apply(_ unitRect: CGRect?, to image: CGImage) -> CGImage? {
        guard let unitRect else { return image }
        let r = unitRect.standardized.intersection(PrivateRegions.unit)
        guard !r.isEmpty else { return nil }
        let pixels = r.applying(CGAffineTransform(scaleX:CGFloat(image.width),y:CGFloat(image.height))).integral
        return image.cropping(to:pixels)
    }
}

struct ImageReview: View {
    let original: CGImage
    let redact: Bool
    @State private var boxes: [CGRect] = []
    @State private var undoStack: [[CGRect]] = []
    @State private var draft: CGRect?
    @State private var crop: CGRect?
    @State private var cropMode = false
    @State private var fit = false
    @State private var note = ""
    @State private var scanning = false
    @State private var started = false
    @State private var zoom = false
    @State private var checked = false
    @State private var exporting = false

    func scan() {
        guard !started else { return }
        started = true
        guard redact else { return }
        scanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Result { try PrivateRegions.scan(original) }
            DispatchQueue.main.async {
                scanning = false
                switch found {
                case .success(let values):
                    boxes = values
                    note = L("找到 \(boxes.count) 处，可能漏掉，请逐处核对。", "\(boxes.count) detected. Review for missed items.")
                case .failure: note = L("识别失败，请手动框选。", "Detection failed. Drag to cover manually.")
                }
            }
        }
    }
    func export(_ copy: Bool) {
        var output: URL?
        if !copy {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = (redact ? "Redacted-" : "Scroll-") + ScreenshotManager.makeTimestampedFileName() + ".png"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            output = url
        }
        let target = output
        guard let source = ScrollCrop.apply(crop,to:original) else {
            note = L("请重新框选裁剪范围","Select another crop")
            return
        }
        exporting = true
        DispatchQueue.global(qos: .userInitiated).async { [boxes] in
            do {
                let flattened = try boxes.isEmpty ? source : PrivateRegions.render(source, boxes: boxes)
                let png = try BatchRecipe.encode(flattened, jpeg: false)
                if let target { try png.write(to: target, options: .atomic) }
                DispatchQueue.main.async {
                    exporting = false
                    if copy {
                        NSPasteboard.general.clearContents()
                        let ok = NSPasteboard.general.setData(png, forType: .png)
                        note = ok ? L("已复制图片", "Copied") : L("复制失败", "Copy failed")
                        if ok {
                            ToastHUD.shared.show(message: L("已复制图片", "Copied"), symbol: "checkmark.circle.fill", tint: .systemGreen)
                        }
                    } else {
                        note = L("已保存", "Saved")
                        ToastHUD.shared.show(message: L("已保存图片", "Saved"), symbol: "checkmark.circle.fill", tint: .systemGreen)
                    }
                }
            } catch {
                DispatchQueue.main.async { exporting = false; note = error.localizedDescription }
            }
        }
    }
    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { move in
                let a = move.startLocation, b = move.location
                let clipped = CGRect(x: min(a.x, b.x) / size.width, y: min(a.y, b.y) / size.height,
                                     width: abs(b.x - a.x) / size.width, height: abs(b.y - a.y) / size.height)
                    .intersection(PrivateRegions.unit)
                draft = (!clipped.isNull && !clipped.isEmpty) ? clipped : nil
            }.onEnded { move in
                if let draft, !draft.isNull, draft.width * size.width > 3, draft.height * size.height > 3 {
                    if redact {
                        undoStack.append(boxes)
                        boxes.append(draft)
                    } else { crop = draft; note = "" }
                } else if let i = boxes.lastIndex(where: { $0.contains(CGPoint(x: move.location.x / size.width, y: move.location.y / size.height)) }) {
                    undoStack.append(boxes)
                    boxes.remove(at: i)
                }
                self.draft = nil
                checked = false
            }
    }
    private func canvas(_ size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: original, scale: 1).resizable().frame(width: size.width, height: size.height)
            if !redact, let selection = draft ?? crop {
                let cut = selection.applying(CGAffineTransform(scaleX:size.width,y:size.height))
                Path { path in
                    path.addRect(CGRect(origin:.zero,size:size))
                    path.addRect(cut)
                }.fill(Color.black.opacity(0.52),style:FillStyle(eoFill:true))
                Rectangle().stroke(Color.accentColor,lineWidth:2)
                    .frame(width:cut.width,height:cut.height).offset(x:cut.minX,y:cut.minY)
            }
            ForEach(Array((boxes + [redact ? draft : nil].compactMap { $0 }).enumerated()), id: \.offset) { _, region in
                Color.black.frame(width: size.width * region.width, height: size.height * region.height)
                    .offset(x: size.width * region.minX, y: size.height * region.minY)
            }
        }.frame(width: size.width, height: size.height).contentShape(Rectangle())
        .gesture(gesture(size), including: (redact || cropMode) ? .all : .none)
        .allowsHitTesting(!scanning && !exporting)
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(redact ? L("拖动补遮 · 点黑块取消", "Drag to cover · Click a block to remove")
                            : (cropMode ? L("拖动框选要保留的区域（关闭裁剪即可自由滚动）", "Drag to crop (toggle off to scroll)")
                                        : L("滚轮浏览整张长图 · 点击「框选裁剪」再裁切", "Scroll to inspect · Turn on Crop to trim")))
                Spacer()
                Text("\(original.width) × \(original.height)").font(.caption).foregroundStyle(.secondary)
                if redact {
                Toggle(L("放大", "Enlarge"), isOn: $zoom).toggleStyle(.button)
                Button(L("撤销", "Undo")) {
                    if let prev = undoStack.popLast() { boxes = prev; checked = false }
                }.disabled(undoStack.isEmpty || exporting)
                Button(L("撤掉最后一块", "Remove last")) {
                    undoStack.append(boxes)
                    _ = boxes.popLast()
                    checked = false
                }.disabled(boxes.isEmpty || exporting)
                } else {
                    Toggle(L("框选裁剪", "Crop"), isOn: $cropMode).toggleStyle(.button)
                    Toggle(L("查看全图","Fit image"),isOn:$fit).toggleStyle(.button)
                    Button(L("清除裁剪","Reset crop")) { crop = nil; note = "" }
                        .disabled(crop == nil || exporting)
                    Button(ProGate.buttonTitle(L("自动打码", "Redact"))) {
                        let source = ScrollCrop.apply(crop, to: original) ?? original
                        let nsImg = NSImage(cgImage: source, size: NSSize(width: source.width, height: source.height))
                        PreviewTools.shared.review(nsImg, redact: true)
                    }.disabled(exporting)
                }
            }
            GeometryReader { geo in
                let width = CGFloat(original.width), height = CGFloat(original.height)
                let factor = min(geo.size.width / width, (redact || fit) ? geo.size.height / height : 1.0) * (zoom ? 2 : 1)
                ScrollView([.horizontal, .vertical]) {
                    canvas(CGSize(width: width*factor, height: height*factor))
                        .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                }.background(.black.opacity(0.12))
            }
            HStack {
                if scanning || exporting { ProgressView().controlSize(.small) }
                Text(scanning ? L("正在本机识别…", "Detecting locally…") : note).font(.callout)
                Spacer()
                if redact { Toggle(L("已核对", "Reviewed"), isOn: $checked).disabled(scanning) }
                Group {
                    Button(L("保存…", "Save…")) { export(false) }
                        .keyboardShortcut("s", modifiers: .command)
                    Button(L("复制图片", "Copy image")) { export(true) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut("c", modifiers: .command)
                }.disabled(scanning || exporting || (redact && !checked))
            }
        }.padding(16).onAppear(perform: scan)
    }
}
