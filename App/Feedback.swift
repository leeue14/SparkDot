import Cocoa

/// 菜单栏和关于页共用。只生成草稿链接，内容由用户确认后发送。
enum FeedbackAction: CaseIterable {
    case problem, idea, browse, email

    static let address = "leeue@foxmail.com"
    private static let issues = URL(string: AppConfig.githubRepoURL + "/issues")!
    static var heading: String { L("反馈与建议", "Feedback & Ideas") }

    var title: String {
        switch self {
        case .problem: return L("遇到问题", "Report a Problem")
        case .idea: return L("想要新功能", "Suggest a Feature")
        case .browse: return L("查看大家的建议", "Browse Feedback")
        case .email: return L("邮件反馈", "Send Feedback by Email")
        }
    }

    var symbol: String {
        switch self {
        case .problem: return "exclamationmark.bubble"
        case .idea: return "lightbulb"
        case .browse: return "bubble.left.and.bubble.right"
        case .email: return "envelope"
        }
    }

    var hint: String {
        switch self {
        case .problem, .idea: return L("在 GitHub 上填写，提交后公开可见", "Opens GitHub. Submitted issues are public.")
        case .browse: return L("查看 GitHub 上已有的反馈和进展", "View feedback and updates on GitHub")
        case .email: return Self.address
        }
    }

    func destination(english: Bool = L10n.isEnglish) -> URL {
        var parts = URLComponents(url: Self.issues, resolvingAgainstBaseURL: false)!
        switch self {
        case .problem, .idea:
            // 不依赖线上仓库的模板或标签，也不读取日志、剪贴板、文件路径或设备信息。
            let prefix: String
            let prompts: [String]
            if self == .problem {
                prefix = english ? "[Bug] " : "【问题】"
                prompts = english
                    ? ["What steps led to the problem?", "What did you expect? What happened instead?",
                       "SparkDot version \(UpdateChecker.currentVersion) · macOS version"]
                    : ["做了哪些操作后遇到了问题？", "你希望看到什么？实际发生了什么？",
                       "闪点版本 \(UpdateChecker.currentVersion) · macOS 版本"]
            } else {
                prefix = english ? "[Idea] " : "【建议】"
                prompts = english
                    ? ["What are you trying to do?", "How do you do it today? How often?", "How could SparkDot help?"]
                    : ["你在什么场景下需要这个功能？", "现在是怎么做的？多久会用一次？", "希望闪点帮你省掉哪一步？"]
            }
            let notice = english ? "This issue will be public. Remove personal details and secrets before posting."
                                 : "提交后所有人都能看到。请删去隐私信息和密钥，截图请先打码。"
            parts.path += "/new"
            parts.queryItems = [
                URLQueryItem(name: "title", value: prefix),
                URLQueryItem(name: "body", value: ([notice] + prompts).joined(separator: "\n\n"))
            ]
        case .browse:
            parts.queryItems = [URLQueryItem(name: "q", value: "is:issue sort:updated-desc")]
        case .email:
            parts = URLComponents()
            parts.scheme = "mailto"
            parts.path = Self.address
            parts.queryItems = [URLQueryItem(name: "subject", value: english ? "SparkDot feedback" : "闪点反馈与建议")]
        }
        return parts.url!
    }

    @MainActor func open() {
        guard !NSWorkspace.shared.open(destination()) else { return }
        let alert = NSAlert()
        alert.messageText = self == .email
            ? L("无法打开邮件应用", "Couldn’t open your email app")
            : L("无法打开 GitHub", "Couldn’t open GitHub")
        alert.informativeText = L("也可以直接写信给 \(Self.address)", "You can email \(Self.address) directly.")
        alert.addButton(withTitle: L("好", "OK"))
        alert.addButton(withTitle: L("复制邮箱地址", "Copy Email Address"))
        if alert.runModal() == .alertSecondButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Self.address, forType: .string)
        }
    }
}
