import Cocoa

extension NSVisualEffectView {
    /// 生成圆角遮罩图，彻底消除 macOS 下 .behindWindow 毛玻璃四个角的直角溢出
    static func roundedMaskImage(size: NSSize, cornerRadius: CGFloat) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// 轻量非侵入式毛玻璃提示条，支持主/副标题、分色状态图标及可选交互按钮（如「撤销」）
final class ToastHUD: NSObject {
    static let shared = ToastHUD()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private var currentActionHandler: (() -> Void)?

    func dismissImmediately() {
        let cleanup = {
            self.dismissWorkItem?.cancel()
            self.dismissWorkItem = nil
            self.currentActionHandler = nil
            self.panel?.orderOut(nil)
            self.panel = nil
        }
        if Thread.isMainThread {
            cleanup()
        } else {
            DispatchQueue.main.async(execute: cleanup)
        }
    }

    private override init() { super.init() }

    func show(
        message: String,
        subtitle: String? = nil,
        symbol: String = "checkmark.circle.fill",
        tint: NSColor = .systemGreen,
        duration: TimeInterval = 0.95,
        actionTitle: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.presentOnMain(
                message: message,
                subtitle: subtitle,
                symbol: symbol,
                tint: tint,
                duration: duration,
                actionTitle: actionTitle,
                onAction: onAction
            )
        }
    }

    @objc private func handleActionTap() {
        let handler = currentActionHandler
        dismissImmediately()
        handler?()
    }

    private func presentOnMain(
        message: String,
        subtitle: String?,
        symbol: String,
        tint: NSColor,
        duration: TimeInterval,
        actionTitle: String?,
        onAction: (() -> Void)?
    ) {
        dismissWorkItem?.cancel()
        panel?.orderOut(nil)
        currentActionHandler = onAction

        let hasSubtitle = !(subtitle?.isEmpty ?? true)
        let hasAction = !(actionTitle?.isEmpty ?? true) && onAction != nil

        let titleLabel = NSTextField(labelWithString: message)
        titleLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2.5
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.addArrangedSubview(titleLabel)

        if let sub = subtitle, !sub.isEmpty {
            let subLabel = NSTextField(labelWithString: sub)
            subLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
            subLabel.textColor = .secondaryLabelColor
            subLabel.lineBreakMode = .byTruncatingMiddle
            subLabel.maximumNumberOfLines = 1
            subLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            textStack.addArrangedSubview(subLabel)
        }

        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: hasSubtitle ? 22 : 17, weight: .semibold)
            iconView.image = img.withSymbolConfiguration(cfg)
            iconView.contentTintColor = tint
        }
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        var stackViews: [NSView] = [iconView, textStack]
        if let btnTitle = actionTitle, hasAction {
            let actionBtn = NSButton(title: btnTitle, target: self, action: #selector(handleActionTap))
            actionBtn.bezelStyle = .rounded
            actionBtn.controlSize = .regular
            actionBtn.keyEquivalent = ""
            actionBtn.setContentHuggingPriority(.required, for: .horizontal)
            actionBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
            stackViews.append(actionBtn)
        }

        let rootStack = NSStackView(views: stackViews)
        rootStack.orientation = .horizontal
        rootStack.alignment = .centerY
        rootStack.spacing = 12
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.edgeInsets = NSEdgeInsets(
            top: hasSubtitle ? 11 : 10,
            left: 16,
            bottom: hasSubtitle ? 11 : 10,
            right: hasAction ? 14 : 18
        )

        rootStack.layoutSubtreeIfNeeded()
        let fitting = rootStack.fittingSize
        let maxW: CGFloat = hasAction ? 520 : 440
        let width = ceil(min(max(fitting.width, 168), maxW))
        let height = ceil(max(fitting.height, hasSubtitle ? 56 : 42))
        let cornerRadius: CGFloat = hasSubtitle ? 16 : (height / 2)

        let effectView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.maskImage = NSVisualEffectView.roundedMaskImage(
            size: NSSize(width: width, height: height),
            cornerRadius: cornerRadius
        )
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = cornerRadius
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 0.75
        effectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor

        effectView.addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.centerXAnchor.constraint(equalTo: effectView.centerXAnchor),
            rootStack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            rootStack.leadingAnchor.constraint(greaterThanOrEqualTo: effectView.leadingAnchor),
            rootStack.trailingAnchor.constraint(lessThanOrEqualTo: effectView.trailingAnchor),
            rootStack.widthAnchor.constraint(lessThanOrEqualToConstant: width)
        ])

        let hudPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = true
        hudPanel.level = .statusBar
        hudPanel.sharingType = .none
        hudPanel.ignoresMouseEvents = !hasAction
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hudPanel.contentView = effectView

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            let x = round(vf.midX - width / 2)
            // 顶部居中（菜单栏下方 18pt），绝不遮挡微信、飞书及 IDE 底部输入框
            let y = round(vf.maxY - height - 18)
            hudPanel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        hudPanel.alphaValue = 0
        hudPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.10
            hudPanel.animator().alphaValue = 1
        }

        self.panel = hudPanel

        let work = DispatchWorkItem { [weak self, weak hudPanel] in
            guard let hudPanel = hudPanel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                hudPanel.animator().alphaValue = 0
            }, completionHandler: {
                hudPanel.orderOut(nil)
                if self?.panel === hudPanel {
                    self?.panel = nil
                    self?.currentActionHandler = nil
                }
            })
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
