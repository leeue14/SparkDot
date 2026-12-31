import Cocoa
import SwiftUI

/// 剪贴板激活码自动检测与离线激活共享视图模型
final class ProUnlockViewModel: ObservableObject {
    let gate: ProGate
    @Published var feature: ProFeature?
    @Published var codeInput: String = ""
    @Published var feedbackMessage: String = ""
    @Published var feedbackIsSuccess: Bool = false
    @Published var detectedLicense: OfflineLicense.VerifiedLicense?

    var onUnlockedSuccess: (() -> Void)?

    init(gate: ProGate = .shared, feature: ProFeature? = nil) {
        self.gate = gate
        self.feature = feature
        refreshClipboardDetection()
    }

    var detectedShortID: String {
        guard let id = detectedLicense?.id.uuidString else { return "" }
        return String(id.prefix(8)).uppercased()
    }

    func refreshClipboardDetection(from pasteboard: NSPasteboard = .general) {
        detectedLicense = gate.detectClipboardLicense(from: pasteboard)
    }

    func unlockWithDetectedClipboard() {
        guard let detected = detectedLicense else { return }
        submitActivation(detected.canonicalCode)
    }

    func pasteAndActivate(from pasteboard: NSPasteboard = .general) {
        let trimmed = codeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            submitActivation(trimmed)
            return
        }
        guard let clip = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            feedbackIsSuccess = false
            feedbackMessage = L("剪贴板里还没有内容，请先复制 SPK1 开头的激活码", "Clipboard is empty. Copy your SPK1 license code first.")
            return
        }
        codeInput = clip
        submitActivation(clip)
    }

    func submitActivation(_ rawCode: String? = nil) {
        let target = (rawCode ?? codeInput).trimmingCharacters(in: .whitespacesAndNewlines)
        switch gate.activate(target) {
        case .success:
            codeInput = ""
            feedbackIsSuccess = true
            feedbackMessage = L("已成功激活 SparkDot Pro \(gate.majorVersion).x", "SparkDot Pro \(gate.majorVersion).x activated")
            refreshClipboardDetection()
            ToastHUD.shared.show(
                message: L("已激活 SparkDot Pro", "SparkDot Pro Activated"),
                subtitle: L("全部高级工具已永久解锁", "All \(gate.majorVersion).x Pro tools unlocked"),
                symbol: "checkmark.seal.fill",
                tint: .systemGreen,
                duration: 2.0
            )
            let callback = onUnlockedSuccess
            onUnlockedSuccess = nil
            callback?()
        case .failure(let err):
            feedbackIsSuccess = false
            feedbackMessage = err.localizedDescription
        }
    }

    func startFreeTrial() {
        switch gate.startTrial() {
        case .success:
            feedbackIsSuccess = true
            feedbackMessage = L("已开启 7 天免费试用", "7-day free trial started")
            ToastHUD.shared.show(
                message: L("已开启 7 天免费试用", "7-Day Free Trial Started"),
                subtitle: L("到期不会自动扣费，期间可体验全部高级工具", "No automatic charge when the trial ends"),
                symbol: "sparkles",
                tint: .systemGreen,
                duration: 2.2
            )
            let callback = onUnlockedSuccess
            onUnlockedSuccess = nil
            callback?()
        case .failure(let err):
            feedbackIsSuccess = false
            feedbackMessage = err.localizedDescription
        }
    }
}

/// 独立的「解锁 SparkDot Pro」窗口控制器（支持任意锁态入口唤起，解锁成功后自动续接原操作）
final class ProUnlockWindowController: NSObject, NSWindowDelegate {
    static let shared = ProUnlockWindowController()

    private var window: NSWindow?
    private let viewModel = ProUnlockViewModel()
    private var pendingContinuation: (() -> Void)?
    private var appActiveObserver: NSObjectProtocol?

    private override init() {
        super.init()
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.window?.isVisible == true else { return }
            self.viewModel.refreshClipboardDetection()
        }
    }

    deinit {
        if let obs = appActiveObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func present(for feature: ProFeature? = nil, onUnlocked: (() -> Void)? = nil) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.present(for: feature, onUnlocked: onUnlocked)
            }
            return
        }

        PreviewTools.shared.dismissQuickPanelIfVisible()

        pendingContinuation = onUnlocked
        viewModel.feature = feature
        viewModel.feedbackMessage = ""
        viewModel.feedbackIsSuccess = false
        viewModel.refreshClipboardDetection()
        viewModel.onUnlockedSuccess = { [weak self] in
            guard let self else { return }
            let next = self.pendingContinuation
            self.pendingContinuation = nil
            self.window?.close()
            if let next {
                DispatchQueue.main.async { next() }
            }
        }

        let targetScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
        let area = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 520
        let height: CGFloat = 516

        if let existing = window {
            existing.title = L("解锁 SparkDot Pro", "Unlock SparkDot Pro")
            if !existing.isVisible {
                let rect = NSRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height).integral
                existing.setFrame(rect, display: true)
            }
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rect = NSRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height).integral
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = L("解锁 SparkDot Pro", "Unlock SparkDot Pro")
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = NSHostingView(
            rootView: ProUnlockModalView(vm: viewModel) { [weak win] in
                win?.close()
            }
        )
        win.setContentSize(NSSize(width: width, height: height))
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        viewModel.refreshClipboardDetection()
    }

    func windowWillClose(_ notification: Notification) {
        pendingContinuation = nil
        viewModel.codeInput = ""
        viewModel.feedbackMessage = ""
    }
}

/// 独立解锁弹窗视图
struct ProUnlockModalView: View {
    @ObservedObject var vm: ProUnlockViewModel
    @ObservedObject private var gate: ProGate
    let onClose: () -> Void

    init(vm: ProUnlockViewModel, onClose: @escaping () -> Void) {
        self.vm = vm
        self.gate = vm.gate
        self.onClose = onClose
    }

    private var subtitleText: String {
        if let feature = vm.feature {
            return L("解锁「\(feature.displayTitle)」及 \(gate.majorVersion).x 全部高级工具，纯本机运行",
                     "Unlock \(feature.displayTitle) and all \(gate.majorVersion).x Pro tools offline")
        }
        return L("一次买断 \(gate.majorVersion).x 全部高级工具，纯本机离线运行，无订阅负担",
                 "One-time unlock for all \(gate.majorVersion).x Pro tools. Runs 100% locally with no subscription.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部品牌区
            HStack(spacing: 13) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("SparkDot Pro")
                            .font(.system(size: 19, weight: .semibold))
                        statusBadge
                    }
                    Text(subtitleText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            // 剪贴板激活码一键解锁横幅
            if vm.detectedLicense != nil && !gate.isPaid {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("已识别到剪贴板中的有效激活码", "Valid license code detected in clipboard"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(L("编号 \(vm.detectedShortID)… 可直接离线解锁", "ID \(vm.detectedShortID)… ready for offline unlock"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("一键解锁", "Unlock Now")) {
                        vm.unlockWithDetectedClipboard()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(Color.green.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.green.opacity(0.28), lineWidth: 0.8)
                )
            }

            // 首发四项主打 PRO 功能清单
            VStack(spacing: 8) {
                ForEach(ProGate.visibleFeatures, id: \.rawValue) { item in
                    let highlighted = (vm.feature == item)
                    HStack(alignment: .center, spacing: 11) {
                        Image(systemName: item.symbolName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(highlighted ? Color.white : Color.accentColor)
                            .frame(width: 30, height: 30)
                            .background(
                                highlighted ? Color.accentColor : Color.accentColor.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayTitle)
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(item.summaryText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(
                        highlighted ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.035),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
            }

            Divider()

            // 激活输入区
            if gate.isPaid {
                HStack {
                    Label(
                        L("当前设备已激活 SparkDot Pro \(gate.majorVersion).x", "SparkDot Pro \(gate.majorVersion).x is active on this Mac"),
                        systemImage: "checkmark.seal.fill"
                    )
                    .foregroundStyle(.green)
                    .font(.callout.weight(.medium))
                    Spacer()
                    Button(L("完成", "Done"), action: onClose)
                        .buttonStyle(.borderedProminent)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField(
                            L("粘贴 SPK1 开头的离线激活码", "Paste offline license code starting with SPK1"),
                            text: $vm.codeInput
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                        .onSubmit { vm.submitActivation() }

                        Button(
                            vm.codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? L("粘贴并激活", "Paste & Activate")
                                : L("离线激活", "Activate")
                        ) {
                            vm.pasteAndActivate()
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !vm.feedbackMessage.isEmpty {
                        Text(vm.feedbackMessage)
                            .font(.caption)
                            .foregroundStyle(vm.feedbackIsSuccess ? .green : .orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(alignment: .center, spacing: 10) {
                    Text(L("换机或重装后用原码直接离线激活，无需联网", "Reinstall or switch Macs anytime with the same offline code"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if gate.canStartTrial {
                        Button(L("免费试用 7 天", "Try Free for 7 Days")) {
                            vm.startFreeTrial()
                        }
                    } else {
                        Button(L("稍后", "Later"), action: onClose)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear { vm.refreshClipboardDetection() }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch gate.accessState {
        case .licensed:
            Text(L("已激活", "Active"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.green.opacity(0.14), in: Capsule())
        case .trial:
            if let rem = gate.trialRemainingText {
                Text(rem)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Color.blue.opacity(0.13), in: Capsule())
            }
        case .trialExpired:
            Text(L("试用已结束", "Trial ended"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.orange.opacity(0.14), in: Capsule())
        case .free:
            Text(L("可免费试用 7 天", "7-day free trial"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.primary.opacity(0.07), in: Capsule())
        }
    }
}

/// 嵌入设置页（「关于闪点」页顶部）的离线激活与授权状态管理卡片
struct ProLicenseSettingsCard: View {
    @ObservedObject private var gate = ProGate.shared
    @StateObject private var vm = ProUnlockViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: gate.isPaid ? "checkmark.seal.fill" : "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(gate.isPaid ? Color.green : Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background(
                        (gate.isPaid ? Color.green : Color.accentColor).opacity(0.13),
                        in: Circle()
                    )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("SparkDot Pro")
                            .font(.system(size: 15, weight: .semibold))
                        statusPill
                    }
                    Text(statusSubtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if gate.canStartTrial {
                    Button(L("免费试用 7 天", "Try 7 Days Free")) {
                        vm.startFreeTrial()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if !gate.isPaid {
                if vm.detectedLicense != nil {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundStyle(.green)
                        Text(L("剪贴板中检测到有效激活码（\(vm.detectedShortID)…）",
                               "Valid license detected in clipboard (\(vm.detectedShortID)…)"))
                            .font(.callout)
                        Spacer()
                        Button(L("一键解锁", "Unlock Now")) {
                            vm.unlockWithDetectedClipboard()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                HStack(spacing: 8) {
                    TextField(
                        L("粘贴 SPK1 开头的离线激活码", "Paste offline license code starting with SPK1"),
                        text: $vm.codeInput
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5, design: .monospaced))
                    .onSubmit { vm.submitActivation() }

                    Button(
                        vm.codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? L("粘贴并激活", "Paste & Activate")
                            : L("离线激活", "Activate")
                    ) {
                        vm.pasteAndActivate()
                    }
                }

                if !vm.feedbackMessage.isEmpty {
                    Text(vm.feedbackMessage)
                        .font(.caption)
                        .foregroundStyle(vm.feedbackIsSuccess ? .green : .orange)
                }
            }
        }
        .padding(16)
        .settingsCard()
        .onAppear { vm.refreshClipboardDetection() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            vm.refreshClipboardDetection()
        }
    }

    private var statusSubtitle: String {
        switch gate.accessState {
        case .licensed:
            if let shortID = gate.shortLicenseID {
                return L("已离线买断激活 \(gate.majorVersion).x 全部高级工具（编号 \(shortID)）",
                         "All \(gate.majorVersion).x Pro tools unlocked offline (ID \(shortID))")
            }
            return L("已离线买断激活 \(gate.majorVersion).x 全部高级工具",
                     "All \(gate.majorVersion).x Pro tools unlocked offline")
        case .trial(let until):
            let dateStr = until.formatted(date: .abbreviated, time: .shortened)
            return L("试用期内可使用全部高级工具，截止 \(dateStr)，到期不自动扣费",
                     "All Pro tools open until \(dateStr). No automatic charge.")
        case .trialExpired:
            return L("7 天免费试用已结束，输入离线激活码即可永久解锁 \(gate.majorVersion).x 高级工具",
                     "7-day trial ended. Enter your offline license code to unlock \(gate.majorVersion).x Pro tools.")
        case .free:
            return L("包含菜单栏收纳、超级剪贴板、自动打码与批量处理图片，支持本机离线激活",
                     "Includes Menu Bar Organizer, Clipboard Plus, Auto Redaction and Batch Images.")
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch gate.accessState {
        case .licensed:
            Text(L("已激活 · \(gate.majorVersion).x", "Activated · \(gate.majorVersion).x"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.green.opacity(0.14), in: Capsule())
        case .trial:
            if let text = gate.trialRemainingText {
                Text(text)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Color.blue.opacity(0.13), in: Capsule())
            }
        case .trialExpired:
            Text(L("试用已结束", "Trial ended"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.orange.opacity(0.14), in: Capsule())
        case .free:
            Text(L("未激活", "Not activated"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.primary.opacity(0.07), in: Capsule())
        }
    }
}
