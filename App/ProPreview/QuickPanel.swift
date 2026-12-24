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
    var onHide: (() -> Void)?
    private var outside: Any?
    private var local: Any?
    private var hiding = false

    init() {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel,.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        animationBehavior = .none
    }

    func show<V: View>(_ view: V, under anchor: NSRect? = nil, focus: Bool = true) {
        let mouse = NSEvent.mouseLocation
        guard let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame else { return }
        let w = min(564,area.width-12), h = min(430,area.height-12)
        let x = min(area.maxX-w-6,max(area.minX+6, (anchor?.midX ?? mouse.x)-w/2))
        let y = min(area.maxY-h-6,max(area.minY+6,(anchor?.minY ?? (mouse.y+36))-h-5))
        contentView = NSHostingView(rootView: view.frame(width:w,height:h).background(.thickMaterial, in:RoundedRectangle(cornerRadius:16)))
        setFrame(NSRect(x:x,y:y,width:w,height:h).integral,display:true)
        if focus { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            if self?.attachedSheet == nil { self?.hide() }
        }
        local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown]) { [weak self] e in
            if let self, e.window !== self, self.attachedSheet == nil, e.window?.level == .normal { self.hide() }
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
        arrow = nil; contentView = nil
        onHide?(); onHide = nil
        hiding = false
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, attachedSheet == nil,
           event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            if event.keyCode == 53 { hide(); return }
            if let arrow, [125,126,36,76].contains(event.keyCode) {
                arrow(event.keyCode == 125 ? 1 : event.keyCode == 126 ? -1 : 0)
                return
            }
        }
        super.sendEvent(event)
    }
}

// Return should paste only into the original editor. A changed target, secure
// field, missing permission or clipboard change falls back to copy only.
struct PasteDestination {
    let pid: pid_t
    let field: AXUIElement
    static func current() -> PasteDestination? {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != getpid() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.12)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app,kAXFocusedUIElementAttribute as CFString,&raw) == .success,
              let value = raw, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element,0.12)
        var role: CFTypeRef?, subrole: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,kAXRoleAttribute as CFString,&role) == .success,
              ["AXTextField","AXTextArea","AXComboBox"].contains(role as? String ?? "") else { return nil }
        AXUIElementCopyAttributeValue(element,kAXSubroleAttribute as CFString,&subrole)
        guard subrole as? String != "AXSecureTextField" else { return nil }
        return PasteDestination(pid:pid, field:element)
    }
    static func mayPaste(pid: pid_t, currentPID: pid_t, sameField: Bool, change: Int, now: Int) -> Bool {
        pid > 0 && pid == currentPID && sameField && change == now
    }
    func paste(change: Int) -> Bool {
        guard let now = Self.current(),
              let down = CGEvent(keyboardEventSource:nil, virtualKey:9, keyDown:true),
              let up = CGEvent(keyboardEventSource:nil, virtualKey:9, keyDown:false),
              Self.mayPaste(pid:pid,currentPID:now.pid,sameField:CFEqual(now.field,field),change:change,now:NSPasteboard.general.changeCount) else { return false }
        down.flags = .maskCommand; up.flags = .maskCommand
        down.postToPid(pid); up.postToPid(pid)
        return true
    }
}
