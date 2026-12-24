import Cocoa
import SwiftUI

enum ScrollLayout {
    static let size = CGSize(width: 184, height: 282)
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
        return CGRect(x: min(maxX,max(minX,x)), y: min(maxY,max(minY,y-h)), width:w, height:h)
    }

    static func resize(_ rect: CGRect, edge: CGRectEdge, delta: CGPoint, screen: CGRect, scale: CGFloat) -> CGRect {
        var r = rect
        let minW = ceil(100 / scale), minH = ceil(160 / scale)
        switch edge {
        case .minXEdge:
            r.origin.x = max(screen.minX,min(rect.maxX-minW,rect.minX+delta.x))
            r.size.width = rect.maxX-r.minX
        case .maxXEdge:
            r.size.width = min(screen.maxX-r.minX,max(minW,rect.width+delta.x))
        case .minYEdge:
            r.origin.y = max(screen.minY,min(rect.maxY-minH,rect.minY+delta.y))
            r.size.height = rect.maxY-r.minY
        case .maxYEdge:
            r.size.height = min(screen.maxY-r.minY,max(minH,rect.height+delta.y))
        }
        return r.width*r.height*scale*scale <= 20_000_000 ? r : rect
    }

    static func source(_ rect: CGRect, screen: CGRect) -> CGRect {
        CGRect(x: rect.minX-screen.minX, y: screen.maxY-rect.maxY, width:rect.width,height:rect.height)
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
        super.init(contentRect: frame, styleMask: [.nonactivatingPanel,.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = .floating
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        collectionBehavior = [.fullScreenAuxiliary,.moveToActiveSpace]
        animationBehavior = .none
    }
}

// Four narrow hit areas leave the interior completely open to native scrolling.
// Once scrolling starts even the edges become click-through.
final class ScrollEdge: NSView {
    private let side: CGRectEdge
    private var origin = CGPoint.zero
    private let resize: (CGRectEdge,CGPoint,Bool) -> Void
    private var vertical: Bool { side == .minXEdge || side == .maxXEdge }
    init(side: CGRectEdge, resize: @escaping (CGRectEdge,CGPoint,Bool) -> Void) {
        self.side = side
        self.resize = resize
        super.init(frame:.zero)
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemBlue.setFill()
        bounds.insetBy(dx: vertical ? 4.5 : 0, dy: vertical ? 0 : 4.5).fill()
    }
    override func resetCursorRects() {
        addCursorRect(bounds,cursor:vertical ? .resizeLeftRight : .resizeUpDown)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { origin = NSEvent.mouseLocation }
    override func mouseDragged(with event: NSEvent) { drag(false) }
    override func mouseUp(with event: NSEvent) { drag(true) }
    private func drag(_ finished: Bool) {
        let p = NSEvent.mouseLocation
        resize(side,CGPoint(x:p.x-origin.x,y:p.y-origin.y),finished)
    }
    func place(_ r: CGRect) {
        let frame: CGRect
        if vertical {
            frame = CGRect(x:(side == .minXEdge ? r.minX : r.maxX)-5,y:r.minY,width:10,height:r.height)
        } else {
            frame = CGRect(x:r.minX,y:(side == .minYEdge ? r.minY : r.maxY)-5,width:r.width,height:10)
        }
        window?.setFrame(frame, display:true)
    }
}

struct ScrollBadge: View {
    @ObservedObject var session: ScrollSession
    var body: some View {
        VStack(spacing: 8) {
            Button { session.finish(review:true) } label: {
                ZStack {
                    RoundedRectangle(cornerRadius:7).fill(.black.opacity(0.14))
                    if let image = session.preview {
                        Image(decorative:image,scale:2).resizable().scaledToFit()
                            .overlay {
                                if session.viewport != 0..<1 {
                                    GeometryReader { geo in
                                        let span = session.viewport
                                        let tint = session.gap ? Color.orange : Color.blue
                                        Rectangle().fill(tint.opacity(0.08))
                                            .overlay(Rectangle().strokeBorder(tint,lineWidth:1.5))
                                            .frame(height:geo.size.height*(span.upperBound-span.lowerBound))
                                            .offset(y:geo.size.height*span.lowerBound)
                                    }.allowsHitTesting(false)
                                }
                            }
                    }
                }.clipShape(RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(L("放大查看、裁剪或保存","View, crop or save"))
            .accessibilityLabel(L("查看长截图","Review screenshot"))
            if session.gap && session.canDrive && !session.automatic {
                Button(L("补上这段", "Recover gap")) { session.repair() }
                    .help(L("回滚查找遗漏的部分，手动滚动即可停止","Scroll back to find the gap. Scroll manually to stop."))
            } else {
                Text(session.message).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8).help(session.message)
            }
            HStack(spacing:6) {
                Button { session.cancel() } label: {
                    Image(systemName:"xmark.circle").font(.system(size:18))
                }.buttonStyle(.plain).accessibilityLabel(L("取消截图","Cancel capture"))
                    .help(L("取消截图 (Esc)","Cancel capture (Esc)"))
                Menu {
                    Button(session.automatic ? L("停止滚动","Stop scrolling") : session.direction == .up ? L("自动向上滚动","Auto scroll up") : L("自动向下滚动","Auto scroll down")) {
                        session.toggleAuto()
                    }.disabled(!session.automatic && (!session.canDrive || session.gap))
                    Button(L("撤回上一段","Undo last section")) { session.undo() }
                        .keyboardShortcut("z",modifiers:.command).disabled(!session.canUndo)
                    Button(L("裁剪或保存…","Crop or save…")) { session.finish(review:true) }

                } label: {
                    Image(systemName:"ellipsis.circle").font(.system(size:18))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(L("更多","More"))
                Spacer()
                Button(session.gap ? L("复制已截部分","Copy captured") : L("完成","Done")) {
                    session.finish(review:false)
                }.buttonStyle(.borderedProminent).help(L("回车或 ⌘C 复制","Return or ⌘C to copy"))
            }.controlSize(.regular)
        }.disabled(session.finishing).padding(10)
        .frame(width:ScrollLayout.size.width,height:ScrollLayout.size.height)
        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
        .overlay(RoundedRectangle(cornerRadius:14).stroke(.primary.opacity(0.12)))
    }
}
