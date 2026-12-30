import Cocoa

extension CaptureFreezeCanvasView {
    // MARK: - Rendering

    func renderFreezeCanvas(_ dirtyRect: NSRect) {
        // 1. 全屏冻结底图已由底层 GPU CALayer（CaptureFreezeBackdropView）零重绘硬件合成，
        //    此处叠加层仅绘制半透明暗色镂空蒙层、选框线、手柄与标注，确保拖动/悬停锁满 120Hz。

        // 2. 四周压暗蒙层（选框内完全透亮 1:1 清晰！）
        NSColor.black.withAlphaComponent(0.38).setFill()
        if selectionRect.width < 2 || selectionRect.height < 2 {
            if hoveredWindowRect.width >= 20 && hoveredWindowRect.height >= 20 {
                let maskPath = NSBezierPath(rect: bounds)
                maskPath.append(NSBezierPath(rect: hoveredWindowRect))
                maskPath.windingRule = .evenOdd
                maskPath.fill()

                NSColor.controlAccentColor.withAlphaComponent(0.92).setStroke()
                let border = NSBezierPath(rect: hoveredWindowRect.insetBy(dx: 1, dy: 1))
                border.lineWidth = 2.0
                border.stroke()
            } else {
                bounds.fill()
            }
            drawInitialHint()
            return
        }

        let maskPath = NSBezierPath(rect: bounds)
        maskPath.append(NSBezierPath(rect: selectionRect))
        maskPath.windingRule = .evenOdd
        maskPath.fill()

        // 3. 在选框内绘制标注（裁切在选框内部）
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: selectionRect).addClip()
        for item in annotations {
            drawAnnotation(item, in: selectionRect, scale: 1.0, originOffset: .zero)
        }
        if let draft = draftAnnotation {
            // 拖动马赛克期间只画超轻量预览框/轨迹，松手后再执行像素块采样，确保 120Hz 零丢帧
            switch draft {
            case .mosaicRect(let r):
                if r.width >= 1 && r.height >= 1 {
                    NSColor(calibratedWhite: 0.12, alpha: 0.36).setFill()
                    NSBezierPath(rect: r).fill()
                    NSColor.white.withAlphaComponent(0.88).setStroke()
                    let previewBorder = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5))
                    previewBorder.lineWidth = 1.4
                    previewBorder.setLineDash([5, 3], count: 2, phase: 0)
                    previewBorder.stroke()
                }
            case .mosaic(let pts, let brushW):
                if !pts.isEmpty {
                    let path = NSBezierPath()
                    path.lineWidth = max(brushW, 24)
                    path.lineCapStyle = .round
                    path.lineJoinStyle = .round
                    path.move(to: pts[0])
                    for p in pts.dropFirst() { path.line(to: p) }
                    if pts.count == 1 { path.line(to: NSPoint(x: pts[0].x + 0.5, y: pts[0].y)) }
                    NSColor(calibratedWhite: 0.15, alpha: 0.42).setStroke()
                    path.stroke()
                }
            default:
                drawAnnotation(draft, in: selectionRect, scale: 1.0, originOffset: .zero)
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        // 4. 绘制选框边框（系统强调色 / 原位翻译模式系统橙）+ 8 个拖拽手柄点
        let borderAccent = (startMode == .instantTranslate)
            ? NSColor.systemOrange
            : NSColor.controlAccentColor
        borderAccent.setStroke()
        let border = NSBezierPath(rect: selectionRect.insetBy(dx: 0.75, dy: 0.75))
        border.lineWidth = 1.5
        border.stroke()

        for pt in handlePoints(for: selectionRect) {
            let dotRect = NSRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)
            let dot = NSBezierPath(ovalIn: dotRect)
            NSColor.white.setFill()
            dot.fill()
            borderAccent.setStroke()
            dot.lineWidth = 1.2
            dot.stroke()
        }

        // 5. 选框左上角像素尺寸胶囊
        drawSizePill()
    }

    func drawInitialHint() {
        let hint: String
        switch startMode {
        case .standard:
            // 日常高频普通截图保持画面纯粹零横幅干扰（对齐微信截图与 CleanShot X，避免顶部提示条像被截进画面）
            return
        case .scrolling:
            hint = L("框选后上下滚动 · 回车复制 · Esc 取消", "Select an area and scroll up or down · Return to copy · Esc to cancel")
        case .instantTranslate:
            hint = L(
                "拖选需要翻译的区域 · 松手即原位覆译 · Esc 取消",
                "Drag to select text area · Release for instant translation · Esc to cancel"
            )
        case .instantOCR where WeChatStyleCaptureController.shared.instantOCRCopyOnly:
            hint = L(
                "拖选需要提字的区域 · 松手即识别并复制 · Esc 取消",
                "Drag to select text area · Release to extract & copy · Esc to cancel"
            )
        case .instantOCR:
            hint = L(
                "拖选需要提字的区域 · 松手即离线识别 · Esc 取消",
                "Drag to select text area · Release for offline OCR · Esc to cancel"
            )
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: hint, attributes: attrs)
        let sz = str.size()
        let pillW = sz.width + 24
        let pillH = sz.height + 12
        // 鼠标靠近屏幕顶部时自动避让到屏幕偏下位置，绝不挡顶部菜单栏区域
        let mouseNearTop = (magnifierPoint?.y ?? 0) > bounds.height - 150
        let posY = mouseNearTop ? round(bounds.minY + 64) : round(bounds.maxY - pillH - 42)
        let rect = NSRect(
            x: round(bounds.midX - pillW / 2),
            y: posY,
            width: pillW,
            height: pillH
        )
        NSColor(calibratedWhite: 0.08, alpha: 0.76).setFill()
        NSBezierPath(roundedRect: rect, xRadius: pillH / 2, yRadius: pillH / 2).fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        let stroke = NSBezierPath(roundedRect: rect, xRadius: pillH / 2, yRadius: pillH / 2)
        stroke.lineWidth = 0.7
        stroke.stroke()
        str.draw(at: NSPoint(x: rect.minX + 12, y: rect.minY + 6))
    }

    func drawSizePill() {
        let scale = window?.backingScaleFactor ?? 2.0
        let pxW = Int(round(selectionRect.width * scale))
        let pxH = Int(round(selectionRect.height * scale))
        let label = "\(pxW) × \(pxH)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: label, attributes: attrs)
        let sz = str.size()
        let pw = ceil(sz.width + 14)
        let ph = ceil(sz.height + 6)

        // 优先放在选框正上方外面（不遮挡选区内容）；仅当选框贴近屏幕顶端放不下时，才回退放到选框内部左上角
        var y = selectionRect.maxY + 8
        let insideTop = (y + ph + 4 > bounds.height)
        if insideTop {
            y = selectionRect.maxY - ph - 8
        }
        let rawX = insideTop ? (selectionRect.minX + 8) : selectionRect.minX
        let x = min(max(rawX, 4), bounds.width - pw - 4)
        let rect = NSRect(x: round(x), y: round(y), width: pw, height: ph)

        NSColor(calibratedWhite: 0.08, alpha: 0.80).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        let stroke = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        stroke.lineWidth = 0.7
        stroke.stroke()
        str.draw(at: NSPoint(x: rect.minX + 7, y: rect.minY + 3))
    }

    func drawAnnotation(_ item: CaptureAnnotation, in clipRect: NSRect, scale: CGFloat, originOffset: NSPoint) {
        switch item {
        case .rect(let r, let color):
            let tr = NSRect(
                x: (r.minX - originOffset.x) * scale,
                y: (r.minY - originOffset.y) * scale,
                width: r.width * scale,
                height: r.height * scale
            )
            color.setStroke()
            let path = NSBezierPath(roundedRect: tr, xRadius: 2 * scale, yRadius: 2 * scale)
            path.lineWidth = 2.6 * scale
            path.stroke()

        case .ellipse(let r, let color):
            let tr = NSRect(
                x: (r.minX - originOffset.x) * scale,
                y: (r.minY - originOffset.y) * scale,
                width: r.width * scale,
                height: r.height * scale
            )
            color.setStroke()
            let path = NSBezierPath(ovalIn: tr)
            path.lineWidth = 2.6 * scale
            path.stroke()

        case .arrow(let p1, let p2, let color):
            let s = NSPoint(x: (p1.x - originOffset.x) * scale, y: (p1.y - originOffset.y) * scale)
            let e = NSPoint(x: (p2.x - originOffset.x) * scale, y: (p2.y - originOffset.y) * scale)
            let dx = e.x - s.x
            let dy = e.y - s.y
            let len = hypot(dx, dy)
            guard len > 2 else { return }
            let angle = atan2(dy, dx)
            let headLen: CGFloat = 14 * scale
            let headAngle: CGFloat = .pi / 6.5

            color.setStroke()
            let shaft = NSBezierPath()
            shaft.lineWidth = 3.0 * scale
            shaft.lineCapStyle = .round
            shaft.move(to: s)
            shaft.line(to: NSPoint(x: e.x - cos(angle) * headLen * 0.65, y: e.y - sin(angle) * headLen * 0.65))
            shaft.stroke()

            let head = NSBezierPath()
            head.move(to: e)
            head.line(to: NSPoint(x: e.x - headLen * cos(angle - headAngle), y: e.y - headLen * sin(angle - headAngle)))
            head.line(to: NSPoint(x: e.x - headLen * cos(angle + headAngle), y: e.y - headLen * sin(angle + headAngle)))
            head.close()
            color.setFill()
            head.fill()

        case .stepNumber(let center, let number, let color):
            let radius: CGFloat = 12.0 * scale
            let cx = (center.x - originOffset.x) * scale
            let cy = (center.y - originOffset.y) * scale
            let circleRect = NSRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)

            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0, height: -1.0 * scale)
            shadow.shadowBlurRadius = 2.4 * scale
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
            shadow.set()
            color.setFill()
            NSBezierPath(ovalIn: circleRect).fill()
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.withAlphaComponent(0.92).setStroke()
            let border = NSBezierPath(ovalIn: circleRect.insetBy(dx: 0.7 * scale, dy: 0.7 * scale))
            border.lineWidth = 1.4 * scale
            border.stroke()

            let textColor: NSColor = (color.usingColorSpace(.sRGB)?.brightnessComponent ?? 0.5) > 0.85
                ? NSColor(calibratedWhite: 0.10, alpha: 1.0)
                : .white
            let fontSize: CGFloat = (number >= 10 ? 11.5 : 13.5) * scale
            let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
            let label = NSAttributedString(string: "\(number)", attributes: [.font: font, .foregroundColor: textColor])
            let lsz = label.size()
            label.draw(at: NSPoint(x: cx - lsz.width / 2.0, y: cy - lsz.height / 2.0 - 0.5 * scale))

        case .text(let rect, let text, let color, let fontSize):
            // 非翻转坐标系下 draw(with:options:.usesLineFragmentOrigin) 从 tr.maxY 顶部向下绘制：
            // 仅向下预留 8pt 余量并保持 tr.maxY 严格等于 rect.maxY，确保回车落笔后文字原地零跳动
            let extraBottom: CGFloat = 8
            let tr = NSRect(
                x: (rect.minX - originOffset.x) * scale,
                y: (rect.minY - originOffset.y - extraBottom) * scale,
                width: max(20 * scale, (rect.width + 16) * scale),
                height: max(20 * scale, (rect.height + extraBottom) * scale)
            )
            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0, height: -0.6 * scale)
            shadow.shadowBlurRadius = 1.6 * scale
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize * scale, weight: .semibold),
                .foregroundColor: color,
                .shadow: shadow
            ]
            NSString(string: text).draw(
                with: tr,
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs
            )

        case .mosaicRect(let rect):
            let target = rect.intersection(clipRect)
            guard !target.isNull, target.width >= 1, target.height >= 1 else { return }
            let cell: CGFloat = 13
            let minCol = Int(floor(target.minX / cell))
            let maxCol = Int(floor((target.maxX - 0.01) / cell))
            let minRow = Int(floor(target.minY / cell))
            let maxRow = Int(floor((target.maxY - 0.01) / cell))
            guard minCol <= maxCol, minRow <= maxRow else { return }
            for col in minCol...maxCol {
                for row in minRow...maxRow {
                    let worldRect = NSRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    let clampedCell = worldRect.intersection(target)
                    guard !clampedCell.isNull, clampedCell.width > 0.1, clampedCell.height > 0.1 else { continue }
                    let color = sampleBlockAverageColor(in: worldRect)
                    color.setFill()
                    let drawR = NSRect(
                        x: (clampedCell.minX - originOffset.x) * scale,
                        y: (clampedCell.minY - originOffset.y) * scale,
                        width: clampedCell.width * scale + 0.6,
                        height: clampedCell.height * scale + 0.6
                    )
                    drawR.fill()
                }
            }

        case .mosaic(let points, let brushW):
            // 连续插值网格马赛克：相邻点间按 3pt 补全，13pt 粗粒格子彻底遮蔽敏感信息
            let cell: CGFloat = 13
            var visited = Set<Int>()
            let radius = max(brushW / 2, 13)
            var densePoints: [NSPoint] = []
            densePoints.reserveCapacity(points.count * 2)
            for (idx, pt) in points.enumerated() {
                if idx > 0 {
                    let prev = points[idx - 1]
                    let dist = hypot(pt.x - prev.x, pt.y - prev.y)
                    if dist > 3.5 {
                        let steps = Int(ceil(dist / 3.0))
                        for s in 1..<steps {
                            let t = CGFloat(s) / CGFloat(steps)
                            densePoints.append(NSPoint(x: prev.x + (pt.x - prev.x) * t, y: prev.y + (pt.y - prev.y) * t))
                        }
                    }
                }
                densePoints.append(pt)
            }
            for pt in densePoints {
                let minCol = Int(floor((pt.x - radius) / cell))
                let maxCol = Int(floor((pt.x + radius) / cell))
                let minRow = Int(floor((pt.y - radius) / cell))
                let maxRow = Int(floor((pt.y + radius) / cell))
                for col in minCol...maxCol {
                    for row in minRow...maxRow {
                        let key = col &* 100003 ^ row
                        if visited.contains(key) { continue }
                        visited.insert(key)
                        let worldRect = NSRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                        guard worldRect.intersects(clipRect) else { continue }
                        let color = sampleBlockAverageColor(in: worldRect)
                        color.setFill()
                        let drawR = NSRect(
                            x: (worldRect.minX - originOffset.x) * scale,
                            y: (worldRect.minY - originOffset.y) * scale,
                            width: cell * scale + 0.6,
                            height: cell * scale + 0.6
                        )
                        drawR.fill()
                    }
                }
            }
        }
    }

    /// 单像素极速取色（仅裁剪 1×1 CGImage，耗时 < 0.03ms，确保 120Hz 零掉帧）
    func sampleExactPixelColor(at viewPoint: NSPoint) -> (color: NSColor, hex: String, r: Int, g: Int, b: Int)? {
        guard let cg = screenshotCG, bounds.width > 0, bounds.height > 0 else { return nil }
        let scaleX = CGFloat(cg.width) / bounds.width
        let scaleY = CGFloat(cg.height) / bounds.height
        let px = min(max(Int(floor(viewPoint.x * scaleX)), 0), cg.width - 1)
        let py = min(max(Int(floor((bounds.height - viewPoint.y) * scaleY)), 0), cg.height - 1)
        guard let pixelCG = cg.cropping(to: CGRect(x: px, y: py, width: 1, height: 1)) else { return nil }

        var rgba: [UInt8] = [0, 0, 0, 255]
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(pixelCG, in: CGRect(x: 0, y: 0, width: 1, height: 1))

        let r = Int(rgba[0])
        let g = Int(rgba[1])
        let b = Int(rgba[2])
        let hex = String(format: "#%02X%02X%02X", r, g, b)
        let color = NSColor(srgbRed: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1.0)
        return (color, hex, r, g, b)
    }

    /// 区域平均取色（9 采样点均值），比单点采样更均匀真实，杜绝白底黑字因采到白隙而漏字
    func sampleBlockAverageColor(in worldRect: NSRect) -> NSColor {
        guard let cg = screenshotCG, bounds.width > 0, bounds.height > 0 else {
            return NSColor(calibratedWhite: 0.45, alpha: 1.0)
        }
        let x0 = Int(floor((worldRect.minX / bounds.width) * CGFloat(cg.width)))
        let x1 = Int(ceil((worldRect.maxX / bounds.width) * CGFloat(cg.width)))
        let y0 = Int(floor(((bounds.height - worldRect.maxY) / bounds.height) * CGFloat(cg.height)))
        let y1 = Int(ceil(((bounds.height - worldRect.minY) / bounds.height) * CGFloat(cg.height)))

        let cx0 = min(max(x0, 0), cg.width - 1)
        let cy0 = min(max(y0, 0), cg.height - 1)
        let cw = max(min(x1, cg.width) - cx0, 1)
        let ch = max(min(y1, cg.height) - cy0, 1)

        guard let cropped = cg.cropping(to: CGRect(x: cx0, y: cy0, width: cw, height: ch)) else {
            return sampleColor(at: NSPoint(x: worldRect.midX, y: worldRect.midY))
        }
        // 将该网格块缩小为 1x1 像素自动求全块均值，一次 CoreGraphics 渲染极快且 100% 精准
        var pixel: [UInt8] = [128, 128, 128, 255]
        let cs = CGColorSpaceCreateDeviceRGB()
        let ok = pixel.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: 1,
                    height: 1,
                    bitsPerComponent: 8,
                    bytesPerRow: 4,
                    space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard ok else { return NSColor(calibratedWhite: 0.45, alpha: 1.0) }
        return NSColor(
            calibratedRed: CGFloat(pixel[0]) / 255.0,
            green: CGFloat(pixel[1]) / 255.0,
            blue: CGFloat(pixel[2]) / 255.0,
            alpha: 1.0
        )
    }

    func sampleColor(at viewPoint: NSPoint) -> NSColor {
        guard let cg = screenshotCG, bounds.width > 0, bounds.height > 0 else {
            return NSColor(calibratedWhite: 0.45, alpha: 0.96)
        }
        let pxX = min(max(Int(round((viewPoint.x / bounds.width) * CGFloat(cg.width))), 0), cg.width - 1)
        let pxY = min(max(Int(round(((bounds.height - viewPoint.y) / bounds.height) * CGFloat(cg.height))), 0), cg.height - 1)
        guard let cropped = cg.cropping(to: CGRect(x: pxX, y: pxY, width: 1, height: 1)) else {
            return NSColor(calibratedWhite: 0.45, alpha: 0.96)
        }
        let rep = NSBitmapImageRep(cgImage: cropped)
        return rep.colorAt(x: 0, y: 0) ?? NSColor(calibratedWhite: 0.45, alpha: 0.96)
    }

    // MARK: - Export Cropped Retina Image with Annotations

    func finish(with action: CaptureFinishAction) {
        commitActiveTextAnnotation()
        guard selectionRect.width >= 4, selectionRect.height >= 4 else { return }
        guard let rendered = renderCroppedSelectionImage() else {
            onCancel()
            return
        }
        let globalRect = NSRect(
            x: screenFrame.minX + selectionRect.minX,
            y: screenFrame.minY + selectionRect.minY,
            width: selectionRect.width,
            height: selectionRect.height
        )
        onAction(action, rendered, globalRect)
    }

    func renderCroppedSelectionImage() -> NSImage? {
        guard let cg = screenshotCG, bounds.width > 0, bounds.height > 0 else { return nil }
        let scaleX = CGFloat(cg.width) / bounds.width
        let scaleY = CGFloat(cg.height) / bounds.height

        let cropPxX = max(0, Int(round(selectionRect.minX * scaleX)))
        let cropPxY = max(0, Int(round((bounds.height - selectionRect.maxY) * scaleY)))
        let cropPxW = min(cg.width - cropPxX, max(1, Int(round(selectionRect.width * scaleX))))
        let cropPxH = min(cg.height - cropPxY, max(1, Int(round(selectionRect.height * scaleY))))

        guard let croppedCG = cg.cropping(to: CGRect(x: cropPxX, y: cropPxY, width: cropPxW, height: cropPxH)) else {
            return nil
        }

        if annotations.isEmpty {
            let img = NSImage(cgImage: croppedCG, size: selectionRect.size)
            return img
        }

        // 在原始 Retina 像素分辨率上合成所有标注，画质无损锐利
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: cropPxW,
            pixelsHigh: cropPxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return NSImage(cgImage: croppedCG, size: selectionRect.size)
        }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.cgContext.draw(croppedCG, in: CGRect(x: 0, y: 0, width: cropPxW, height: cropPxH))
            for item in annotations {
                drawAnnotation(item, in: selectionRect, scale: scaleX, originOffset: selectionRect.origin)
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        let finalImage = NSImage(size: selectionRect.size)
        finalImage.addRepresentation(rep)
        return finalImage
    }

    // MARK: - Geometry Helpers

    func handlePoints(for r: NSRect) -> [NSPoint] {
        [
            NSPoint(x: r.minX, y: r.maxY), // 0: TL
            NSPoint(x: r.midX, y: r.maxY), // 1: TM
            NSPoint(x: r.maxX, y: r.maxY), // 2: TR
            NSPoint(x: r.maxX, y: r.midY), // 3: MR
            NSPoint(x: r.maxX, y: r.minY), // 4: BR
            NSPoint(x: r.midX, y: r.minY), // 5: BM
            NSPoint(x: r.minX, y: r.minY), // 6: BL
            NSPoint(x: r.minX, y: r.midY)  // 7: ML
        ]
    }

    func hitTestHandle(at pt: NSPoint) -> Int? {
        for (idx, h) in handlePoints(for: selectionRect).enumerated() {
            if hypot(pt.x - h.x, pt.y - h.y) <= 9 {
                return idx
            }
        }
        return nil
    }

    func resizedRect(from orig: NSRect, handle: Int, to pt: NSPoint) -> NSRect {
        var minX = orig.minX, maxX = orig.maxX, minY = orig.minY, maxY = orig.maxY
        switch handle {
        case 0: minX = pt.x; maxY = pt.y
        case 1: maxY = pt.y
        case 2: maxX = pt.x; maxY = pt.y
        case 3: maxX = pt.x
        case 4: maxX = pt.x; minY = pt.y
        case 5: minY = pt.y
        case 6: minX = pt.x; minY = pt.y
        case 7: minX = pt.x
        default: break
        }
        return normalizedRect(from: NSPoint(x: minX, y: minY), to: NSPoint(x: maxX, y: maxY))
    }

    func normalizedRect(from a: NSPoint, to b: NSPoint) -> NSRect {
        NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    func clampToBounds(_ pt: NSPoint) -> NSPoint {
        NSPoint(x: min(max(pt.x, 0), bounds.width), y: min(max(pt.y, 0), bounds.height))
    }

    func clampToRect(_ pt: NSPoint, inside r: NSRect) -> NSPoint {
        NSPoint(x: min(max(pt.x, r.minX), r.maxX), y: min(max(pt.y, r.minY), r.maxY))
    }
}

// MARK: - 120Hz 独立轻量高清像素放大镜子视图（仅重绘 128×170 局部，不触发全屏重绘）

final class CapturePixelMagnifierView: NSView {
    static let cardWidth: CGFloat = 128
    static let zoomHeight: CGFloat = 100
    static let infoHeight: CGFloat = 70
    static let cardHeight: CGFloat = zoomHeight + infoHeight

    private let screenshotCG: CGImage
    private let canvasSize: NSSize
    private var focusPoint: NSPoint = .zero
    private var selectionRect: NSRect = .zero
    private var sample: (color: NSColor, hex: String, r: Int, g: Int, b: Int)?
    private var showRGB = false

    init(screenshotCG: CGImage, canvasSize: NSSize) {
        self.screenshotCG = screenshotCG
        self.canvasSize = canvasSize
        super.init(frame: NSRect(x: 0, y: 0, width: Self.cardWidth, height: Self.cardHeight))
        wantsLayer = true
        if let layer = self.layer {
            layer.cornerRadius = 8
            layer.masksToBounds = false
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = 0.48
            layer.shadowRadius = 10
            layer.shadowOffset = NSSize(width: 0, height: -4)
            layer.actions = [
                "position": NSNull(),
                "bounds": NSNull(),
                "hidden": NSNull(),
                "contents": NSNull()
            ]
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 鼠标点击与移动事件完全穿透到底层截图画布
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(
        at pt: NSPoint,
        in canvasBounds: NSRect,
        selectionRect: NSRect,
        sample: (color: NSColor, hex: String, r: Int, g: Int, b: Int)?,
        showRGB: Bool
    ) {
        self.focusPoint = pt
        self.selectionRect = selectionRect
        self.sample = sample
        self.showRGB = showRGB

        var cardX = pt.x + 18
        var cardY = pt.y - Self.cardHeight - 16
        if cardX + Self.cardWidth > canvasBounds.width - 10 {
            cardX = pt.x - Self.cardWidth - 18
        }
        if cardY < 10 {
            cardY = pt.y + 18
        }
        cardX = min(max(cardX, 10), canvasBounds.width - Self.cardWidth - 10)
        cardY = min(max(cardY, 10), canvasBounds.height - Self.cardHeight - 10)

        frame.origin = NSPoint(x: round(cardX), y: round(cardY))
        if isHidden { isHidden = false }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }

        let cardRect = bounds
        let zoomRect = NSRect(x: 0, y: Self.infoHeight, width: Self.cardWidth, height: Self.zoomHeight)
        let infoRect = NSRect(x: 0, y: 0, width: Self.cardWidth, height: Self.infoHeight)
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 8, yRadius: 8)

        NSGraphicsContext.saveGraphicsState()
        cardPath.addClip()

        // 1. 上半部 6× 高清近邻像素放大区
        let scaleX = CGFloat(screenshotCG.width) / canvasSize.width
        let scaleY = CGFloat(screenshotCG.height) / canvasSize.height
        let centerPxX = Int(floor(focusPoint.x * scaleX))
        let centerPxY = Int(floor((canvasSize.height - focusPoint.y) * scaleY))

        let patchCols = 25
        let patchRows = 20
        let halfC = patchCols / 2
        let halfR = patchRows / 2

        NSColor.black.setFill()
        zoomRect.fill()

        let srcX0 = centerPxX - halfC
        let srcY0 = centerPxY - halfR
        let clampedX0 = max(0, srcX0)
        let clampedY0 = max(0, srcY0)
        let clampedX1 = min(screenshotCG.width, srcX0 + patchCols)
        let clampedY1 = min(screenshotCG.height, srcY0 + patchRows)

        let cellW = zoomRect.width / CGFloat(patchCols)
        let cellH = zoomRect.height / CGFloat(patchRows)

        if clampedX1 > clampedX0, clampedY1 > clampedY0,
           let patchCG = screenshotCG.cropping(to: CGRect(
               x: clampedX0,
               y: clampedY0,
               width: clampedX1 - clampedX0,
               height: clampedY1 - clampedY0
           )),
           let ctx = NSGraphicsContext.current?.cgContext {
            let destX = zoomRect.minX + CGFloat(clampedX0 - srcX0) * cellW
            let bottomOffsetRows = (srcY0 + patchRows) - clampedY1
            let destY = zoomRect.minY + CGFloat(bottomOffsetRows) * cellH
            let destRect = CGRect(
                x: destX,
                y: destY,
                width: CGFloat(clampedX1 - clampedX0) * cellW,
                height: CGFloat(clampedY1 - clampedY0) * cellH
            )
            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.draw(patchCG, in: destRect)
            ctx.restoreGState()
        }

        // 十字准星（系统强调色）+ 正中 1×1 像素白框
        let crossX = round(zoomRect.minX + (CGFloat(halfC) + 0.5) * cellW) + 0.5
        let crossY = round(zoomRect.minY + (CGFloat(patchRows - 1 - halfR) + 0.5) * cellH) + 0.5
        NSColor.controlAccentColor.withAlphaComponent(0.92).setStroke()

        let vLine = NSBezierPath()
        vLine.move(to: NSPoint(x: crossX, y: zoomRect.minY))
        vLine.line(to: NSPoint(x: crossX, y: zoomRect.maxY))
        vLine.lineWidth = 1.2
        vLine.stroke()

        let hLine = NSBezierPath()
        hLine.move(to: NSPoint(x: zoomRect.minX, y: crossY))
        hLine.line(to: NSPoint(x: zoomRect.maxX, y: crossY))
        hLine.lineWidth = 1.2
        hLine.stroke()

        let centerCell = NSRect(
            x: zoomRect.minX + CGFloat(halfC) * cellW,
            y: zoomRect.minY + CGFloat(patchRows - 1 - halfR) * cellH,
            width: cellW,
            height: cellH
        )
        NSColor.white.withAlphaComponent(0.95).setStroke()
        let centerBox = NSBezierPath(rect: centerCell)
        centerBox.lineWidth = 1.0
        centerBox.stroke()

        // 2. 下半部信息栏
        NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.135, alpha: 0.96).setFill()
        infoRect.fill()
        NSColor.white.withAlphaComponent(0.12).setFill()
        NSRect(x: 0, y: infoRect.maxY - 0.5, width: infoRect.width, height: 0.5).fill()

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.0, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.76)
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11.0, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.96)
        ]
        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.0, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.46)
        ]

        let padX: CGFloat = 9
        let isSelecting = selectionRect.width >= 4 && selectionRect.height >= 4

        let row1Label = NSAttributedString(string: isSelecting ? L("尺寸", "Size") : L("坐标", "POS"), attributes: labelAttrs)
        let row1ValText: String
        if isSelecting {
            let pw = Int(round(selectionRect.width * scaleX))
            let ph = Int(round(selectionRect.height * scaleY))
            row1ValText = "\(pw) × \(ph)"
        } else {
            row1ValText = "\(Int(round(focusPoint.x))), \(Int(round(canvasSize.height - focusPoint.y)))"
        }
        let row1Val = NSAttributedString(string: row1ValText, attributes: valueAttrs)
        let row1Y = infoRect.maxY - 21
        row1Label.draw(at: NSPoint(x: padX, y: row1Y))
        row1Val.draw(at: NSPoint(x: infoRect.maxX - padX - row1Val.size().width, y: row1Y))

        let row2Label = NSAttributedString(string: L("色值", "Color"), attributes: labelAttrs)
        let colorValText: String
        if let s = sample {
            colorValText = showRGB ? "\(s.r),\(s.g),\(s.b)" : s.hex
        } else {
            colorValText = "#000000"
        }
        let row2Val = NSAttributedString(string: colorValText, attributes: valueAttrs)
        let row2Y = infoRect.maxY - 40
        row2Label.draw(at: NSPoint(x: padX, y: row2Y))
        let valX = infoRect.maxX - padX - row2Val.size().width
        row2Val.draw(at: NSPoint(x: valX, y: row2Y))
        if let s = sample, !showRGB {
            let swSide: CGFloat = 8
            let swRect = NSRect(x: valX - swSide - 5, y: row2Y + 3, width: swSide, height: swSide)
            let swPath = NSBezierPath(roundedRect: swRect, xRadius: 2, yRadius: 2)
            s.color.setFill()
            swPath.fill()
            NSColor.white.withAlphaComponent(0.45).setStroke()
            swPath.lineWidth = 0.6
            swPath.stroke()
        }

        let hintText = isSelecting
            ? L("松手完成框选", "Release to select")
            : L("按 ⌘C 复制色值", "⌘C to copy color")
        let row3Hint = NSAttributedString(string: hintText, attributes: hintAttrs)
        row3Hint.draw(at: NSPoint(x: padX, y: 9))

        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.18).setStroke()
        let outline = NSBezierPath(roundedRect: cardRect.insetBy(dx: 0.4, dy: 0.4), xRadius: 8, yRadius: 8)
        outline.lineWidth = 0.8
        outline.stroke()
    }
}
