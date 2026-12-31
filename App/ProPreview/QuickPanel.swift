import Cocoa
import SwiftUI
import ApplicationServices
import Carbon.HIToolbox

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
    /// ⇧↩ 纯文本 / 路径直贴
    var plainPaste: (() -> Void)?
    /// ⌘1–⌘9 盲按直贴（0-based 索引）
    var quickPick: ((Int) -> Void)?
    /// 空格预览当前选中项（返回 true 表示已消费）
    var spacePreview: (() -> Bool)?
    /// Esc 优先关闭面板内部浮层（如内联预览），返回 true 表示已消费，不关闭主浮窗
    var escapeOverride: (() -> Bool)?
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

    func show<V: View>(_ view: V, under anchor: NSRect? = nil, focus: Bool = true, width: CGFloat = 600, height: CGFloat = 486) {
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
        arrow = nil; plainPaste = nil; quickPick = nil; spacePreview = nil; escapeOverride = nil
        suppressAutoHide = false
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
                // ⇧↩ 纯文本 / 文件路径直贴
                if mods == .shift, [36, 76].contains(event.keyCode), let plainPaste {
                    plainPaste()
                    return
                }
                if mods.isEmpty {
                    if event.keyCode == 53 {
                        if let escapeOverride, escapeOverride() { return }
                        hide()
                        return
                    }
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
    /// 合成粘贴事件的内部签名，供全局 CGEventTap 识别放行，避免与用户自定义快捷键递归碰撞
    static let syntheticEventTag: Int64 = 0x5350_4B56 // 'SPKV'

    let pid: pid_t
    let appName: String
    let bundleID: String
    /// 仅在纯原生 AppKit 宿主且读出明确文本控件时记录；
    /// Chromium / Electron / 微信 / 飞书 / JetBrains 等混合视图应用在失焦恢复瞬间可能重建 AX 节点句柄，走同进程非密码框判定更稳。
    let field: AXUIElement?
    let isWebOrHybridHost: Bool

    private static let nativeTextRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    /// 明确不可承接文本粘贴的原生控件角色（防止焦点从原生输入框跳到按钮或复选框后误发 ⌘V）
    private static let nonEditableControlRoles: Set<String> = [
        "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton",
        "AXMenuButton", "AXMenuItem", "AXMenu", "AXToolbar", "AXSlider"
    ]

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func openAccessibilitySettings() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func isHybridOrWebBundle(_ bundleID: String) -> Bool {
        let lower = bundleID.lowercased()
        let markers = [
            "com.google.chrome", "org.chromium.", "com.microsoft.edgemac", "com.brave.browser",
            "company.thebrowser.browser", "org.mozilla.firefox", "com.apple.safari",
            "com.todesktop.", "com.cursor.", "com.microsoft.vscode", "com.exafunction.",
            "com.google.antigravity", "com.openai.chat", "com.anthropic.claudefordesktop",
            "com.electron.", "feishu", "lark", "com.tencent.xinwechat",
            "com.tencent.qq", "ru.keepcoder.telegram", "com.jetbrains.", "dev.zed.zed",
            "md.obsidian", "notion.id", "com.figma.desktop", "com.tinyspeck.slackmacgap"
        ]
        return markers.contains { lower.hasPrefix($0) || lower.contains($0) }
    }

    private static func focusedElement(for pid: pid_t) -> (element: AXUIElement, role: String, subrole: String, isSecure: Bool, insideWebArea: Bool)? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &raw) == .success,
              let value = raw, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.12)
        var roleRef: CFTypeRef?, subroleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef)
        let role = (roleRef as? String) ?? ""
        let subrole = (subroleRef as? String) ?? ""
        var secure = (subrole == "AXSecureTextField" || role == "AXSecureTextField")
        var webArea = (role == "AXWebArea")

        // 向上检查最多 3 层父节点，既能抓出嵌套在 WebView / 复合容器里的密码框，也能识别 Web 宿主
        var cursor: AXUIElement? = element
        for _ in 0..<3 {
            guard let cur = cursor else { break }
            var parentRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(cur, kAXParentAttribute as CFString, &parentRef) == .success,
                  let pVal = parentRef, CFGetTypeID(pVal) == AXUIElementGetTypeID() else { break }
            let parent = pVal as! AXUIElement
            AXUIElementSetMessagingTimeout(parent, 0.08)
            var pRoleRef: CFTypeRef?, pSubRef: CFTypeRef?
            AXUIElementCopyAttributeValue(parent, kAXRoleAttribute as CFString, &pRoleRef)
            AXUIElementCopyAttributeValue(parent, kAXSubroleAttribute as CFString, &pSubRef)
            let pRole = (pRoleRef as? String) ?? ""
            let pSub = (pSubRef as? String) ?? ""
            if pSub == "AXSecureTextField" || pRole == "AXSecureTextField" { secure = true }
            if pRole == "AXWebArea" { webArea = true }
            cursor = parent
        }
        return (element, role, subrole, secure, webArea)
    }

    static func current() -> PasteDestination? {
        guard AXIsProcessTrusted(),
              let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != getpid() else { return nil }
        let pid = front.processIdentifier
        let bid = front.bundleIdentifier ?? ""
        var hybrid = isHybridOrWebBundle(bid)
        if let info = focusedElement(for: pid) {
            if info.isSecure { return nil }
            if info.insideWebArea { hybrid = true }
            let tracked = (!hybrid && nativeTextRoles.contains(info.role)) ? info.element : nil
            return PasteDestination(pid: pid, appName: front.localizedName ?? "", bundleID: bid,
                                    field: tracked, isWebOrHybridHost: hybrid)
        }
        return PasteDestination(pid: pid, appName: front.localizedName ?? "", bundleID: bid,
                                field: nil, isWebOrHybridHost: hybrid)
    }

    /// 判断焦点是否仍处于可安全粘贴的目标区域（供单测覆盖原生与 Chromium/Electron 各种焦点切换情形）
    static func evaluateSameField(trackedIsNative: Bool, isWebOrHybridHost: Bool, currentRole: String, elementsEqual: Bool) -> Bool {
        if isWebOrHybridHost { return true }
        guard trackedIsNative else {
            return !nonEditableControlRoles.contains(currentRole)
        }
        if nativeTextRoles.contains(currentRole) {
            return elementsEqual
        }
        if nonEditableControlRoles.contains(currentRole) {
            return false
        }
        // 某些原生窗口刚收回 Key 时短暂返回 AXWindow / AXScrollArea / 空角色，放行以避免漏贴
        return true
    }

    static func mayPaste(pid: pid_t, currentPID: pid_t, sameField: Bool, change: Int, now: Int) -> Bool {
        pid > 0 && pid == currentPID && sameField && change == now
    }

    /// 按当前键盘布局动态解析字符 "v" 的物理虚拟键码（兼容 Dvorak / Colemak；纯中文输入法态安全回退 ANSI 9）
    static func virtualKeyForV() -> CGKeyCode {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return CGKeyCode(kVK_ANSI_V)
        }
        let data = unsafeBitCast(rawPtr, to: CFData.self)
        guard let bytes = CFDataGetBytePtr(data) else { return CGKeyCode(kVK_ANSI_V) }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let kbdType = UInt32(LMGetKbdType())
        for code in UInt16(0)..<UInt16(128) {
            var deadKeyState: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length: Int = 0
            let err = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), 0, kbdType,
                                     OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState,
                                     chars.count, &length, &chars)
            if err == noErr, length == 1, chars[0] == UniChar(0x76) { // 'v'
                return CGKeyCode(code)
            }
        }
        return CGKeyCode(kVK_ANSI_V)
    }

    func paste(change: Int) -> Bool {
        guard AXIsProcessTrusted(),
              let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier == pid else { return false }
        var sameField = true
        if let info = Self.focusedElement(for: pid) {
            if info.isSecure { return false }
            let eq = field.map { CFEqual(info.element, $0) } ?? true
            sameField = Self.evaluateSameField(
                trackedIsNative: field != nil,
                isWebOrHybridHost: isWebOrHybridHost || info.insideWebArea,
                currentRole: info.role,
                elementsEqual: eq
            )
        }
        guard Self.mayPaste(pid: pid, currentPID: front.processIdentifier, sameField: sameField,
                            change: change, now: NSPasteboard.general.changeCount) else { return false }
        // 使用 .privateState 彻底隔离用户物理键盘尚未松开的 ⌃/⌥/⇧ 修饰键残留
        let source = CGEventSource(stateID: .privateState)
        let vKey = Self.virtualKeyForV()
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        // 发送到会话级事件流（兼容 Chrome / Electron / JetBrains / 微信 / 飞书 / 原生 App）
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
        return true
    }
}
