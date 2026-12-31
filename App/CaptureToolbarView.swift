import Cocoa
import SwiftUI

enum CaptureToolbarContent {
    static let labelsKey = "SparkDot.captureLabels"
    static var showsLabels: Bool {
        UserDefaults.standard.object(forKey: labelsKey) as? Bool ?? true
    }

    // 设置预览与截图使用同一批按钮。没有画布时不执行任何截图操作。
    static func make(canvas: CaptureFreezeCanvasView?, aiReady: Bool, saveTitle: String, maxWidth: CGFloat) -> NSStackView {
        let showTip: (ToolbarIconButton, String?) -> Void = { [weak canvas] btn, tip in
            canvas?.updateHoverTip(for: btn, text: tip)
        }

        // 统一单色高质感调色板：常态象牙白、悬停亮白、选中/完成使用 macOS 系统强调色（controlAccentColor）
        let ivoryWhite = NSColor.white.withAlphaComponent(0.92)
        let mutedWhite = NSColor.white.withAlphaComponent(0.76)
        let accent     = NSColor.controlAccentColor

        // 1. 标注工具组（矩形、圆形、箭头、打码、撤销）
        let rectBtn = ToolbarIconButton(
            normalImage: CaptureIconFactory.rectIcon(color: ivoryWhite),
            hoverImage: CaptureIconFactory.rectIcon(color: .white),
            caption: L("矩形", "Rect"),
            tip: L("矩形高亮框", "Rectangle Annotation"),
            onHover: showTip
        ) { [weak canvas] in canvas?.toggleTool(.rect) }

        let ellipseBtn = ToolbarIconButton(
            normalImage: CaptureIconFactory.ellipseIcon(color: ivoryWhite),
            hoverImage: CaptureIconFactory.ellipseIcon(color: .white),
            caption: L("圆形", "Oval"),
            tip: L("圆形 / 椭圆标注", "Oval Annotation"),
            onHover: showTip
        ) { [weak canvas] in canvas?.toggleTool(.ellipse) }

        let arrowBtn = ToolbarIconButton(
            normalImage: CaptureIconFactory.arrowIcon(color: ivoryWhite),
            hoverImage: CaptureIconFactory.arrowIcon(color: .white),
            caption: L("箭头", "Arrow"),
            tip: L("指示箭头", "Arrow Annotation"),
            onHover: showTip
        ) { [weak canvas] in canvas?.toggleTool(.arrow) }

        let stepBtn = ToolbarIconButton(
            symbol: "1.circle",
            caption: L("序号", "Step"),
            tint: ivoryWhite,
            hoverTint: .white,
            tip: L("步骤序号标注（① ② ③）", "Step Number Stamp (1, 2, 3)"),
            onHover: showTip
        ) { [weak canvas] in canvas?.toggleTool(.stepNumber) }

        let textBtn = ToolbarIconButton(
            symbol: "t.square",
            caption: L("文字", "Text"),
            tint: ivoryWhite,
            hoverTint: .white,
            tip: L("在截图上打字标注（回车落笔 · ⇧↩︎ 换行）", "Add Text Annotation (Return to commit, ⇧↩︎ newline)"),
            onHover: showTip
        ) { [weak canvas] in canvas?.toggleTool(.text) }

        let mosaicBtn = ToolbarIconButton(
            normalImage: CaptureIconFactory.mosaicIcon(color: ivoryWhite),
            hoverImage: CaptureIconFactory.mosaicIcon(color: .white),
            caption: L("打码", "Blur"),
            tip: L("拖框打码，按住 Shift 用画笔", "Drag box to blur, hold Shift for brush"),
            onHover: showTip
        ) { [weak canvas] in canvas?.toggleTool(.mosaic) }

        let undoBtn = ToolbarIconButton(
            symbol: "arrow.uturn.backward",
            caption: L("撤销", "Undo"),
            tint: mutedWhite,
            hoverTint: .white,
            tip: L("撤销上一笔标注 (⌘Z)", "Undo Last Stroke (⌘Z)"),
            onHover: showTip
        ) { [weak canvas] in canvas?.undoAnnotation() }

        canvas?.toolButtons = [.rect: rectBtn, .ellipse: ellipseBtn, .arrow: arrowBtn, .stepNumber: stepBtn, .text: textBtn, .mosaic: mosaicBtn]
        canvas?.undoButton = undoBtn

        // 2. 文字工具组（提字、全文、翻译、解释 — 全部统一单色）
        // 提字快捷键藏得深，在悬停提示里顺带告诉用户下次可以一步到位
        let ocrBadge = WeChatStyleCaptureController.shared.ocrShortcutBadge
        let ocrTip = ocrBadge.isEmpty
            ? L("在本机识别图中文字并复制", "Extract & Copy Text Locally")
            : L("在本机识别图中文字并复制 · 下次可直接按 \(ocrBadge) 框选提字",
                "Extract & Copy Text Locally · Next time just press \(ocrBadge)")
        let ocrBtn = ToolbarIconButton(
            symbol: "text.viewfinder",
            caption: L("复制文字", "Copy text"),
            tint: ivoryWhite,
            hoverTint: .white,
            tip: ocrTip,
            onHover: showTip
        ) { [weak canvas] in canvas?.finish(with: .extractOCR) }

        let expandOCRBtn = ToolbarIconButton(
            symbol: "doc.text",
            caption: L("编辑文字", "Edit text"),
            tint: ivoryWhite,
            hoverTint: .white,
            tip: L("打开全文编辑窗（划选 / 修改 / 存储）", "Open Full Text Editor"),
            onHover: showTip
        ) { [weak canvas] in canvas?.finish(with: .expandOCR) }

        let transBtn = ToolbarIconButton(
            normalImage: CaptureIconFactory.translateIcon(color: ivoryWhite),
            hoverImage: CaptureIconFactory.translateIcon(color: .white),
            caption: L("翻译", "Translate"),
            tip: L("翻译（支持原图覆译）", "Translate (Overlay Supported)"),
            onHover: showTip
        ) { [weak canvas] in canvas?.finish(with: .fastTranslate) }

        // 3. 结果操作组（钉住、保存、取消、完成 — 完成按钮采用系统强调色）
        let pinBtn = ToolbarIconButton(
            symbol: "pin",
            caption: L("钉住", "Pin"),
            tint: ivoryWhite,
            hoverTint: .white,
            tip: L("原地钉在桌面最前（滚轮缩放 · 右键可提字/翻译）", "Pin on Screen (Scroll to Zoom)"),
            onHover: showTip
        ) { [weak canvas] in canvas?.finish(with: .pinImage) }

        let saveBtn = ToolbarIconButton(
            symbol: "arrow.down.to.line",
            caption: saveTitle,
            tint: ivoryWhite,
            hoverTint: .white,
            tip: L("\(saveTitle)为 PNG 图片", "Save as PNG"),
            onHover: showTip
        ) { [weak canvas] in canvas?.finish(with: .saveImage) }

        let cancelBtn = ToolbarIconButton(
            symbol: "xmark",
            caption: L("取消", "Cancel"),
            tint: mutedWhite,
            hoverTint: .white,
            tip: L("取消截图 (Esc)", "Cancel (Esc)"),
            onHover: showTip
        ) { [weak canvas] in canvas?.onCancel() }

        let okBtn = ToolbarIconButton(
            symbol: "checkmark",
            caption: L("复制图片", "Copy image"),
            tint: .white,
            tip: L("复制图片到剪贴板 (回车 / 双击 / ⌘C)", "Copy Image (Return / Double-Click / ⌘C)"),
            primaryColor: accent,
            onHover: showTip
        ) { [weak canvas] in canvas?.finish(with: .copyImage) }

        // 三组清晰分区，组间留白 + 细分隔线
        let annotations = [rectBtn, ellipseBtn, arrowBtn, stepBtn, textBtn, mosaicBtn, undoBtn]
        var recognition = [ocrBtn, expandOCRBtn, transBtn]
        recognition.append(ToolbarIconButton(symbol: "rectangle.dashed.badge.record",
            caption: ProGate.buttonTitle(L("自动打码", "Redact")), tint: ivoryWhite, hoverTint: .white,
            tip: L("在本机查找手机号、邮箱和二维码，核对后再导出", "Review sensitive regions before export"), onHover: showTip
        ) { [weak canvas] in canvas?.finish(with: .privateImage) })
        if ProGate.scrollCaptureVisible {
            recognition.append(ToolbarIconButton(symbol: "arrow.down.to.line.compact",
                caption: ProGate.buttonTitle(L("长截图", "Scroll")), tint: ivoryWhite, hoverTint: .white,
                tip: L("在选区内上下滚动，回车复制长图", "Scroll up or down in the selection, then press Return to copy"), onHover: showTip
            ) { [weak canvas] in canvas?.finish(with: .scrollImage) })
        }
        if aiReady {
            let aiBtn = ToolbarIconButton(
                symbol: "sparkles",
                caption: L("AI 解释", "Explain"),
                tint: ivoryWhite,
                hoverTint: .white,
                tip: L("AI 解释（支持追问）", "AI Explain & Follow-up Chat"),
                onHover: showTip
            ) { [weak canvas] in canvas?.finish(with: .aiExplain) }
            recognition.append(aiBtn)
        }

        let groups = [annotations, recognition, [pinBtn, saveBtn, cancelBtn, okBtn]]
        let widths = groups.map { $0.reduce(CGFloat.zero) { $0 + $1.fittingSize.width + 2 } }
        let splitAfterAnnotations = widths.reduce(46, +) > maxWidth
        var rows = [[NSView]()]
        var used: CGFloat = 20
        for (index, group) in groups.enumerated() {
            if used > 20 && ((index == 1 && splitAfterAnnotations) || used + widths[index] + 13 > maxWidth) {
                rows.append([])
                used = 20
            }
            if used > 20 {
                rows[rows.count - 1].append(makeBarDivider())
                used += 13
            }
            for button in group {
                button.isPreview = canvas == nil
                let w = button.fittingSize.width + 2
                if used + w > maxWidth && used > 20 {
                    rows.append([])
                    used = 20
                }
                rows[rows.count - 1].append(button)
                used += w
            }
        }
        let lines = rows.map { views -> NSStackView in
            let line = NSStackView(views: views)
            line.orientation = .horizontal
            line.alignment = .centerY
            line.spacing = 2
            return line
        }
        let stack = NSStackView(views: lines)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 3
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        return stack
    }

    private static func makeBarDivider() -> NSView {
        let wrap = NSView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        wrap.widthAnchor.constraint(equalToConstant: 11).isActive = true
        wrap.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let line = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
        wrap.addSubview(line)
        NSLayoutConstraint.activate([
            line.centerXAnchor.constraint(equalTo: wrap.centerXAnchor),
            line.centerYAnchor.constraint(equalTo: wrap.centerYAnchor),
            line.widthAnchor.constraint(equalToConstant: 1),
            line.heightAnchor.constraint(equalToConstant: 20)
        ])
        return wrap
    }
}

struct CaptureToolbarPreview: NSViewRepresentable {
    let aiReady: Bool
    let width: CGFloat
    func makeNSView(context: Context) -> NSStackView {
        CaptureToolbarContent.make(canvas: nil, aiReady: aiReady,
                                   saveTitle: L("保存", "Save"), maxWidth: width)
    }
    func updateNSView(_ view: NSStackView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSStackView, context: Context) -> CGSize? {
        nsView.fittingSize
    }
}

extension CaptureFreezeCanvasView {
    /// 懒加载构建悬浮工具条：首帧弹出冻结遮罩时 0 按钮创建开销，真正出选框时才初始化
    func ensureToolbarBuilt() {
        guard !isToolbarBuilt else { return }
        isToolbarBuilt = true
        setupToolbar()
    }

    func setupToolbar() {
        // 深邃黑曜石磨砂胶囊：无论底层是纯白网页还是深色 IDE，始终保持高对比度与精致玻璃边框
        toolbarView.material = .hudWindow
        toolbarView.blendingMode = .withinWindow
        toolbarView.state = .active
        toolbarView.wantsLayer = true
        toolbarView.layer?.cornerCurve = .continuous
        toolbarView.layer?.cornerRadius = 16
        toolbarView.layer?.masksToBounds = true
        toolbarView.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.115, alpha: 0.90).cgColor
        toolbarView.layer?.borderWidth = 0.9
        toolbarView.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        toolbarView.isHidden = true

        // 0ms 瞬显悬停详情气泡
        hoverTipContainer.wantsLayer = true
        hoverTipContainer.layer?.cornerRadius = 8
        hoverTipContainer.layer?.backgroundColor = NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.10, alpha: 0.94).cgColor
        hoverTipContainer.layer?.borderWidth = 0.7
        hoverTipContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        hoverTipContainer.isHidden = true
        hoverTipLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        hoverTipLabel.textColor = .white
        hoverTipContainer.addSubview(hoverTipLabel)
        addSubview(hoverTipContainer)

        let stack = CaptureToolbarContent.make(canvas: self, aiReady: aiReady, saveTitle: saveTitle,
                                               maxWidth: bounds.width - 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        toolbarView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: toolbarView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: toolbarView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: toolbarView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: toolbarView.trailingAnchor)
        ])

        stack.layoutSubtreeIfNeeded()
        let sz = stack.fittingSize
        toolbarView.frame = NSRect(x: 0, y: 0, width: ceil(sz.width), height: ceil(sz.height))
        addSubview(toolbarView)

        setupColorBar()
    }

    /// 迷你 6 色切换胶囊（仅在选中矩形/圆形/箭头/文字时浮现，常态保持主工具条极简）
    func setupColorBar() {
        colorBarView.material = .hudWindow
        colorBarView.blendingMode = .withinWindow
        colorBarView.state = .active
        colorBarView.wantsLayer = true
        colorBarView.layer?.cornerRadius = 11
        colorBarView.layer?.masksToBounds = true
        colorBarView.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.115, alpha: 0.92).cgColor
        colorBarView.layer?.borderWidth = 0.85
        colorBarView.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        colorBarView.isHidden = true

        let palette: [NSColor] = [
            NSColor(calibratedRed: 0.96, green: 0.24, blue: 0.24, alpha: 1.0), // 红
            NSColor(calibratedRed: 1.00, green: 0.62, blue: 0.04, alpha: 1.0), // 橙
            NSColor(calibratedRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0), // 绿
            NSColor(calibratedRed: 0.04, green: 0.52, blue: 1.00, alpha: 1.0), // 蓝
            NSColor(calibratedWhite: 0.98, alpha: 1.0),                        // 白
            NSColor(calibratedWhite: 0.12, alpha: 1.0)                         // 黑
        ]

        var dots: [CaptureColorDotButton] = []
        for (idx, color) in palette.enumerated() {
            let dot = CaptureColorDotButton(color: color) { [weak self] chosen in
                self?.selectAnnotationColor(chosen)
            }
            dot.setSelected(idx == 0)
            dots.append(dot)
        }
        colorButtons = dots

        let colorStack = NSStackView(views: dots)
        colorStack.orientation = .horizontal
        colorStack.alignment = .centerY
        colorStack.spacing = 7
        colorStack.edgeInsets = NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        colorStack.translatesAutoresizingMaskIntoConstraints = false
        colorBarView.addSubview(colorStack)
        NSLayoutConstraint.activate([
            colorStack.topAnchor.constraint(equalTo: colorBarView.topAnchor),
            colorStack.bottomAnchor.constraint(equalTo: colorBarView.bottomAnchor),
            colorStack.leadingAnchor.constraint(equalTo: colorBarView.leadingAnchor),
            colorStack.trailingAnchor.constraint(equalTo: colorBarView.trailingAnchor)
        ])
        colorStack.layoutSubtreeIfNeeded()
        let csz = colorStack.fittingSize
        colorBarView.frame = NSRect(x: 0, y: 0, width: ceil(csz.width), height: 30)
        addSubview(colorBarView)
    }

    func selectAnnotationColor(_ color: NSColor) {
        activeAnnotationColor = color
        for btn in colorButtons {
            btn.setSelected(btn.swatchColor == color)
        }
        // 若当前正在原地输入文字，立刻同步变色
        if let tv = activeTextView {
            tv.textColor = color
            tv.insertionPointColor = color
        }
        if let container = activeTextContainer {
            container.layer?.borderColor = color.withAlphaComponent(0.9).cgColor
        }
    }

    func updateColorBarVisibilityAndPosition() {
        guard isToolbarBuilt, !toolbarView.isHidden, activeTool.supportsColor else {
            colorBarView.isHidden = true
            return
        }
        let cw = colorBarView.frame.width
        let ch = colorBarView.frame.height
        let margin: CGFloat = 10
        let x = min(max(toolbarView.frame.minX + 6, margin), bounds.width - cw - margin)
        // 优先放在工具条正下方；空间不够时放工具条正上方
        var y = toolbarView.frame.minY - ch - 6
        if y < margin {
            y = toolbarView.frame.maxY + 6
        }
        colorBarView.frame.origin = NSPoint(x: round(x), y: round(y))
        colorBarView.isHidden = false
    }

    func updateHoverTip(for button: ToolbarIconButton, text: String?) {
        guard let text = text, !text.isEmpty, !toolbarView.isHidden else {
            hoverTipContainer.isHidden = true
            return
        }
        hoverTipLabel.stringValue = text
        hoverTipLabel.sizeToFit()
        let padX: CGFloat = 9
        let padY: CGFloat = 4
        let tipW = ceil(hoverTipLabel.frame.width + padX * 2)
        let tipH = ceil(hoverTipLabel.frame.height + padY * 2)
        hoverTipLabel.frame = NSRect(x: padX, y: padY, width: hoverTipLabel.frame.width, height: hoverTipLabel.frame.height)

        let btnRectInCanvas = button.convert(button.bounds, to: self)
        var x = round(btnRectInCanvas.midX - tipW / 2)
        x = min(max(x, 8), bounds.width - tipW - 8)

        // 优先浮在工具条正下方（避免遮住选框画面），空间不够时浮在工具条正上方
        var y = toolbarView.frame.minY - tipH - 6
        if y < 8 {
            y = toolbarView.frame.maxY + 6
        }
        hoverTipContainer.frame = NSRect(x: x, y: round(y), width: tipW, height: tipH)
        hoverTipContainer.isHidden = false
    }

    func toggleTool(_ tool: CaptureAnnotationTool) {
        commitActiveTextAnnotation()
        activeTool = (activeTool == tool) ? .none : tool
        for (t, btn) in toolButtons {
            btn.setSelected(t == activeTool)
        }
        updateColorBarVisibilityAndPosition()
    }

    func undoAnnotation() {
        if isEditingText {
            cancelActiveTextAnnotation()
            return
        }
        guard !annotations.isEmpty else { return }
        annotations.removeLast()
        needsDisplay = true
    }

    func clearSelection() {
        cancelActiveTextAnnotation()
        selectionRect = .zero
        annotations.removeAll()
        draftAnnotation = nil
        activeTool = .none
        for (_, btn) in toolButtons { btn.setSelected(false) }
        toolbarView.isHidden = true
        colorBarView.isHidden = true
        hoverTipContainer.isHidden = true
        needsDisplay = true
    }

    func commitCopyIfReady() {
        guard selectionRect.width >= 4, selectionRect.height >= 4 else { return }
        finish(with: .copyImage)
    }

    func commitFastTranslateIfReady() {
        guard selectionRect.width >= 4, selectionRect.height >= 4 else { return }
        finish(with: .fastTranslate)
    }

    func positionToolbar() {
        guard selectionRect.width >= 4, selectionRect.height >= 4 else {
            toolbarView.isHidden = true
            return
        }
        ensureToolbarBuilt()
        let barW = toolbarView.frame.width
        let barH = toolbarView.frame.height
        let margin: CGFloat = 10

        var x = selectionRect.maxX - barW
        x = min(max(x, margin), bounds.width - barW - margin)

        var y = selectionRect.minY - barH - 8
        if y < margin {
            // 下方空间不够则放到选框上方；上方也不够则放到选框内部底边上方
            let aboveY = selectionRect.maxY + 8
            if aboveY + barH + margin <= bounds.height {
                y = aboveY
            } else {
                y = selectionRect.minY + 10
            }
        }
        toolbarView.frame.origin = NSPoint(x: round(x), y: round(y))
        toolbarView.isHidden = false
        updateColorBarVisibilityAndPosition()
    }

}

// MARK: - Custom Vector Icon Factory

enum CaptureIconFactory {
    /// 精致圆角矩形标注图标（20×20 统一 1.65px 圆角笔触）
    static func rectIcon(color: NSColor) -> NSImage {
        let size = NSSize(width: 20, height: 20)
        let img = NSImage(size: size, flipped: false) { _ in
            let rect = NSRect(x: 2.8, y: 4.0, width: 14.4, height: 12.0)
            let path = NSBezierPath(roundedRect: rect, xRadius: 3.0, yRadius: 3.0)
            color.withAlphaComponent(0.08).setFill()
            path.fill()
            color.setStroke()
            path.lineWidth = 1.65
            path.stroke()
            return true
        }
        img.isTemplate = false
        return img
    }

    /// 精致细圆环标注图标
    static func ellipseIcon(color: NSColor) -> NSImage {
        let size = NSSize(width: 20, height: 20)
        let img = NSImage(size: size, flipped: false) { _ in
            let rect = NSRect(x: 3.0, y: 3.0, width: 14.0, height: 14.0)
            let path = NSBezierPath(ovalIn: rect)
            color.withAlphaComponent(0.08).setFill()
            path.fill()
            color.setStroke()
            path.lineWidth = 1.65
            path.stroke()
            return true
        }
        img.isTemplate = false
        return img
    }

    /// 45° 锐利圆角指示箭头图标
    static func arrowIcon(color: NSColor) -> NSImage {
        let size = NSSize(width: 20, height: 20)
        let img = NSImage(size: size, flipped: false) { _ in
            color.setStroke()
            let shaft = NSBezierPath()
            shaft.lineWidth = 1.7
            shaft.lineCapStyle = .round
            shaft.lineJoinStyle = .round
            shaft.move(to: NSPoint(x: 4.0, y: 4.0))
            shaft.line(to: NSPoint(x: 15.5, y: 15.5))
            shaft.stroke()

            let head = NSBezierPath()
            head.lineWidth = 1.7
            head.lineCapStyle = .round
            head.lineJoinStyle = .round
            head.move(to: NSPoint(x: 9.2, y: 15.8))
            head.line(to: NSPoint(x: 15.8, y: 15.8))
            head.line(to: NSPoint(x: 15.8, y: 9.2))
            head.stroke()
            return true
        }
        img.isTemplate = false
        return img
    }

    /// 3×3 交错圆角像素马赛克图标（双层透明度更有层次感）
    static func mosaicIcon(color: NSColor) -> NSImage {
        let size = NSSize(width: 20, height: 20)
        let img = NSImage(size: size, flipped: false) { _ in
            let start: CGFloat = 3.1
            let cell: CGFloat = 4.1
            let gap: CGFloat = 0.75
            for r in 0..<3 {
                for c in 0..<3 {
                    let isStrong = (r + c) % 2 == 0
                    let x = start + CGFloat(c) * (cell + gap)
                    let y = start + CGFloat(r) * (cell + gap)
                    let rect = NSRect(x: x, y: y, width: cell, height: cell)
                    let p = NSBezierPath(roundedRect: rect, xRadius: 1.0, yRadius: 1.0)
                    color.withAlphaComponent(isStrong ? 0.94 : 0.26).setFill()
                    p.fill()
                }
            }
            return true
        }
        img.isTemplate = false
        return img
    }

    /// 精雕「文 / A」双层翻译图标（20×20 舒展比例）
    static func translateIcon(color: NSColor) -> NSImage {
        let size = NSSize(width: 20, height: 20)
        let img = NSImage(size: size, flipped: false) { _ in
            let backRect = NSRect(x: 2.0, y: 7.2, width: 10.6, height: 10.6)
            let backPath = NSBezierPath(roundedRect: backRect, xRadius: 2.6, yRadius: 2.6)
            color.withAlphaComponent(0.18).setFill()
            backPath.fill()
            color.setStroke()
            backPath.lineWidth = 1.25
            backPath.stroke()

            let zhAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 8.0, weight: .semibold),
                .foregroundColor: color
            ]
            let zhStr = NSAttributedString(string: "文", attributes: zhAttrs)
            let zhSz = zhStr.size()
            zhStr.draw(at: NSPoint(x: backRect.midX - zhSz.width / 2, y: backRect.midY - zhSz.height / 2 + 0.3))

            let frontRect = NSRect(x: 7.8, y: 2.0, width: 10.2, height: 10.2)
            let frontPath = NSBezierPath(roundedRect: frontRect, xRadius: 2.6, yRadius: 2.6)
            color.setFill()
            frontPath.fill()

            let enAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 8.2, weight: .bold),
                .foregroundColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.115, alpha: 1.0)
            ]
            let enStr = NSAttributedString(string: "A", attributes: enAttrs)
            let enSz = enStr.size()
            enStr.draw(at: NSPoint(x: frontRect.midX - enSz.width / 2, y: frontRect.midY - enSz.height / 2 + 0.2))
            return true
        }
        img.isTemplate = false
        return img
    }
}

// MARK: - Toolbar Button（绝对像素居中 + 常态纯净 / 悬停光晕点亮）

final class ToolbarIconButton: NSView {
    let tipText: String
    let primaryColor: NSColor?
    let normalImage: NSImage?
    let hoverImage: NSImage?
    let onHover: (ToolbarIconButton, String?) -> Void
    let onClick: () -> Void
    var tracking: NSTrackingArea?
    var isPreview = false
    var isHovering = false
    var isSelected = false

    let iconView = NSImageView()
    var captionLabel: NSTextField?

    convenience init(
        symbol: String,
        caption: String? = nil,
        tint: NSColor,
        hoverTint: NSColor? = nil,
        tip: String,
        primaryColor: NSColor? = nil,
        onHover: @escaping (ToolbarIconButton, String?) -> Void,
        onClick: @escaping () -> Void
    ) {
        let ptSize: CGFloat = 15.5
        let weight: NSFont.Weight = (caption == nil) ? .semibold : .medium

        func makeSymbol(_ color: NSColor) -> NSImage? {
            guard let raw = NSImage(systemSymbolName: symbol, accessibilityDescription: tip) else { return nil }
            let sizeCfg = NSImage.SymbolConfiguration(pointSize: ptSize, weight: weight)
            let colorCfg = NSImage.SymbolConfiguration(paletteColors: [color])
            return raw.withSymbolConfiguration(sizeCfg.applying(colorCfg)) ?? raw.withSymbolConfiguration(sizeCfg)
        }

        self.init(
            normalImage: makeSymbol(tint),
            hoverImage: hoverTint.flatMap { makeSymbol($0) },
            caption: caption,
            tip: tip,
            primaryColor: primaryColor,
            onHover: onHover,
            onClick: onClick
        )
    }

    init(
        normalImage: NSImage?,
        hoverImage: NSImage? = nil,
        caption: String? = nil,
        tip: String,
        primaryColor: NSColor? = nil,
        onHover: @escaping (ToolbarIconButton, String?) -> Void,
        onClick: @escaping () -> Void
    ) {
        self.tipText = tip
        self.primaryColor = primaryColor
        self.normalImage = normalImage
        self.hoverImage = hoverImage
        self.onHover = onHover
        self.onClick = onClick
        super.init(frame: .zero)
        self.translatesAutoresizingMaskIntoConstraints = false
        self.wantsLayer = true
        self.layer?.cornerCurve = .continuous
        self.layer?.cornerRadius = 10
        self.layer?.masksToBounds = true

        iconView.image = normalImage
        iconView.imageAlignment = .alignCenter
        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(caption ?? tip)
        if CaptureToolbarContent.showsLabels, let caption, !caption.isEmpty {
            let lbl = NSTextField(labelWithString: caption)
            lbl.font = NSFont.systemFont(ofSize: 10.0, weight: .medium)
            lbl.textColor = NSColor.white.withAlphaComponent(0.80)
            lbl.alignment = .center
            lbl.lineBreakMode = .byClipping
            lbl.translatesAutoresizingMaskIntoConstraints = false
            addSubview(lbl)
            self.captionLabel = lbl

            // 按选中态（semibold）实测文字宽度，保证 “Translate” 这类长词不被裁掉
            let textW = (caption as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10.0, weight: .semibold)]).width
            let baseW: CGFloat = L10n.isEnglish ? (caption.count >= 5 ? 46 : 42) : (caption.count >= 3 ? 46 : 42)
            let btnW: CGFloat = max(baseW, ceil(textW) + 8)
            NSLayoutConstraint.activate([
                widthAnchor.constraint(equalToConstant: btnW),
                heightAnchor.constraint(equalToConstant: 46),

                iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
                iconView.topAnchor.constraint(equalTo: topAnchor, constant: 5.5),
                iconView.widthAnchor.constraint(equalToConstant: 20),
                iconView.heightAnchor.constraint(equalToConstant: 20),

                lbl.leadingAnchor.constraint(equalTo: leadingAnchor),
                lbl.trailingAnchor.constraint(equalTo: trailingAnchor),
                lbl.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4.5)
            ])
        } else {
            let btnW: CGFloat = (primaryColor != nil) ? 44 : 36
            let btnH: CGFloat = 36
            NSLayoutConstraint.activate([
                widthAnchor.constraint(equalToConstant: btnW),
                heightAnchor.constraint(equalToConstant: btnH),
                iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
                iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 18),
                iconView.heightAnchor.constraint(equalToConstant: 18)
            ])
            if primaryColor != nil {
                layer?.borderWidth = 0.75
                layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
            }
        }
        refreshBg()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ selected: Bool) {
        isSelected = selected
        refreshBg()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old) }
        guard !isPreview else { return }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        refreshBg()
        NSCursor.pointingHand.set()
        onHover(self, tipText)
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        refreshBg()
        NSCursor.crosshair.set()
        onHover(self, nil)
    }

    override func accessibilityPerformPress() -> Bool {
        guard !isPreview else { return false }
        onClick()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        if let primary = primaryColor {
            layer?.backgroundColor = primary.withAlphaComponent(0.75).cgColor
        } else {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.20).cgColor
        }
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        refreshBg()
        if inside { onClick() }
    }

    func refreshBg() {
        if let primary = primaryColor {
            layer?.backgroundColor = primary.withAlphaComponent(isHovering ? 1.0 : 0.92).cgColor
            iconView.image = normalImage
            captionLabel?.textColor = .white
        } else if isSelected {
            // 选中态使用高对比系统强调色实底 + 纯白图标/文字，与未选中态一眼区分
            layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.80).cgColor
            layer?.borderWidth = 0.75
            layer?.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
            captionLabel?.textColor = .white
            captionLabel?.font = NSFont.systemFont(ofSize: 10.0, weight: .semibold)
            iconView.image = hoverImage ?? normalImage
        } else if isHovering {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
            layer?.borderWidth = 0
            captionLabel?.textColor = .white
            captionLabel?.font = NSFont.systemFont(ofSize: 10.0, weight: .medium)
            iconView.image = hoverImage ?? normalImage
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.borderWidth = 0
            captionLabel?.textColor = NSColor.white.withAlphaComponent(0.80)
            captionLabel?.font = NSFont.systemFont(ofSize: 10.0, weight: .medium)
            iconView.image = normalImage
        }
    }
}

/// 迷你选色浮条中的单个色点按钮（选中带高亮白圈）
final class CaptureColorDotButton: NSView {
    let swatchColor: NSColor
    private let onSelect: (NSColor) -> Void
    private var isSelected = false

    init(color: NSColor, onSelect: @escaping (NSColor) -> Void) {
        self.swatchColor = color
        self.onSelect = onSelect
        super.init(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 18).isActive = true
        heightAnchor.constraint(equalToConstant: 18).isActive = true
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ selected: Bool) {
        isSelected = selected
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let dotRect = bounds.insetBy(dx: 3, dy: 3)
        swatchColor.setFill()
        NSBezierPath(ovalIn: dotRect).fill()

        if isSelected {
            NSColor.white.setStroke()
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.2, dy: 1.2))
            ring.lineWidth = 1.6
            ring.stroke()
        } else {
            NSColor.white.withAlphaComponent(0.30).setStroke()
            let ring = NSBezierPath(ovalIn: dotRect)
            ring.lineWidth = 0.8
            ring.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        onSelect(swatchColor)
    }
}

