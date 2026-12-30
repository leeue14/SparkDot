import Cocoa

// 只比较真实设备的按下次数，不读取键值。闪点自己投递的会话事件不会计入 HID。
struct MenuBarInputStamp: Equatable {
    let keys, left, right, other: UInt32

    static func current() -> Self {
        func count(_ type: CGEventType) -> UInt32 {
            CGEventSource.counterForEventType(.hidSystemState, eventType: type)
        }
        return Self(keys: count(.keyDown), left: count(.leftMouseDown),
                    right: count(.rightMouseDown), other: count(.otherMouseDown))
    }
}

/// 只在菜单栏窗口之间移动。坐标可以在屏幕外，窗口身份必须唯一。
struct MenuBarSlot: Equatable {
    let number: Int
    let owner: pid_t
    let frame: CGRect

    static func snapshot(onScreenOnly: Bool = false) -> [Self] {
        guard let list = CGWindowListCopyWindowInfo([onScreenOnly ? .optionOnScreenOnly : .optionAll, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.statusWindow)),
                  let number = info[kCGWindowNumber as String] as? Int, number > 0,
                  let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner > 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: Double],
                  let x = bounds["X"], let y = bounds["Y"], let w = bounds["Width"], let h = bounds["Height"],
                  w > 0, h >= 16, h <= 60 else { return nil }
            return Self(number: number, owner: owner, frame: CGRect(x: x, y: y, width: w, height: h))
        }
    }

    // macOS 26 把状态栏窗口交给控制中心托管。用 AX 坐标和窗口中心匹配，不能只看进程名。
    static func match(_ rect: CGRect, pid: pid_t, host: pid_t?, in slots: [Self]) -> Self? {
        guard !rect.isEmpty else { return nil }
        let hits = slots.filter { slot in
            (slot.owner == pid || slot.owner == host) &&
            abs(slot.frame.midX - rect.midX) <= 3 && abs(slot.frame.midY - rect.midY) <= 5 &&
            abs(slot.frame.width - rect.width) <= 8
        }
        return hits.count == 1 ? hits.first : nil
    }
}

struct MenuBarTransfer {
    // 临时显示的位置在占位条和箭头之间，只有主动换组才越过箭头。
    enum Purpose {
        case placement
        case showIcon(CGRect)
        case hideIcon

        func temporaryMove(source: MenuBarSlot, spacer: MenuBarSlot, arrow: MenuBarSlot) -> MenuBarTransfer? {
            guard source.number != spacer.number, source.number != arrow.number,
                  spacer.frame.width >= 4900, abs(source.frame.midY - spacer.frame.midY) < 6,
                  abs(arrow.frame.midY - spacer.frame.midY) < 6 else { return nil }
            switch self {
            case .placement:
                return nil
            case .showIcon(let track):
                guard source.frame.maxX <= spacer.frame.minX + 5,
                      abs(arrow.frame.minX - spacer.frame.maxX) <= 8,
                      arrow.frame.minX - source.frame.width >= track.minX,
                      track.contains(CGPoint(x: arrow.frame.minX, y: arrow.frame.midY)) else { return nil }
                return MenuBarTransfer(source: source, destination: arrow, after: false)
            case .hideIcon:
                guard source.frame.minX >= spacer.frame.maxX - 5, source.frame.maxX <= arrow.frame.minX + 5,
                      arrow.frame.minX - spacer.frame.maxX >= 8 else { return nil }
                return MenuBarTransfer(source: source, destination: spacer, after: false)
            }
        }
    }

    let source: MenuBarSlot
    let destination: MenuBarSlot
    let after: Bool

    var start: CGPoint { CGPoint(x: source.frame.midX, y: source.frame.midY) }
    var end: CGPoint {
        CGPoint(x: after ? destination.frame.maxX : destination.frame.minX, y: destination.frame.minY + 4)
    }

    // 两次采样之间如果窗口换了位置，留给调用方重新定位，不向失效落点发事件。
    func isStable(in slots: [MenuBarSlot]) -> Bool {
        [source, destination].allSatisfy { expected in
            guard let live = slots.first(where: { $0.number == expected.number }),
                  live.owner == expected.owner else { return false }
            return abs(live.frame.minX - expected.frame.minX) <= 1 &&
                abs(live.frame.maxX - expected.frame.maxX) <= 1 &&
                abs(live.frame.midY - expected.frame.midY) <= 1
        }
    }

    // 用 AppKit 的 windowNumber 表达窗口身份，不写未公开的事件字段。
    func events(primaryHeight: CGFloat) -> (down: CGEvent, up: CGEvent)? {
        guard source.number != destination.number, source.frame.width < 400,
              abs(source.frame.midY - destination.frame.midY) < 6 else { return nil }
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint, _ slot: MenuBarSlot) -> CGEvent? {
            let down = type == .leftMouseDown
            guard let event = NSEvent.mouseEvent(with: type,
                location: CGPoint(x: point.x, y: primaryHeight - point.y),
                modifierFlags: down ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: slot.number, context: nil, eventNumber: 1, clickCount: 0,
                pressure: down ? 1 : 0)?.cgEvent else { return nil }
            event.location = point
            event.flags = down ? .maskCommand : []
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(slot.number))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(slot.number))
            event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(source.owner))
            return event
        }
        guard let down = mouse(.leftMouseDown, start, source),
              let up = mouse(.leftMouseUp, end, destination) else { return nil }
        return (down, up)
    }

    static func canRestore(_ point: CGPoint, end: CGPoint, screens: [CGRect]) -> Bool {
        if hypot(point.x - end.x, point.y - end.y) <= 2 { return true }
        // 屏外落点会被系统裁到相邻屏幕边缘。
        return screens.contains { screen in
            let x = min(max(end.x, screen.minX), screen.maxX - 1)
            let y = min(max(end.y, screen.minY), screen.maxY - 1)
            return hypot(point.x - x, point.y - y) <= 2
        }
    }

    func perform(pointer: CGPoint, screens: [CGRect]) -> Bool {
        guard let height = screens.first?.height, let pair = events(primaryHeight: height),
              let current = CGEvent(source: nil)?.location,
              !CGEventSource.buttonState(.combinedSessionState, button: .left),
              !CGEventSource.buttonState(.combinedSessionState, button: .right) else { return false }
        let display = CGMainDisplayID()
        let hidden = CGDisplayHideCursor(display) == .success
        defer { if hidden { CGDisplayShowCursor(display) } }
        pair.down.post(tap: .cgSessionEventTap)
        usleep(62_000)
        pair.up.post(tap: .cgSessionEventTap)
        usleep(12_000)
        if let position = CGEvent(source: nil)?.location,
           Self.canRestore(position, end: end, screens: screens),
           !CGEventSource.buttonState(.combinedSessionState, button: .left),
           !CGEventSource.buttonState(.combinedSessionState, button: .right) {
            CGWarpMouseCursorPosition(current)
        }
        return true
    }
}
