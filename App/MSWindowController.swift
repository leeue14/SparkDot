import Cocoa

/// 支持非激活态第一下点击穿透的系统材质容器
final class MSWindowEffectView: NSVisualEffectView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// 自动响应深浅色与增强对比度外观切换的圆角卡片容器（避免静态 .cgColor 在切换外观时发黑）
final class MSDynamicSurfaceView: NSView {
    var fillColor: NSColor
    var fillAlpha: CGFloat
    var borderColor: NSColor
    var borderWidth: CGFloat
    var cornerRadius: CGFloat

    init(
        frame: NSRect = .zero,
        fillColor: NSColor = .controlBackgroundColor,
        fillAlpha: CGFloat = 0.85,
        borderColor: NSColor = .separatorColor,
        borderWidth: CGFloat = 0.75,
        cornerRadius: CGFloat = 14
    ) {
        self.fillColor = fillColor
        self.fillAlpha = fillAlpha
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.cornerRadius = cornerRadius
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.cornerCurve = .continuous
            layer?.cornerRadius = cornerRadius
            layer?.masksToBounds = true
            layer?.backgroundColor = fillColor.withAlphaComponent(fillAlpha).cgColor
            layer?.borderWidth = borderWidth
            layer?.borderColor = borderWidth > 0 ? borderColor.cgColor : nil
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 统一标准系统窗口：标准红黄绿标题栏、Esc/⌘W 关闭、普通窗口层级不抢占前台
class MSBaseWindow: NSWindow {
    var closesOnEscape: Bool = true

    override func cancelOperation(_ sender: Any?) {
        if closesOnEscape {
            performClose(sender)
        } else {
            super.cancelOperation(sender)
        }
    }

    override func keyDown(with event: NSEvent) {
        if closesOnEscape, event.keyCode == 53 { // Esc
            performClose(nil)
            return
        }
        super.keyDown(with: event)
    }
}

/// 所有小窗口的共用基类：
/// - 统一系统标准标题栏（标题居中、红黄绿按系统规范、不可缩放时绿灯自动变灰）
/// - 统一系统 `.windowBackground` 材质（深浅色、增强对比度、减弱透明度自动适配）
/// - 统一 Esc / ⌘W 关闭、第一下点击即响应、普通窗口层级（不置顶）
/// - 首次打开位于鼠标所在屏幕中间偏上，并记住用户上次位置（自动防外接屏越界）
class MSWindowController: NSWindowController, NSWindowDelegate {
    let rootEffectView = MSWindowEffectView()
    private let autosaveKey: String?

    init(
        title: String,
        contentSize: NSSize,
        minSize: NSSize? = nil,
        resizable: Bool = true,
        autosaveKey: String? = nil,
        closesOnEscape: Bool = true
    ) {
        self.autosaveKey = autosaveKey

        var styleMask: NSWindow.StyleMask = [.titled, .closable]
        if resizable {
            styleMask.insert([.miniaturizable, .resizable])
        }

        let win = MSBaseWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        win.closesOnEscape = closesOnEscape
        win.title = title
        win.titleVisibility = .visible
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        win.toolbarStyle = .unifiedCompact
        win.level = .normal
        win.isReleasedWhenClosed = false
        win.hidesOnDeactivate = false
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        if let minSize = minSize {
            win.minSize = minSize
        }

        rootEffectView.material = .windowBackground
        rootEffectView.blendingMode = .behindWindow
        rootEffectView.state = .active
        win.contentView = rootEffectView

        super.init(window: win)
        win.delegate = self

        positionWindow(win, autosaveKey: autosaveKey)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 激活并带到最前面成为当前键窗口（支持相对前一个普通窗口的左上角往右下错开，避免完全遮挡）
    func presentAndFocus(offsetFromKeyWindow: NSPoint? = nil) {
        if let win = window, let offset = offsetFromKeyWindow {
            let refWin = [NSApp.keyWindow, NSApp.mainWindow]
                .compactMap { $0 }
                .first(where: { $0 !== win && $0.isVisible && $0.level == .normal })
                ?? NSApp.windows.first(where: { $0 !== win && $0.isVisible && $0.level == .normal && $0.frame.width >= 260 })
            if let keyWin = refWin {
                // 按左上角基准错开（macOS 坐标系 y 向上增大，top = maxY）
                let targetTop = keyWin.frame.maxY + offset.y
                var nextOrigin = NSPoint(
                    x: keyWin.frame.minX + offset.x,
                    y: targetTop - win.frame.height
                )
                if let vf = (keyWin.screen ?? NSScreen.main)?.visibleFrame {
                    nextOrigin.x = min(max(nextOrigin.x, vf.minX + 12), vf.maxX - win.frame.width - 12)
                    nextOrigin.y = min(max(nextOrigin.y, vf.minY + 12), vf.maxY - win.frame.height - 12)
                }
                win.setFrameOrigin(nextOrigin)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
    }

    /// 定位到鼠标所在屏幕的中间偏上（若已保存且位于当前可见屏幕内则恢复上次位置）
    private func positionWindow(_ win: NSWindow, autosaveKey: String?) {
        let mouse = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main

        if let key = autosaveKey, !key.isEmpty {
            let restored = win.setFrameUsingName(key)
            win.setFrameAutosaveName(key)
            if restored, isRectVisibleOnAnyScreen(win.frame) {
                return
            }
        }

        guard let vf = activeScreen?.visibleFrame else {
            win.center()
            return
        }
        let x = round(vf.midX - win.frame.width / 2)
        let y = round(vf.midY - win.frame.height / 2 + 36)
        win.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func isRectVisibleOnAnyScreen(_ rect: NSRect) -> Bool {
        NSScreen.screens.contains { screen in
            let inter = screen.visibleFrame.intersection(rect)
            return !inter.isNull && inter.width >= 120 && inter.height >= 80
        }
    }

    /// 按内容高度平滑调整窗口高度（保持顶部锚点不动），不留大块空白
    func adjustContentHeight(to desiredHeight: CGFloat, minHeight: CGFloat, maxHeight: CGFloat, animate: Bool = false) {
        guard let win = window else { return }
        let clamped = round(min(max(desiredHeight, minHeight), maxHeight))
        let currentContentH = win.contentRect(forFrameRect: win.frame).height
        guard abs(clamped - currentContentH) > 4 else { return }

        let targetFrameSize = win.frameRect(forContentRect: NSRect(x: 0, y: 0, width: win.contentRect(forFrameRect: win.frame).width, height: clamped)).size
        let deltaH = targetFrameSize.height - win.frame.height
        var nextFrame = win.frame
        nextFrame.origin.y -= deltaH
        nextFrame.size.height = targetFrameSize.height

        if let vf = (win.screen ?? NSScreen.main)?.visibleFrame {
            if nextFrame.minY < vf.minY + 12 {
                nextFrame.origin.y = vf.minY + 12
            }
            if nextFrame.maxY > vf.maxY - 12 {
                nextFrame.size.height = min(nextFrame.size.height, vf.height - 24)
                nextFrame.origin.y = vf.maxY - 12 - nextFrame.size.height
            }
        }
        win.setFrame(nextFrame, display: true, animate: animate)
    }

    func onWindowWillClose() {}

    func windowWillClose(_ notification: Notification) {
        onWindowWillClose()
    }
}
