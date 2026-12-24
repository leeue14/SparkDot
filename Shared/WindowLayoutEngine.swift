import Foundation
import CoreGraphics

enum WindowAction: String, CaseIterable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case leftTwoThirds
    case rightOneThird
    case maximize
    case center
    case nextScreen
    case arrangeTwoLeftRight
    case arrangeTwoTopBottom
    case arrangeAutoTile
    case undoLastArrange

    var title: String {
        switch self {
        case .leftHalf:            return L("左半屏", "Left Half")
        case .rightHalf:           return L("右半屏", "Right Half")
        case .topHalf:             return L("上半屏", "Top Half")
        case .bottomHalf:          return L("下半屏", "Bottom Half")
        case .topLeft:             return L("左上四分屏", "Top Left Quarter")
        case .topRight:            return L("右上四分屏", "Top Right Quarter")
        case .bottomLeft:          return L("左下四分屏", "Bottom Left Quarter")
        case .bottomRight:         return L("右下四分屏", "Bottom Right Quarter")
        case .leftTwoThirds:       return L("左侧 2/3（主力）", "Left Two-Thirds")
        case .rightOneThird:       return L("右侧 1/3（辅助）", "Right One-Third")
        case .maximize:            return L("铺满屏幕", "Fill Screen")
        case .center:              return L("舒适居中", "Center Window")
        case .nextScreen:          return L("移至下一显示器", "Move to Next Display")
        case .arrangeTwoLeftRight: return L("双应用左右分屏", "Split Two Left / Right")
        case .arrangeTwoTopBottom: return L("双应用上下分屏", "Split Two Top / Bottom")
        case .arrangeAutoTile:     return L("智能整理窗口", "Smart Arrange Windows")
        case .undoLastArrange:     return L("撤销上次整理", "Undo Last Arrange")
        }
    }

    var shortcutHint: String {
        switch self {
        case .leftHalf:            return "⌃⌥←"
        case .rightHalf:           return "⌃⌥→"
        case .topHalf:             return "⌃⌥↑"
        case .bottomHalf:          return "⌃⌥↓"
        case .topLeft:             return "⌃⌥1"
        case .topRight:            return "⌃⌥2"
        case .bottomLeft:          return "⌃⌥3"
        case .bottomRight:         return "⌃⌥4"
        case .leftTwoThirds:       return "⌃⌥["
        case .rightOneThird:       return "⌃⌥]"
        case .maximize:            return "⌃⌥↩︎"
        case .center:              return "⌃⌥C"
        case .nextScreen:          return "⌃⌥N"
        case .arrangeTwoLeftRight: return "⌃⌥H"
        case .arrangeTwoTopBottom: return "⌃⌥V"
        case .arrangeAutoTile:     return "⌃⌥A"
        case .undoLastArrange:     return "⌃⌥Z"
        }
    }

    /// 供 NSMenuItem.keyEquivalent 使用的原生键位字符（配合 [.control, .option] 由系统靠右对齐绘制）
    var menuKeyEquivalent: String {
        switch self {
        case .leftHalf:            return "\u{F702}"
        case .rightHalf:           return "\u{F703}"
        case .topHalf:             return "\u{F700}"
        case .bottomHalf:          return "\u{F701}"
        case .topLeft:             return "1"
        case .topRight:            return "2"
        case .bottomLeft:          return "3"
        case .bottomRight:         return "4"
        case .leftTwoThirds:       return "["
        case .rightOneThird:       return "]"
        case .maximize:            return "\r"
        case .center:              return "c"
        case .nextScreen:          return "n"
        case .arrangeTwoLeftRight: return "h"
        case .arrangeTwoTopBottom: return "v"
        case .arrangeAutoTile:     return "a"
        case .undoLastArrange:     return "z"
        }
    }
}

/// 纯函数窗口布局引擎与 Cocoa -> Accessibility 坐标系转换
enum WindowLayoutEngine {
    static let defaultGap: CGFloat = 8.0

    // 先按列分组，再按目标槽位顺序输出。不要用带阈值的比较器，窗口靠近时它不满足传递性。
    static func tileOrder(_ frames: [CGRect]) -> [Int] {
        let columns = frames.indices.sorted {
            if frames[$0].midX != frames[$1].midX { return frames[$0].midX < frames[$1].midX }
            return frames[$0].midY < frames[$1].midY
        }
        guard columns.count == 3 || columns.count == 4 else { return columns }
        let right = columns.suffix(2).sorted { frames[$0].midY < frames[$1].midY }
        if columns.count == 3 { return [columns[0]] + right }
        let left = columns.prefix(2).sorted { frames[$0].midY < frames[$1].midY }
        return [left[0], right[0], left[1], right[1]]
    }

    /// 每列先取最宽的实际窗口，两列分好宽度后再各自分配上下空间。
    static func adjustedTiles(actual: [CGRect], in bounds: CGRect, gap: CGFloat) -> [CGRect] {
        guard actual.count == 3 || actual.count == 4 else { return actual }
        let four = actual.count == 4
        let columns = negotiateLeftRightFrames(
            leftActualWidth: four ? max(actual[0].width, actual[2].width) : actual[0].width,
            rightActualWidth: max(actual[1].width, actual[actual.count - 1].width),
            in: bounds, gap: gap)
        let right = negotiateTopBottomFrames(topActualHeight: actual[1].height,
            bottomActualHeight: actual[actual.count - 1].height, in: columns.right, gap: gap)
        if !four { return [columns.left, right.top, right.bottom] }
        let left = negotiateTopBottomFrames(topActualHeight: actual[0].height,
            bottomActualHeight: actual[2].height, in: columns.left, gap: gap)
        return [left.top, right.top, left.bottom, right.bottom]
    }

    static func matches(_ actual: CGRect?, _ target: CGRect) -> Bool {
        guard let actual, !actual.isEmpty else { return false }
        return abs(actual.minX - target.minX) <= 1 && abs(actual.minY - target.minY) <= 1 &&
            abs(actual.width - target.width) <= 1 && abs(actual.height - target.height) <= 1
    }

    static func hasOverlap(_ frames: [CGRect]) -> Bool {
        for (i, frame) in frames.enumerated() {
            for other in frames.dropFirst(i + 1) {
                let overlap = frame.intersection(other)
                if overlap.width > 1 && overlap.height > 1 { return true }
            }
        }
        return false
    }

    /// 将 NSScreen.visibleFrame（Cocoa 左下角原点）换算为 Accessibility API 全局坐标系（主屏左上角原点，Y 向下）
    static func cocoaVisibleFrameToAXRect(_ visibleFrame: CGRect, primaryScreenMaxY: CGFloat) -> CGRect {
        return CGRect(
            x: visibleFrame.origin.x,
            y: primaryScreenMaxY - visibleFrame.maxY,
            width: visibleFrame.width,
            height: visibleFrame.height
        )
    }

    /// 计算单个窗口的目标 AX Frame（bounds 为 AX 坐标系可用区，gap 为窗口间距）
    static func frame(for action: WindowAction, in bounds: CGRect, gap: CGFloat = defaultGap) -> CGRect {
        let inset = bounds.insetBy(dx: gap, dy: gap)
        let x = inset.origin.x
        let y = inset.origin.y
        let w = max(100, inset.width)
        let h = max(100, inset.height)
        let halfW = floor((w - gap) / 2.0)
        let halfH = floor((h - gap) / 2.0)

        switch action {
        case .leftHalf:
            return CGRect(x: x, y: y, width: halfW, height: h)
        case .rightHalf:
            let rw = w - halfW - gap
            return CGRect(x: x + halfW + gap, y: y, width: rw, height: h)
        case .topHalf:
            return CGRect(x: x, y: y, width: w, height: halfH)
        case .bottomHalf:
            let bh = h - halfH - gap
            return CGRect(x: x, y: y + halfH + gap, width: w, height: bh)
        case .topLeft:
            return CGRect(x: x, y: y, width: halfW, height: halfH)
        case .topRight:
            let rw = w - halfW - gap
            return CGRect(x: x + halfW + gap, y: y, width: rw, height: halfH)
        case .bottomLeft:
            let bh = h - halfH - gap
            return CGRect(x: x, y: y + halfH + gap, width: halfW, height: bh)
        case .bottomRight:
            let rw = w - halfW - gap
            let bh = h - halfH - gap
            return CGRect(x: x + halfW + gap, y: y + halfH + gap, width: rw, height: bh)
        case .leftTwoThirds:
            let lw = floor((w - gap) * 0.65)
            return CGRect(x: x, y: y, width: lw, height: h)
        case .rightOneThird:
            let lw = floor((w - gap) * 0.65)
            return CGRect(x: x + lw + gap, y: y, width: w - lw - gap, height: h)
        case .maximize:
            return inset
        case .center:
            let cw = floor(w * 0.78)
            let ch = floor(h * 0.80)
            return CGRect(
                x: x + floor((w - cw) / 2.0),
                y: y + floor((h - ch) / 2.0),
                width: cw,
                height: ch
            )
        case .nextScreen, .arrangeTwoLeftRight, .arrangeTwoTopBottom, .arrangeAutoTile, .undoLastArrange:
            return inset
        }
    }

    /// 当窗口因自身最小宽高限制被系统撑大后，将 origin 夹紧在屏幕安全区域内，防止右侧或底部冲出屏幕
    static func clampedOrigin(
        desiredOrigin: CGPoint,
        actualSize: CGSize,
        in bounds: CGRect,
        gap: CGFloat = defaultGap
    ) -> CGPoint {
        let safe = bounds.insetBy(dx: gap, dy: gap)
        let maxX = max(safe.minX, safe.maxX - actualSize.width)
        let maxY = max(safe.minY, safe.maxY - actualSize.height)
        let x = min(max(desiredOrigin.x, safe.minX), maxX)
        let y = min(max(desiredOrigin.y, safe.minY), maxY)
        return CGPoint(x: x, y: y)
    }

    /// 双窗左右排布自适应协商：若其中一侧窗口因最小宽度被系统撑大，自动为另一侧重新分配剩余空间，避免越界与重叠
    static func negotiateLeftRightFrames(
        leftActualWidth: CGFloat,
        rightActualWidth: CGFloat,
        in bounds: CGRect,
        gap: CGFloat = defaultGap
    ) -> (left: CGRect, right: CGRect) {
        let safe = bounds.insetBy(dx: gap, dy: gap)
        let availW = safe.width - gap
        let halfW = floor(availW / 2.0)

        let leftOver = leftActualWidth > halfW + 1
        let rightOver = rightActualWidth > (availW - halfW) + 1

        if rightOver && !leftOver {
            // 右窗较宽（例如访达多栏视图）：右窗贴右边界，左窗自适应占剩余宽度
            let rw = min(rightActualWidth, safe.width)
            let rx = safe.maxX - rw
            let lw = max(220, rx - gap - safe.minX)
            return (
                CGRect(x: safe.minX, y: safe.minY, width: lw, height: safe.height),
                CGRect(x: rx, y: safe.minY, width: rw, height: safe.height)
            )
        } else if leftOver && !rightOver {
            // 左窗较宽：左窗贴左边界，右窗占剩余宽度
            let lw = min(leftActualWidth, safe.width)
            let rx = min(safe.minX + lw + gap, safe.maxX - 220)
            let rw = max(220, safe.maxX - rx)
            return (
                CGRect(x: safe.minX, y: safe.minY, width: lw, height: safe.height),
                CGRect(x: rx, y: safe.minY, width: rw, height: safe.height)
            )
        } else {
            return (
                frame(for: .leftHalf, in: bounds, gap: gap),
                frame(for: .rightHalf, in: bounds, gap: gap)
            )
        }
    }

    /// 双窗上下排布自适应协商：若上方或下方窗口因最小高度被系统撑高，自动为另一侧重新分配剩余高度，防止上下重叠与越界
    static func negotiateTopBottomFrames(
        topActualHeight: CGFloat,
        bottomActualHeight: CGFloat,
        in columnBounds: CGRect,
        gap: CGFloat = defaultGap
    ) -> (top: CGRect, bottom: CGRect) {
        let availH = columnBounds.height - gap
        let halfH = floor(availH / 2.0)

        let topOver = topActualHeight > halfH + 1
        let bottomOver = bottomActualHeight > (availH - halfH) + 1

        if bottomOver && !topOver {
            let bh = min(bottomActualHeight, columnBounds.height)
            let by = columnBounds.maxY - bh
            let th = max(180, by - gap - columnBounds.minY)
            return (
                CGRect(x: columnBounds.minX, y: columnBounds.minY, width: columnBounds.width, height: th),
                CGRect(x: columnBounds.minX, y: by, width: columnBounds.width, height: bh)
            )
        } else if topOver && !bottomOver {
            let th = min(topActualHeight, columnBounds.height)
            let by = min(columnBounds.minY + th + gap, columnBounds.maxY - 180)
            let bh = max(180, columnBounds.maxY - by)
            return (
                CGRect(x: columnBounds.minX, y: columnBounds.minY, width: columnBounds.width, height: th),
                CGRect(x: columnBounds.minX, y: by, width: columnBounds.width, height: bh)
            )
        } else {
            return (
                CGRect(x: columnBounds.minX, y: columnBounds.minY, width: columnBounds.width, height: halfH),
                CGRect(x: columnBounds.minX, y: columnBounds.minY + halfH + gap, width: columnBounds.width, height: availH - halfH)
            )
        }
    }

    /// 当 3 窗布局（左全高 + 右上下）在垂直方向无法同时容纳右侧两窗时，选出最难压矮的窗口索引放到左侧全高主位
    static func preferredFullHeightIndexForThreeWindows(actualHeights: [CGFloat]) -> Int {
        guard actualHeights.count == 3 else { return 0 }
        var maxIdx = 0
        var maxH = actualHeights[0]
        for i in 1..<3 where actualHeights[i] > maxH {
            maxH = actualHeights[i]
            maxIdx = i
        }
        return maxIdx
    }

    /// 计算多应用一键排布的各窗口目标 AX Frame 列表
    static func multiWindowFrames(for action: WindowAction, count: Int, in bounds: CGRect, gap: CGFloat = defaultGap) -> [CGRect] {
        guard count > 0 else { return [] }
        switch action {
        case .arrangeTwoLeftRight:
            if count == 1 { return [frame(for: .leftHalf, in: bounds, gap: gap)] }
            return [
                frame(for: .leftHalf, in: bounds, gap: gap),
                frame(for: .rightHalf, in: bounds, gap: gap)
            ]

        case .arrangeTwoTopBottom:
            if count == 1 { return [frame(for: .topHalf, in: bounds, gap: gap)] }
            return [
                frame(for: .topHalf, in: bounds, gap: gap),
                frame(for: .bottomHalf, in: bounds, gap: gap)
            ]

        case .arrangeAutoTile:
            switch count {
            case 1:
                return [frame(for: .center, in: bounds, gap: gap)]
            case 2:
                return [
                    frame(for: .leftHalf, in: bounds, gap: gap),
                    frame(for: .rightHalf, in: bounds, gap: gap)
                ]
            case 3:
                return [
                    frame(for: .leftHalf, in: bounds, gap: gap),
                    frame(for: .topRight, in: bounds, gap: gap),
                    frame(for: .bottomRight, in: bounds, gap: gap)
                ]
            default:
                return [
                    frame(for: .topLeft, in: bounds, gap: gap),
                    frame(for: .topRight, in: bounds, gap: gap),
                    frame(for: .bottomLeft, in: bounds, gap: gap),
                    frame(for: .bottomRight, in: bounds, gap: gap)
                ]
            }

        default:
            return [frame(for: action, in: bounds, gap: gap)]
        }
    }
}

/// 仅当原窗口没有完整落在目标屏幕内时，才调整它的位置和尺寸。
enum PreferencesPlacement {
    static func frame(_ original: CGRect, in visible: CGRect) -> CGRect {
        guard !visible.isEmpty, !visible.contains(original) else { return original }
        let width = min(original.width, visible.width)
        let height = min(original.height, visible.height)
        return CGRect(x: floor(visible.midX - width / 2), y: floor(visible.midY - height / 2),
                      width: width, height: height)
    }
}
