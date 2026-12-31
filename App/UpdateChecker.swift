import Cocoa
import CryptoKit

struct ReleaseUpdateInfo {
    let version: String
    let releaseNotes: String
    let pageURL: URL
    let dmgURL: URL?
    let zipURL: URL?
    let zipFileName: String?
    let checksumsURL: URL?
}

/// 纯原生 URLSession GitHub Releases 更新检查与安全自更新器（零第三方依赖）
/// - 应用内直接下载 universal.zip（不带浏览器 quarantine 隔离标记），校验 SHA256SUMS.txt 与 codesign 后原地原子替换并重启
enum UpdateChecker {
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/leeue14/SparkDot/releases/latest")!
    static let latestReleaseWebURL = URL(string: "https://github.com/leeue14/SparkDot/releases/latest")!
    static let releasesAtomURL = URL(string: "https://github.com/leeue14/SparkDot/releases.atom")!
    static let mirrorStatsURL = URL(string: "https://leeue14.github.io/SparkDot/stats/downloads.json")!
    static let releasesPageURL = URL(string: "https://github.com/leeue14/SparkDot/releases")!
    static let downloadBaseURLString = "https://github.com/leeue14/SparkDot/releases/download"

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.5.0"
    }

    /// 检测当前 SparkDot 是否由 Homebrew Cask 管理（避免应用内替换导致 Homebrew 记录版本号错位）
    static func isManagedByHomebrew(
        caskroomDirs: [String] = ["/opt/homebrew/Caskroom/sparkdot", "/usr/local/Caskroom/sparkdot"]
    ) -> Bool {
        let fm = FileManager.default
        return caskroomDirs.contains { fm.fileExists(atPath: $0) }
    }

    /// 从 `codesign -dr -` 输出中提取签名证书固定锚点（自签名 certificate root 哈希或 Apple Developer Team OU）
    static func extractCertificateAnchor(from designatedRequirement: String) -> String? {
        let patterns = [
            #"certificate root\s*=\s*H"([0-9a-fA-F]{40,64})""#,
            #"certificate leaf\[subject\.OU\]\s*=\s*"?([A-Z0-9]{10})"?"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: designatedRequirement, range: NSRange(designatedRequirement.startIndex..., in: designatedRequirement)),
               match.numberOfRanges > 1,
               let r = Range(match.range(at: 1), in: designatedRequirement) {
                return String(designatedRequirement[r]).lowercased()
            }
        }
        return nil
    }

    /// 读取指定 .app 包的签名证书锚点（若为 ad-hoc 签名则返回 nil）
    static func signingCertificateAnchor(for appURL: URL) -> String? {
        let output = runSyncOutput("/usr/bin/codesign", ["-dr", "-", appURL.path])
        return extractCertificateAnchor(from: output)
    }

    /// 将 GitHub Release Markdown 清洗为干净的纯文本（去除 ##、**、代码块、链接语法，列表统一用 “· ” 开头）
    static func plainTextReleaseNotes(from markdown: String, isEnglish: Bool, maxLength: Int = 320) -> String {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        // 若包含中英双语分隔线 `---`，按当前界面语言优先选取对应语段
        let section: String
        if let sepRange = normalized.range(of: "\n---\n") {
            let zhPart = String(normalized[..<sepRange.lowerBound])
            let enPart = String(normalized[sepRange.upperBound...])
            section = isEnglish && !enPart.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? enPart : zhPart
        } else {
            section = normalized
        }

        var inCodeFence = false
        var outLines: [String] = []
        for rawLine in section.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence { continue }
            if trimmed.isEmpty { continue }

            // 仅在章节标题行命中安装命令/校验和小节时停止（避免误伤正文中提到 SHA-256 的更新说明）
            if trimmed.hasPrefix("#") {
                let lower = trimmed.lowercased()
                if lower.contains("快速安装") || lower.contains("校验和") || lower.contains("sha-256") || lower.contains("checksum") || lower.contains("quick install") {
                    break
                }
            }

            var line = trimmed
            // 去掉标题井号
            while line.hasPrefix("#") {
                line.removeFirst()
            }
            line = line.trimmingCharacters(in: .whitespaces)
            // 跳过纯版本大标题行（弹窗标题已展示版本号）
            if line.hasPrefix("闪点 · SparkDot v") || line.hasPrefix("SparkDot v") || line == "本次更新内容" || line == "English Summary" {
                continue
            }

            // 列表符号统一为 "· "
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = "· " + line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            }

            // 去除常见 Markdown 行内排版符号
            line = line.replacingOccurrences(of: "**", with: "")
            line = line.replacingOccurrences(of: "__", with: "")
            line = line.replacingOccurrences(of: "`", with: "")
            // 将 [文字](链接) 转为纯文字
            if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^\)]+\)"#) {
                let nsRange = NSRange(line.startIndex..., in: line)
                line = linkRegex.stringByReplacingMatches(in: line, range: nsRange, withTemplate: "$1")
            }

            line = line.trimmingCharacters(in: .whitespaces)
            if !line.isEmpty {
                outLines.append(line)
            }
        }

        let joined = outLines.joined(separator: "\n")
        if joined.count > maxLength {
            return String(joined.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        return joined
    }

    /// 语义化版本对比（支持带 v 前缀，如 "v1.10.0" > "1.2.0"）
    static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let rParts = parseSemver(remote)
        let lParts = parseSemver(local)
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    private static func parseSemver(_ raw: String) -> [Int] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        let core = cleaned.split(separator: "-").first.map(String.init) ?? cleaned
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }

    /// 从 SHA256SUMS.txt 中提取指定文件名对应的 64 位小写 SHA-256 哈希
    static func parseExpectedSHA256(from checksumsText: String, fileName: String) -> String? {
        for rawLine in checksumsText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            var name = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            if name == fileName, hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) {
                return hash
            }
        }
        return nil
    }

    /// 流式计算文件 SHA-256（小写 64 位十六进制）
    static func computeFileSHA256(at fileURL: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = (try? handle.read(upToCount: 256 * 1024)) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 从 GitHub `/releases/latest` 302 跳转后的最终 URL 中提取 Tag（如 `.../releases/tag/v1.3.7` -> `v1.3.7`）
    static func extractTag(fromReleaseRedirectURL url: URL?) -> String? {
        guard let url = url else { return nil }
        let comps = url.pathComponents
        guard let tagIdx = comps.firstIndex(of: "tag"), tagIdx + 1 < comps.count else {
            return nil
        }
        let raw = comps[tagIdx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : raw
    }

    /// 按固定发版命名规则构造某 Tag 对应的官方下载与校验地址（全部走 github.com，不经 api.github.com 限流）
    static func buildFallbackReleaseInfo(tag: String, releaseNotes: String = "") -> ReleaseUpdateInfo {
        let normalizedTag = tag.hasPrefix("v") || tag.hasPrefix("V") ? tag : "v\(tag)"
        let cleanVer = String(normalizedTag.dropFirst())
        let pageURL = URL(string: "https://github.com/leeue14/SparkDot/releases/tag/\(normalizedTag)") ?? releasesPageURL
        let zipName = "\(AppConfig.appName)-\(normalizedTag)-universal.zip"
        let dmgName = "\(AppConfig.appName)-\(normalizedTag)-universal.dmg"
        let zipURL = URL(string: "\(downloadBaseURLString)/\(normalizedTag)/\(zipName)")
        let dmgURL = URL(string: "\(downloadBaseURLString)/\(normalizedTag)/\(dmgName)")
        let sumsURL = URL(string: "\(downloadBaseURLString)/\(normalizedTag)/SHA256SUMS.txt")
        return ReleaseUpdateInfo(
            version: cleanVer,
            releaseNotes: releaseNotes,
            pageURL: pageURL,
            dmgURL: dmgURL,
            zipURL: zipURL,
            zipFileName: zipName,
            checksumsURL: sumsURL
        )
    }

    /// 从 GitHub `releases.atom` XML 中提取指定 Tag 对应的更新日志，并清洗为接近 Markdown 的文本供 `plainTextReleaseNotes` 消费
    static func extractReleaseNotesFromAtom(_ xml: String, tag: String) -> String {
        let normalizedTag = tag.hasPrefix("v") || tag.hasPrefix("V") ? tag : "v\(tag)"
        let entryParts = xml.components(separatedBy: "<entry>")
        for rawEntry in entryParts.dropFirst() {
            guard let endIdx = rawEntry.range(of: "</entry>")?.lowerBound else { continue }
            let entry = String(rawEntry[..<endIdx])
            let matchesTag = entry.contains("/releases/tag/\(normalizedTag)\"")
                || entry.contains("/\(normalizedTag)</id>")
            guard matchesTag else { continue }

            guard let contentStart = entry.range(of: "<content"),
                  let gtRange = entry[contentStart.upperBound...].range(of: ">"),
                  let contentEnd = entry[gtRange.upperBound...].range(of: "</content>") else {
                return ""
            }
            let escapedHTML = String(entry[gtRange.upperBound..<contentEnd.lowerBound])
            let html = decodeXMLEntities(escapedHTML)
            return convertReleaseHTMLToMarkdownLikeText(html)
        }
        return ""
    }

    private static func decodeXMLEntities(_ text: String) -> String {
        return text
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func convertReleaseHTMLToMarkdownLikeText(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "\r\n", with: "\n")
        // 先剔除 <pre>...</pre> 代码块，避免把 brew/shell 命令混入弹窗正文
        if let preRegex = try? NSRegularExpression(pattern: #"<pre\b[^>]*>[\s\S]*?</pre>"#, options: [.caseInsensitive]) {
            s = preRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\n")
        }
        if let hrRegex = try? NSRegularExpression(pattern: #"<hr\b[^>]*/?>"#, options: [.caseInsensitive]) {
            s = hrRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\n---\n")
        }
        if let hRegex = try? NSRegularExpression(pattern: #"<h[1-6]\b[^>]*>"#, options: [.caseInsensitive]) {
            s = hRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\n## ")
        }
        if let liRegex = try? NSRegularExpression(pattern: #"<li\b[^>]*>"#, options: [.caseInsensitive]) {
            s = liRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\n- ")
        }
        if let blockEndRegex = try? NSRegularExpression(pattern: #"</(?:p|div|h[1-6]|li|ul|ol|blockquote|tr)>|<br\s*/?>"#, options: [.caseInsensitive]) {
            s = blockEndRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\n")
        }
        if let tagRegex = try? NSRegularExpression(pattern: #"<[^>]+>"#) {
            s = tagRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        // 二次解码（Atom 中经常出现双重转义如 &amp;amp;）
        s = decodeXMLEntities(s)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func checkForUpdates(completion: @escaping (Result<ReleaseUpdateInfo?, Error>) -> Void) {
        var req = URLRequest(url: latestReleaseAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("SparkDot/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, error in
            if error == nil,
               let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tagName = json["tag_name"] as? String {
                let cleanVer = tagName.hasPrefix("v") || tagName.hasPrefix("V") ? String(tagName.dropFirst()) : tagName
                guard isVersion(cleanVer, newerThan: currentVersion) else {
                    DispatchQueue.main.async { completion(.success(nil)) }
                    return
                }

                let body = (json["body"] as? String) ?? ""
                let htmlURL = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesPageURL
                var dmgURL: URL?
                var zipURL: URL?
                var zipFileName: String?
                var checksumsURL: URL?

                if let assets = json["assets"] as? [[String: Any]] {
                    for asset in assets {
                        guard let name = asset["name"] as? String,
                              let dl = asset["browser_download_url"] as? String,
                              let u = URL(string: dl) else { continue }
                        if name.hasSuffix(".dmg"), dmgURL == nil {
                            dmgURL = u
                        } else if name.hasSuffix(".zip"), zipURL == nil {
                            zipURL = u
                            zipFileName = name
                        } else if name == "SHA256SUMS.txt", checksumsURL == nil {
                            checksumsURL = u
                        }
                    }
                }

                let info = ReleaseUpdateInfo(
                    version: cleanVer,
                    releaseNotes: body,
                    pageURL: htmlURL,
                    dmgURL: dmgURL,
                    zipURL: zipURL,
                    zipFileName: zipFileName,
                    checksumsURL: checksumsURL
                )
                DispatchQueue.main.async { completion(.success(info)) }
                return
            }

            // 通道 1 遇 403 共享节点限流或异常时，自动切到不走 API 的网页跳转 + Atom 兜底
            checkViaWebRedirectAndAtom(completion: completion)
        }.resume()
    }

    private static func checkViaWebRedirectAndAtom(completion: @escaping (Result<ReleaseUpdateInfo?, Error>) -> Void) {
        var req = URLRequest(url: latestReleaseWebURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        req.httpMethod = "HEAD"
        req.setValue("SparkDot/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { _, response, error in
            if error == nil,
               let http = response as? HTTPURLResponse, (200...399).contains(http.statusCode),
               let tag = extractTag(fromReleaseRedirectURL: http.url) {
                let cleanVer = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
                guard isVersion(cleanVer, newerThan: currentVersion) else {
                    DispatchQueue.main.async { completion(.success(nil)) }
                    return
                }
                fetchAtomNotes(forTag: tag) { notes in
                    let info = buildFallbackReleaseInfo(tag: tag, releaseNotes: notes)
                    DispatchQueue.main.async { completion(.success(info)) }
                }
                return
            }

            // 通道 2 仍不可达时，走官网 GitHub Pages CDN 静态快照兜底
            checkViaMirrorStats(completion: completion)
        }.resume()
    }

    private static func fetchAtomNotes(forTag tag: String, completion: @escaping (String) -> Void) {
        var req = URLRequest(url: releasesAtomURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        req.setValue("SparkDot/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, error in
            guard error == nil,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let xml = String(data: data, encoding: .utf8) else {
                completion("")
                return
            }
            completion(extractReleaseNotesFromAtom(xml, tag: tag))
        }.resume()
    }

    private static func checkViaMirrorStats(completion: @escaping (Result<ReleaseUpdateInfo?, Error>) -> Void) {
        var req = URLRequest(url: mirrorStatsURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        req.setValue("SparkDot/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, error in
            if error == nil,
               let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let latestTag = json["latest_version"] as? String,
               !latestTag.isEmpty {
                let cleanVer = latestTag.hasPrefix("v") || latestTag.hasPrefix("V") ? String(latestTag.dropFirst()) : latestTag
                guard isVersion(cleanVer, newerThan: currentVersion) else {
                    DispatchQueue.main.async { completion(.success(nil)) }
                    return
                }
                let info = buildFallbackReleaseInfo(tag: latestTag)
                DispatchQueue.main.async { completion(.success(info)) }
                return
            }

            let err = NSError(
                domain: "SparkDot.Update",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: L("无法连接更新服务，请稍后重试", "Cannot reach update server")]
            )
            DispatchQueue.main.async { completion(.failure(err)) }
        }.resume()
    }

    private static let updateLock = NSLock()
    private static var isUpdatingInProgress = false

    /// 应用内下载 universal.zip、严格校验 SHA-256 与代码签名、启动后台替换脚本并重启
    static func downloadAndInstallUpdate(
        _ info: ReleaseUpdateInfo,
        onProgress: @escaping (String) -> Void,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        updateLock.lock()
        if isUpdatingInProgress {
            updateLock.unlock()
            completion(.failure(NSError(domain: "SparkDot.Update", code: 10, userInfo: [NSLocalizedDescriptionKey: L("已有更新任务正在进行中，请稍候", "An update is already in progress")])))
            return
        }
        isUpdatingInProgress = true
        updateLock.unlock()

        func finishWith(_ result: Result<Void, Error>) {
            updateLock.lock()
            isUpdatingInProgress = false
            updateLock.unlock()
            completion(result)
        }

        guard let zipURL = info.zipURL, let zipFileName = info.zipFileName else {
            finishWith(.failure(NSError(domain: "SparkDot.Update", code: 1, userInfo: [NSLocalizedDescriptionKey: L("该版本缺少自动更新压缩包，请前往发布页下载", "No .zip archive found for this release")])))
            return
        }

        guard let sumsURL = info.checksumsURL else {
            finishWith(.failure(NSError(domain: "SparkDot.Update", code: 3, userInfo: [NSLocalizedDescriptionKey: L("该版本缺少 SHA-256 校验文件，已中止自动更新以保障安全", "Missing SHA-256 checksums file; update aborted for safety")])))
            return
        }

        let targetAppURL: URL = {
            let current = Bundle.main.bundleURL
            if current.pathExtension == "app", FileManager.default.isWritableFile(atPath: current.deletingLastPathComponent().path) {
                return current
            }
            return URL(fileURLWithPath: "/Applications/\(AppConfig.appName).app")
        }()

        guard FileManager.default.isWritableFile(atPath: targetAppURL.deletingLastPathComponent().path) else {
            finishWith(.failure(NSError(domain: "SparkDot.Update", code: 2, userInfo: [NSLocalizedDescriptionKey: L("当前用户对安装目录无写权限，请使用 Homebrew 或手动安装", "Install directory is not writable; please upgrade via Homebrew or manually")])))
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let workDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("sparkdot_self_update_\(UUID().uuidString)", isDirectory: true)

            func fail(_ msg: String, code: Int = -1) {
                try? fm.removeItem(at: workDir)
                DispatchQueue.main.async {
                    finishWith(.failure(NSError(domain: "SparkDot.Update", code: code, userInfo: [NSLocalizedDescriptionKey: msg])))
                }
            }

            do {
                try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            } catch {
                fail(error.localizedDescription)
                return
            }

            DispatchQueue.main.async { onProgress(L("正在下载 v\(info.version) 安装包…", "Downloading v\(info.version)…")) }
            let localZip = workDir.appendingPathComponent(zipFileName)
            guard downloadSync(from: zipURL, to: localZip) else {
                fail(L("下载安装包失败，请检查网络或稍后重试", "Failed to download update archive"))
                return
            }

            DispatchQueue.main.async { onProgress(L("正在校验 SHA-256 完整性…", "Verifying SHA-256 checksum…")) }
            let localSums = workDir.appendingPathComponent("SHA256SUMS.txt")
            guard downloadSync(from: sumsURL, to: localSums),
                  let sumsText = try? String(contentsOf: localSums, encoding: .utf8),
                  let expected = parseExpectedSHA256(from: sumsText, fileName: zipFileName),
                  let actual = computeFileSHA256(at: localZip),
                  actual == expected else {
                fail(L("安装包 SHA-256 校验失败，已中止更新以保障安全", "SHA-256 verification failed; update aborted"), code: 3)
                return
            }

            DispatchQueue.main.async { onProgress(L("正在解压并验证新版本…", "Extracting & verifying app…")) }
            let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
            try? fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            guard runSync("/usr/bin/ditto", ["-x", "-k", localZip.path, extractDir.path]) == 0 else {
                fail(L("解压更新包失败", "Failed to extract update archive"), code: 4)
                return
            }

            let newAppURL = extractDir.appendingPathComponent("\(AppConfig.appName).app")
            guard fm.fileExists(atPath: newAppURL.path) else {
                fail(L("更新包内未找到 \(AppConfig.appName).app", "App bundle not found inside archive"), code: 5)
                return
            }

            guard runSync("/usr/bin/codesign", ["--verify", "--deep", "--strict", newAppURL.path]) == 0 else {
                fail(L("新版本代码签名校验失败，已中止更新", "Code signature check failed; update aborted"), code: 6)
                return
            }

            // 同源证书锚点校验：若当前包使用固定代码签名证书，新包必须由同一张证书签名，防止安装包被调包
            if let currentAnchor = signingCertificateAnchor(for: targetAppURL) {
                let newAnchor = signingCertificateAnchor(for: newAppURL)
                guard newAnchor == currentAnchor else {
                    fail(L("新版本签名证书与当前应用不一致，已中止更新以保障安全", "New bundle signing certificate does not match current app; update aborted"), code: 7)
                    return
                }
            }

            // 写出独立后台替换脚本：等待主进程退出 → 原子替换 .app（失败自动回滚）→ 清理隔离并注册扩展 → 重新启动
            DispatchQueue.main.async { onProgress(L("即将替换并重启 \(L10n.brandName)…", "Installing & restarting \(L10n.brandName)…")) }
            let pid = ProcessInfo.processInfo.processIdentifier
            let scriptURL = workDir.appendingPathComponent("apply_update.sh")
            let script = """
            #!/usr/bin/env bash
            set -euo pipefail
            OLD_PID="$1"
            NEW_APP="$2"
            TARGET_APP="$3"
            WORK_DIR="$4"
            EXT_ID="$5"

            for _ in $(seq 1 50); do
                kill -0 "$OLD_PID" 2>/dev/null || break
                sleep 0.2
            done

            LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
            OLD_APPEX="${TARGET_APP}/Contents/PlugIns/SparkDotFinderSync.appex"
            if [ -d "$OLD_APPEX" ]; then
                pluginkit -e ignore -i "$EXT_ID" >/dev/null 2>&1 || true
                sleep 0.7
                pluginkit -r "$OLD_APPEX" >/dev/null 2>&1 || true
                [ -x "$LSREG" ] && "$LSREG" -u "$TARGET_APP" >/dev/null 2>&1 || true
                sleep 0.7
            fi

            BACKUP_APP="${TARGET_APP}.backup.$$"
            rm -rf "$BACKUP_APP"
            if [ -d "$TARGET_APP" ]; then
                mv "$TARGET_APP" "$BACKUP_APP"
            fi

            if ditto "$NEW_APP" "$TARGET_APP"; then
                rm -rf "$BACKUP_APP"
            else
                [ -d "$BACKUP_APP" ] && mv "$BACKUP_APP" "$TARGET_APP"
                exit 1
            fi

            xattr -cr "$TARGET_APP" 2>/dev/null || true
            [ -x "$LSREG" ] && "$LSREG" -f "$TARGET_APP" >/dev/null 2>&1 || true
            APPEX="${TARGET_APP}/Contents/PlugIns/SparkDotFinderSync.appex"
            if [ -d "$APPEX" ]; then
                sleep 0.4
                if ! pluginkit -m -v -i "$EXT_ID" | grep -Fq "$APPEX"; then
                    pluginkit -a "$APPEX" >/dev/null 2>&1 || true
                fi
                pluginkit -e use -i "$EXT_ID" >/dev/null 2>&1 || true
            fi

            open -a "$TARGET_APP"
            sleep 1
            rm -rf "$WORK_DIR"
            """
            do {
                try script.data(using: .utf8)?.write(to: scriptURL)
                try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
            } catch {
                fail(L("准备安装脚本失败：\(error.localizedDescription)", "Failed to stage installer script"))
                return
            }

            let launcher = Process()
            launcher.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
            launcher.arguments = [
                "/bin/bash",
                scriptURL.path,
                "\(pid)",
                newAppURL.path,
                targetAppURL.path,
                workDir.path,
                AppConfig.extensionBundleID
            ]
            launcher.standardOutput = FileHandle.nullDevice
            launcher.standardError = FileHandle.nullDevice
            do {
                try launcher.run()
            } catch {
                fail(L("启动安装器失败：\(error.localizedDescription)", "Failed to launch updater"))
                return
            }

            DispatchQueue.main.async {
                finishWith(.success(()))
            }
        }
    }

    private static func downloadSync(from url: URL, to destination: URL) -> Bool {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        req.setValue("SparkDot/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        URLSession.shared.downloadTask(with: req) { tempURL, response, error in
            defer { sem.signal() }
            guard error == nil,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let tempURL = tempURL else { return }
            try? FileManager.default.removeItem(at: destination)
            if (try? FileManager.default.moveItem(at: tempURL, to: destination)) != nil {
                ok = true
            }
        }.resume()
        sem.wait()
        return ok
    }

    private static func runSync(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus
        } catch {
            return -1
        }
    }

    private static func runSyncOutput(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        do {
            try p.run()
            p.waitUntilExit()
            let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return out + "\n" + err
        } catch {
            return ""
        }
    }
}
