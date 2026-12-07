#!/usr/bin/env swift
import Cocoa
import CoreGraphics

// 高精度矢量生成「闪点 · SparkDot」新版 macOS 应用图标：
// - Layer 1 (Backdrop): 深黑曜石圆角方盾 + 玻璃顶光与微妙描边
// - Layer 2 (Context Menu): 居中偏左上的磨砂右键菜单小面板（4 行圆角条目 + 高亮行 + 分隔线）
// - Layer 3 (SparkDot Star): 落在菜单右下角的立体切面炽金四角星（主图标含小点缀星，16/32px 简化版去小星并加粗菜单条）
// 同时导出 Icon Composer 分层包 Resources/AppIcon.icon/

let rootDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let resourcesDir = rootDir.appendingPathComponent("Resources", isDirectory: true)
let iconComposerDir = resourcesDir.appendingPathComponent("AppIcon.icon", isDirectory: true)
let iconAssetsDir = iconComposerDir.appendingPathComponent("Assets", isDirectory: true)

try FileManager.default.createDirectory(at: iconAssetsDir, withIntermediateDirectories: true)

func makeCanvas(size: Int, draw: (CGContext, CGFloat) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    draw(ctx, CGFloat(size))
    return rep
}

func savePNG(_ rep: NSBitmapImageRep, to url: URL) throws {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    try data.write(to: url)
}

/// 连续平滑 macOS Squircle 圆角路径（近似 Apple 图标曲率）
func squirclePath(in rect: CGRect, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let r = min(radius, min(rect.width, rect.height) * 0.45)
    let k: CGFloat = 1.28 // 略超圆角的柔和过渡系数
    let x0 = rect.minX, x1 = rect.maxX
    let y0 = rect.minY, y1 = rect.maxY

    path.move(to: CGPoint(x: x0 + r * k, y: y1))
    path.addLine(to: CGPoint(x: x1 - r * k, y: y1))
    path.addCurve(to: CGPoint(x: x1, y: y1 - r * k),
                  control1: CGPoint(x: x1 - r * 0.36, y: y1),
                  control2: CGPoint(x: x1, y: y1 - r * 0.36))
    path.addLine(to: CGPoint(x: x1, y: y0 + r * k))
    path.addCurve(to: CGPoint(x: x1 - r * k, y: y0),
                  control1: CGPoint(x: x1, y: y0 + r * 0.36),
                  control2: CGPoint(x: x1 - r * 0.36, y: y0))
    path.addLine(to: CGPoint(x: x0 + r * k, y: y0))
    path.addCurve(to: CGPoint(x: x0, y: y0 + r * k),
                  control1: CGPoint(x: x0 + r * 0.36, y: y0),
                  control2: CGPoint(x: x0, y: y0 + r * 0.36))
    path.addLine(to: CGPoint(x: x0, y: y1 - r * k))
    path.addCurve(to: CGPoint(x: x0 + r * k, y: y1),
                  control1: CGPoint(x: x0, y: y1 - r * 0.36),
                  control2: CGPoint(x: x0 + r * 0.36, y: y1))
    path.closeSubpath()
    return path
}

/// 四角星路径（中心 cx, cy，外半径 R，内凹控制系数 pinch）
func fourPointStarPath(center: CGPoint, outer: CGFloat, pinch: CGFloat = 0.22) -> CGPath {
    let p = CGMutablePath()
    let c = center
    let k = outer * pinch
    p.move(to: CGPoint(x: c.x, y: c.y + outer))
    p.addCurve(to: CGPoint(x: c.x + outer, y: c.y),
               control1: CGPoint(x: c.x + k * 0.32, y: c.y + k * 1.18),
               control2: CGPoint(x: c.x + k * 1.18, y: c.y + k * 0.32))
    p.addCurve(to: CGPoint(x: c.x, y: c.y - outer),
               control1: CGPoint(x: c.x + k * 1.18, y: c.y - k * 0.32),
               control2: CGPoint(x: c.x + k * 0.32, y: c.y - k * 1.18))
    p.addCurve(to: CGPoint(x: c.x - outer, y: c.y),
               control1: CGPoint(x: c.x - k * 0.32, y: c.y - k * 1.18),
               control2: CGPoint(x: c.x - k * 1.18, y: c.y - k * 0.32))
    p.addCurve(to: CGPoint(x: c.x, y: c.y + outer),
               control1: CGPoint(x: c.x - k * 1.18, y: c.y + k * 0.32),
               control2: CGPoint(x: c.x - k * 0.32, y: c.y + k * 1.18))
    p.closeSubpath()
    return p
}

/// 绘制底板层
func drawBackdrop(in ctx: CGContext, size: CGFloat, compact: Bool) {
    let inset = size * (compact ? 0.065 : 0.098)
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = rect.width * 0.225
    let path = squirclePath(in: rect, radius: radius)

    // 柔和外投影
    if !compact {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.016), blur: size * 0.036, color: CGColor(gray: 0, alpha: 0.42))
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // 主黑曜石渐变底
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    let cs = CGColorSpaceCreateDeviceRGB()
    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.20, green: 0.22, blue: 0.28, alpha: 1.0),
            CGColor(red: 0.11, green: 0.12, blue: 0.16, alpha: 1.0),
            CGColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: rect.midX, y: rect.maxY),
        end: CGPoint(x: rect.midX, y: rect.minY),
        options: []
    )

    // 右下角极柔和暖金氛围反光（呼应闪点星）
    let ambientGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.0, green: 0.68, blue: 0.24, alpha: 0.20),
            CGColor(red: 1.0, green: 0.68, blue: 0.24, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        ambientGrad,
        startCenter: CGPoint(x: rect.maxX - rect.width * 0.26, y: rect.minY + rect.height * 0.28),
        startRadius: 0,
        endCenter: CGPoint(x: rect.maxX - rect.width * 0.26, y: rect.minY + rect.height * 0.28),
        endRadius: rect.width * 0.52,
        options: []
    )

    // 顶部柔和玻璃弧面反光
    let sheenRect = CGRect(x: rect.minX - rect.width * 0.15, y: rect.midY + rect.height * 0.04, width: rect.width * 1.3, height: rect.height * 0.72)
    let sheenPath = CGPath(ellipseIn: sheenRect, transform: nil)
    ctx.addPath(sheenPath)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.045))
    ctx.fillPath()
    ctx.restoreGState()

    // 精致内高光描边
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setLineWidth(max(1.0, size * 0.0055))
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.16))
    ctx.strokePath()
    ctx.restoreGState()
}

/// 绘制右键菜单轮廓层（Layer 2）
func drawContextMenuLayer(in ctx: CGContext, size: CGFloat, compact: Bool) {
    // 面板居中略偏左上，给右下角闪点星留出交错舞台且严格保持在安全区内
    let panelW = size * (compact ? 0.54 : 0.48)
    let panelH = size * (compact ? 0.55 : 0.50)
    let panelX = size * (compact ? 0.175 : 0.205)
    let panelY = size * (compact ? 0.265 : 0.285)
    let panelRect = CGRect(x: panelX, y: panelY, width: panelW, height: panelH)
    let panelRadius = size * (compact ? 0.075 : 0.056)
    let panelPath = CGPath(roundedRect: panelRect, cornerWidth: panelRadius, cornerHeight: panelRadius, transform: nil)

    // 面板柔和立体投影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.018), blur: size * 0.042, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(panelPath)
    ctx.setFillColor(CGColor(red: 0.22, green: 0.24, blue: 0.30, alpha: 0.94))
    ctx.fillPath()
    ctx.restoreGState()

    // 面板表面磨砂玻璃渐变
    ctx.saveGState()
    ctx.addPath(panelPath)
    ctx.clip()
    let cs = CGColorSpaceCreateDeviceRGB()
    let panelGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.31, green: 0.34, blue: 0.42, alpha: 0.95),
            CGColor(red: 0.20, green: 0.22, blue: 0.28, alpha: 0.95)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        panelGrad,
        start: CGPoint(x: panelRect.midX, y: panelRect.maxY),
        end: CGPoint(x: panelRect.midX, y: panelRect.minY),
        options: []
    )
    ctx.restoreGState()

    // 面板亮边描边
    ctx.saveGState()
    ctx.addPath(panelPath)
    ctx.setLineWidth(max(1.0, size * (compact ? 0.014 : 0.006)))
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: compact ? 0.28 : 0.24))
    ctx.strokePath()
    ctx.restoreGState()

    // 面板内部菜单行
    let padX = panelW * 0.115
    if compact {
        // 16 / 32px 专用：3 条更粗更清晰的菜单横条，零视觉糊边
        let barH = panelH * 0.125
        let ys: [CGFloat] = [
            panelRect.maxY - panelH * 0.26,
            panelRect.maxY - panelH * 0.52,
            panelRect.maxY - panelH * 0.78
        ]
        let widths: [CGFloat] = [panelW * 0.77, panelW * 0.62, panelW * 0.46]
        for i in 0..<3 {
            let r = CGRect(x: panelRect.minX + padX, y: ys[i] - barH * 0.5, width: widths[i], height: barH)
            let bp = CGPath(roundedRect: r, cornerWidth: barH * 0.5, cornerHeight: barH * 0.5, transform: nil)
            ctx.addPath(bp)
            if i == 0 {
                ctx.setFillColor(CGColor(red: 1.0, green: 0.88, blue: 0.58, alpha: 0.96))
            } else {
                ctx.setFillColor(CGColor(red: 0.88, green: 0.91, blue: 0.97, alpha: 0.72))
            }
            ctx.fillPath()
        }
    } else {
        // 标准尺寸：第 1 行带柔和选中胶囊背景 + 4 条精致菜单项 + 中间细分隔线
        let highlightRect = CGRect(
            x: panelRect.minX + panelW * 0.065,
            y: panelRect.maxY - panelH * 0.275,
            width: panelW * 0.87,
            height: panelH * 0.205
        )
        let hlPath = CGPath(roundedRect: highlightRect, cornerWidth: size * 0.024, cornerHeight: size * 0.024, transform: nil)
        ctx.saveGState()
        ctx.addPath(hlPath)
        ctx.setFillColor(CGColor(red: 1.0, green: 0.78, blue: 0.34, alpha: 0.24))
        ctx.fillPath()
        ctx.addPath(hlPath)
        ctx.setLineWidth(size * 0.0025)
        ctx.setStrokeColor(CGColor(red: 1.0, green: 0.84, blue: 0.46, alpha: 0.32))
        ctx.strokePath()
        ctx.restoreGState()

        let rows: [(yFrac: CGFloat, wFrac: CGFloat, active: Bool)] = [
            (0.172, 0.58, true),
            (0.395, 0.66, false),
            (0.640, 0.52, false),
            (0.835, 0.38, false)
        ]
        let dotR = size * 0.017
        let barH = size * 0.032

        // 中间精致分隔线
        let sepY = panelRect.maxY - panelH * 0.52
        ctx.saveGState()
        ctx.move(to: CGPoint(x: panelRect.minX + padX, y: sepY))
        ctx.addLine(to: CGPoint(x: panelRect.maxX - padX, y: sepY))
        ctx.setLineWidth(size * 0.004)
        ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14))
        ctx.strokePath()
        ctx.restoreGState()

        for row in rows {
            let cy = panelRect.maxY - panelH * row.yFrac
            let dotCenter = CGPoint(x: panelRect.minX + padX + dotR, y: cy)
            let dotRect = CGRect(x: dotCenter.x - dotR, y: dotCenter.y - dotR, width: dotR * 2, height: dotR * 2)
            ctx.addEllipse(in: dotRect)
            if row.active {
                ctx.setFillColor(CGColor(red: 1.0, green: 0.84, blue: 0.42, alpha: 0.98))
            } else {
                ctx.setFillColor(CGColor(red: 0.84, green: 0.88, blue: 0.96, alpha: 0.55))
            }
            ctx.fillPath()

            let barX = dotRect.maxX + size * 0.026
            let barW = panelW * row.wFrac
            let barRect = CGRect(x: barX, y: cy - barH * 0.5, width: barW, height: barH)
            let barPath = CGPath(roundedRect: barRect, cornerWidth: barH * 0.5, cornerHeight: barH * 0.5, transform: nil)
            ctx.addPath(barPath)
            if row.active {
                ctx.setFillColor(CGColor(red: 1.0, green: 0.95, blue: 0.82, alpha: 0.96))
            } else {
                ctx.setFillColor(CGColor(red: 0.88, green: 0.91, blue: 0.97, alpha: 0.58))
            }
            ctx.fillPath()
        }
    }
}

/// 绘制炽金四角星层（Layer 3），落在右键菜单右下角，稳居方盾安全区内
func drawStarLayer(in ctx: CGContext, size: CGFloat, compact: Bool) {
    let cs = CGColorSpaceCreateDeviceRGB()
    let center = CGPoint(
        x: size * (compact ? 0.655 : 0.655),
        y: size * (compact ? 0.345 : 0.340)
    )
    let outer = size * (compact ? 0.215 : 0.192)
    let starPath = fourPointStarPath(center: center, outer: outer, pinch: compact ? 0.27 : 0.245)

    // 暖金外辉光 + 落地阴影（让星有浮于菜单一角之上的立体层次）
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.012), blur: size * (compact ? 0.04 : 0.055), color: CGColor(red: 1.0, green: 0.58, blue: 0.14, alpha: 0.68))
    ctx.addPath(starPath)
    ctx.setFillColor(CGColor(red: 1.0, green: 0.74, blue: 0.26, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 四象限立体钻石切面（保留闪点极具识别度的暖白→亮金→琥珀橙质感）
    ctx.saveGState()
    ctx.addPath(starPath)
    ctx.clip()

    let baseGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.00, green: 0.97, blue: 0.80, alpha: 1.0),
            CGColor(red: 1.00, green: 0.78, blue: 0.30, alpha: 1.0),
            CGColor(red: 0.96, green: 0.48, blue: 0.20, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 0.50, 1.0]
    )!
    ctx.drawLinearGradient(
        baseGrad,
        start: CGPoint(x: center.x - outer * 0.6, y: center.y + outer),
        end: CGPoint(x: center.x + outer * 0.6, y: center.y - outer),
        options: []
    )

    // 左上最亮切面
    ctx.setFillColor(CGColor(red: 1.0, green: 0.99, blue: 0.88, alpha: 0.45))
    ctx.fill(CGRect(x: center.x - outer, y: center.y, width: outer, height: outer))

    // 右下深琥珀切面
    ctx.setFillColor(CGColor(red: 0.88, green: 0.34, blue: 0.14, alpha: 0.38))
    ctx.fill(CGRect(x: center.x, y: center.y - outer, width: outer, height: outer))

    // 中心璀璨星芒高光
    let coreGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.95),
            CGColor(red: 1.0, green: 0.96, blue: 0.82, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        coreGrad,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: outer * 0.42,
        options: []
    )
    ctx.restoreGState()

    // 星体细腻金白描边
    ctx.saveGState()
    ctx.addPath(starPath)
    ctx.setLineWidth(max(1.0, size * 0.0045))
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.95, blue: 0.78, alpha: 0.65))
    ctx.strokePath()
    ctx.restoreGState()

    // 仅大图保留右上角小呼应星；16/32px 简化版严格去掉小星！
    if !compact {
        let miniCenter = CGPoint(x: size * 0.760, y: size * 0.715)
        let miniOuter = size * 0.056
        let miniPath = fourPointStarPath(center: miniCenter, outer: miniOuter, pinch: 0.24)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: size * 0.022, color: CGColor(red: 1.0, green: 0.78, blue: 0.35, alpha: 0.72))
        ctx.addPath(miniPath)
        ctx.setFillColor(CGColor(red: 1.0, green: 0.93, blue: 0.68, alpha: 0.95))
        ctx.fillPath()
        ctx.restoreGState()
    }
}

// 1. 导出主图标 1024x1024 (Resources/AppIcon.png)
let mainIcon = makeCanvas(size: 1024) { ctx, s in
    drawBackdrop(in: ctx, size: s, compact: false)
    drawContextMenuLayer(in: ctx, size: s, compact: false)
    drawStarLayer(in: ctx, size: s, compact: false)
}
try savePNG(mainIcon, to: resourcesDir.appendingPathComponent("AppIcon.png"))

// 2. 导出 16/32px 专属简化版源图 128x128 (Resources/AppIcon_small.png，去掉小星，加粗菜单条)
let smallIcon = makeCanvas(size: 128) { ctx, s in
    drawBackdrop(in: ctx, size: s, compact: true)
    drawContextMenuLayer(in: ctx, size: s, compact: true)
    drawStarLayer(in: ctx, size: s, compact: true)
}
try savePNG(smallIcon, to: resourcesDir.appendingPathComponent("AppIcon_small.png"))

// 3. 导出 Icon Composer 分图层资产 (Resources/AppIcon.icon)
// 底板由 Icon Composer 原生 fill 定义；菜单面板和闪点星拆分为独立 1024x1024 透明图层
let menuLayer = makeCanvas(size: 1024) { ctx, s in
    drawContextMenuLayer(in: ctx, size: s, compact: false)
}
try savePNG(menuLayer, to: iconAssetsDir.appendingPathComponent("context_menu.png"))

let starLayer = makeCanvas(size: 1024) { ctx, s in
    drawStarLayer(in: ctx, size: s, compact: false)
}
try savePNG(starLayer, to: iconAssetsDir.appendingPathComponent("spark_star.png"))

let iconJSON = """
{
  "fill": {
    "linear-gradient": [
      "display-p3:0.20000,0.22000,0.28000,1.00000",
      "display-p3:0.07500,0.08500,0.11500,1.00000"
    ]
  },
  "groups": [
    {
      "layers": [
        {
          "glass": true,
          "image-name": "context_menu.png",
          "name": "ContextMenu"
        },
        {
          "image-name": "spark_star.png",
          "name": "SparkStar"
        }
      ],
      "shadow": {
        "kind": "neutral",
        "opacity": 0.45
      },
      "translucency": {
        "enabled": true,
        "value": 0.4
      }
    }
  ],
  "supported-platforms": {
    "circles": [],
    "squares": "shared"
  }
}
"""
try iconJSON.write(to: iconComposerDir.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)

print("Generated AppIcon.png (1024x1024), AppIcon_small.png (128x128), and Resources/AppIcon.icon/ layers.")
