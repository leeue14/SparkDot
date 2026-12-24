#!/usr/bin/env swift
import Cocoa
import CoreGraphics

// swift scripts/generate_app_icon.swift [输出根目录] [pointer|orbit|menu]
// 小尺寸单独调整留白与笔画。导出普通图标和 Icon Composer 的两张透明图层。
enum Design: String { case pointer, orbit, menu }
let design = Design(rawValue: CommandLine.arguments.dropFirst(2).first ?? "pointer")!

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

func drawAccent(in ctx: CGContext, size: CGFloat, compact: Bool) {
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.scaleBy(x: size/1000, y: size/1000)
    let shape = CGMutablePath()
    switch design {
    case .pointer:
        // 指针朝向星心，镂空处保留一圈底色。
        shape.move(to: CGPoint(x: 565, y: 463))
        for (x,y) in [(808,353),(708,324),(776,222),(720,185),(653,290),(590,205)] {
            shape.addLine(to: CGPoint(x:x,y:y))
        }
        shape.closeSubpath()
    case .orbit:
        shape.addEllipse(in: CGRect(x: 665, y: 655, width: 115, height: 115))
    case .menu:
        for (y,w) in [(695,436),(565,258),(435,134)] {
            shape.addRoundedRect(in: CGRect(x:230,y:y,width:w,height:65),cornerWidth:32,cornerHeight:32)
        }
    }
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 19, color: CGColor(gray:0,alpha:0.48))
    ctx.setLineJoin(.round)
    ctx.setLineWidth(compact ? 28 : 17)
    ctx.addPath(shape)
    ctx.replacePathWithStrokedPath()
    ctx.addPath(shape)
    ctx.setFillColor(CGColor(gray:1,alpha:1))
    ctx.fillPath()
    ctx.addPath(shape)
    ctx.clip()
    let glaze = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        CGColor(gray:1,alpha:1), CGColor(red:0.72,green:0.81,blue:0.94,alpha:1)
    ] as CFArray, locations: [0,1])!
    let bounds = shape.boundingBox
    ctx.drawLinearGradient(glaze,start:CGPoint(x:bounds.minX,y:bounds.maxY),end:CGPoint(x:bounds.midX,y:bounds.minY),options:[.drawsAfterEndLocation])
}

func drawStarLayer(in ctx: CGContext, size: CGFloat, compact: Bool) {
    let cs = CGColorSpaceCreateDeviceRGB()
    let geometry: (CGFloat, CGFloat, CGFloat)
    switch design {
    case .pointer: geometry = (0.429, 0.571, compact ? 0.304 : 0.27)
    case .orbit: geometry = (0.476, 0.476, compact ? 0.36 : 0.318)
    case .menu: geometry = (0.608, 0.39, compact ? 0.261 : 0.232)
    }
    let center = CGPoint(x: size * geometry.0, y: size * geometry.1)
    let outer = size * geometry.2
    let starPath = fourPointStarPath(center: center, outer: outer, pinch: compact ? 0.36 : 0.31)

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

}

// 1. 导出主图标 1024x1024 (Resources/AppIcon.png)
let mainIcon = makeCanvas(size: 1024) { ctx, s in
    drawBackdrop(in: ctx, size: s, compact: false)
    drawAccent(in: ctx, size: s, compact: false)
    drawStarLayer(in: ctx, size: s, compact: false)
}
try savePNG(mainIcon, to: resourcesDir.appendingPathComponent("AppIcon.png"))

// 2. 导出 16/32px 专属简化版源图 128x128 (Resources/AppIcon_small.png)
let smallIcon = makeCanvas(size: 128) { ctx, s in
    drawBackdrop(in: ctx, size: s, compact: true)
    drawAccent(in: ctx, size: s, compact: true)
    drawStarLayer(in: ctx, size: s, compact: true)
}
try savePNG(smallIcon, to: resourcesDir.appendingPathComponent("AppIcon_small.png"))

// 3. 导出 Icon Composer 分图层资产 (Resources/AppIcon.icon)
// 底板由 Icon Composer 原生 fill 定义；辅助图形和闪点星拆分为独立 1024x1024 透明图层
let menuLayer = makeCanvas(size: 1024) { ctx, s in
    drawAccent(in: ctx, size: s, compact: false)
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
          "glass": false,
          "image-name": "context_menu.png",
          "name": "Accent"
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
