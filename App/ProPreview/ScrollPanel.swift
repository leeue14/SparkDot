import Cocoa
import SwiftUI

enum ScrollLayout {
    static let size = CGSize(width: 210, height: 312)
    static func panel(for rect: CGRect, in area: CGRect) -> CGRect {
        let w = size.width, h = size.height, space: CGFloat = 10
        let right = rect.maxX + space, left = rect.minX - w - space
        let minX = area.minX + 4, maxX = area.maxX - w - 4
        let minY = area.minY + 4, maxY = area.maxY - h - 4
        var x = right, y = rect.maxY
        if right > maxX {
            x = left
            if left < minX {
                // For very wide selections use the space above or below.
                // On a full display the preview can be dragged by its surface.
                x = rect.midX > area.midX ? minX : maxX
                if rect.minY - h - space >= minY { y = rect.minY - space }
                else if rect.maxY + space + h <= area.maxY { y = rect.maxY + space + h }
            }
        }
        return CGRect(x: min(maxX, max(minX, x)), y: min(maxY, max(minY, y - h)), width: w, height: h)
    }

    static func resize(_ rect: CGRect, edge: CGRectEdge, delta: CGPoint, screen: CGRect, scale: CGFloat) -> CGRect {
        var r = rect
        let minW = ceil(100 / scale), minH = ceil(160 / scale)
        switch edge {
        case .minXEdge:
            r.origin.x = max(screen.minX, min(rect.maxX - minW, rect.minX + delta.x))
            r.size.width = rect.maxX - r.minX
        case .maxXEdge:
            r.size.width = min(screen.maxX - r.minX, max(minW, rect.width + delta.x))
        case .minYEdge:
            r.origin.y = max(screen.minY, min(rect.maxY - minH, rect.minY + delta.y))
            r.size.height = rect.maxY - r.minY
        case .maxYEdge:
            r.size.height = min(screen.maxY - r.minY, max(minH, rect.height + delta.y))
        }
        return r.width * r.height * scale * scale <= 20_000_000 ? r : rect
    }

    static func source(_ rect: CGRect, screen: CGRect) -> CGRect {
        CGRect(x: rect.minX - screen.minX, y: screen.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}

final class ScrollPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var shortcut: ((NSEvent) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, shortcut?(event) == true { return }
        super.sendEvent(event)
    }
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = .floating
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        animationBehavior = .none
    }
}

// Four narrow hit areas leave the interior completely open to native scrolling.
// Once scrolling starts even the edges become click-through.
final class ScrollEdge: NSView {
    private let side: CGRectEdge
    private var origin = CGPoint.zero
    private let resize: (CGRectEdge, CGPoint, Bool) -> Void
    private var vertical: Bool { side == .minXEdge || side == .maxXEdge }
    init(side: CGRectEdge, resize: @escaping (CGRectEdge, CGPoint, Bool) -> Void) {
        self.side = side
        self.resize = resize
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemBlue.setFill()
        bounds.insetBy(dx: vertical ? 4.5 : 0, dy: vertical ? 0 : 4.5).fill()
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: vertical ? .resizeLeftRight : .resizeUpDown)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { origin = NSEvent.mouseLocation }
    override func mouseDragged(with event: NSEvent) { drag(false) }
    override func mouseUp(with event: NSEvent) { drag(true) }
    private func drag(_ finished: Bool) {
        let p = NSEvent.mouseLocation
        resize(side, CGPoint(x: p.x - origin.x, y: p.y - origin.y), finished)
    }
    func place(_ r: CGRect) {
        let frame: CGRect
        if vertical {
            frame = CGRect(x: (side == .minXEdge ? r.minX : r.maxX) - 5, y: r.minY, width: 10, height: r.height)
        } else {
            frame = CGRect(x: r.minX, y: (side == .minYEdge ? r.minY : r.maxY) - 5, width: r.width, height: 10)
        }
        window?.setFrame(frame, display: true)
    }
}

struct ScrollBadge: View {
    @ObservedObject var session: ScrollSession

    /// 计算当前视口在局部预览切片 `previewRange` 内的相对位置，确保超长图的高亮框准确落位
    private var localViewport: Range<CGFloat>? {
        let span = session.viewport
        let pr = session.previewRange
        let prLen = pr.upperBound - pr.lowerBound
        guard prLen > 0.0001 else { return nil }
        let lo = max(0, min(1, (span.lowerBound - pr.lowerBound) / prLen))
        let hi = max(lo, min(1, (span.upperBound - pr.lowerBound) / prLen))
        return lo..<hi
    }

    private var accentTint: Color {
        if session.occluded { return .yellow }
        if session.gap { return .orange }
        return .blue
    }

    private var screenBadgeText: String? {
        guard session.capturedHeight > session.viewportHeight else { return nil }
        let ratio = Double(session.capturedHeight) / Double(max(1, session.viewportHeight))
        return String(format: "%.1f× · %dpx", ratio, session.capturedHeight)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                Button { session.finish(review: true) } label: {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.14))
                        if let image = session.preview {
                            Image(decorative: image, scale: 2)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .overlay {
                                    if session.viewport != 0..<1, let local = localViewport {
                                        GeometryReader { geo in
                                            Rectangle().fill(accentTint.opacity(0.08))
                                                .overlay(Rectangle().strokeBorder(accentTint, lineWidth: 1.5))
                                                .frame(height: max(8, geo.size.height * (local.upperBound - local.lowerBound)))
                                                .offset(y: geo.size.height * local.lowerBound)
                                        }.allowsHitTesting(false)
                                    }
                                }
                        }
                        if let badge = screenBadgeText {
                            Text(badge)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.58), in: Capsule())
                                .padding(5)
                                .allowsHitTesting(false)
                        }
                        if session.occluded {
                            VStack {
                                Spacer()
                                HStack(spacing: 3) {
                                    Image(systemName: "pause.circle.fill").font(.system(size: 10))
                                    Text(L("暂被遮挡", "Paused")).font(.system(size: 10, weight: .medium))
                                }
                                .foregroundStyle(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.yellow.opacity(0.92), in: Capsule())
                                .padding(5)
                            }
                            .frame(maxWidth: .infinity)
                            .allowsHitTesting(false)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("点击放大查看、裁剪、打码或保存", "Click to view, crop, redact or save"))
                .accessibilityLabel(L("查看长截图", "Review screenshot"))

                // 右侧全图进度轨道：长图变长后一眼看清当前视口在整张长图中的位置
                if session.viewport != 0..<1 {
                    GeometryReader { geo in
                        let span = session.viewport
                        let thumbHeight = max(12, geo.size.height * (span.upperBound - span.lowerBound))
                        let maxOffset = max(0, geo.size.height - thumbHeight)
                        let thumbY = min(maxOffset, geo.size.height * span.lowerBound)
                        ZStack(alignment: .top) {
                            Capsule().fill(.primary.opacity(0.12))
                            Capsule().fill(accentTint.opacity(0.85))
                                .frame(height: thumbHeight)
                                .offset(y: thumbY)
                        }
                    }
                    .frame(width: 5)
                    .padding(.vertical, 2)
                    .allowsHitTesting(false)
                }
            }

            if session.gap && session.canDrive && !session.automatic && !session.occluded {
                Button(L("补上这段", "Recover gap")) { session.repair() }
                    .controlSize(.small)
                    .help(L("自动回滚查找遗漏的部分，手动滚动即可停止", "Scroll back to find the gap. Scroll manually to stop."))
            } else {
                Text(session.message)
                    .font(.caption)
                    .foregroundStyle(session.occluded ? .orange : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .help(session.message)
            }

            HStack(spacing: 6) {
                Button { session.cancel() } label: {
                    Image(systemName: "xmark.circle").font(.system(size: 16))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("取消截图", "Cancel capture"))
                .help(L("取消截图 (Esc)", "Cancel capture (Esc)"))

                Button { session.toggleAuto() } label: {
                    Image(systemName: session.automatic
                          ? "stop.circle.fill"
                          : (session.direction == .up ? "arrow.up.circle" : "arrow.down.circle"))
                        .font(.system(size: 16))
                        .foregroundStyle(session.automatic ? Color.accentColor : Color.primary)
                }
                .buttonStyle(.plain)
                .disabled(!session.automatic && (!session.canDrive || session.gap || session.occluded))
                .accessibilityLabel(session.automatic ? L("停止自动滚动", "Stop auto scroll") : L("自动滚动", "Auto scroll"))
                .help(session.automatic
                      ? L("停止自动滚动", "Stop auto scroll")
                      : (session.canDrive
                         ? (session.direction == .up ? L("自动向上滚动", "Auto scroll up") : L("自动向下滚动", "Auto scroll down"))
                         : L("需开启辅助功能权限才能自动滚动", "Grant Accessibility to auto scroll")))

                Button { session.undo() } label: {
                    Image(systemName: "arrow.uturn.backward.circle").font(.system(size: 16))
                }
                .buttonStyle(.plain)
                .disabled(!session.canUndo)
                .accessibilityLabel(L("撤回上一段", "Undo last section"))
                .help(L("撤回上一段 (⌘Z)", "Undo last section (⌘Z)"))

                Button { session.finish(review: true) } label: {
                    Image(systemName: "crop").font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("裁剪、打码或保存", "Crop, redact or save"))
                .help(L("查看大图、裁剪、打码或保存", "View, crop, redact or save"))

                Spacer(minLength: 2)

                Button(session.gap ? L("复制已截", "Copy") : L("完成", "Done")) {
                    session.finish(review: false)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help(L("回车或 ⌘C 复制高清原图", "Return or ⌘C to copy full image"))
            }
        }
        .disabled(session.finishing)
        .padding(10)
        .frame(width: ScrollLayout.size.width, height: ScrollLayout.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.12)))
    }
}
