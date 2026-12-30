import Cocoa

/// 用户可以自己录制的全局快捷键（打开设置的 ⌃⌥, 是找不到菜单栏图标时的救命键，故意不开放）
enum HotkeyAction: String, CaseIterable, Codable {
    case capture
    case ocr
    case translate
    case clipboard
    case menuBar

    /// Carbon 热键 ID，沿用老版本编号，事件分发表不用改
    var hotKeyID: UInt32 {
        switch self {
        case .capture:   return 101
        case .ocr:       return 102
        case .clipboard: return 104
        case .translate: return 103
        case .menuBar:   return 105
        }
    }

    var title: String {
        switch self {
        case .capture:   return L("智能截图", "Smart Screenshot")
        case .ocr:       return L("识别图片文字", "Extract Text")
        case .clipboard: return L("呼出剪贴板", "Show Clipboard")
        case .translate: return L("原位翻译", "Translate in Place")
        case .menuBar:   return L("展开菜单栏收纳", "Toggle Menu Bar Tray")
        }
    }

    var defaultCombo: HotkeyCombo {
        switch self {
        case .capture:   return HotkeyCombo(keyCode: 0, modifiers: HotkeyCombo.control | HotkeyCombo.command)   // ⌃⌘A
        case .ocr:       return HotkeyCombo(keyCode: 1, modifiers: HotkeyCombo.control | HotkeyCombo.command)   // ⌃⌘S
        case .clipboard: return HotkeyCombo(keyCode: 9, modifiers: HotkeyCombo.control | HotkeyCombo.command)   // ⌃⌘V
        case .translate: return HotkeyCombo(keyCode: 17, modifiers: HotkeyCombo.control | HotkeyCombo.option)   // ⌃⌥T
        case .menuBar:   return HotkeyCombo(keyCode: 11, modifiers: HotkeyCombo.control | HotkeyCombo.command)  // ⌃⌘B
        }
    }
}

/// 一个按键组合：物理键位 + 修饰键（键位按位置存，换键盘布局也不会错位）
struct HotkeyCombo: Codable, Equatable, Hashable {
    static let command: UInt32 = 1 << 0
    static let shift: UInt32 = 1 << 1
    static let option: UInt32 = 1 << 2
    static let control: UInt32 = 1 << 3
    static let allModifiers: UInt32 = command | shift | option | control

    var keyCode: UInt16
    var modifiers: UInt32

    init(keyCode: UInt16, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers & HotkeyCombo.allModifiers
    }

    init(keyCode: UInt16, cocoaModifiers flags: NSEvent.ModifierFlags) {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= HotkeyCombo.command }
        if flags.contains(.shift) { mods |= HotkeyCombo.shift }
        if flags.contains(.option) { mods |= HotkeyCombo.option }
        if flags.contains(.control) { mods |= HotkeyCombo.control }
        self.init(keyCode: keyCode, modifiers: mods)
    }

    func has(_ mod: UInt32) -> Bool { modifiers & mod != 0 }

    var cocoaModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if has(HotkeyCombo.command) { flags.insert(.command) }
        if has(HotkeyCombo.shift) { flags.insert(.shift) }
        if has(HotkeyCombo.option) { flags.insert(.option) }
        if has(HotkeyCombo.control) { flags.insert(.control) }
        return flags
    }

    /// 按苹果惯例排序：⌃⌥⇧⌘
    static func modifierSymbols(_ modifiers: UInt32) -> String {
        var s = ""
        if modifiers & control != 0 { s += "⌃" }
        if modifiers & option != 0 { s += "⌥" }
        if modifiers & shift != 0 { s += "⇧" }
        if modifiers & command != 0 { s += "⌘" }
        return s
    }

    var displayString: String {
        HotkeyCombo.modifierSymbols(modifiers) + HotkeyCombo.keyName(for: keyCode)
    }

    var isFunctionKey: Bool { HotkeyCombo.functionKeyNumbers[keyCode] != nil }

    /// App 启动时挂上“按当前键盘布局翻译键名”的实现；单元测试里为空，退回美式键盘表
    static var keyNameProvider: ((UInt16) -> String?)?

    static func keyName(for keyCode: UInt16) -> String {
        if let n = functionKeyNumbers[keyCode] { return "F\(n)" }
        if keyCode == 49 { return L("空格", "Space") }
        if let special = specialKeyNames[keyCode] { return special }
        if let name = keyNameProvider?(keyCode), !name.isEmpty { return name }
        return ansiKeyNames[keyCode] ?? "#\(keyCode)"
    }

    /// 菜单项右侧显示快捷键用的字符（NSMenuItem.keyEquivalent）
    var menuKeyEquivalent: String {
        if let n = HotkeyCombo.functionKeyNumbers[keyCode],
           let scalar = UnicodeScalar(NSF1FunctionKey + n - 1) {
            return String(Character(scalar))
        }
        let arrows: [UInt16: Int] = [123: NSLeftArrowFunctionKey, 124: NSRightArrowFunctionKey,
                                     125: NSDownArrowFunctionKey, 126: NSUpArrowFunctionKey]
        if let a = arrows[keyCode], let scalar = UnicodeScalar(a) { return String(Character(scalar)) }
        switch keyCode {
        case 36: return "\r"
        case 48: return "\t"
        case 49: return " "
        case 51: return "\u{8}"
        case 53: return "\u{1b}"
        default: break
        }
        if HotkeyCombo.specialKeyNames[keyCode] != nil { return "" }
        let name = HotkeyCombo.keyName(for: keyCode)
        return name.count == 1 ? name.lowercased() : ""
    }

    static let functionKeyNumbers: [UInt16: Int] = [
        122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10,
        103: 11, 111: 12, 105: 13, 107: 14, 113: 15, 106: 16, 64: 17, 79: 18, 80: 19, 90: 20
    ]

    static let specialKeyNames: [UInt16: String] = [
        36: "↩︎", 48: "⇥", 51: "⌫", 53: "⎋", 117: "⌦",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑", 76: "⌤"
    ]

    static let ansiKeyNames: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
        29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J",
        39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
        50: "`"
    ]
}

/// 偏好里存的一条快捷键设置：combo 为 nil 表示用户把它关掉了
struct HotkeyBinding: Codable, Equatable {
    var combo: HotkeyCombo?
}

enum HotkeyValidationError: Equatable {
    case needsModifier
    case systemReserved
    case usedBySettingsShortcut
    case usedByWindowHotkeys
    case usedByOtherAction(HotkeyAction)
    case textEditing

    var message: String {
        switch self {
        case .needsModifier:
            return L("要带上 ⌘、⌃ 或 ⌥ 里至少一个，不然平时打字会被截走（F1~F20 可以单按）",
                     "Include ⌘, ⌃ or ⌥ so normal typing isn't hijacked (F1–F20 can be used alone)")
        case .systemReserved:
            return L("这是系统或常用软件的快捷键，换一个吧", "That combination is reserved by macOS or common apps")
        case .usedBySettingsShortcut:
            return L("⌃⌥, 留给“打开设置”，换一个吧", "⌃⌥, is reserved for opening Settings")
        case .usedByWindowHotkeys:
            return L("跟窗口整理的快捷键撞了，换一个吧", "That combination is used by window arrangement")
        case .textEditing:
            return L("这是打字时按词删除、移动光标的键，占了会影响全电脑打字", "That key is used for word-wise editing while typing")
        case .usedByOtherAction(let other):
            return L("跟“\(other.title)”撞了，换一个吧", "Already used by \(other.title)")
        }
    }
}

enum HotkeyRules {
    /// 窗口整理快捷键都是 ⌃⌥ + 这些键（方向键、回车、C、[ ]、1~4、H、V、A、N、Z）
    static let windowHotkeyKeyCodes: Set<UInt16> = [123, 124, 125, 126, 36, 8, 33, 30, 18, 19, 20, 21, 4, 9, 0, 45, 6]
    /// 方向键、删除键、向前删除键
    static let textEditingKeyCodes: Set<UInt16> = [123, 124, 125, 126, 51, 117]
    static let settingsCombo = HotkeyCombo(keyCode: 43, modifiers: HotkeyCombo.control | HotkeyCombo.option)

    /// 系统级快捷键（只有 ⌘ 的组合另外整体拦掉）
    static let systemReserved: Set<HotkeyCombo> = {
        let c = HotkeyCombo.command, s = HotkeyCombo.shift, o = HotkeyCombo.option, t = HotkeyCombo.control
        return [
            HotkeyCombo(keyCode: 20, modifiers: s | c), HotkeyCombo(keyCode: 21, modifiers: s | c),   // ⇧⌘3 ⇧⌘4 系统截图
            HotkeyCombo(keyCode: 23, modifiers: s | c), HotkeyCombo(keyCode: 22, modifiers: s | c),   // ⇧⌘5 ⇧⌘6
            HotkeyCombo(keyCode: 20, modifiers: t | s | c), HotkeyCombo(keyCode: 21, modifiers: t | s | c),
            HotkeyCombo(keyCode: 12, modifiers: s | c),        // ⇧⌘Q 退出登录
            HotkeyCombo(keyCode: 12, modifiers: t | c),        // ⌃⌘Q 锁屏
            HotkeyCombo(keyCode: 3, modifiers: t | c),         // ⌃⌘F 全屏
            HotkeyCombo(keyCode: 49, modifiers: t | c),        // ⌃⌘空格 表情
            HotkeyCombo(keyCode: 49, modifiers: t),            // ⌃空格 切换输入法
            HotkeyCombo(keyCode: 49, modifiers: o | c),        // ⌥⌘空格 访达搜索
            HotkeyCombo(keyCode: 53, modifiers: o | c),        // ⌥⌘Esc 强制退出
            HotkeyCombo(keyCode: 123, modifiers: t), HotkeyCombo(keyCode: 124, modifiers: t),         // ⌃← ⌃→ 切桌面
            HotkeyCombo(keyCode: 125, modifiers: t), HotkeyCombo(keyCode: 126, modifiers: t)          // ⌃↓ ⌃↑ 调度中心
        ]
    }()

    static func validate(
        _ combo: HotkeyCombo,
        for action: HotkeyAction,
        others: [HotkeyAction: HotkeyCombo]
    ) -> HotkeyValidationError? {
        let essential = HotkeyCombo.command | HotkeyCombo.option | HotkeyCombo.control
        if combo.modifiers & essential == 0 && !combo.isFunctionKey { return .needsModifier }
        if combo.modifiers == HotkeyCombo.command { return .systemReserved }
        if systemReserved.contains(combo) { return .systemReserved }
        if combo == settingsCombo { return .usedBySettingsShortcut }
        // ⌥⌫ 删词、⌥←→ 按词移动、⇧⌥←→ 按词选中、⌥↑↓ 按段移动：全电脑打字都在用
        let editingMods = combo.modifiers & ~HotkeyCombo.shift
        if editingMods == HotkeyCombo.option && textEditingKeyCodes.contains(combo.keyCode) {
            return .textEditing
        }
        if combo.modifiers == (HotkeyCombo.control | HotkeyCombo.option) && windowHotkeyKeyCodes.contains(combo.keyCode) {
            return .usedByWindowHotkeys
        }
        for other in HotkeyAction.allCases where other != action {
            if others[other] == combo { return .usedByOtherAction(other) }
        }
        return nil
    }
}
