import Foundation

enum AppLanguage: String, Codable, CaseIterable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    var displayTitle: String {
        switch self {
        case .system: return L("跟随系统语言", "Follow System Language")
        case .zhHans: return "简体中文"
        case .en:     return "English"
        }
    }
}

// 宿主和访达扩展共用一份语言设置。每次检查文件身份，只有内容变化才解码。
// 原子替换会改变 inode，即便两次写入大小相同且时间很近也能及时跟上。
final class LanguagePreference {
    private struct Revision: Equatable {
        let file: ino_t
        let seconds: Int
        let nanos: Int
        let size: off_t
    }
    private let url: URL
    private let lock = NSLock()
    private var previous: Revision?
    private var language: AppLanguage = .system

    init(url: URL) { self.url = url }

    func read() -> AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        var info = stat()
        guard stat(url.path, &info) == 0 else {
            previous = nil
            return .system
        }
        let revision = Revision(file: info.st_ino, seconds: info.st_mtimespec.tv_sec,
                                nanos: info.st_mtimespec.tv_nsec, size: info.st_size)
        if previous == revision { return language }
        struct Selection: Decodable { let appLanguage: AppLanguage? }
        guard let data = try? Data(contentsOf: url),
              let selection = try? JSONDecoder().decode(Selection.self, from: data) else {
            previous = nil
            return .system
        }
        previous = revision
        language = selection.appLanguage ?? .system
        return language
    }
}

enum L10n {
    private static let language = LanguagePreference(url: ExternalToolManager.preferencesFileURL)
    /// 判断当前是否应使用英文界面（自动遵循用户设置；未设置时按 macOS 系统首选语言）
    static var isEnglish: Bool {
        let pref = language.read()
        switch pref {
        case .en:
            return true
        case .zhHans:
            return false
        case .system:
            let primary = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return !primary.hasPrefix("zh")
        }
    }

    static let brandEnglishName = "SparkDot"
    static let brandChineseName = "闪点"

    static var brandName: String {
        isEnglish ? brandEnglishName : brandChineseName
    }

    static var brandFullName: String {
        isEnglish ? brandEnglishName : "\(brandChineseName) · \(brandEnglishName)"
    }
}

/// 轻量双语文本辅助函数（宿主 App 与沙盒 FinderSync 扩展共用，改完语言即刻生效）
@inline(__always)
func L(_ zh: String, _ en: String) -> String {
    L10n.isEnglish ? en : zh
}
