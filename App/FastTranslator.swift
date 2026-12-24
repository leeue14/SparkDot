import Cocoa
import Foundation
import NaturalLanguage
#if canImport(SwiftUI)
import SwiftUI
#endif
#if canImport(Translation)
import Translation
#endif

enum FastTranslateTarget: String, CaseIterable {
    case auto = "auto"
    case zhHans = "zh-CN"
    case en = "en"
    case ja = "ja"

    var displayTitle: String {
        switch self {
        case .auto:   return L("自动互译", "Auto")
        case .zhHans: return L("译为中文", "To Chinese")
        case .en:     return L("译为英文", "To English")
        case .ja:     return L("译为日文", "To Japanese")
        }
    }
}

struct FastTranslationResult {
    let translatedBlocks: [String]
    let fullText: String
    let engineLabel: String
    let latencyMs: Int
    let isAppleOfflineAvailableToDownload: Bool
}

/// 免大模型、免 API Key 的极速翻译引擎：
/// - Tier 1 (macOS 26+ 且已装系统离线包): 苹果原生 Translation.framework，~50-150ms 100% 离线秒翻
/// - Tier 2 (零配置极速兜底): 复用持久连接的高速神经机器翻译（一次请求批量翻完所有块，~300-800ms）
enum FastTranslator {
    /// 复用 TCP/TLS/HTTP2 长连接，避免每次翻译重新握手
    private static let sharedSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        cfg.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: cfg)
    }()

    /// 判断输入文本是否以中文为主（用于自动中英互译）
    static func isMostlyChinese(_ text: String) -> Bool {
        var cjk = 0
        var latin = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                cjk += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) {
                latin += 1
            }
        }
        return cjk > 0 && cjk * 2 >= latin
    }

    static func resolveTargetCode(for text: String, preference: FastTranslateTarget) -> (googleCode: String, appleID: String, sourceAppleID: String) {
        let mostlyZH = isMostlyChinese(text)
        switch preference {
        case .auto:
            if mostlyZH {
                return ("en", "en", "zh-Hans")
            } else {
                return ("zh-CN", "zh-Hans", detectSourceAppleLanguage(for: text))
            }
        case .zhHans:
            return ("zh-CN", "zh-Hans", detectSourceAppleLanguage(for: text))
        case .en:
            return ("en", "en", mostlyZH ? "zh-Hans" : detectSourceAppleLanguage(for: text))
        case .ja:
            return ("ja", "ja", mostlyZH ? "zh-Hans" : detectSourceAppleLanguage(for: text))
        }
    }

    private static func detectSourceAppleLanguage(for text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let lang = recognizer.dominantLanguage {
            switch lang {
            case .simplifiedChinese:  return "zh-Hans"
            case .traditionalChinese: return "zh-Hant"
            case .japanese:           return "ja"
            case .korean:             return "ko"
            case .french:             return "fr"
            case .german:             return "de"
            case .spanish:            return "es"
            case .russian:            return "ru"
            default:                  return "en"
            }
        }
        return "en"
    }

    /// 批量极速翻译多个文字块（保持与 OCR 原图文字块一一对应）
    static func translateBlocks(
        _ blocks: [String],
        target: FastTranslateTarget = .auto,
        completion: @escaping (Result<FastTranslationResult, Error>) -> Void
    ) {
        let cleaned = blocks.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let nonEmpty = cleaned.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "SparkDot.Translate", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有可翻译的文字"])))
            }
            return
        }

        let joined = nonEmpty.joined(separator: "\n")
        let langPair = resolveTargetCode(for: joined, preference: target)
        let start = Date()

        #if canImport(Translation)
        if #available(macOS 26.0, *) {
            Task {
                let src = Locale.Language(identifier: langPair.sourceAppleID)
                let dst = Locale.Language(identifier: langPair.appleID)
                let avail = LanguageAvailability()
                let status = await avail.status(from: src, to: dst)
                if status == .installed {
                    do {
                        let session = TranslationSession(installedSource: src, target: dst)
                        let requests = cleaned.enumerated().map { idx, text in
                            TranslationSession.Request(sourceText: text.isEmpty ? " " : text, clientIdentifier: "\(idx)")
                        }
                        let responses = try await session.translations(from: requests)
                        var translated = Array(repeating: "", count: cleaned.count)
                        for resp in responses {
                            if let idStr = resp.clientIdentifier, let idx = Int(idStr), translated.indices.contains(idx) {
                                translated[idx] = cleaned[idx].isEmpty ? "" : resp.targetText
                            }
                        }
                        guard zip(cleaned, translated).allSatisfy({ $0.isEmpty || !$1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                            throw incompleteTranslation
                        }
                        let ms = Int(Date().timeIntervalSince(start) * 1000)
                        let res = FastTranslationResult(
                            translatedBlocks: translated,
                            fullText: translated.filter { !$0.isEmpty }.joined(separator: "\n"),
                            engineLabel: " Apple 离线翻译 · \(ms)ms",
                            latencyMs: ms,
                            isAppleOfflineAvailableToDownload: false
                        )
                        DispatchQueue.main.async { completion(.success(res)) }
                        return
                    } catch {
                        // 离线调用失败则自动回退高速在线神经翻译
                    }
                }
                let canDownload = (status == .supported)
                translateOnlineBatch(
                    cleanedBlocks: cleaned,
                    targetGoogleCode: langPair.googleCode,
                    start: start,
                    canDownloadApplePack: canDownload,
                    completion: completion
                )
            }
            return
        }
        #endif

        translateOnlineBatch(
            cleanedBlocks: cleaned,
            targetGoogleCode: langPair.googleCode,
            start: start,
            canDownloadApplePack: false,
            completion: completion
        )
    }

    /// 将文字块列表按字符数与行数上限切分成多个有序批次（绝不截断任何文本）
    static func splitIntoChunks(_ blocks: [String], maxChars: Int, maxItems: Int) -> [(startIndex: Int, blocks: [String])] {
        guard !blocks.isEmpty else { return [] }
        let safeMaxChars = max(64, maxChars)
        let safeMaxItems = max(1, maxItems)
        var chunks: [(startIndex: Int, blocks: [String])] = []
        var current: [String] = []
        var currentStart = 0
        var currentLen = 0

        for (idx, block) in blocks.enumerated() {
            let addLen = (current.isEmpty ? 0 : 1) + block.count
            if !current.isEmpty && (currentLen + addLen > safeMaxChars || current.count >= safeMaxItems) {
                chunks.append((startIndex: currentStart, blocks: current))
                current = [block]
                currentStart = idx
                currentLen = block.count
            } else {
                current.append(block)
                currentLen += addLen
            }
        }
        if !current.isEmpty {
            chunks.append((startIndex: currentStart, blocks: current))
        }
        return chunks
    }

    /// application/x-www-form-urlencoded 安全编码（正确转义 +、&、=、% 与换行）
    static func formURLEncoded(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    /// 将单个超长字符串按标点/空白拆分为不超过 maxChars 的片段，供备用引擎无截断翻译
    static func splitLongText(_ text: String, maxChars: Int) -> [String] {
        let safeMax = max(64, maxChars)
        guard text.count > safeMax else { return [text] }
        var parts: [String] = []
        var remaining = Substring(text)
        while remaining.count > safeMax {
            let cutIdx = remaining.index(remaining.startIndex, offsetBy: safeMax)
            let window = remaining[..<cutIdx]
            let splitPoint = window.lastIndex(where: { ".!?。！？;；,， ".contains($0) })
                .map { remaining.index(after: $0) }
                ?? cutIdx
            let piece = String(remaining[..<splitPoint]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { parts.append(piece) }
            remaining = remaining[splitPoint...]
        }
        let tail = String(remaining).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { parts.append(tail) }
        return parts.isEmpty ? [text] : parts
    }

    /// POST 分批并发极速翻译所有文字块（告别 GET URL 长度上限与 480 字截断，按原位精准回填）
    private static func translateOnlineBatch(
        cleanedBlocks: [String],
        targetGoogleCode: String,
        start: Date,
        canDownloadApplePack: Bool,
        completion: @escaping (Result<FastTranslationResult, Error>) -> Void
    ) {
        // 将每个块内部换行替换为空格，用顶级 \n 隔开块，确保按行精准还原每个块
        let normalizedBlocks = cleanedBlocks.map {
            $0.replacingOccurrences(of: "\r\n", with: " ")
              .replacingOccurrences(of: "\n", with: " ")
        }

        let chunks = splitIntoChunks(normalizedBlocks, maxChars: 1600, maxItems: 22)
        var finalBlocks = cleanedBlocks
        let lock = NSLock()
        let group = DispatchGroup()
        var gtxSucceededChunks = 0
        var fallbackSucceededChunks = 0
        var lastErrorMsg: String?

        for chunk in chunks {
            group.enter()
            requestGoogleGTXChunk(blocks: chunk.blocks, targetGoogleCode: targetGoogleCode) { gtxResult in
                if case .success(let translatedChunk) = gtxResult {
                    lock.lock()
                    for (offset, line) in translatedChunk.enumerated() {
                        let targetIdx = chunk.startIndex + offset
                        if targetIdx < finalBlocks.count {
                            finalBlocks[targetIdx] = line
                        }
                    }
                    gtxSucceededChunks += 1
                    lock.unlock()
                    group.leave()
                    return
                }

                // 单批 Google GTX 失败时，自动降级为 MyMemory 无截断分批兜底
                requestMyMemoryChunked(blocks: chunk.blocks, targetCode: targetGoogleCode) { mmResult in
                    lock.lock()
                    switch mmResult {
                    case .success(let translatedChunk):
                        for (offset, line) in translatedChunk.enumerated() {
                            let targetIdx = chunk.startIndex + offset
                            if targetIdx < finalBlocks.count {
                                finalBlocks[targetIdx] = line
                            }
                        }
                        fallbackSucceededChunks += 1
                    case .failure(let err):
                        lastErrorMsg = err.localizedDescription
                    }
                    lock.unlock()
                    group.leave()
                }
            }
        }

        group.notify(queue: .main) {
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            if gtxSucceededChunks + fallbackSucceededChunks == chunks.count {
                let engine = fallbackSucceededChunks > 0 && gtxSucceededChunks == 0
                    ? "⚡ 翻译 (备用) · \(ms)ms"
                    : "⚡ 翻译 · \(ms)ms"
                let fullText = finalBlocks.filter { !$0.isEmpty }.joined(separator: "\n")
                let res = FastTranslationResult(
                    translatedBlocks: finalBlocks,
                    fullText: fullText,
                    engineLabel: engine,
                    latencyMs: ms,
                    isAppleOfflineAvailableToDownload: canDownloadApplePack
                )
                completion(.success(res))
            } else {
                let detail = lastErrorMsg ?? L("翻译网络不可用，请检查网络或下载 Apple 离线语言包", "Translation network unavailable")
                completion(.failure(NSError(domain: "SparkDot.Translate", code: 4, userInfo: [NSLocalizedDescriptionKey: L("翻译失败：\(detail)", "Translation failed: \(detail)")])))
            }
        }
    }

    private static func requestGoogleGTXChunk(
        blocks: [String],
        targetGoogleCode: String,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetGoogleCode),
            URLQueryItem(name: "dt", value: "t")
        ]

        guard let url = components.url else {
            completion(.failure(NSError(domain: "SparkDot.Translate", code: 2, userInfo: [NSLocalizedDescriptionKey: "构造翻译请求失败"])))
            return
        }

        let payloadText = blocks.joined(separator: "\n")
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        req.httpBody = "q=\(formURLEncoded(payloadText))".data(using: .utf8)

        sharedSession.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let fullTranslated = parseGoogleGTXResponse(data) else {
                completion(.failure(NSError(domain: "SparkDot.Translate", code: 3, userInfo: [NSLocalizedDescriptionKey: "翻译响应异常"])))
                return
            }
            guard let mapped = alignTranslatedLines(fullTranslated, originals: blocks) else {
                // 多行批量翻译时翻译引擎可能自动合并或拆行：二分拆批重试，既保证逐块精准不错位，又不整页报失败
                if blocks.count > 1 {
                    let mid = blocks.count / 2
                    let leftBlocks = Array(blocks[..<mid])
                    let rightBlocks = Array(blocks[mid...])
                    let splitLock = NSLock()
                    let splitGroup = DispatchGroup()
                    var leftResult: Result<[String], Error>?
                    var rightResult: Result<[String], Error>?

                    splitGroup.enter()
                    requestGoogleGTXChunk(blocks: leftBlocks, targetGoogleCode: targetGoogleCode) { res in
                        splitLock.withLock { leftResult = res }
                        splitGroup.leave()
                    }
                    splitGroup.enter()
                    requestGoogleGTXChunk(blocks: rightBlocks, targetGoogleCode: targetGoogleCode) { res in
                        splitLock.withLock { rightResult = res }
                        splitGroup.leave()
                    }
                    splitGroup.notify(queue: .global(qos: .userInitiated)) {
                        if case .success(let l) = leftResult, case .success(let r) = rightResult {
                            completion(.success(l + r))
                        } else if case .failure(let err) = leftResult {
                            completion(.failure(err))
                        } else if case .failure(let err) = rightResult {
                            completion(.failure(err))
                        } else {
                            completion(.failure(incompleteTranslation))
                        }
                    }
                    return
                }
                completion(.failure(incompleteTranslation))
                return
            }
            completion(.success(mapped))
        }.resume()
    }

    /// MyMemory 备用接口（自动按 <= 420 字符分批并发翻译，彻底消除 480 字截断）
    private static func requestMyMemoryChunked(
        blocks: [String],
        targetCode: String,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        let subChunks = splitIntoChunks(blocks, maxChars: 420, maxItems: 6)
        var results = blocks
        let lock = NSLock()
        let group = DispatchGroup()
        var succeeded = 0
        var lastError: Error?

        for sub in subChunks {
            group.enter()
            let joined = sub.blocks.joined(separator: "\n")
            if sub.blocks.count == 1 && joined.count > 440 {
                // 单个超长块拆句分段翻译后拼接
                let pieces = splitLongText(joined, maxChars: 420)
                var translatedPieces = pieces
                let pieceGroup = DispatchGroup()
                var pieceOK = 0
                for (pIdx, piece) in pieces.enumerated() {
                    pieceGroup.enter()
                    requestMyMemorySingle(text: piece, targetCode: targetCode) { r in
                        lock.lock()
                        if case .success(let t) = r {
                            translatedPieces[pIdx] = t
                            pieceOK += 1
                        } else if case .failure(let e) = r {
                            lastError = e
                        }
                        lock.unlock()
                        pieceGroup.leave()
                    }
                }
                pieceGroup.notify(queue: .global(qos: .userInitiated)) {
                    lock.lock()
                    if pieceOK == pieces.count {
                        results[sub.startIndex] = translatedPieces.joined()
                        succeeded += 1
                    }
                    lock.unlock()
                    group.leave()
                }
            } else {
                requestMyMemorySingle(text: joined, targetCode: targetCode) { r in
                    switch r {
                    case .success(let translated):
                        if let mapped = alignTranslatedLines(translated, originals: sub.blocks) {
                            lock.lock()
                            for (offset, line) in mapped.enumerated() {
                                let idx = sub.startIndex + offset
                                if idx < results.count { results[idx] = line }
                            }
                            succeeded += 1
                            lock.unlock()
                            group.leave()
                            return
                        }
                        // MyMemory 常把多行换行合成空格，单批超 1 行对不上时自动回退逐行单块请求
                        if sub.blocks.count > 1 {
                            var singleTranslated = sub.blocks
                            var singleOK = 0
                            var singleErr: Error?
                            let singleGroup = DispatchGroup()
                            for (offset, text) in sub.blocks.enumerated() {
                                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    lock.lock()
                                    singleOK += 1
                                    lock.unlock()
                                    continue
                                }
                                singleGroup.enter()
                                requestMyMemorySingle(text: text, targetCode: targetCode) { sr in
                                    lock.lock()
                                    switch sr {
                                    case .success(let t):
                                        singleTranslated[offset] = t.trimmingCharacters(in: .whitespacesAndNewlines)
                                        singleOK += 1
                                    case .failure(let e):
                                        singleErr = e
                                    }
                                    lock.unlock()
                                    singleGroup.leave()
                                }
                            }
                            singleGroup.notify(queue: .global(qos: .userInitiated)) {
                                lock.lock()
                                if singleOK == sub.blocks.count {
                                    for (offset, line) in singleTranslated.enumerated() {
                                        let idx = sub.startIndex + offset
                                        if idx < results.count { results[idx] = line }
                                    }
                                    succeeded += 1
                                } else {
                                    lastError = singleErr ?? incompleteTranslation
                                }
                                lock.unlock()
                                group.leave()
                            }
                            return
                        }
                        lock.lock()
                        lastError = incompleteTranslation
                        lock.unlock()
                        group.leave()
                    case .failure(let err):
                        lock.lock()
                        lastError = err
                        lock.unlock()
                        group.leave()
                    }
                }
            }
        }

        group.notify(queue: .global(qos: .userInitiated)) {
            if succeeded == subChunks.count {
                completion(.success(results))
            } else {
                completion(.failure(lastError ?? NSError(domain: "SparkDot.Translate", code: 4, userInfo: [NSLocalizedDescriptionKey: "备用翻译请求失败"])))
            }
        }
    }

    /// 检测文本的 MyMemory 源语言码；若与目标语种相同则无需发跨语种请求（避免 MyMemory 返回 403）
    static func detectMyMemorySourceCode(for text: String, targetCode: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let lang = recognizer.dominantLanguage {
            switch lang {
            case .simplifiedChinese: return "zh-CN"
            case .traditionalChinese: return "zh-TW"
            case .english: return "en"
            case .japanese: return "ja"
            case .korean: return "ko"
            case .french: return "fr"
            case .german: return "de"
            case .spanish: return "es"
            case .russian: return "ru"
            case .portuguese: return "pt"
            case .italian: return "it"
            default: break
            }
        }
        return isMostlyChinese(text) ? "zh-CN" : "en"
    }

    private static func requestMyMemorySingle(
        text: String,
        targetCode: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let sourceCode = detectMyMemorySourceCode(for: text, targetCode: targetCode)
        // 源语言与目标语言相同时直接返回原文，避免 MyMemory 403 同语种报错导致整页失败
        if sourceCode.lowercased() == targetCode.lowercased()
            || (sourceCode.lowercased().hasPrefix("zh") && targetCode.lowercased().hasPrefix("zh")) {
            completion(.success(text))
            return
        }
        let pair = "\(sourceCode)|\(targetCode)"
        var components = URLComponents(string: "https://api.mymemory.translated.net/get")!
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: pair)
        ]
        guard let url = components.url else {
            completion(.failure(NSError(domain: "SparkDot.Translate", code: 3, userInfo: [NSLocalizedDescriptionKey: "构造备用翻译请求失败"])))
            return
        }

        sharedSession.dataTask(with: url) { data, response, error in
            if let error {
                completion(.failure(error))
            } else if let http = response as? HTTPURLResponse, let data,
                      let text = parseBackupTranslation(data, httpStatus: http.statusCode) {
                completion(.success(text))
            } else {
                completion(.failure(incompleteTranslation))
            }
        }.resume()
    }

    private static var incompleteTranslation: NSError {
        NSError(domain: "SparkDot.Translate", code: 5, userInfo: [
            NSLocalizedDescriptionKey: L("未收到完整译文，请重试", "Incomplete translation. Please retry.")
        ])
    }

    static func parseBackupTranslation(_ data: Data, httpStatus: Int) -> String? {
        guard (200...299).contains(httpStatus),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = json["responseStatus"],
              String(describing: status) == "200",
              let response = json["responseData"] as? [String: Any],
              let text = response["translatedText"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    static func parseGoogleGTXResponse(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            return nil
        }
        var out = ""
        for item in segments {
            if let pair = item as? [Any], let piece = pair.first as? String {
                out += piece
            }
        }
        return out.isEmpty ? nil : out
    }

    // 不把缺行的结果错贴到后续原文上，也不把原文当成已翻译的内容。
    static func alignTranslatedLines(_ fullTranslated: String, originals: [String]) -> [String]? {
        let text = fullTranslated.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if originals.count == 1 { return [text] }
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let indices = originals.indices.filter { !originals[$0].isEmpty }
        let translated = lines.filter { !$0.isEmpty }
        guard indices.count == translated.count else { return nil }
        var result = originals
        for (i, line) in zip(indices, translated) { result[i] = line }
        return result
    }

    /// 触发系统官方的 Apple 离线翻译语言包下载面板（macOS 15+）
    static func triggerAppleOfflineDownload(from hostWindow: NSWindow?, onPrepared: @escaping (Bool) -> Void) {
        #if canImport(SwiftUI) && canImport(Translation)
        if #available(macOS 15.0, *) {
            DispatchQueue.main.async {
                let installerView = AppleLanguageDownloadBridgeView(onFinished: onPrepared)
                let host = NSHostingController(rootView: installerView)
                let sheetWin = NSWindow(contentViewController: host)
                sheetWin.title = L("启用 Apple 离线翻译包", "Enable Apple Offline Translation")
                sheetWin.setContentSize(NSSize(width: 340, height: 140))
                sheetWin.styleMask = [.titled, .closable]
                sheetWin.isReleasedWhenClosed = false
                sheetWin.center()
                sheetWin.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                _ = hostWindow
            }
            return
        }
        #endif
        onPrepared(false)
    }
}

#if canImport(SwiftUI) && canImport(Translation)
@available(macOS 15.0, *)
private struct AppleLanguageDownloadBridgeView: View {
    let onFinished: (Bool) -> Void
    @State private var config: TranslationSession.Configuration? = TranslationSession.Configuration(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "zh-Hans")
    )
    @State private var statusText = "正在向 macOS 请求下载中英离线翻译包…"

    var body: some View {
        VStack(spacing: 12) {
            Text(statusText)
                .font(.system(size: 13))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            Text(L("下载完成后，\(L10n.brandName) 截图翻译将自动切换为 50ms 本地纯离线瞬翻。", "Once downloaded, \(L10n.brandName) will translate offline locally in ~50ms."))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
        .frame(width: 340, height: 140)
        .translationTask(config) { session in
            do {
                try await session.prepareTranslation()
                await MainActor.run {
                    statusText = "✓ Apple 离线翻译语言包已就绪！"
                    onFinished(true)
                }
            } catch {
                await MainActor.run {
                    statusText = "已取消或无法下载：\(error.localizedDescription)"
                    onFinished(false)
                }
            }
        }
    }
}
#endif
