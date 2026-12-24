import Cocoa
import SwiftUI

/// 全局统一视觉样式表：
/// 严格遵循 macOS 原生克制配色，避免各处硬编码深灰或彩色文本
enum MSStyle {
    enum Color {
        static let textPrimary: NSColor = .labelColor
        static let textSecondary: NSColor = .secondaryLabelColor
        static let textTertiary: NSColor = .tertiaryLabelColor
        static let accent: NSColor = .controlAccentColor
        static let statusReady: NSColor = .systemGreen
        static let statusWarning: NSColor = .systemOrange
        static let statusError: NSColor = .systemRed
        static let separator: NSColor = .separatorColor
        static let surfaceText: NSColor = .textBackgroundColor
        static let surfaceControl: NSColor = .controlBackgroundColor
    }

    enum Font {
        static let title = NSFont.systemFont(ofSize: 15, weight: .semibold)
        static let headline = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        static let body = NSFont.systemFont(ofSize: 13, weight: .regular)
        static let callout = NSFont.systemFont(ofSize: 12, weight: .regular)
        static let caption = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        static let monoSmall = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        static let monoDigit = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
    }

    enum Radius {
        static let sm: CGFloat = 6
        static let card: CGFloat = 10
        static let sheet: CGFloat = 12
    }
}

/// 支持非激活态第一下点击直接生效的系统原生按钮
final class MSNativeButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    static func make(
        title: String,
        target: AnyObject?,
        action: Selector?,
        controlSize: NSControl.ControlSize = .regular,
        isDefault: Bool = false,
        isCancel: Bool = false
    ) -> MSNativeButton {
        let btn = MSNativeButton(title: title, target: target, action: action)
        btn.bezelStyle = .rounded
        btn.controlSize = controlSize
        if isDefault {
            btn.keyEquivalent = "\r"
        } else if isCancel {
            btn.keyEquivalent = "\u{1b}"
        }
        return btn
    }
}

/// 支持非激活态第一下点击穿透的系统弹出菜单按钮
final class MSNativePopUpButton: NSPopUpButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// 支持非激活态第一下点击直接生效的系统分段控件
final class MSNativeSegmentedControl: NSSegmentedControl {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

enum PreferencesPalette {
    static let canvas = adaptive(light: 0xf5f6f8, dark: 0x22262e)
    static let card = adaptive(light: 0xffffff, dark: 0x2e333d)
    static let sidebar = adaptive(light: 0xeaf2fc, dark: 0x141d2c)

    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

extension View {
    func settingsCard() -> some View {
        background(PreferencesPalette.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}
