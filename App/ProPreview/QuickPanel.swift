import Cocoa
import SwiftUI
import ApplicationServices

struct QuickSelection {
    var index = 0
    mutating func move(_ delta: Int, count: Int) {
        index = max(0, min(index + delta, count - 1))
    }
    func selected<T>(_ items: [T]) -> T? { items.indices.contains(index) ? items[index] : nil }
}

final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var arrow: ((Int) -> Void)?
    /// ⌘1–⌘9 盲按直贴（0-based 索引）
    var quickPick: ((Int) -> Void)?
    /// 空格预览当前选中项（返回 true 表示已消费）
    var spacePreview: (() -> Bool)?
    /// 当弹窗内部正弹出模态选择框（如 NSOpenPanel / NSSavePanel）时置为 true，避免外部点击监听误关面板
    var suppressAutoHide = false
    var onHide: (() -> Void)?
    private var outside: Any?
    private var local: Any?
    private var hiding = false

    init() {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        animationBehavior = .none
    }

    func show<V: View>(_ view: V, under anchor: NSRect? = nil, focus: Bool = true, width: CGFloat = 600, height: CGFloat = 468) {
        let mouse = NSEvent.mouseLocation
        guard let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame else { return }
        let w = min(width, area.width - 12), h = min(height, area.height - 12)
        let x = min(area.maxX - w - 6, max(area.minX + 6, (anchor?.midX ?? mouse.x) - w / 2))
        let y = min(area.maxY - h - 6, max(area.minY + 6, (anchor?.minY ?? (mouse.y + 36)) - h - 5))
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
        if let local { NSEvent.removeMonitor(local); self.local = nil }
        contentView = NSHostingView(rootView: view.frame(width: w, height: h).background(.thickMaterial, in: RoundedRectangle(cornerRadius: 16)))
        setFrame(NSRect(x: x, y: y, width: w, height: h).integral, display: true)
        if focus { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, !self.suppressAutoHide, self.attachedSheet == nil, NSApp.modalWindow == nil else { return }
            self.hide()
        }
        local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            if let self, !self.suppressAutoHide, e.window !== self,
               self.attachedSheet == nil, NSApp.modalWindow == nil,
               e.window?.level == .normal {
                self.hide()
            }
            return e
        }
    }

    func hide() {
        guard !hiding else { return }
        hiding = true
        if let outside { NSEvent.removeMonitor(outside) }
        if let local { NSEvent.removeMonitor(local) }
        outside = nil; local = nil
        orderOut(nil)
        arrow = nil; quickPick = nil; spacePreview = nil; suppressAutoHide = false
        contentView = nil
        onHide?(); onHide = nil
        hiding = false
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, attachedSheet == nil, NSApp.modalWindow == nil {
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let composing = (firstResponder as? NSTextView)?.hasMarkedText() == true
            if !composing {
                // ⌘1–⌘9 快捷直贴前 9 项
                if mods == .command, let quickPick,
                   let ch = event.charactersIgnoringModifiers,
                   let digit = Int(ch), (1...9).contains(digit) {
                    quickPick(digit - 1)
                    return
                }
                if mods.isEmpty {
                    if event.keyCode == 53 { hide(); return }
                    if event.keyCode == 49, let spacePreview, spacePreview() {
                        return
                    }
                    if let arrow, [125, 126, 36, 76].contains(event.keyCode) {
                        arrow(event.keyCode == 125 ? 1 : event.keyCode == 126 ? -1 : 0)
                        return
                    }
                }
            }
        }
        super.sendEvent(event)
    }
}

/// 粘贴目标：兼容原生 AppKit、Chrome、Electron（Cursor / 飞书 / 微信 / Antigravity / ChatGPT）与 JetBrains。
/// 仍严格守住安全底线：遇到密码框（AXSecureTextField）、前台切换、剪贴板被改或无辅助功能权限时，安全回退为仅复制。
struct PasteDestination {
    let pid: pid_t
    let appName: String
    /// 仅当目标能读出明确原生文本控件时才记录，用于防止焦点意外跳出；
    /// Chromium / Electron / JetBrains 等返回 AXWebArea / AXGroup / nil 时依然允许按同进程粘贴。
    let field: AXUIElement?

    private static let nativeTextRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]

    private static func focusedElement(for pid: pid_t) -> (element: AXUIElement, role: String, subrole: String)? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &raw) == .success,
              let value = raw, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.12)
        var role: CFTypeRef?, subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        return (element, (role as? String) ?? "", (subrole as? String) ?? "")
    }

    static func current() -> PasteDestination? {
        guard AXIsProcessTrusted(),
              let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != getpid() else { return nil }
        let pid = front.processIdentifier
        if let info = focusedElement(for: pid) {
            // 绝对不在密码框自动粘贴
            if info.subrole == "AXSecureTextField" { return nil }
            let tracked = nativeTextRoles.contains(info.role) ? info.element : nil
            return PasteDestination(pid: pid, appName: front.localizedName ?? "", field: tracked)
        }
        // Chrome / Electron / JetBrains / QQ 等未开启无障碍或返回非标准焦点时，仍保留同进程直贴能力
        return PasteDestination(pid: pid, appName: front.localizedName ?? "", field: nil)
    }

    static func mayPaste(pid: pid_t, currentPID: pid_t, sameField: Bool, change: Int, now: Int) -> Bool {
        pid > 0 && pid == currentPID && sameField && change == now
    }

    func paste(change: Int) -> Bool {
        guard AXIsProcessTrusted(),
              let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier == pid else { return false }
        var sameField = true
        if let info = Self.focusedElement(for: pid) {
            if info.subrole == "AXSecureTextField" { return false }
            if let field, Self.nativeTextRoles.contains(info.role) {
                sameField = CFEqual(info.element, field)
            }
        }
        guard Self.mayPaste(pid: pid, currentPID: front.processIdentifier, sameField: sameField,
                            change: change, now: NSPasteboard.general.changeCount) else { return false }
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        // 发送到会话级事件流（兼容 Chrome / Electron / JetBrains / 微信 / 原生 App）
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
        return true
    }
}
