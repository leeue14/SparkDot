import Cocoa

/// 进入截图模式时显示的清晰视觉引导层（屏幕边缘电光蓝描边 + 顶部毛玻璃操作提示胶囊）。
/// 使用 `window.sharingType = .none` 与 `ignoresMouseEvents = true`，人眼清晰可见、不拦截拖拽，且绝对不会被截进最终图片里。
final class CaptureGuideOverlay {
    static let shared = CaptureGuideOverlay()

    private var overlayWindows: [NSWindow] = []

    private init() {}

    func show(modeText: String = "智能截图") {
        DispatchQueue.main.async { [weak self] in
            self?.presentOnMain(modeText: modeText)
        }
    }

    func hide() {
        DispatchQueue.main.async { [weak self] in
            self?.dismissOnMain()
        }
    }

    private func presentOnMain(modeText: String) {
        dismissOnMain()

        let mouse = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main

        for screen in NSScreen.screens {
            // 1. 屏幕边缘柔和电光蓝边框（极清晰但不遮挡内容）
            let borderWin = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            borderWin.isOpaque = false
            borderWin.backgroundColor = .clear
            borderWin.hasShadow = false
            borderWin.ignoresMouseEvents = true
            borderWin.level = .screenSaver
            borderWin.sharingType = .none
            borderWin.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

            let borderView = ScreenFrameBorderView(frame: NSRect(origin: .zero, size: screen.frame.size))
            borderWin.contentView = borderView
            borderWin.alphaValue = 0
            borderWin.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                borderWin.animator().alphaValue = 1
            }
            overlayWindows.append(borderWin)

            // 2. 在当前活跃屏幕顶部居中展示毛玻璃操作胶囊
            if screen == activeScreen {
                let bannerWin = makeBannerWindow(on: screen, modeText: modeText)
                bannerWin.alphaValue = 0
                bannerWin.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.12
                    bannerWin.animator().alphaValue = 1
                }
                overlayWindows.append(bannerWin)
            }
        }
    }

    private func makeBannerWindow(on screen: NSScreen, modeText: String) -> NSWindow {
        let iconView = NSImageView()
        if let img = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            iconView.image = img.withSymbolConfiguration(cfg)
            iconView.contentTintColor = NSColor.controlAccentColor
        }
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        let label = NSTextField(labelWithString: L("\(modeText) · 拖动框选区域 · 空格切窗口 · Esc 取消", "\(modeText) · Drag to select · Space for window · Esc to cancel"))
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .labelColor

        let stack = NSStackView(views: [iconView, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.edgeInsets = NSEdgeInsets(top: 9, left: 16, bottom: 9, right: 18)

        stack.layoutSubtreeIfNeeded()
        let size = stack.fittingSize
        let width = ceil(max(size.width, 320))
        let height = ceil(max(size.height, 38))
        let cornerRadius = height / 2

        let effect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.maskImage = NSVisualEffectView.roundedMaskImage(
            size: NSSize(width: width, height: height),
            cornerRadius: cornerRadius
        )
        effect.wantsLayer = true
        effect.layer?.cornerRadius = cornerRadius
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 1.2
        effect.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor

        effect.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: effect.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: effect.centerYAnchor)
        ])

        let vf = screen.visibleFrame
        let rect = NSRect(
            x: vf.midX - width / 2,
            y: vf.maxY - height - 14,
            width: width,
            height: height
        )

        let win = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.ignoresMouseEvents = true
        win.level = .screenSaver
        win.sharingType = .none
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        win.contentView = effect
        return win
    }

    private func dismissOnMain() {
        for win in overlayWindows {
            win.orderOut(nil)
        }
        overlayWindows.removeAll()
    }
}

private final class ScreenFrameBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()

        // 外层柔和蓝光 + 内层锐利亮蓝细边，确保深浅壁纸下都一眼可见
        let outerRect = bounds.insetBy(dx: 2, dy: 2)
        let outerPath = NSBezierPath(rect: outerRect)
        outerPath.lineWidth = 4
        NSColor.controlAccentColor.withAlphaComponent(0.72).setStroke()
        outerPath.stroke()

        let innerRect = bounds.insetBy(dx: 5, dy: 5)
        let innerPath = NSBezierPath(rect: innerRect)
        innerPath.lineWidth = 1.2
        NSColor.controlAccentColor.withAlphaComponent(0.90).setStroke()
        innerPath.stroke()
    }
}
