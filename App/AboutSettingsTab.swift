import Cocoa
import SwiftUI

/// 检查结果留在当前页。只有用户主动检查才联网。
struct AboutUpdateCheck: View {
    private enum Status {
        case idle, checking, current, failed
        case available(String)
    }
    @State private var status: Status = .idle

    var body: some View {
        HStack(spacing: 8) {
            switch status {
            case .checking:
                ProgressView().controlSize(.small)
                Text(L("正在检查…", "Checking…")).foregroundStyle(.secondary)
            case .available(let version):
                Link(L("查看新版本 \(version)", "View version \(version)"), destination: UpdateChecker.latestReleaseWebURL)
            case .idle, .current, .failed:
                if case .current = status {
                    Label(L("已是最新版本", "Up to date"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else if case .failed = status {
                    Text(L("检查失败", "Check failed")).foregroundStyle(.secondary)
                }
                Button(L("检查更新", "Check for Updates")) {
                    status = .checking
                    UpdateChecker.checkForUpdates { result in
                        switch result {
                        case .success(let info):
                            status = info.map { .available($0.version) } ?? .current
                        case .failure: status = .failed
                        }
                    }
                }
            }
        }
    }
}

struct AboutSettingsTab: View {
    private enum Disclosure { case sponsor, changes, feedback }
    @ObservedObject var vm: PreferencesViewModel
    let compact: Bool
    @State private var expanded: Disclosure?
    @State private var helpfulCount: Int = SparkUsageCounter.count()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let sponsorImage: NSImage? = {
        if let bundled = Bundle.main.url(forResource: "SponsorQR", withExtension: "jpg"),
           let img = NSImage(contentsOf: bundled) {
            return img
        }
        let devFallback = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/SponsorQR.jpg")
        return NSImage(contentsOf: devFallback)
    }()
    private static let site = URL(string: "https://leeue14.github.io/SparkDot/")!
    private static let repo = URL(string: AppConfig.githubRepoURL)!

    private var brand: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 4))
        let side: CGFloat = compact ? 48 : 78
        return layout {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high).frame(width: side, height: side)
                .accessibilityHidden(true)
            VStack(alignment: compact ? .leading : .center, spacing: 4) {
                HStack(spacing: 8) {
                    Text(L10n.brandFullName).font(.system(size: 21, weight: .semibold))
                    Text("v\(UpdateChecker.currentVersion)").font(.body.monospacedDigit())
                        .foregroundStyle(.secondary).textSelection(.enabled)
                }
                Text(L("让 Mac 用起来更顺手", "Everyday shortcuts for your Mac"))
                    .foregroundStyle(.secondary)
            }
        }
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 18) {
                    brand.padding(.bottom, 5)

                    if let image = Self.sponsorImage {
                        sponsor(image).id(Disclosure.sponsor)
                    }
                    VStack(spacing: 0) {
                        Button { toggle(.changes) } label: {
                            row(L("更新日志", "Release Notes"), icon: "clock.arrow.circlepath",
                                end: expanded == .changes ? "chevron.up" : "chevron.down")
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(disclosureValue(.changes))
                        .id(Disclosure.changes)
                        if expanded == .changes { changes }
                        Divider().padding(.leading, 52)
                        feedback.id(Disclosure.feedback)
                        link(L("官方网站", "Website"), icon: "globe", url: Self.site)
                        if expanded != .sponsor {
                            link(L("去 GitHub 点颗 Star", "Star on GitHub"), icon: "star", url: Self.repo)
                        }
                    }.settingsCard()

                    Text(L("由 \(AppConfig.authorNameZh) 开发", "Made by \(AppConfig.authorNameEn)"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: 630)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 28).padding(.bottom, 24)
            }.onAppear {
                helpfulCount = SparkUsageCounter.count()
                consumePendingSponsorExpand(reader)
            }
            .onReceive(NotificationCenter.default.publisher(for: SparkUsageCounter.didChangeNotification)) { _ in
                helpfulCount = SparkUsageCounter.count()
            }
            .onChange(of: vm.expandSponsorRequested) { wanted in
                if wanted { consumePendingSponsorExpand(reader) }
            }
            .onChange(of: expanded) { section in
                guard let section else { return }
                // 按需最小滚动：默认窗口高度足够时不把顶部品牌图标切掉半截，小窗口放不下时自动滚出完整卡片
                DispatchQueue.main.async {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        reader.scrollTo(section)
                    }
                }
            }
        }
    }

    private func consumePendingSponsorExpand(_ reader: ScrollViewProxy) {
        guard vm.expandSponsorRequested else { return }
        vm.expandSponsorRequested = false
        if expanded == .sponsor {
            reader.scrollTo(Disclosure.sponsor)
        } else {
            expanded = .sponsor
        }
    }

    private func toggle(_ section: Disclosure) {
        expanded = expanded == section ? nil : section
    }

    private func disclosureValue(_ section: Disclosure) -> Text {
        Text(expanded == section ? L("已展开", "Expanded") : L("已收起", "Collapsed"))
    }

    private func sponsor(_ image: NSImage) -> some View {
        let open = expanded == .sponsor
        return VStack(spacing: 0) {
            Button { toggle(.sponsor) } label: {
                HStack(spacing: 13) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.orange)
                        .frame(width: 42, height: 42)
                        .background(.orange.opacity(0.13), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(L("请作者喝杯咖啡", "Buy me a coffee")).font(.system(size: 15, weight: .semibold))
                            if helpfulCount > 0 {
                                Text(L("已完成 \(helpfulCount) 次操作", "\(helpfulCount) actions on this Mac"))
                                    .font(.caption.monospacedDigit().weight(.medium))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.12), in: Capsule())
                            }
                        }
                        Text(L("我用业余时间独立开发和维护闪点。所有功能免费，没有广告。",
                               "I build and maintain SparkDot in my spare time. All features are free and ad-free."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 5) {
                        Text(open ? L("收起", "Hide") : L("微信赞赏", "WeChat"))
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption.bold())
                    }
                    .font(.callout.weight(.medium)).fixedSize()
                    .padding(.horizontal, 12).frame(height: 29)
                    .background(.orange.opacity(0.15), in: Capsule())
                }
                .padding(.horizontal, 17).padding(.vertical, 15).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(open ? L("收起微信赞赏码", "Hide WeChat code") : L("微信赞赏", "Support via WeChat"))
            .accessibilityValue(disclosureValue(.sponsor))
            if open {
                Divider().padding(.horizontal, 17)
                VStack(spacing: 10) {
                    Text(L("如果闪点帮你省了时间，欢迎用微信请我喝杯咖啡。", "If SparkDot saves you time, scan with WeChat to buy me a coffee.")).font(.headline)
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                        .frame(width: 248, height: 248).background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel(L("作者的微信赞赏码", "Author’s WeChat support code"))
                    Text(L("微信昵称  Zed 咚咚锵", "WeChat name  Zed 咚咚锵"))
                        .font(.callout.weight(.medium))
                    Text(L("你的赞赏能帮我支付苹果开发者年费，也支持我继续改进闪点、开发新功能。",
                           "Your support helps me cover the Apple Developer Program fee, improve SparkDot and build new features."))
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Link(destination: Self.repo) {
                        HStack(spacing: 5) {
                            Image(systemName: "star.fill")
                                .font(.caption)
                                .foregroundStyle(.yellow)
                            Text(L("也欢迎去 GitHub 点颗 Star，谢谢你的支持", "A star on GitHub helps too. Thank you!"))
                            Image(systemName: "arrow.up.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.05), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }.padding(16)
            }
        }.settingsCard()
    }

    private var feedback: some View {
        let open = expanded == .feedback
        return VStack(alignment: .leading, spacing: 0) {
            Button { toggle(.feedback) } label: {
                row(FeedbackAction.heading, icon: "text.bubble", end: open ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(.plain)
            .accessibilityValue(disclosureValue(.feedback))
            if open {
                Text(L("GitHub 上的反馈会公开显示。想私下联系我，可以发邮件。",
                       "GitHub issues are public. You can also email me privately."))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 52).padding(.trailing, 16).padding(.bottom, 8)
                ForEach(FeedbackAction.allCases, id: \.self) { action in
                    HStack(spacing: 12) {
                        Button { action.open() } label: {
                            Label(action.title, systemImage: action.symbol)
                        }
                        .buttonStyle(.link).help(action.hint)
                        if action == .email {
                            Text(verbatim: FeedbackAction.address)
                                .foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .padding(.horizontal, 52)
                Spacer().frame(height: 12)
            }
        }
    }

    private func row(_ title: String, icon: String, end: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(width: 21)
                .foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text(title)
            Spacer()
            Image(systemName: end).font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }.padding(.horizontal, 19).frame(height: 45).contentShape(Rectangle())
    }

    @ViewBuilder private func link(_ title: String, icon: String, url: URL) -> some View {
        Divider().padding(.leading, 52)
        Link(destination: url) { row(title, icon: icon, end: "arrow.up.right") }
            .buttonStyle(.plain).foregroundStyle(.primary).help(url.absoluteString)
    }

    // 已发布版本的简短摘要，离线也能看。完整记录以 GitHub Releases 为准。
    private var changes: some View {
        VStack(alignment: .leading, spacing: 14) {
            note("1.5.0", date: "2026.12.31", text: L(
                "新增菜单栏收纳、加密超级剪贴板、截图离线自动打码与批量压图，全部功能免费开放。",
                "Added menu bar organizer, encrypted Clipboard Plus, offline auto redaction and batch image compression. All features are free."))
            note("1.3.10", date: "2026.12.21", text: L(
                "访达能识别新版 Pages、Numbers 和 Keynote，没装的应用会自动隐藏。",
                "Finder detects the latest Pages, Numbers and Keynote and hides apps you haven’t installed."))
            note("1.3.9", date: "2026.12.17", text: L(
                "截图、识字和翻译都能自定义快捷键。框选识字后可以直接复制。",
                "Customize shortcuts for screenshots, text recognition and translation. Copy recognized text right away."))
            Link(L("查看全部更新记录", "View all releases"), destination: UpdateChecker.releasesPageURL)
        }.padding(.leading, 52).padding(.trailing, 20).padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ version: String, date: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("v\(version)").fontWeight(.semibold)
                Text(verbatim: date).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
