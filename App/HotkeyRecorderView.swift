import Cocoa
import Carbon.HIToolbox
import SwiftUI

/// 按当前键盘布局翻译键名（法语、德语键盘上 A/Q、Z/Y 位置不同，显示要跟键帽一致）
enum KeyboardLayoutKeyNames {
    static func install() {
        HotkeyCombo.keyNameProvider = { name(for: $0) }
    }

    static func name(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = layoutData.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count, &length, &chars
            )
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text.uppercased()
    }
}

/// 设置页里的“按键框”：点一下进入录制，直接按组合键；Esc 取消，删除键清空（关闭这个快捷键）
final class HotkeyRecorderNSView: NSView {
    var combo: HotkeyCombo? { didSet { if !isRecording { needsDisplay = true } } }
    var onRecorded: ((HotkeyCombo?) -> Void)?
    private(set) var isRecording = false
    private var liveModifiers: NSEvent.ModifierFlags = []

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 132, height: 24) }
    /// 设置窗口不在最前面时，第一下点击也直接开始录制
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        toggleRecording()
    }

    private func toggleRecording() {
        if isRecording {
            endRecording()
            window?.makeFirstResponder(nil)
        } else {
            window?.makeFirstResponder(self)
            beginRecording()
        }
    }

    // 读屏软件（旁白）能识别成按钮，按一下就开始录制
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? {
        if isRecording { return L("正在录制快捷键", "Recording shortcut") }
        return combo?.displayString ?? L("未设置快捷键", "No shortcut")
    }
    override func accessibilityPerformPress() -> Bool {
        toggleRecording()
        return true
    }

    private var resignKeyObserver: NSObjectProtocol?

    deinit {
        if let observer = resignKeyObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let observer = resignKeyObserver {
            NotificationCenter.default.removeObserver(observer)
            resignKeyObserver = nil
        }
        guard let window = window else { return }
        // 录到一半切到别的软件：结束录制，把全局快捷键还回去
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            guard let self = self, self.isRecording else { return }
            self.endRecording()
            self.window?.makeFirstResponder(nil)
        }
    }

    override func resignFirstResponder() -> Bool {
        if isRecording { endRecording() }
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        // 设置窗口在录制中途被关掉时，记得把全局快捷键还回去
        if newWindow == nil, isRecording { endRecording() }
        super.viewWillMove(toWindow: newWindow)
    }

    private func beginRecording() {
        isRecording = true
        liveModifiers = []
        WindowManager.shared.suspendAllHotkeysForRecording()
        needsDisplay = true
    }

    private func endRecording() {
        guard isRecording else { return }
        isRecording = false
        liveModifiers = []
        WindowManager.shared.resumeAllHotkeysAfterRecording()
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { return super.keyDown(with: event) }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods.isEmpty && event.keyCode == UInt16(kVK_Escape) {
            endRecording()
            window?.makeFirstResponder(nil)
            return
        }
        if mods.isEmpty && (event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete)) {
            endRecording()
            window?.makeFirstResponder(nil)
            onRecorded?(nil)
            return
        }
        let recorded = HotkeyCombo(keyCode: event.keyCode, cocoaModifiers: mods)
        endRecording()
        window?.makeFirstResponder(nil)
        onRecorded?(recorded)
    }

    /// ⌘ 组合先走这里，录制时截下来，免得被菜单的 ⌘Q、⌘W 吃掉
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func flagsChanged(with event: NSEvent) {
        guard isRecording else { return super.flagsChanged(with: event) }
        liveModifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 1.5 : 1
        path.stroke()

        let text: String
        let color: NSColor
        if isRecording {
            let live = HotkeyCombo.modifierSymbols(HotkeyCombo(keyCode: 0, cocoaModifiers: liveModifiers).modifiers)
            text = live.isEmpty ? L("请按快捷键…", "Press keys…") : live
            color = .controlAccentColor
        } else if let combo = combo {
            text = combo.displayString
            color = .labelColor
        } else {
            text = L("点击录制", "Click to Record")
            color = .secondaryLabelColor
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: isRecording || combo == nil ? .regular : .medium),
            .foregroundColor: color
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let origin = NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        (text as NSString).draw(at: origin, withAttributes: attrs)
    }
}

struct HotkeyRecorderField: NSViewRepresentable {
    let combo: HotkeyCombo?
    let onRecorded: (HotkeyCombo?) -> Void

    func makeNSView(context: Context) -> HotkeyRecorderNSView {
        let view = HotkeyRecorderNSView()
        view.combo = combo
        view.onRecorded = onRecorded
        return view
    }

    func updateNSView(_ view: HotkeyRecorderNSView, context: Context) {
        view.onRecorded = onRecorded
        if !view.isRecording { view.combo = combo }
    }
}
