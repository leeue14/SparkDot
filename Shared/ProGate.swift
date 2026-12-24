import Foundation

/// 闪点 Pro 功能清单（单仓单包，所有 Pro 入口统一经过 ProGate，后续接离线激活码只改本文件）
enum ProFeature: String, CaseIterable {
    case menuBarOrganizer
    case superClipboard
    case recentFiles
    case scrollCapture
    case autoRedaction
    case batchImage
}

/// 统一 Pro 权限门禁与标识。
/// 当前处于收款通道申请前的开放预览阶段，所有 PRO 功能统一标 PRO 并默认放行；
/// 后续接入 Ed25519 离线激活码时，只需在此处切换 accessState 与解锁校验，无需改动各业务入口。
final class ProGate: ObservableObject {
    enum AccessState: Equatable {
        case previewOpen
        case licensed(id: String)
        case locked
    }

    static let shared = ProGate()

    @Published private(set) var accessState: AccessState = .previewOpen

    var isUnlocked: Bool {
        switch accessState {
        case .previewOpen, .licensed:
            return true
        case .locked:
            return false
        }
    }

    var isPaid: Bool {
        if case .licensed = accessState { return true }
        return false
    }

    var showsProBadge: Bool {
        !isPaid
    }

    static func isAvailable(_ feature: ProFeature) -> Bool {
        shared.isUnlocked
    }

    @discardableResult
    static func canUse(_ feature: ProFeature, onLocked: (() -> Void)? = nil) -> Bool {
        if shared.isUnlocked { return true }
        onLocked?()
        return false
    }

    static func menuTitle(_ title: String) -> String {
        shared.showsProBadge ? "\(title)  ·  PRO" : title
    }

    static func buttonTitle(_ title: String) -> String {
        shared.showsProBadge ? "\(title) PRO" : title
    }
}
