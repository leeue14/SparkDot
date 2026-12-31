import Combine
import Cocoa
import CryptoKit
import Foundation

/// 闪点 Pro 功能清单（单仓单包，所有 Pro 入口统一经过 ProGate）
enum ProFeature: String, CaseIterable {
    case menuBarOrganizer
    case superClipboard
    case recentFiles
    case scrollCapture
    case autoRedaction
    case batchImage

    /// 当前首发版本是否对外展示该功能的界面入口
    var isVisibleInCurrentRelease: Bool {
        switch self {
        case .scrollCapture:
            return ProGate.scrollCaptureVisible
        case .recentFiles:
            return ProGate.recentFilesVisible
        case .menuBarOrganizer, .superClipboard, .autoRedaction, .batchImage:
            return true
        }
    }

    var symbolName: String {
        switch self {
        case .menuBarOrganizer: return "menubar.rectangle"
        case .superClipboard:   return "doc.on.clipboard.fill"
        case .recentFiles:      return "clock.arrow.circlepath"
        case .scrollCapture:    return "arrow.down.to.line.compact"
        case .autoRedaction:    return "eye.slash.fill"
        case .batchImage:       return "photo.stack.fill"
        }
    }

    var displayTitle: String {
        switch self {
        case .menuBarOrganizer: return L("菜单栏图标收纳", "Menu Bar Organizer")
        case .superClipboard:   return L("超级剪贴板", "Clipboard Plus")
        case .recentFiles:      return L("最近文件", "Recent Files")
        case .scrollCapture:    return L("长截图", "Scrolling Capture")
        case .autoRedaction:    return L("截图自动打码", "Auto Redaction")
        case .batchImage:       return L("批量处理图片", "Batch Image Processing")
        }
    }

    var summaryText: String {
        switch self {
        case .menuBarOrganizer:
            return L("把放不下的顶部图标收进毛玻璃浮窗，悬停或快捷键随叫随出", "Tuck extra menu bar icons into a clean floating tray")
        case .superClipboard:
            return L("本机 AES-256 加密保存图文与文件历史，支持直贴、提字与翻译联动", "Encrypted local history for text, images and files with instant paste")
        case .recentFiles:
            return L("快速检索近期导出文件并拖入聊天窗口或网页", "Find recent files and drag them directly into chats or webpages")
        case .scrollCapture:
            return L("滚动拼接多屏画面导出高清长图", "Capture scrolling content into a single stitched image")
        case .autoRedaction:
            return L("离线识别手机号、密钥、微信号、身份证与二维码，三种样式一键遮挡", "Detect phones, keys, IDs and QR codes locally before sharing")
        case .batchImage:
            return L("拖拽图片或整个文件夹批量压缩转格式，支持原位对比帘与清除定位信息", "Compress and convert folders of images with live before-and-after preview")
        }
    }
}

/// 客户端仅内置 32 字节 Ed25519 验签公钥（签发私钥离线保存在作者本机 SparkDotIssuer，绝不入库）
enum IssuerIdentity {
    static let publicKeyBase64 = "mvlmPU9CzNIQvgbjpEQjROn1hmXeS9z1IdWLO7EltYM="
    static let publicKey: Curve25519.Signing.PublicKey = {
        guard let raw = Data(base64Encoded: publicKeyBase64),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else {
            preconditionFailure("Invalid embedded Ed25519 public key")
        }
        return key
    }()
}

/// SPK1 离线激活码验签与智能提取（原生兼容 SPK1.<UUID>.<Base64> 与 SPK1-<UUID>.<Base64>）
enum OfflineLicense {
    struct VerifiedLicense: Equatable {
        let id: UUID
        let canonicalCode: String
    }

    private static let candidateRegex = try! NSRegularExpression(
        pattern: #"(?i)SPK1[.\-][0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}[.\-][A-Za-z0-9+/_=\-]{84,92}"#
    )

    static func payload(major: Int, id: UUID) -> Data {
        Data("\(AppConfig.appBundleID)|pro|\(major)|\(id.uuidString)".utf8)
    }

    static func decodeBase64Flexible(_ raw: String) -> Data? {
        var normalized = raw
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: normalized)
    }

    /// 校验单枚激活码字符串，通过后返回 UUID 与规范化存储串
    static func validate(
        _ rawValue: String,
        major: Int = ProGate.defaultMajorVersion,
        key: Curve25519.Signing.PublicKey = IssuerIdentity.publicKey
    ) -> VerifiedLicense? {
        guard major > 0 else { return nil }
        let trimSet = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "\"'`「」『』【】()[]<>，,。；;"))
        let cleaned = rawValue.trimmingCharacters(in: trimSet)
        guard cleaned.utf8.count >= 120, cleaned.utf8.count <= 256 else { return nil }

        let chars = Array(cleaned)
        guard chars.count >= 43 else { return nil }
        let prefix = String(chars[0..<4]).uppercased()
        let sep1 = chars[4]
        let sep2 = chars[41]
        guard prefix == "SPK1",
              sep1 == "." || sep1 == "-",
              sep2 == "." || sep2 == "-" else {
            return nil
        }

        let uuidString = String(chars[5..<41])
        let sigString = String(chars[42...])
        guard let id = UUID(uuidString: uuidString),
              let signature = decodeBase64Flexible(sigString),
              signature.count == 64,
              key.isValidSignature(signature, for: payload(major: major, id: id)) else {
            return nil
        }
        let canonical = "SPK1.\(id.uuidString).\(signature.base64EncodedString())"
        return VerifiedLicense(id: id, canonicalCode: canonical)
    }

    /// 从整段粘贴文本或剪贴板消息中提取第一枚通过 Ed25519 真实验签的激活码
    static func extractValidLicense(
        from text: String,
        major: Int = ProGate.defaultMajorVersion,
        key: Curve25519.Signing.PublicKey = IssuerIdentity.publicKey
    ) -> VerifiedLicense? {
        guard !text.isEmpty else { return nil }
        let bounded = text.count > 8192 ? String(text.prefix(8192)) : text
        if let direct = validate(bounded, major: major, key: key) {
            return direct
        }
        let nsRange = NSRange(bounded.startIndex..<bounded.endIndex, in: bounded)
        for match in candidateRegex.matches(in: bounded, range: nsRange) {
            guard let range = Range(match.range, in: bounded) else { continue }
            if let verified = validate(String(bounded[range]), major: major, key: key) {
                return verified
            }
        }
        return nil
    }
}

/// 主程序写入 AppSupport 共享目录的脱敏授权状态快照（供沙盒内的 FinderSyncExt 只读同步去 PRO 标，不含激活码原文）
private struct SharedProStatusSnapshot: Codable, Equatable {
    let major: Int
    let kind: String
    let trialUntil: TimeInterval?
}

/// 统一 Pro 权限门禁、Ed25519 离线激活、本地 7 天免费试用与访达扩展状态同步
final class ProGate: ObservableObject {
    enum AccessState: Equatable {
        case free
        case trial(until: Date)
        case trialExpired
        case licensed(id: String)
    }

    enum ActivationError: LocalizedError, Equatable {
        case emptyCode
        case invalidCode
        case trialAlreadyUsed
        case storageFailed

        var errorDescription: String? {
            switch self {
            case .emptyCode:
                return L("请先粘贴激活码", "Paste your license code first")
            case .invalidCode:
                return L("激活码不完整或签名无效，请核对是否复制完整（SPK1 开头）", "Incomplete or invalid license code. Make sure the full SPK1 code is copied.")
            case .trialAlreadyUsed:
                return L("本机 7 天免费试用已使用过，请输入激活码解锁", "The 7-day free trial has already been used on this Mac.")
            case .storageFailed:
                return L("无法写入本机授权文件，请检查目录读写权限", "Could not save license file. Check folder permissions.")
            }
        }
    }

    static let trialDuration: TimeInterval = 7 * 86_400
    static let didChangeNotification = Notification.Name("SparkDot.ProGateDidChange")

    /// 付费门禁总开关：当前采用全功能免费开放 + 自愿赞赏路线（底层 Ed25519 验签与单测保留封存）
    static let licenseGateEnabled = false

    /// 首发阶段暂不下放长截图与最近文件界面入口（底层引擎与专项单测保留在仓库，后续版本打磨成熟后再开启）
    static let scrollCaptureVisible = false
    static let recentFilesVisible = false

    static var visibleFeatures: [ProFeature] {
        ProFeature.allCases.filter(\.isVisibleInCurrentRelease)
    }

    static var defaultMajorVersion: Int {
        if let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           let first = ver.split(separator: ".").first,
           let major = Int(first), major > 0 {
            return major
        }
        return 1
    }

    static var isRunningInAppExtension: Bool {
        let path = Bundle.main.bundlePath
        return path.hasSuffix(".appex") || Bundle.main.bundleIdentifier == AppConfig.extensionBundleID
    }

    /// 命令行单测进程（非 .app / .appex 包）自动隔离到进程临时目录，绝不污染本机真实试用或激活状态
    private static var isStandaloneTestBinary: Bool {
        let path = Bundle.main.bundlePath
        return !path.hasSuffix(".app") && !path.hasSuffix(".appex")
    }

    static let shared: ProGate = {
        if isStandaloneTestBinary {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("sparkdot-progate-test-\(getpid())", isDirectory: true)
            return ProGate(
                privateDirectory: root.appendingPathComponent("Private", isDirectory: true),
                sharedSupportDirectory: root.appendingPathComponent("Shared", isDirectory: true),
                isExtensionProcess: false
            )
        }
        return ProGate(
            privateDirectory: AppConfig.privateDirectoryURL,
            sharedSupportDirectory: AppConfig.appSupportDirectoryURL,
            isExtensionProcess: isRunningInAppExtension
        )
    }()

    let privateDirectory: URL
    let sharedSupportDirectory: URL
    let majorVersion: Int
    let publicKey: Curve25519.Signing.PublicKey
    let isExtensionProcess: Bool
    let licenseRequired: Bool
    private let nowProvider: () -> Date

    /// 主程序在启动时绑定独立解锁弹窗回调；测试环境下为空不阻塞
    var onLockedFeatureAttempt: ((ProFeature, (() -> Void)?) -> Void)?

    @Published private(set) var accessState: AccessState = .free

    private var expiryTimer: Timer?
    private var lastSyncedSnapshot: SharedProStatusSnapshot?
    private var lastExtensionCheckUptime: TimeInterval = 0
    private var lastExtensionStatusMTime: Date?

    private var licenseFileURL: URL {
        privateDirectory.appendingPathComponent("pro-v\(majorVersion).key")
    }

    private var trialFileURL: URL {
        privateDirectory.appendingPathComponent("pro-v\(majorVersion).trial")
    }

    var sharedStatusFileURL: URL {
        sharedSupportDirectory.appendingPathComponent("pro_status.json")
    }

    init(
        privateDirectory: URL,
        sharedSupportDirectory: URL,
        majorVersion: Int = ProGate.defaultMajorVersion,
        publicKey: Curve25519.Signing.PublicKey = IssuerIdentity.publicKey,
        isExtensionProcess: Bool = false,
        licenseRequired: Bool = ProGate.licenseGateEnabled,
        nowProvider: @escaping () -> Date = Date.init
    ) {
        self.privateDirectory = privateDirectory
        self.sharedSupportDirectory = sharedSupportDirectory
        self.majorVersion = max(1, majorVersion)
        self.publicKey = publicKey
        self.isExtensionProcess = isExtensionProcess
        self.licenseRequired = licenseRequired
        self.nowProvider = nowProvider
        if isExtensionProcess {
            reloadForExtensionIfNeeded(force: true)
        } else {
            refresh(notifyIfUnchanged: false)
        }
    }

    deinit {
        expiryTimer?.invalidate()
    }

    var isUnlocked: Bool {
        if !licenseRequired { return true }
        if isExtensionProcess {
            reloadForExtensionIfNeeded()
        } else if case .trial(let until) = accessState, nowProvider() >= until {
            refresh()
        }
        switch accessState {
        case .trial, .licensed:
            return true
        case .free, .trialExpired:
            return false
        }
    }

    var isPaid: Bool {
        if !licenseRequired { return false }
        if isExtensionProcess {
            reloadForExtensionIfNeeded()
        }
        if case .licensed = accessState { return true }
        return false
    }

    var isTrialActive: Bool {
        if !licenseRequired { return false }
        if case .trial(let until) = accessState {
            return nowProvider() < until
        }
        return false
    }

    var canStartTrial: Bool {
        if !licenseRequired { return false }
        if case .free = accessState { return true }
        return false
    }

    var showsProBadge: Bool {
        guard licenseRequired else { return false }
        return !isPaid
    }

    var shortLicenseID: String? {
        guard case .licensed(let id) = accessState else { return nil }
        let prefix = id.split(separator: "-").first.map(String.init) ?? String(id.prefix(8))
        return prefix.uppercased()
    }

    var trialRemainingText: String? {
        guard case .trial(let until) = accessState else { return nil }
        let remaining = until.timeIntervalSince(nowProvider())
        guard remaining > 0 else { return nil }
        let hours = Int(ceil(remaining / 3600))
        if hours >= 24 {
            let days = Int(ceil(remaining / 86_400))
            return L("试用剩余 \(days) 天", "\(days) days left in trial")
        }
        return L("试用剩余 \(max(1, hours)) 小时", "\(max(1, hours))h left in trial")
    }

    // MARK: - 状态计算、激活与 7 天试用

    private func evaluateAuthoritativeState(at now: Date) -> AccessState {
        if let rawCode = try? String(contentsOf: licenseFileURL, encoding: .utf8),
           let verified = OfflineLicense.validate(rawCode, major: majorVersion, key: publicKey) {
            return .licensed(id: verified.id.uuidString)
        }
        guard FileManager.default.fileExists(atPath: trialFileURL.path) else {
            return .free
        }
        guard let rawStart = try? String(contentsOf: trialFileURL, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
              let start = Double(rawStart),
              start > 0,
              start <= now.timeIntervalSince1970 + 300 else {
            return .trialExpired
        }
        let until = Date(timeIntervalSince1970: start + Self.trialDuration)
        return now < until ? .trial(until: until) : .trialExpired
    }

    func refresh(notifyIfUnchanged: Bool = false) {
        guard !isExtensionProcess else {
            reloadForExtensionIfNeeded(force: true)
            return
        }
        expiryTimer?.invalidate()
        expiryTimer = nil

        let now = nowProvider()
        let next = evaluateAuthoritativeState(at: now)
        let changed = (next != accessState)
        accessState = next
        syncSharedStatusSnapshot(for: next)

        if case .trial(let until) = next {
            let delay = max(0.2, until.timeIntervalSince(now))
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                self?.refresh()
            }
            RunLoop.main.add(timer, forMode: .common)
            expiryTimer = timer
        }

        if changed || notifyIfUnchanged {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    private func preparePrivateDirectory() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: privateDirectory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: privateDirectory.path)
    }

    private func writeAtomically(_ data: Data, to destination: URL, directory: URL, directoryMode: Int) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: directoryMode])
        if directoryMode == 0o700 {
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
        let tmp = directory.appendingPathComponent(".tmp-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        try data.write(to: tmp, options: .withoutOverwriting)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
        guard rename(tmp.path, destination.path) == 0 else {
            throw ActivationError.storageFailed
        }
    }

    @discardableResult
    func startTrial() -> Result<Date, ActivationError> {
        let now = nowProvider()
        guard evaluateAuthoritativeState(at: now) == .free else {
            refresh()
            return .failure(.trialAlreadyUsed)
        }
        do {
            try preparePrivateDirectory()
            let payload = Data(String(format: "%.3f", now.timeIntervalSince1970).utf8)
            try writeAtomically(payload, to: trialFileURL, directory: privateDirectory, directoryMode: 0o700)
            refresh(notifyIfUnchanged: true)
            let until = now.addingTimeInterval(Self.trialDuration)
            return .success(until)
        } catch {
            return .failure(.storageFailed)
        }
    }

    @discardableResult
    func activate(_ rawInput: String) -> Result<String, ActivationError> {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyCode)
        }
        guard let verified = OfflineLicense.extractValidLicense(from: trimmed, major: majorVersion, key: publicKey) else {
            return .failure(.invalidCode)
        }
        do {
            try preparePrivateDirectory()
            try writeAtomically(
                Data(verified.canonicalCode.utf8),
                to: licenseFileURL,
                directory: privateDirectory,
                directoryMode: 0o700
            )
            refresh(notifyIfUnchanged: true)
            return .success(verified.id.uuidString)
        } catch {
            return .failure(.storageFailed)
        }
    }

    /// 检测剪贴板内是否包含尚未在当前机器激活的有效 SPK1 激活码
    func detectClipboardLicense(from pasteboard: NSPasteboard = .general) -> OfflineLicense.VerifiedLicense? {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty,
              let verified = OfflineLicense.extractValidLicense(from: text, major: majorVersion, key: publicKey) else {
            return nil
        }
        if case .licensed(let currentID) = accessState,
           currentID.caseInsensitiveCompare(verified.id.uuidString) == .orderedSame {
            return nil
        }
        return verified
    }

    // MARK: - 主程序 -> FinderSyncExt 授权状态同步

    private func syncSharedStatusSnapshot(for state: AccessState) {
        let snapshot: SharedProStatusSnapshot
        if !licenseRequired {
            snapshot = SharedProStatusSnapshot(major: majorVersion, kind: "open", trialUntil: nil)
        } else {
            switch state {
            case .free:
                snapshot = SharedProStatusSnapshot(major: majorVersion, kind: "free", trialUntil: nil)
            case .trial(let until):
                snapshot = SharedProStatusSnapshot(major: majorVersion, kind: "trial", trialUntil: until.timeIntervalSince1970)
            case .trialExpired:
                snapshot = SharedProStatusSnapshot(major: majorVersion, kind: "trialExpired", trialUntil: nil)
            case .licensed:
                snapshot = SharedProStatusSnapshot(major: majorVersion, kind: "licensed", trialUntil: nil)
            }
        }
        let fm = FileManager.default
        if snapshot == lastSyncedSnapshot, fm.fileExists(atPath: sharedStatusFileURL.path) {
            return
        }
        guard let encoded = try? JSONEncoder().encode(snapshot) else { return }
        if (try? writeAtomically(encoded, to: sharedStatusFileURL, directory: sharedSupportDirectory, directoryMode: 0o755)) != nil {
            lastSyncedSnapshot = snapshot
        }
    }

    func reloadForExtensionIfNeeded(force: Bool = false) {
        let uptime = ProcessInfo.processInfo.systemUptime
        if !force, uptime - lastExtensionCheckUptime < 0.25 {
            if case .trial(let until) = accessState, nowProvider() >= until {
                accessState = .trialExpired
            }
            return
        }
        lastExtensionCheckUptime = uptime

        let url = sharedStatusFileURL
        let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
        if !force, mtime == lastExtensionStatusMTime {
            if case .trial(let until) = accessState, nowProvider() >= until {
                accessState = .trialExpired
            }
            return
        }
        lastExtensionStatusMTime = mtime

        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(SharedProStatusSnapshot.self, from: data),
              snapshot.major == majorVersion else {
            accessState = .free
            return
        }

        let now = nowProvider()
        switch snapshot.kind {
        case "licensed", "open":
            accessState = .licensed(id: "synced")
        case "trial":
            if let ts = snapshot.trialUntil {
                let until = Date(timeIntervalSince1970: ts)
                accessState = now < until ? .trial(until: until) : .trialExpired
            } else {
                accessState = .trialExpired
            }
        case "trialExpired":
            accessState = .trialExpired
        default:
            accessState = .free
        }
    }

    // MARK: - 统一静态门禁入口

    @discardableResult
    func checkFeatureAccess(
        _ feature: ProFeature,
        onUnlocked: (() -> Void)? = nil,
        onLocked: (() -> Void)? = nil
    ) -> Bool {
        if isUnlocked { return true }
        if let onLocked {
            onLocked()
        } else {
            onLockedFeatureAttempt?(feature, onUnlocked)
        }
        return false
    }

    static func isAvailable(_ feature: ProFeature) -> Bool {
        shared.isUnlocked
    }

    @discardableResult
    static func canUse(
        _ feature: ProFeature,
        onUnlocked: (() -> Void)? = nil,
        onLocked: (() -> Void)? = nil
    ) -> Bool {
        shared.checkFeatureAccess(feature, onUnlocked: onUnlocked, onLocked: onLocked)
    }

    static func menuTitle(_ title: String) -> String {
        shared.showsProBadge ? "\(title)  ·  PRO" : title
    }

    static func buttonTitle(_ title: String) -> String {
        shared.showsProBadge ? "\(title) PRO" : title
    }
}
