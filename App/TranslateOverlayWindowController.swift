import Cocoa

/// 智能背景融合覆译图渲染器：
/// - 逐块沿着 OCR 文字框四周边缘采样原图局部背景色（取 RGB 中位数抗噪点）
/// - 根据背景感知亮度自动选择深炭黑 / 柔白高对比文字，彻底告别生硬黑底白字贴纸
/// - 自适应字号拟合与防溢出排版，既可用于 1:1 盖回网页原位，也可直接导出/复制高清覆译图
enum TranslatedImageRenderer {
    struct BlockPalette {
        let background: NSColor
        let foreground: NSColor
        let isLightBackground: Bool
    }

    /// 计算感知亮度（0...1）
    static func perceivedLuminance(r: CGFloat, g: CGFloat, b: CGFloat) -> CGFloat {
        0.299 * r + 0.587 * g + 0.114 * b
    }

    /// 根据背景 RGB 推算高可读前景色与 100% 不透明融图背景色（彻底遮盖原文残影）
    static func palette(forBackgroundR r: CGFloat, g: CGFloat, b: CGFloat) -> BlockPalette {
        let luma = perceivedLuminance(r: r, g: g, b: b)
        let isLight = luma >= 0.52
        let bg = NSColor(calibratedRed: r, green: g, blue: b, alpha: 1.0)
        let fg: NSColor = isLight
            ? NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
            : NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0)
        return BlockPalette(background: bg, foreground: fg, isLightBackground: isLight)
    }

    /// 将 CGImage 一次性解码到 RGBA8 像素缓冲，便于毫秒级多块取样
    private struct PixelBuffer {
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let data: [UInt8]

        init?(cgImage: CGImage) {
            let w = cgImage.width
            let h = cgImage.height
            guard w > 0, h > 0 else { return nil }
            let bpr = w * 4
            var buf = [UInt8](repeating: 0, count: h * bpr)
            let cs = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let ok = buf.withUnsafeMutableBytes { rawPtr -> Bool in
                guard let base = rawPtr.baseAddress,
                      let ctx = CGContext(
                        data: base,
                        width: w,
                        height: h,
                        bitsPerComponent: 8,
                        bytesPerRow: bpr,
                        space: cs,
                        bitmapInfo: bitmapInfo
                      ) else { return false }
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            self.width = w
            self.height = h
            self.bytesPerRow = bpr
            self.data = buf
        }

        func rgbAt(x: Int, y: Int) -> (CGFloat, CGFloat, CGFloat) {
            let cx = min(max(x, 0), width - 1)
            let cy = min(max(y, 0), height - 1)
            let off = cy * bytesPerRow + cx * 4
            let a = max(CGFloat(data[off + 3]) / 255.0, 0.001)
            let r = min(CGFloat(data[off]) / 255.0 / a, 1.0)
            let g = min(CGFloat(data[off + 1]) / 255.0 / a, 1.0)
            let b = min(CGFloat(data[off + 2]) / 255.0 / a, 1.0)
            return (r, g, b)
        }

        /// 沿着 Vision 归一化文字框四周外扩 2~4px 取中位数背景色（有效过滤抗锯齿与字迹像素）
        func sampleBorderPalette(normalizedBox: CGRect) -> BlockPalette {
            let w = CGFloat(width)
            let h = CGFloat(height)
            let pxLeft = Int(floor(normalizedBox.minX * w))
            let pxRight = Int(ceil(normalizedBox.maxX * w))
            // Vision 原点左下 -> CGImage 原点左上
            let pxTop = Int(floor((1.0 - normalizedBox.maxY) * h))
            let pxBottom = Int(ceil((1.0 - normalizedBox.minY) * h))

            let margin = max(2, min(5, Int(round(min(w, h) * 0.006))))
            let sampleTop = max(0, pxTop - margin)
            let sampleBottom = min(height - 1, pxBottom + margin)
            let sampleLeft = max(0, pxLeft - margin)
            let sampleRight = min(width - 1, pxRight + margin)

            var rs: [CGFloat] = []
            var gs: [CGFloat] = []
            var bs: [CGFloat] = []
            rs.reserveCapacity(36)
            gs.reserveCapacity(36)
            bs.reserveCapacity(36)

            let hSteps = 8
            for i in 0...hSteps {
                let t = CGFloat(i) / CGFloat(hSteps)
                let sx = pxLeft + Int(round(CGFloat(max(pxRight - pxLeft, 1)) * t))
                let (r1, g1, b1) = rgbAt(x: sx, y: sampleTop)
                rs.append(r1); gs.append(g1); bs.append(b1)
                let (r2, g2, b2) = rgbAt(x: sx, y: sampleBottom)
                rs.append(r2); gs.append(g2); bs.append(b2)
            }

            let vSteps = 4
            for i in 0...vSteps {
                let t = CGFloat(i) / CGFloat(vSteps)
                let sy = pxTop + Int(round(CGFloat(max(pxBottom - pxTop, 1)) * t))
                let (r1, g1, b1) = rgbAt(x: sampleLeft, y: sy)
                rs.append(r1); gs.append(g1); bs.append(b1)
                let (r2, g2, b2) = rgbAt(x: sampleRight, y: sy)
                rs.append(r2); gs.append(g2); bs.append(b2)
            }

            rs.sort(); gs.sort(); bs.sort()
            let mid = rs.count / 2
            let mr = rs.isEmpty ? 0.96 : rs[mid]
            let mg = gs.isEmpty ? 0.96 : gs[mid]
            let mb = bs.isEmpty ? 0.96 : bs[mid]
            return TranslatedImageRenderer.palette(forBackgroundR: mr, g: mg, b: mb)
        }
    }

    /// 将所有译文块以自适应背景融合的方式直接绘制到给定矩形内（原点左下，AppKit 坐标系）
    static func drawOverlay(
        sourceImage: NSImage,
        in drawRect: NSRect,
        blocks: [OCRTextBlock],
        translations: [String],
        showOriginalOnly: Bool = false
    ) {
        sourceImage.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        guard !showOriginalOnly, !blocks.isEmpty, !translations.isEmpty else { return }

        let cgImage = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let pixelBuffer = cgImage.flatMap { PixelBuffer(cgImage: $0) }

        // 先按从上到下排序（大 Y 在前），计算好每块目标布局
        let indexed: [(Int, OCRTextBlock, String)] = blocks.enumerated().compactMap { idx, block in
            guard idx < translations.count else { return nil }
            let text = translations[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return (idx, block, text)
        }

        // 第 1 遍：先用取样原图背景色柔和抹除全部原外文（避免相邻块底色盖掉已绘译文）
        struct PreparedBlock {
            let eraseRect: NSRect
            let textRect: NSRect
            let attrStr: NSAttributedString
            let palette: BlockPalette
        }

        var prepared: [PreparedBlock] = []
        prepared.reserveCapacity(indexed.count)

        // 预先将全部块映射到目标画布坐标，便于做左右/上下邻居防碰撞边界计算
        let rawRects: [NSRect] = indexed.map { _, block, _ in
            let box = block.boundingBox
            return NSRect(
                x: drawRect.minX + box.minX * drawRect.width,
                y: drawRect.minY + box.minY * drawRect.height,
                width: max(box.width * drawRect.width, 16),
                height: max(box.height * drawRect.height, 11)
            )
        }

        for (itemPos, (_, block, translated)) in indexed.enumerated() {
            let box = block.boundingBox
            let raw = rawRects[itemPos]
            let rawX = raw.minX
            let rawY = raw.minY
            let rawW = raw.width
            let rawH = raw.height

            // 1. 计算右侧防撞墙：若同一水平带右侧紧邻另一个文字块，严禁越界压住邻居
            var rightLimit = drawRect.maxX - 3
            for (otherPos, other) in rawRects.enumerated() where otherPos != itemPos {
                let overlapY = min(raw.maxY, other.maxY) - max(raw.minY, other.minY)
                let minH = min(raw.height, other.height)
                if minH > 0, overlapY / minH >= 0.30, other.minX > raw.minX + raw.width * 0.25 {
                    rightLimit = min(rightLimit, other.minX - 6)
                }
            }
            // 2. 计算垂直防撞墙：避免多行折行后侵占正下方相邻行
            var bottomGapBelow: CGFloat = raw.minY - (drawRect.minY + 2)
            for (otherPos, other) in rawRects.enumerated() where otherPos != itemPos {
                let overlapX = min(raw.maxX, other.maxX) - max(raw.minX, other.minX)
                if overlapX > 4, other.maxY <= raw.minY + 2 {
                    bottomGapBelow = min(bottomGapBelow, max(0, raw.minY - other.maxY - 3))
                }
            }

            let pal = pixelBuffer?.sampleBorderPalette(normalizedBox: box)
                ?? palette(forBackgroundR: 0.96, g: 0.96, b: 0.97)

            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byWordWrapping
            para.alignment = .left
            para.lineHeightMultiple = 1.02

            // 在安全防撞框内计算允许的最大宽与高
            let safeMaxW = max(min(max(rawW * 1.15, rawW + 10), rightLimit - rawX), min(rawW, max(rightLimit - rawX, 24)))
            let safeMaxH = max(rawH + min(bottomGapBelow, rawH * 0.55), rawH * 1.12)

            // 字号细粒度自适应拟合：普通 UI 文字绝不盲目加粗，优先在不撞邻居的前提下完整放下
            let maxFont = min(max(rawH * 0.72, 9.0), 24.0)
            let minFont: CGFloat = min(8.5, maxFont)
            let weight: NSFont.Weight = rawH >= 26 ? .semibold : .regular

            var chosenBounds = NSRect.zero
            var chosenAttr = NSAttributedString(string: translated)
            var fitted = false

            let steps = 10
            for step in 0...steps {
                let frac = CGFloat(step) / CGFloat(steps)
                let candidateSize = maxFont - (maxFont - minFont) * frac
                let font = NSFont.systemFont(ofSize: candidateSize, weight: weight)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: pal.foreground,
                    .paragraphStyle: para
                ]
                let candidateAttr = NSAttributedString(string: translated, attributes: attrs)
                let measured = candidateAttr.boundingRect(
                    with: NSSize(width: safeMaxW, height: safeMaxH * 2.0),
                    options: [.usesLineFragmentOrigin, .usesFontLeading]
                )
                chosenBounds = measured
                chosenAttr = candidateAttr
                if measured.height <= safeMaxH && measured.width <= safeMaxW {
                    fitted = true
                    break
                }
            }

            // 若极长译文在最小字号仍超安全高，收紧至安全高并省略尾部，绝不溢出撞车
            let finalTextW = min(max(ceil(chosenBounds.width) + 2, min(rawW, safeMaxW)), safeMaxW)
            let finalTextH = fitted ? min(ceil(chosenBounds.height) + 1, safeMaxH) : safeMaxH

            // 上下左右各外扩 3pt（受下邻居安全间隙保护），确保彻底盖净原文基线下沉笔画与上下残影
            let padX: CGFloat = 3.0
            let padY: CGFloat = 3.0
            let bgX = max(drawRect.minX, rawX - padX)
            let maxBgW = max(rightLimit - bgX, rawW)
            let bgW = min(max(rawW + padX * 2, finalTextW + padX * 2), maxBgW)
            let extraBelow = min(padY, bottomGapBelow)
            let desiredBgH = max(rawH + padY + extraBelow, finalTextH + padY * 1.6)
            let bgH = min(desiredBgH, drawRect.height)
            let idealBgY = rawY - extraBelow
            let bgY = max(drawRect.minY, min(idealBgY, drawRect.maxY - bgH))
            let eraseRect = NSRect(x: bgX, y: bgY, width: bgW, height: bgH)

            let textRect = NSRect(
                x: bgX + padX,
                y: bgY + max((bgH - finalTextH) / 2, 0),
                width: max(bgW - padX * 2, 12),
                height: min(finalTextH, bgH)
            )

            prepared.append(PreparedBlock(eraseRect: eraseRect, textRect: textRect, attrStr: chosenAttr, palette: pal))
        }

        // 先统一铺设局部原底色，抹除英文
        for item in prepared {
            let corner = min(3.5, item.eraseRect.height * 0.22)
            let path = NSBezierPath(roundedRect: item.eraseRect, xRadius: corner, yRadius: corner)
            item.palette.background.setFill()
            path.fill()
        }

        // 再统一绘制清晰中文译文，严格限制在各自安全框内防止越界叠字
        for item in prepared {
            item.attrStr.draw(
                with: item.textRect,
                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
            )
        }
    }

    /// 离屏生成高清覆译 NSImage（可用于原位贴图、一键复制覆译图或保存为 PNG）
    static func renderCompositeImage(
        sourceImage: NSImage,
        blocks: [OCRTextBlock],
        translations: [String],
        targetPointSize: NSSize? = nil
    ) -> NSImage {
        let size = targetPointSize ?? sourceImage.size
        guard size.width > 1, size.height > 1 else { return sourceImage }
        let scale = max(NSScreen.main?.backingScaleFactor ?? 2.0, 2.0)
        let pxW = max(Int(round(size.width * scale)), 2)
        let pxH = max(Int(round(size.height * scale)), 2)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxW,
            pixelsHigh: pxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return sourceImage
        }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            drawOverlay(
                sourceImage: sourceImage,
                in: NSRect(origin: .zero, size: size),
                blocks: blocks,
                translations: translations,
                showOriginalOnly: false
            )
            ctx.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: size)
        out.addRepresentation(rep)
        return out
    }
}

/// 翻译调度控制器：
/// - 截屏触发且携带 `anchorScreenRect` 时，直接 1:1 在网页/桌面原位置弹出无缝覆译浮层，中文原地盖回原文位置
/// - 支持在「原位覆译浮层」与「完整毛玻璃译文编辑窗」之间一键切换，支持空格/按钮原图对照、复制译文、复制覆译图、保存 PNG 与 AI 解释
final class TranslateOverlayWindowController: MSWindowController {
    private let sourceLabel: String
    private let sourceImage: NSImage?
    private let ocrBlocks: [OCRTextBlock]
    private let fallbackSourceText: String
    private let anchorScreenRect: NSRect?
    private let saveDirectory: URL
    private let onCopy: (String) -> Void
    private let onAskAIExplain: ((String) -> Void)?
    private let onClose: () -> Void

    private var translatedBlocks: [String] = []
    private var fullTranslatedText: String = ""
    private var translationID = UUID()
    private weak var translationEditor: NSTextView?
    private var currentTarget: FastTranslateTarget = .auto
    private var isTranslating = true
    private var lastErrorMessage: String?
    private var showImageOverlayInDialog = false
    private var showOriginalOnly = false
    private var isClosed = false

    private var inPlacePanel: InPlaceTranslationOverlayPanel?

    private let contentContainer = NSView()
    private let modeButton = MSNativeButton(title: L("原图覆译", "Overlay"), target: nil, action: nil)
    private let compareButton = MSNativeButton(title: L("看原图", "Original"), target: nil, action: nil)
    private let targetPopup = MSNativePopUpButton(frame: .zero, pullsDown: false)
    private let aiButton = MSNativeButton(title: L("AI 解释", "AI Explain"), target: nil, action: nil)
    private let copyButton = MSNativeButton(title: L("复制译文", "Copy"), target: nil, action: nil)
    private let retryButton = MSNativeButton(title: L("重试", "Retry"), target: nil, action: nil)
    private let spinner = NSProgressIndicator()

    private var sourceTextAll: String {
        !ocrBlocks.isEmpty ? ocrBlocks.map(\.text).joined(separator: "\n") : fallbackSourceText
    }

    private var hasImageOverlay: Bool {
        sourceImage != nil && !ocrBlocks.isEmpty
    }

    private var canPresentInPlace: Bool {
        hasImageOverlay && anchorScreenRect != nil
    }

    init(
        sourceLabel: String,
        sourceImage: NSImage?,
        ocrBlocks: [OCRTextBlock],
        fallbackSourceText: String,
        anchorScreenRect: NSRect? = nil,
        saveDirectory: URL,
        onCopy: @escaping (String) -> Void,
        onAskAIExplain: ((String) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.sourceLabel = sourceLabel
        self.sourceImage = sourceImage
        self.ocrBlocks = ocrBlocks
        self.fallbackSourceText = fallbackSourceText
        self.anchorScreenRect = anchorScreenRect
        self.saveDirectory = saveDirectory
        self.onCopy = onCopy
        self.onAskAIExplain = onAskAIExplain
        self.onClose = onClose

        let textLen = (!ocrBlocks.isEmpty ? ocrBlocks.map(\.text).joined(separator: "\n") : fallbackSourceText).count
        let isShort = textLen <= 80 && ocrBlocks.count <= 2
        let width: CGFloat = isShort ? 420 : 540
        let height: CGFloat = isShort ? 186 : 340

        let winTitle = sourceLabel.isEmpty
            ? L("翻译", "Translate")
            : L("翻译 — \(sourceLabel)", "Translate — \(sourceLabel)")

        super.init(
            title: winTitle,
            contentSize: NSSize(width: width, height: height),
            minSize: NSSize(width: 360, height: 180),
            resizable: true,
            autosaveKey: "TranslateWindow"
        )
        setupUI()
    }

    func showAndTranslate() {
        if canPresentInPlace {
            presentInPlaceOverlay()
        } else {
            // 相对前置提字窗口向右下明显错开，一眼辨认新开的译文窗口
            presentAndFocus(offsetFromKeyWindow: NSPoint(x: 46, y: -46))
        }
        runFastTranslate()
    }

    override func close() {
        dismissInPlacePanel()
        super.close()
        notifyClosedIfNeeded()
    }

    override func onWindowWillClose() {
        // 如果正在切换到原位浮层，不触发最终 onClose
        if inPlacePanel != nil { return }
        notifyClosedIfNeeded()
    }

    private func notifyClosedIfNeeded() {
        guard !isClosed else { return }
        isClosed = true
        onClose()
    }

    // MARK: - 原位 1:1 盖回网页浮层

    private func presentInPlaceOverlay() {
        guard let img = sourceImage, let screenRect = anchorScreenRect else { return }
        window?.orderOut(nil)

        if let existing = inPlacePanel {
            existing.updateState(
                isLoading: isTranslating,
                translations: translatedBlocks,
                errorMessage: lastErrorMessage,
                showOriginalOnly: showOriginalOnly
            )
            existing.orderFrontRegardless()
            existing.makeKey()
            return
        }

        let panel = InPlaceTranslationOverlayPanel(
            sourceImage: img,
            blocks: ocrBlocks,
            screenRect: screenRect,
            hasAIExplain: ExternalToolManager.loadPreferences().effectiveAIConfig.isReady && onAskAIExplain != nil,
            onToggleOriginal: { [weak self] showOrig in
                self?.showOriginalOnly = showOrig
            },
            onRetry: { [weak self] in self?.retryTranslation() },
            onCopyText: { [weak self] in
                self?.handleCopy()
            },
            onCopyCompositeImage: { [weak self] in
                self?.copyCompositeOverlayImage()
            },
            onSaveCompositeImage: { [weak self] in
                self?.saveCompositeOverlayImage()
            },
            onOpenTextWindow: { [weak self] in
                self?.switchFromInPlaceToTextWindow()
            },
            onAskAIExplain: { [weak self] in
                self?.handleAskAIExplain()
            },
            onClose: { [weak self] in
                guard let self = self else { return }
                self.inPlacePanel = nil
                self.notifyClosedIfNeeded()
            }
        )
        panel.updateState(
            isLoading: isTranslating,
            translations: translatedBlocks,
            errorMessage: lastErrorMessage,
            showOriginalOnly: showOriginalOnly
        )
        self.inPlacePanel = panel
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    private func dismissInPlacePanel() {
        inPlacePanel?.dismissSilently()
        inPlacePanel = nil
    }

    private func switchFromInPlaceToTextWindow() {
        dismissInPlacePanel()
        showImageOverlayInDialog = false
        modeButton.title = canPresentInPlace ? L("盖回原位", "Pin In-Place") : L("原图覆译", "Overlay")
        renderContent(isLoading: isTranslating, errorMessage: lastErrorMessage)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func copyCompositeOverlayImage() {
        guard !isTranslating, lastErrorMessage == nil, !translatedBlocks.isEmpty, let img = sourceImage else { return }
        let composite = TranslatedImageRenderer.renderCompositeImage(
            sourceImage: img,
            blocks: ocrBlocks,
            translations: translatedBlocks,
            targetPointSize: anchorScreenRect?.size ?? img.size
        )
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([composite])
        ToastHUD.shared.show(
            message: L("已复制覆译图片", "Translated Image Copied"),
            subtitle: L("按 ⌘V 直接粘贴", "Press ⌘V to paste"),
            symbol: "photo.on.rectangle.angled",
            tint: .systemGreen,
            duration: 1.4
        )
    }

    private func saveCompositeOverlayImage() {
        guard !isTranslating, lastErrorMessage == nil, !translatedBlocks.isEmpty, let img = sourceImage else { return }
        let composite = TranslatedImageRenderer.renderCompositeImage(
            sourceImage: img,
            blocks: ocrBlocks,
            translations: translatedBlocks,
            targetPointSize: anchorScreenRect?.size ?? img.size
        )
        guard let data = WeChatStyleCaptureController.pngData(from: composite) else { return }
        let fileURL = saveDirectory.appendingPathComponent("\(L10n.brandEnglishName)_Translate_\(ScreenshotManager.makeTimestampedFileName()).png")
        do {
            try data.write(to: fileURL, options: .atomic)
            ToastHUD.shared.show(
                message: L("覆译图已保存", "Translated Image Saved"),
                subtitle: fileURL.lastPathComponent,
                symbol: "checkmark.circle.fill",
                tint: .systemGreen
            )
        } catch {
            ToastHUD.shared.show(
                message: L("保存失败", "Save Failed"),
                subtitle: error.localizedDescription,
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange
            )
        }
    }

    // MARK: - 译文编辑窗 UI

    private func setupUI() {
        let root = rootEffectView

        targetPopup.bezelStyle = .rounded
        targetPopup.controlSize = .small
        targetPopup.isBordered = true
        targetPopup.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        targetPopup.translatesAutoresizingMaskIntoConstraints = false
        for t in FastTranslateTarget.allCases {
            targetPopup.addItem(withTitle: t.displayTitle)
        }
        targetPopup.target = self
        targetPopup.action = #selector(targetLanguageChanged)

        modeButton.title = canPresentInPlace ? L("盖回原位", "Pin In-Place") : L("原图覆译", "Overlay")
        modeButton.bezelStyle = .rounded
        modeButton.controlSize = .small
        modeButton.target = self
        modeButton.action = #selector(toggleViewMode)
        modeButton.isHidden = !hasImageOverlay
        modeButton.translatesAutoresizingMaskIntoConstraints = false

        compareButton.bezelStyle = .rounded
        compareButton.controlSize = .small
        compareButton.target = self
        compareButton.action = #selector(toggleOriginalImage)
        compareButton.isHidden = true
        compareButton.translatesAutoresizingMaskIntoConstraints = false

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false

        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        aiButton.bezelStyle = .rounded
        aiButton.controlSize = .small
        aiButton.target = self
        aiButton.action = #selector(handleAskAIExplain)
        aiButton.isHidden = !(ExternalToolManager.loadPreferences().effectiveAIConfig.isReady && onAskAIExplain != nil)
        aiButton.translatesAutoresizingMaskIntoConstraints = false

        copyButton.bezelStyle = .rounded
        copyButton.controlSize = .regular
        copyButton.keyEquivalent = "\r"
        copyButton.target = self
        copyButton.action = #selector(handleCopy)
        copyButton.translatesAutoresizingMaskIntoConstraints = false

        let topRight = NSStackView(views: [spinner, compareButton, modeButton, targetPopup])
        topRight.orientation = .horizontal
        topRight.alignment = .centerY
        topRight.spacing = 6
        topRight.translatesAutoresizingMaskIntoConstraints = false

        retryButton.bezelStyle = .rounded
        retryButton.target = self
        retryButton.action = #selector(retryTranslation)
        let bottomRight = NSStackView(views: [aiButton, retryButton, copyButton])
        bottomRight.orientation = .horizontal
        bottomRight.alignment = .centerY
        bottomRight.spacing = 8
        bottomRight.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(topRight)
        root.addSubview(contentContainer)
        root.addSubview(bottomRight)

        NSLayoutConstraint.activate([
            topRight.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            topRight.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            contentContainer.topAnchor.constraint(equalTo: topRight.bottomAnchor, constant: 10),
            contentContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            contentContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            contentContainer.bottomAnchor.constraint(equalTo: bottomRight.topAnchor, constant: -10),

            bottomRight.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            bottomRight.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])

        renderContent(isLoading: true, errorMessage: nil)
    }

    @objc private func retryTranslation() {
        guard !isClosed, !isTranslating, lastErrorMessage != nil else { return }
        runFastTranslate()
    }

    private func runFastTranslate() {
        let requestID = UUID()
        translationID = requestID
        translatedBlocks = []
        fullTranslatedText = ""
        translationEditor = nil
        isTranslating = true
        lastErrorMessage = nil
        spinner.startAnimation(nil)
        renderContent(isLoading: true, errorMessage: nil)
        inPlacePanel?.updateState(isLoading: true, translations: translatedBlocks, errorMessage: nil, showOriginalOnly: showOriginalOnly)

        let inputBlocks: [String]
        if !ocrBlocks.isEmpty {
            inputBlocks = ocrBlocks.map(\.text)
        } else {
            inputBlocks = fallbackSourceText
                .replacingOccurrences(of: "\r\n", with: "\n")
                .components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }

        FastTranslator.translateBlocks(inputBlocks, target: currentTarget) { [weak self] result in
            guard let self = self, !self.isClosed, self.translationID == requestID else { return }
            self.isTranslating = false
            self.spinner.stopAnimation(nil)
            switch result {
            case .success(let res):
                self.translatedBlocks = res.translatedBlocks
                self.fullTranslatedText = res.fullText
                self.lastErrorMessage = nil
                self.renderContent(isLoading: false, errorMessage: nil)
                self.inPlacePanel?.updateState(
                    isLoading: false,
                    translations: res.translatedBlocks,
                    errorMessage: nil,
                    showOriginalOnly: self.showOriginalOnly
                )
            case .failure(let err):
                self.lastErrorMessage = err.localizedDescription
                self.renderContent(isLoading: false, errorMessage: err.localizedDescription)
                self.inPlacePanel?.updateState(
                    isLoading: false,
                    translations: [],
                    errorMessage: err.localizedDescription,
                    showOriginalOnly: false
                )
            }
        }
    }

    private func renderContent(isLoading: Bool, errorMessage: String?) {
        translationEditor = nil
        contentContainer.subviews.forEach { $0.removeFromSuperview() }
        let ready = !isLoading && errorMessage == nil
        retryButton.isHidden = errorMessage == nil
        copyButton.isHidden = errorMessage != nil
        copyButton.isEnabled = ready
        modeButton.isEnabled = ready
        compareButton.isHidden = !(ready && hasImageOverlay && showImageOverlayInDialog)

        let bodyView: NSView
        if ready, showImageOverlayInDialog, let img = sourceImage, !ocrBlocks.isEmpty {
            bodyView = AdaptiveImageOverlayCanvas(
                image: img,
                blocks: ocrBlocks,
                translations: translatedBlocks,
                showOriginalOnly: showOriginalOnly
            )
        } else {
            bodyView = buildCleanCardView(isLoading: isLoading, errorMessage: errorMessage)
        }

        bodyView.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(bodyView)
        NSLayoutConstraint.activate([
            bodyView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            bodyView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            bodyView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            bodyView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor)
        ])
    }

    /// 极简干净的译文视图：上方轻淡原文摘要 + 中间清晰醒目译文（可直接划选/编辑）
    private func buildCleanCardView(isLoading: Bool, errorMessage: String?) -> NSView {
        let card = MSDynamicSurfaceView(
            fillColor: .textBackgroundColor,
            fillAlpha: 0.88,
            borderColor: .separatorColor,
            borderWidth: 0.6,
            cornerRadius: 14
        )

        let origSingle = sourceTextAll.replacingOccurrences(of: "\n", with: " ")
        let origLabel = NSTextField(labelWithString: origSingle)
        origLabel.font = NSFont.systemFont(ofSize: 12)
        origLabel.textColor = .secondaryLabelColor
        origLabel.lineBreakMode = .byTruncatingTail
        origLabel.maximumNumberOfLines = 2
        origLabel.cell?.truncatesLastVisibleLine = true
        origLabel.cell?.wraps = true
        origLabel.isSelectable = true
        origLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        origLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        origLabel.preferredMaxLayoutWidth = max((window?.frame.width ?? 520) - 56, 300)
        origLabel.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let tv = NSTextView()
        tv.isEditable = !isLoading && errorMessage == nil
        if tv.isEditable { translationEditor = tv }
        tv.isSelectable = true
        tv.isRichText = false
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 0, height: 2)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true

        if let err = errorMessage {
            tv.font = NSFont.systemFont(ofSize: 13)
            tv.textColor = .systemOrange
            tv.string = err
        } else if isLoading {
            tv.font = NSFont.systemFont(ofSize: 14)
            tv.textColor = .tertiaryLabelColor
            tv.string = L("翻译中…", "Translating…")
        } else {
            let isShortResult = fullTranslatedText.count <= 40 && !fullTranslatedText.contains("\n")
            tv.font = NSFont.systemFont(ofSize: isShortResult ? 17 : 14, weight: isShortResult ? .medium : .regular)
            tv.textColor = .labelColor
            tv.string = fullTranslatedText
        }
        scroll.documentView = tv

        card.addSubview(origLabel)
        card.addSubview(divider)
        card.addSubview(scroll)

        NSLayoutConstraint.activate([
            origLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            origLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            origLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),

            divider.topAnchor.constraint(equalTo: origLabel.bottomAnchor, constant: 8),
            divider.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            divider.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),

            scroll.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            scroll.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10)
        ])

        return card
    }

    // MARK: - Actions

    @objc private func toggleViewMode() {
        guard !isTranslating, lastErrorMessage == nil else { return }
        if let edit = translationEditor?.string, edit != fullTranslatedText {
            // 原图的每个文字框都要有对应的译文。对不上时留在编辑窗，避免把文字贴错位置。
            guard let blocks = FastTranslator.alignTranslatedLines(edit, originals: translatedBlocks) else {
                ToastHUD.shared.show(
                    message: L("无法盖回原图", "Cannot apply edits to the image"),
                    subtitle: L("请保留每段译文，段落之间用换行分隔。", "Keep one translation per text block, separated by line breaks."),
                    symbol: "exclamationmark.triangle", tint: .systemOrange, duration: 2.5
                )
                return
            }
            fullTranslatedText = edit
            translatedBlocks = blocks
        }
        showOriginalOnly = false
        compareButton.title = L("看原图", "Original")
        // 如果携带网页原坐标，点击直接 1:1 盖回网页原位置
        if canPresentInPlace {
            presentInPlaceOverlay()
            return
        }
        showImageOverlayInDialog.toggle()
        modeButton.title = showImageOverlayInDialog ? L("返回译文", "Text View") : L("原图覆译", "Overlay")
        if showImageOverlayInDialog, let win = window, win.frame.height < 420 {
            var f = win.frame
            let deltaW = max(0, 660 - f.width)
            let deltaH = max(0, 460 - f.height)
            f.origin.x -= deltaW / 2
            f.origin.y -= deltaH / 2
            f.size.width += deltaW
            f.size.height += deltaH
            win.setFrame(f, display: true, animate: true)
        }
        renderContent(isLoading: isTranslating, errorMessage: lastErrorMessage)
    }

    @objc private func toggleOriginalImage() {
        showOriginalOnly.toggle()
        compareButton.title = showOriginalOnly ? L("看覆译", "Overlay") : L("看原图", "Original")
        renderContent(isLoading: isTranslating, errorMessage: lastErrorMessage)
    }

    @objc private func targetLanguageChanged() {
        let idx = targetPopup.indexOfSelectedItem
        guard idx >= 0, idx < FastTranslateTarget.allCases.count else { return }
        currentTarget = FastTranslateTarget.allCases[idx]
        runFastTranslate()
    }

    @objc private func handleAskAIExplain() {
        onAskAIExplain?(sourceTextAll)
    }

    @objc private func handleCopy() {
        guard !isTranslating, lastErrorMessage == nil else { return }
        let text = (translationEditor?.string ?? fullTranslatedText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onCopy(text)
        ToastHUD.shared.show(
            message: L("已复制译文", "Translation Copied"),
            subtitle: L("共 \(text.count) 字", "\(text.count) chars"),
            symbol: "doc.on.clipboard.fill",
            tint: .systemBlue
        )
    }
}

// MARK: - 译文窗内的自适应背景融合覆译画布

private final class AdaptiveImageOverlayCanvas: NSView {
    private let image: NSImage
    private let blocks: [OCRTextBlock]
    private let translations: [String]
    private let showOriginalOnly: Bool

    init(image: NSImage, blocks: [OCRTextBlock], translations: [String], showOriginalOnly: Bool) {
        self.image = image
        self.blocks = blocks
        self.translations = translations
        self.showOriginalOnly = showOriginalOnly
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.16).cgColor
        layer?.borderWidth = 0.6
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let imgSize = image.size
        guard imgSize.width > 0, imgSize.height > 0, bounds.width > 0, bounds.height > 0 else { return }

        let insetBounds = bounds.insetBy(dx: 8, dy: 8)
        let scale = min(insetBounds.width / imgSize.width, insetBounds.height / imgSize.height)
        let drawW = imgSize.width * scale
        let drawH = imgSize.height * scale
        let drawRect = NSRect(
            x: insetBounds.midX - drawW / 2,
            y: insetBounds.midY - drawH / 2,
            width: drawW,
            height: drawH
        )
        TranslatedImageRenderer.drawOverlay(
            sourceImage: image,
            in: drawRect,
            blocks: blocks,
            translations: translations,
            showOriginalOnly: showOriginalOnly
        )
    }
}

// MARK: - 1:1 盖回网页原位置的无边框置顶覆译浮层

private final class InPlaceTranslationOverlayPanel: NSPanel {
    private let initialSize: NSSize
    private var preciseCenter: NSPoint
    private var currentScale: CGFloat = 1.0

    private let canvasView: InPlaceOverlayCanvasView
    private let toolbarPanel: NSPanel
    private let statusLabel = NSTextField(labelWithString: "")
    private let compareBtn = NSButton(title: L("原图", "Orig"), target: nil, action: nil)
    private let retryBtn = NSButton(title: L("重试", "Retry"), target: nil, action: nil)
    private let copyBtn = NSButton(title: L("复制", "Copy"), target: nil, action: nil)
    private let textWinBtn = NSButton(title: L("译文窗", "Text"), target: nil, action: nil)
    private let closeBtn = NSButton(title: "×", target: nil, action: nil)

    private let onToggleOriginal: (Bool) -> Void
    private let onRetry: () -> Void
    private let onCopyText: () -> Void
    private let onCopyCompositeImage: () -> Void
    private let onSaveCompositeImage: () -> Void
    private let onOpenTextWindow: () -> Void
    private let onAskAIExplain: () -> Void
    private let onClose: () -> Void

    private var showOriginalOnly = false
    private var isLoading = true
    private var didDismiss = false

    init(
        sourceImage: NSImage,
        blocks: [OCRTextBlock],
        screenRect: NSRect,
        hasAIExplain: Bool,
        onToggleOriginal: @escaping (Bool) -> Void,
        onRetry: @escaping () -> Void,
        onCopyText: @escaping () -> Void,
        onCopyCompositeImage: @escaping () -> Void,
        onSaveCompositeImage: @escaping () -> Void,
        onOpenTextWindow: @escaping () -> Void,
        onAskAIExplain: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.onToggleOriginal = onToggleOriginal
        self.onRetry = onRetry
        self.onCopyText = onCopyText
        self.onCopyCompositeImage = onCopyCompositeImage
        self.onSaveCompositeImage = onSaveCompositeImage
        self.onOpenTextWindow = onOpenTextWindow
        self.onAskAIExplain = onAskAIExplain
        self.onClose = onClose

        let clampedRect = NSRect(
            x: round(screenRect.minX),
            y: round(screenRect.minY),
            width: max(round(screenRect.width), 80),
            height: max(round(screenRect.height), 36)
        )
        self.initialSize = clampedRect.size
        self.preciseCenter = NSPoint(x: clampedRect.midX, y: clampedRect.midY)

        self.canvasView = InPlaceOverlayCanvasView(
            image: sourceImage,
            blocks: blocks,
            hasAIExplain: hasAIExplain
        )

        self.toolbarPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 248, height: 32),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        super.init(
            contentRect: clampedRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = canvasView

        canvasView.onDoubleClickClose = { [weak self] in self?.closePanel() }
        canvasView.onAfterDrag = { [weak self] in self?.syncGeometryAfterDrag() }
        canvasView.onMenuToggleOriginal = { [weak self] in self?.toggleCompare() }
        canvasView.onMenuCopyText = { [weak self] in self?.onCopyText() }
        canvasView.onMenuCopyImage = { [weak self] in self?.onCopyCompositeImage() }
        canvasView.onMenuSaveImage = { [weak self] in self?.onSaveCompositeImage() }
        canvasView.onMenuOpenTextWindow = { [weak self] in self?.onOpenTextWindow() }
        canvasView.onMenuAIExplain = { [weak self] in self?.onAskAIExplain() }
        canvasView.onMenuResetSize = { [weak self] in self?.resetToOriginalSize() }
        canvasView.onMenuClose = { [weak self] in self?.closePanel() }

        setupFloatingToolbar()
        addChildWindow(toolbarPanel, ordered: .above)
        positionFloatingToolbar()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private func setupFloatingToolbar() {
        toolbarPanel.level = .floating
        toolbarPanel.isOpaque = false
        toolbarPanel.backgroundColor = .clear
        toolbarPanel.hasShadow = true
        toolbarPanel.isReleasedWhenClosed = false
        toolbarPanel.hidesOnDeactivate = false
        toolbarPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let bg = NSVisualEffectView()
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 8
        bg.layer?.masksToBounds = true
        bg.layer?.borderWidth = 0.7
        bg.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        toolbarPanel.contentView = bg

        statusLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L("✦ 原位翻译中…", "✦ Translating…")
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        func stylePillBtn(_ btn: NSButton, action: Selector, tint: NSColor? = nil) {
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            btn.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
            btn.target = self
            btn.action = action
            if let t = tint { btn.contentTintColor = t }
            btn.translatesAutoresizingMaskIntoConstraints = false
        }

        stylePillBtn(compareBtn, action: #selector(toggleCompare))
        stylePillBtn(retryBtn, action: #selector(handleRetryClick))
        stylePillBtn(copyBtn, action: #selector(handleCopyClick))
        stylePillBtn(textWinBtn, action: #selector(handleTextWinClick))
        stylePillBtn(closeBtn, action: #selector(handleCloseClick))
        closeBtn.widthAnchor.constraint(equalToConstant: 24).isActive = true

        let stack = NSStackView(views: [statusLabel, compareBtn, retryBtn, copyBtn, textWinBtn, closeBtn])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 5
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: bg.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bg.trailingAnchor)
        ])
    }

    func updateState(isLoading: Bool, translations: [String], errorMessage: String?, showOriginalOnly: Bool) {
        self.isLoading = isLoading
        self.showOriginalOnly = showOriginalOnly

        statusLabel.toolTip = nil
        retryBtn.isHidden = errorMessage == nil
        canvasView.updateRender(
            isLoading: isLoading,
            translations: translations,
            errorMessage: errorMessage,
            showOriginalOnly: showOriginalOnly
        )

        if isLoading {
            statusLabel.isHidden = false
            statusLabel.textColor = .secondaryLabelColor
            statusLabel.stringValue = L("✦ 原位翻译中…", "✦ Translating…")
            compareBtn.isHidden = true
            copyBtn.isHidden = true
        } else if let err = errorMessage {
            statusLabel.isHidden = false
            statusLabel.textColor = .systemOrange
            statusLabel.stringValue = L("翻译失败", "Translation failed")
            statusLabel.toolTip = err
            compareBtn.isHidden = true
            copyBtn.isHidden = true
        } else {
            statusLabel.isHidden = true
            compareBtn.isHidden = false
            copyBtn.isHidden = false
            compareBtn.title = showOriginalOnly ? L("看覆译", "Overlay") : L("看原图", "Original")
        }

        toolbarPanel.contentView?.layoutSubtreeIfNeeded()
        if let fitting = toolbarPanel.contentView?.fittingSize {
            let w = max(ceil(fitting.width), 120)
            let h = max(ceil(fitting.height), 30)
            toolbarPanel.setContentSize(NSSize(width: w, height: h))
        }
        positionFloatingToolbar()
    }

    private func positionFloatingToolbar() {
        let barSize = toolbarPanel.frame.size
        let screenVF = (screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = frame.maxX - barSize.width
        x = max(screenVF.minX + 6, min(x, screenVF.maxX - barSize.width - 6))
        var y = frame.minY - barSize.height - 6
        if y < screenVF.minY + 6 {
            y = frame.maxY + 6
        }
        if y + barSize.height > screenVF.maxY - 6 {
            y = frame.minY + 6
        }
        toolbarPanel.setFrameOrigin(NSPoint(x: round(x), y: round(y)))
    }

    func syncGeometryAfterDrag() {
        preciseCenter = NSPoint(x: frame.midX, y: frame.midY)
        positionFloatingToolbar()
    }

    private func applyZoom(scaleMultiplier: CGFloat) {
        let newScale = min(max(currentScale * scaleMultiplier, 0.35), 4.0)
        let newW = max(round(initialSize.width * newScale), 80)
        let newH = max(round(initialSize.height * newScale), 36)
        currentScale = newScale
        let next = NSRect(
            x: round(preciseCenter.x - newW / 2),
            y: round(preciseCenter.y - newH / 2),
            width: newW,
            height: newH
        )
        setFrame(next, display: true)
        positionFloatingToolbar()
    }

    private func resetToOriginalSize() {
        currentScale = 1.0
        let next = NSRect(
            x: round(preciseCenter.x - initialSize.width / 2),
            y: round(preciseCenter.y - initialSize.height / 2),
            width: initialSize.width,
            height: initialSize.height
        )
        setFrame(next, display: true, animate: true)
        positionFloatingToolbar()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            closePanel()
            return
        }
        if event.keyCode == 49 && !isLoading { // Space 秒切原图/覆译
            toggleCompare()
            return
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "0" {
            resetToOriginalSize()
            return
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "c" {
            onCopyText()
            return
        }
        super.keyDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if !event.momentumPhase.isEmpty { return }
        let delta = event.scrollingDeltaY
        guard abs(delta) > 0.05 else { return }
        let step: CGFloat = event.hasPreciseScrollingDeltas
            ? max(min(delta * 0.0045, 0.08), -0.08)
            : max(min(delta * 0.035, 0.12), -0.12)
        applyZoom(scaleMultiplier: 1.0 + step)
    }

    override func magnify(with event: NSEvent) {
        let factor = max(min(1.0 + event.magnification, 1.25), 0.75)
        applyZoom(scaleMultiplier: factor)
    }

    @objc private func toggleCompare() {
        guard !isLoading, !compareBtn.isHidden else { return }
        showOriginalOnly.toggle()
        onToggleOriginal(showOriginalOnly)
        compareBtn.title = showOriginalOnly ? L("看覆译", "Overlay") : L("看原图", "Original")
        canvasView.setShowOriginalOnly(showOriginalOnly)
    }

    @objc private func handleRetryClick() { onRetry() }
    @objc private func handleCopyClick() { onCopyText() }
    @objc private func handleTextWinClick() { onOpenTextWindow() }
    @objc private func handleCloseClick() { closePanel() }

    func dismissSilently() {
        guard !didDismiss else { return }
        didDismiss = true
        removeChildWindow(toolbarPanel)
        toolbarPanel.orderOut(nil)
        orderOut(nil)
    }

    private func closePanel() {
        dismissSilently()
        onClose()
    }
}

private final class InPlaceOverlayCanvasView: NSView {
    private let sourceImage: NSImage
    private let blocks: [OCRTextBlock]
    private let hasAIExplain: Bool
    private var translations: [String] = []
    private var cachedCompositeImage: NSImage?
    private var renderGeneration = 0
    private var isLoading = true
    private var showOriginalOnly = false

    var onDoubleClickClose: (() -> Void)?
    var onAfterDrag: (() -> Void)?
    var onMenuToggleOriginal: (() -> Void)?
    var onMenuCopyText: (() -> Void)?
    var onMenuCopyImage: (() -> Void)?
    var onMenuSaveImage: (() -> Void)?
    var onMenuOpenTextWindow: (() -> Void)?
    var onMenuAIExplain: (() -> Void)?
    var onMenuResetSize: (() -> Void)?
    var onMenuClose: (() -> Void)?

    init(image: NSImage, blocks: [OCRTextBlock], hasAIExplain: Bool) {
        self.sourceImage = image
        self.blocks = blocks
        self.hasAIExplain = hasAIExplain
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.borderWidth = 1.25
        layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.85).cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func updateRender(isLoading: Bool, translations: [String], errorMessage: String?, showOriginalOnly: Bool) {
        self.isLoading = isLoading
        self.translations = translations
        self.showOriginalOnly = showOriginalOnly
        self.renderGeneration += 1

        if isLoading {
            layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.90).cgColor
        } else if errorMessage != nil {
            layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.90).cgColor
        } else {
            layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.72).cgColor
        }

        if !isLoading, errorMessage == nil, !translations.isEmpty {
            // AppKit / TextKit 绘图仅可在主线程执行，避免后台与 draw(_:) 并发访问 sourceImage 和排版引擎
            self.cachedCompositeImage = TranslatedImageRenderer.renderCompositeImage(
                sourceImage: self.sourceImage,
                blocks: self.blocks,
                translations: translations,
                targetPointSize: self.sourceImage.size
            )
        } else {
            self.cachedCompositeImage = nil
        }

        needsDisplay = true
    }

    func setShowOriginalOnly(_ orig: Bool) {
        self.showOriginalOnly = orig
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard bounds.width > 0, bounds.height > 0 else { return }

        if isLoading || showOriginalOnly {
            sourceImage.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
        } else if let composite = cachedCompositeImage {
            composite.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
        } else {
            TranslatedImageRenderer.drawOverlay(
                sourceImage: sourceImage,
                in: bounds,
                blocks: blocks,
                translations: translations,
                showOriginalOnly: false
            )
        }

        if isLoading {
            NSColor.black.withAlphaComponent(0.14).setFill()
            bounds.fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClickClose?()
            return
        }
        window?.makeKey()
        window?.performDrag(with: event)
        onAfterDrag?()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(title: "")
        menu.autoenablesItems = false
        let ready = !isLoading && !translations.isEmpty
        let toggleItem = NSMenuItem(
            title: showOriginalOnly ? L("切换为原位覆译 (Space)", "Show Overlay (Space)") : L("切换为原图对照 (Space)", "Show Original (Space)"),
            action: #selector(menuToggleOriginal),
            keyEquivalent: ""
        )
        toggleItem.target = self
        toggleItem.isEnabled = ready
        menu.addItem(toggleItem)

        let copyText = NSMenuItem(title: L("复制译文 (⌘C)", "Copy Translation (⌘C)"), action: #selector(menuCopyText), keyEquivalent: "")
        copyText.target = self
        copyText.isEnabled = ready
        menu.addItem(copyText)

        let copyImg = NSMenuItem(title: L("复制覆译图片", "Copy Translated Image"), action: #selector(menuCopyImage), keyEquivalent: "")
        copyImg.target = self
        copyImg.isEnabled = ready
        menu.addItem(copyImg)

        let openText = NSMenuItem(title: L("打开译文编辑窗 / 切换语种", "Open Text Window / Switch Language"), action: #selector(menuOpenText), keyEquivalent: "")
        openText.target = self
        menu.addItem(openText)

        if hasAIExplain {
            let aiItem = NSMenuItem(title: L("AI 深度解释", "AI Explain"), action: #selector(menuAIExplain), keyEquivalent: "")
            aiItem.target = self
            menu.addItem(aiItem)
        }

        let saveImg = NSMenuItem(title: L("保存覆译图为 PNG…", "Save Translated PNG…"), action: #selector(menuSaveImage), keyEquivalent: "")
        saveImg.target = self
        saveImg.isEnabled = ready
        menu.addItem(saveImg)

        menu.addItem(.separator())

        let resetItem = NSMenuItem(title: L("还原 100% 大小 (⌘0)", "Reset to 100% (⌘0)"), action: #selector(menuResetSize), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        let closeItem = NSMenuItem(title: L("关闭覆译 (Esc)", "Close Overlay (Esc)"), action: #selector(menuClose), keyEquivalent: "")
        closeItem.target = self
        menu.addItem(closeItem)
        return menu
    }

    @objc private func menuToggleOriginal() { onMenuToggleOriginal?() }
    @objc private func menuCopyText() { onMenuCopyText?() }
    @objc private func menuCopyImage() { onMenuCopyImage?() }
    @objc private func menuSaveImage() { onMenuSaveImage?() }
    @objc private func menuOpenText() { onMenuOpenTextWindow?() }
    @objc private func menuAIExplain() { onMenuAIExplain?() }
    @objc private func menuResetSize() { onMenuResetSize?() }
    @objc private func menuClose() { onMenuClose?() }
}
