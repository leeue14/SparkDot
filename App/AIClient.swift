import Cocoa
import Foundation

enum AITaskKind: String {
    case translate = "translate"
    case explain = "explain"
    case toMarkdown = "toMarkdown"
    case summarize = "summarize"
    case batchRename = "batchRename"

    var title: String {
        switch self {
        case .translate:   return L("AI 翻译", "AI Translate")
        case .explain:     return L("AI 解释", "AI Explain")
        case .toMarkdown:  return L("转 Markdown", "To Markdown")
        case .summarize:   return L("AI 总结", "AI Summary")
        case .batchRename: return L("AI 智能重命名", "AI Smart Rename")
        }
    }

    var sfSymbol: String {
        switch self {
        case .translate:   return "character.book.closed"
        case .explain:     return "lightbulb.max"
        case .toMarkdown:  return "text.badge.checkmark"
        case .summarize:   return "sparkles.rectangle.stack"
        case .batchRename: return "pencil.and.sparkles"
        }
    }

    var systemPrompt: String {
        let en = L10n.isEnglish
        switch self {
        case .translate:
            return en ? """
            You are an accurate, natural bilingual translator.
            Rules:
            1. Translate non-English input into natural English; translate English input into natural Simplified Chinese.
            2. Preserve code identifiers, CLI commands, file paths, API names, and Markdown formatting.
            3. Output only the translation without filler.
            """ : """
            你是精准、地道的技术与日常双语翻译助手。
            规则：
            1. 如果输入主要是外文（英文/日文/韩文等），翻译成自然流畅的简体中文；如果输入主要是中文，翻译成自然地道的英文。
            2. 保留代码标识符、命令行、路径、API 名称、专有名词及原有的 Markdown 结构。
            3. 直接输出译文，不要寒暄或添加多余解释。
            """
        case .explain:
            return en ? """
            You are a senior software engineer and technical advisor. Reply in concise, actionable English.
            Rules:
            1. For error logs / stack traces: state the root cause in one sentence, then give direct debugging steps or fix commands.
            2. For code / configs / commands: explain what it does, key options, and caveats.
            3. For UI screenshots or text snippets: summarize meaning and practical next actions.
            4. Keep it crisp and use short bullet lists or code blocks.
            """ : """
            你是资深全栈工程师与技术文档顾问，用简体中文回答，力求直接、准确、可落地。
            规则：
            1. 如果内容是报错日志/堆栈：先用一句话点出根因，再给出最可能的排查步骤或直接可用的修复命令。
            2. 如果内容是代码片段/配置/命令：简明说明它的作用、关键参数和潜在风险点。
            3. 如果内容是英文界面/文章段落：用清晰易懂的中文概括核心含义与操作建议。
            4. 避免冗长废话，善用短列表与代码块。
            """
        case .toMarkdown:
            return en ? """
            You convert messy OCR text or screenshots faithfully into clean Markdown.
            Rules:
            1. Turn tables into standard Markdown tables, code/logs into fenced code blocks, and fix broken OCR line wraps.
            2. Never invent facts not present in the source.
            3. Output only the formatted Markdown.
            """ : """
            你是文档排版专家，负责将零散的截图识别文本（或图片内容）忠实整理为干净、标准的 Markdown。
            规则：
            1. 表格内容还原为标准 Markdown 表格；代码或终端日志包裹为带语言标记的围栏代码块；普通段落修复 OCR 造成的异常断行。
            2. 严禁编造原文中不存在的信息，仅修正明显的 OCR 断行与排版问题。
            3. 直接输出整理后的 Markdown，不要添加额外说明。
            """
        case .summarize:
            return en ? """
            You provide concise structured summaries in English:
            1. Start with a one-sentence overview of what the file/folder is.
            2. List 3–6 crisp bullet points covering key takeaways, data, or modules.
            3. Highlight risks, TODOs, or errors at the end if any exist.
            """ : """
            你是高效的信息提炼助手，请用简体中文对提供的文件或目录内容输出结构化速览：
            1. 第一行用一句话说清它是什么、解决什么问题。
            2. 用 3~6 条简短要点列出核心内容、关键数据/结论或主要模块。
            3. 如有待办事项、风险或明显报错，在最后单列提示。
            4. 保持克制简洁，不空泛套话。
            """
        case .batchRename:
            return """
            You are a file naming expert. Based on original filenames and content previews, propose clean, concise new filenames.
            Strict rules:
            1. Output ONLY a valid JSON array of strings with the exact same length and order as the inputs.
            2. Strictly preserve each file's original extension (.pdf, .png, .md, etc.).
            3. Keep names concise (6–28 chars) with clear topic/date keywords when available.
            4. Never include / \\ : * ? " < > | or newlines.
            5. If content is insufficient, keep the original filename.
            6. Output only the JSON array itself.
            """
        }
    }
}

struct AIChatMessage {
    let role: String // "user" | "assistant"
    let text: String
    let imageDataURI: String?

    init(role: String, text: String, imageDataURI: String? = nil) {
        self.role = role
        self.text = text
        self.imageDataURI = imageDataURI
    }
}

struct AIConnectionTestResult {
    let success: Bool
    let latencyMs: Int
    let message: String
}

/// 支持取消的流式会话句柄
final class AIStreamHandle {
    private var cancelClosure: (() -> Void)?
    private let lock = NSLock()
    private var cancelled = false

    init(cancel: @escaping () -> Void) {
        self.cancelClosure = cancel
    }

    func cancel() {
        lock.lock()
        guard !cancelled else {
            lock.unlock()
            return
        }
        cancelled = true
        let fn = cancelClosure
        cancelClosure = nil
        lock.unlock()
        fn?()
    }
}

enum AIClient {
    /// 将用户填写的各种格式 Base URL 规范化为 OpenAI 兼容的 `/chat/completions` 端点
    static func resolveChatCompletionsURL(from rawBaseURL: String) -> URL? {
        var trimmed = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }

        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }

        guard let parsed = URL(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              parsed.host != nil else {
            return nil
        }

        let path = parsed.path
        if path.isEmpty || path == "/" {
            return URL(string: "\(trimmed)/v1/chat/completions")
        }
        return URL(string: "\(trimmed)/chat/completions")
    }

    /// 解析单行 SSE 数据（返回增量文本、是否结束）
    static func parseSSELine(_ line: String) -> (delta: String?, done: Bool) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return (nil, false) }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
        if payload == "[DONE]" {
            return (nil, true)
        }
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first else {
            return (nil, false)
        }
        if let delta = first["delta"] as? [String: Any],
           let content = delta["content"] as? String {
            return (content, false)
        }
        if let message = first["message"] as? [String: Any],
           let content = message["content"] as? String {
            return (content, false)
        }
        return (nil, false)
    }

    /// 解析非流式完整响应 JSON
    static func extractTextFromCompletionJSON(_ data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return nil
        }
        return content
    }

    /// 解析 OpenAI 兼容错误体
    static func friendlyErrorMessage(statusCode: Int, data: Data?, config: AIConfig) -> String {
        var serverMsg = ""
        if let data = data,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                serverMsg = msg
            } else if let msg = json["message"] as? String {
                serverMsg = msg
            }
        }
        switch statusCode {
        case 401:
            return L("API Key 无效或已过期（HTTP 401）", "Invalid or expired API Key (HTTP 401)") + (serverMsg.isEmpty ? "" : ": \(serverMsg)")
        case 403:
            return L("无权限访问该模型或接口（HTTP 403）", "Access denied for this model/endpoint (HTTP 403)") + (serverMsg.isEmpty ? "" : ": \(serverMsg)")
        case 404:
            return L("接口地址或模型名「\(config.model)」不存在（HTTP 404）", "Endpoint or model \"\(config.model)\" not found (HTTP 404)") + (serverMsg.isEmpty ? "" : ": \(serverMsg)")
        case 429:
            return L("请求过于频繁或账户额度不足（HTTP 429）", "Rate limited or quota exceeded (HTTP 429)") + (serverMsg.isEmpty ? "" : ": \(serverMsg)")
        default:
            return L("请求失败（HTTP \(statusCode)）", "Request failed (HTTP \(statusCode))") + (serverMsg.isEmpty ? "" : ": \(serverMsg)")
        }
    }

    /// 清洗并解析 AI 批量重命名返回的 JSON 数组，强制保留原扩展名并剔除非法字符
    static func parseBatchRenameSuggestions(from rawText: String, originalNames: [String]) -> [String] {
        var cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.firstIndex(of: "["), let end = cleaned.lastIndex(of: "]"), start < end {
            cleaned = String(cleaned[start...end])
        }

        guard let data = cleaned.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return originalNames
        }

        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t")
        var result: [String] = []
        for (idx, orig) in originalNames.enumerated() {
            guard idx < array.count, let rawCandidate = array[idx] as? String else {
                result.append(orig)
                continue
            }
            var candidate = rawCandidate
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`"))
            // 显式拒绝路径穿越尝试
            if candidate.contains("../") || candidate.contains("..\\") || candidate.contains("..") {
                result.append(orig)
                continue
            }
            candidate = candidate.components(separatedBy: forbidden).joined(separator: "_")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // 避免 AI 误将普通文件重命名为以 . 开头的隐藏文件
            if !orig.hasPrefix(".") {
                while candidate.hasPrefix(".") {
                    candidate.removeFirst()
                }
            }

            if candidate.isEmpty || candidate == "." || candidate == ".." {
                result.append(orig)
                continue
            }

            let origExt = (orig as NSString).pathExtension
            if !origExt.isEmpty {
                let candExt = (candidate as NSString).pathExtension
                if candExt.lowercased() != origExt.lowercased() {
                    let base = (candidate as NSString).deletingPathExtension
                    let safeBase = base.isEmpty ? candidate : base
                    candidate = "\(safeBase).\(origExt)"
                }
            }

            let dummyDir = URL(fileURLWithPath: "/tmp", isDirectory: true)
            if case .success = FileCreationHelper.validateRelativeFileName(candidate, in: dummyDir) {
                result.append(candidate)
            } else {
                result.append(orig)
            }
        }
        return result
    }

    /// 构造标准 Chat Completions 请求（支持单轮与多轮对话追问）
    static func buildMultiTurnRequest(
        config: AIConfig,
        apiKey: String?,
        systemPrompt: String,
        messages: [AIChatMessage],
        stream: Bool,
        maxTokens: Int?
    ) throws -> URLRequest {
        guard let url = resolveChatCompletionsURL(from: config.baseURL) else {
            throw NSError(domain: "SparkDot.AI", code: 1, userInfo: [NSLocalizedDescriptionKey: L("API Base URL 格式无效，请检查设置", "Invalid API Base URL. Please check Settings.")])
        }

        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("SparkDot/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3.10")", forHTTPHeaderField: "User-Agent")

        let key = (apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        } else if config.preset.requiresAPIKey {
            throw NSError(domain: "SparkDot.AI", code: 2, userInfo: [NSLocalizedDescriptionKey: L("请先在「设置 → AI」里填写 API Key", "Please enter your API Key in Settings → AI.")])
        }

        var apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]
        for msg in messages {
            if let dataURI = msg.imageDataURI, msg.role == "user" {
                apiMessages.append([
                    "role": "user",
                    "content": [
                        ["type": "text", "text": msg.text],
                        ["type": "image_url", "image_url": ["url": dataURI]]
                    ]
                ])
            } else {
                apiMessages.append([
                    "role": msg.role,
                    "content": msg.text
                ])
            }
        }

        var body: [String: Any] = [
            "model": config.model.trimmingCharacters(in: .whitespacesAndNewlines),
            "stream": stream,
            "messages": apiMessages
        ]
        if let maxTokens = maxTokens {
            body["max_tokens"] = maxTokens
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func buildRequest(
        config: AIConfig,
        apiKey: String?,
        systemPrompt: String,
        userText: String,
        imageDataURI: String?,
        stream: Bool,
        maxTokens: Int?
    ) throws -> URLRequest {
        try buildMultiTurnRequest(
            config: config,
            apiKey: apiKey,
            systemPrompt: systemPrompt,
            messages: [AIChatMessage(role: "user", text: userText, imageDataURI: imageDataURI)],
            stream: stream,
            maxTokens: maxTokens
        )
    }

    /// 将图片压缩为最长边 <= 1600px 的 JPEG Data URI（供多模态视觉模型使用）
    static func encodeImageAsDataURI(from imageURL: URL) -> String? {
        guard let image = NSImage(contentsOf: imageURL) else { return nil }
        return encodeImageAsDataURI(from: image)
    }

    static func encodeImageAsDataURI(from image: NSImage) -> String? {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }

        let maxSide: CGFloat = 1600
        let origW = CGFloat(bitmap.pixelsWide)
        let origH = CGFloat(bitmap.pixelsHigh)
        guard origW > 0, origH > 0 else { return nil }

        let targetBitmap: NSBitmapImageRep
        if max(origW, origH) > maxSide {
            let scale = maxSide / max(origW, origH)
            let newW = max(1, Int(round(origW * scale)))
            let newH = max(1, Int(round(origH * scale)))
            if let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: newW,
                pixelsHigh: newH,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) {
                NSGraphicsContext.saveGraphicsState()
                if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
                    NSGraphicsContext.current = ctx
                    ctx.imageInterpolation = .high
                    image.draw(in: NSRect(x: 0, y: 0, width: newW, height: newH))
                }
                NSGraphicsContext.restoreGraphicsState()
                targetBitmap = rep
            } else {
                targetBitmap = bitmap
            }
        } else {
            targetBitmap = bitmap
        }

        guard let jpegData = targetBitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else {
            return nil
        }
        return "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
    }

    /// 多轮流式对话接口（支持在 AI 浮窗内继续追问，同时兼容 API 模式与本机官方 CLI 模式）
    @discardableResult
    static func streamConversation(
        config: AIConfig,
        apiKey: String?,
        task: AITaskKind,
        messages: [AIChatMessage],
        onDelta: @escaping (String) -> Void,
        onComplete: @escaping (Result<String, Error>) -> Void
    ) -> AIStreamHandle {
        if config.mode == .localCLI {
            let transcript: String
            if messages.count <= 1 {
                transcript = messages.first?.text ?? ""
            } else {
                var parts: [String] = []
                for msg in messages.dropLast() {
                    let roleLabel = msg.role == "user" ? "User" : "Assistant"
                    parts.append("[\(roleLabel)]\n\(msg.text)")
                }
                let latest = messages.last?.text ?? ""
                transcript = "以下是之前的对话上下文：\n" + parts.joined(separator: "\n\n") + "\n\n---\n最新追问：\n\(latest)"
            }
            return runLocalCLIStream(
                config: config,
                systemPrompt: task.systemPrompt,
                userText: transcript,
                onDelta: onDelta,
                onComplete: onComplete
            )
        }

        do {
            let request = try buildMultiTurnRequest(
                config: config,
                apiKey: apiKey,
                systemPrompt: task.systemPrompt,
                messages: messages,
                stream: true,
                maxTokens: nil
            )
            let delegate = SSEStreamDelegate(
                config: config,
                onDelta: onDelta,
                onComplete: onComplete
            )
            let sessionConfig = URLSessionConfiguration.ephemeral
            sessionConfig.timeoutIntervalForRequest = 60
            sessionConfig.timeoutIntervalForResource = 180
            let session = URLSession(configuration: sessionConfig, delegate: delegate, delegateQueue: nil)
            let dataTask = session.dataTask(with: request)
            delegate.attach(session: session, task: dataTask)
            dataTask.resume()
            return AIStreamHandle {
                delegate.cancel()
            }
        } catch {
            DispatchQueue.main.async {
                onComplete(.failure(error))
            }
            return AIStreamHandle {}
        }
    }

    /// 发起流式 AI 请求（自动适配 BYOK API SSE 流式输出 或 本机官方 CLI 管道流式输出）
    @discardableResult
    static func streamChat(
        config: AIConfig,
        apiKey: String?,
        task: AITaskKind,
        userText: String,
        imageDataURI: String? = nil,
        onDelta: @escaping (String) -> Void,
        onComplete: @escaping (Result<String, Error>) -> Void
    ) -> AIStreamHandle {
        streamConversation(
            config: config,
            apiKey: apiKey,
            task: task,
            messages: [AIChatMessage(role: "user", text: userText, imageDataURI: imageDataURI)],
            onDelta: onDelta,
            onComplete: onComplete
        )
    }

    /// 非流式请求（用于批量重命名 JSON 返回）
    static func completeOnce(
        config: AIConfig,
        apiKey: String?,
        task: AITaskKind,
        userText: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        if config.mode == .localCLI {
            _ = runLocalCLIStream(
                config: config,
                systemPrompt: task.systemPrompt,
                userText: userText,
                onDelta: { _ in },
                onComplete: completion
            )
            return
        }
        do {
            let request = try buildRequest(
                config: config,
                apiKey: apiKey,
                systemPrompt: task.systemPrompt,
                userText: userText,
                imageDataURI: nil,
                stream: false,
                maxTokens: 1200
            )
            let session = URLSession(configuration: .ephemeral)
            session.dataTask(with: request) { data, response, error in
                defer { session.finishTasksAndInvalidate() }
                if let error = error {
                    let msg = friendlyNetworkError(error, config: config)
                    DispatchQueue.main.async {
                        completion(.failure(NSError(domain: "SparkDot.AI", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])))
                    }
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200...299).contains(status), let data = data else {
                    let msg = friendlyErrorMessage(statusCode: status, data: data, config: config)
                    DispatchQueue.main.async {
                        completion(.failure(NSError(domain: "SparkDot.AI", code: status, userInfo: [NSLocalizedDescriptionKey: msg])))
                    }
                    return
                }
                if let content = extractTextFromCompletionJSON(data), !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    DispatchQueue.main.async { completion(.success(content)) }
                } else {
                    DispatchQueue.main.async {
                        completion(.failure(NSError(domain: "SparkDot.AI", code: -2, userInfo: [NSLocalizedDescriptionKey: "模型未返回有效内容"])))
                    }
                }
            }.resume()
        } catch {
            DispatchQueue.main.async { completion(.failure(error)) }
        }
    }

    /// 一键测试模型连通性与响应速度（同时支持 API 模式与本机官方 CLI 订阅模式）
    static func testConnection(
        config: AIConfig,
        apiKey: String?,
        completion: @escaping (AIConnectionTestResult) -> Void
    ) {
        let start = Date()
        if config.mode == .localCLI {
            _ = runLocalCLIStream(
                config: config,
                systemPrompt: "Reply with OK only.",
                userText: "ping",
                onDelta: { _ in },
                onComplete: { result in
                    let ms = Int(Date().timeIntervalSince(start) * 1000)
                    switch result {
                    case .success:
                        completion(AIConnectionTestResult(
                            success: true,
                            latencyMs: ms,
                            message: L("连接成功 · \(config.localCLI.shortName) · \(ms)ms", "Connected · \(config.localCLI.shortName) · \(ms)ms")
                        ))
                    case .failure(let err):
                        completion(AIConnectionTestResult(
                            success: false,
                            latencyMs: ms,
                            message: err.localizedDescription
                        ))
                    }
                }
            )
            return
        }
        do {
            var request = try buildRequest(
                config: config,
                apiKey: apiKey,
                systemPrompt: "Reply with OK only.",
                userText: "ping",
                imageDataURI: nil,
                stream: false,
                maxTokens: nil
            )
            request.timeoutInterval = 20
            let session = URLSession(configuration: .ephemeral)
            session.dataTask(with: request) { data, response, error in
                defer { session.finishTasksAndInvalidate() }
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                if let error = error {
                    let msg = friendlyNetworkError(error, config: config)
                    DispatchQueue.main.async {
                        completion(AIConnectionTestResult(success: false, latencyMs: ms, message: msg))
                    }
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200...299).contains(status), let data = data,
                      extractTextFromCompletionJSON(data) != nil else {
                    let msg = friendlyErrorMessage(statusCode: status, data: data, config: config)
                    DispatchQueue.main.async {
                        completion(AIConnectionTestResult(success: false, latencyMs: ms, message: msg))
                    }
                    return
                }
                DispatchQueue.main.async {
                    completion(AIConnectionTestResult(
                        success: true,
                        latencyMs: ms,
                        message: L("连接成功 · \(config.model) · \(ms)ms", "Connected · \(config.model) · \(ms)ms")
                    ))
                }
            }.resume()
        } catch {
            DispatchQueue.main.async {
                completion(AIConnectionTestResult(success: false, latencyMs: 0, message: error.localizedDescription))
            }
        }
    }

    /// 读取 macOS 系统当前生效的 HTTP / HTTPS / SOCKS 代理设置，供 GUI 启动的 CLI 子进程继承
    fileprivate static func systemProxyEnvironment() -> [String: String] {
        guard let rawDict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
            return [:]
        }
        var result: [String: String] = [:]

        if let enabled = rawDict[kCFNetworkProxiesHTTPEnable as String] as? Int, enabled == 1,
           let host = rawDict[kCFNetworkProxiesHTTPProxy as String] as? String, !host.isEmpty,
           let port = rawDict[kCFNetworkProxiesHTTPPort as String] as? Int, port > 0 {
            let url = "http://\(host):\(port)"
            result["HTTP_PROXY"] = url
            result["http_proxy"] = url
        }

        if let enabled = rawDict[kCFNetworkProxiesHTTPSEnable as String] as? Int, enabled == 1,
           let host = rawDict[kCFNetworkProxiesHTTPSProxy as String] as? String, !host.isEmpty,
           let port = rawDict[kCFNetworkProxiesHTTPSPort as String] as? Int, port > 0 {
            let url = "http://\(host):\(port)"
            result["HTTPS_PROXY"] = url
            result["https_proxy"] = url
        } else if let httpURL = result["HTTP_PROXY"] {
            result["HTTPS_PROXY"] = httpURL
            result["https_proxy"] = httpURL
        }

        if let enabled = rawDict[kCFNetworkProxiesSOCKSEnable as String] as? Int, enabled == 1,
           let host = rawDict[kCFNetworkProxiesSOCKSProxy as String] as? String, !host.isEmpty,
           let port = rawDict[kCFNetworkProxiesSOCKSPort as String] as? Int, port > 0 {
            let url = "socks5://\(host):\(port)"
            result["ALL_PROXY"] = url
            result["all_proxy"] = url
        }

        if !result.isEmpty {
            var noProxyItems = ["127.0.0.1", "localhost", "::1"]
            if let exceptions = rawDict[kCFNetworkProxiesExceptionsList as String] as? [String] {
                for raw in exceptions {
                    let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleaned.isEmpty && cleaned != "<local>" && !noProxyItems.contains(cleaned) {
                        noProxyItems.append(cleaned)
                    }
                }
            }
            let joined = noProxyItems.joined(separator: ",")
            result["NO_PROXY"] = joined
            result["no_proxy"] = joined
        }
        return result
    }

    fileprivate static func friendlyNetworkError(_ error: Error, config: AIConfig) -> String {
        let nsErr = error as NSError
        if config.preset == .ollama && (nsErr.code == NSURLErrorCannotConnectToHost || nsErr.code == NSURLErrorCannotFindHost) {
            return L("无法连接本地 Ollama（请确认已启动 ollama serve，默认端口 11434）", "Cannot connect to local Ollama (ensure `ollama serve` is running on port 11434)")
        }
        if nsErr.code == NSURLErrorTimedOut {
            return L("请求超时，请检查网络或代理设置", "Request timed out. Check your network or proxy settings.")
        }
        return L("网络错误：\(error.localizedDescription)", "Network error: \(error.localizedDescription)")
    }

    /// 调用本机已登录的官方公开 CLI 非交互模式（agy / claude / codex / gemini），复用用户已有订阅额度
    @discardableResult
    private static func runLocalCLIStream(
        config: AIConfig,
        systemPrompt: String,
        userText: String,
        onDelta: @escaping (String) -> Void,
        onComplete: @escaping (Result<String, Error>) -> Void
    ) -> AIStreamHandle {
        let cliPath = (config.localCLIPath ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPath = !cliPath.isEmpty && FileManager.default.isExecutableFile(atPath: cliPath)
            ? cliPath
            : (ExternalToolManager.resolveLocalAICLIPath(for: config.localCLI) ?? "")

        guard !resolvedPath.isEmpty else {
            DispatchQueue.main.async {
                onComplete(.failure(NSError(
                    domain: "SparkDot.AI.CLI",
                    code: 404,
                    userInfo: [NSLocalizedDescriptionKey: "未在本机找到 \(config.localCLI.shortName) 可执行文件，请确认已安装并在终端登录。"]
                )))
            }
            return AIStreamHandle {}
        }

        // Antigravity (agy) 使用官方常驻双向 stream-json 暖进程，省去重复冷启动（后续每轮 ~2 秒流式出字）
        if config.localCLI == .agy {
            return AgyWarmSession.shared.send(
                binaryPath: resolvedPath,
                systemPrompt: systemPrompt,
                userText: userText,
                onDelta: onDelta,
                onComplete: onComplete
            )
        }

        let combinedPrompt = """
        [系统要求]
        \(systemPrompt)

        [待处理内容]
        \(userText)
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: resolvedPath)
        process.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)

        var env = ProcessInfo.processInfo.environment
        let home = AppConfig.realHomeDirectoryURL.path
        env["HOME"] = home
        let extraPaths = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        let existingPath = env["PATH"] ?? ""
        env["PATH"] = (extraPaths + [existingPath]).filter { !$0.isEmpty }.joined(separator: ":")
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        // 自动继承 macOS 系统全局代理（解决 GUI App 拉起 agy/claude/codex 时未走代理导致超时的问题）
        for (k, v) in systemProxyEnvironment() where env[k] == nil {
            env[k] = v
        }
        process.environment = env

        var stdinData: Data? = nil
        let isAgyStreamJSON = (config.localCLI == .agy)
        switch config.localCLI {
        case .agy:
            process.arguments = [
                "--disable-slash-commands",
                "--model", "gemini-4-hydrogen-low",
                "--effort", "low",
                "--output-format", "stream-json",
                "--print=\(combinedPrompt)"
            ]
        case .claude:
            process.arguments = ["-p", "--output-format", "text"]
            stdinData = Data(combinedPrompt.utf8)
        case .codex:
            process.arguments = ["exec", "--skip-git-repo-check", "-"]
            stdinData = Data(combinedPrompt.utf8)
        case .gemini:
            process.arguments = ["-p", combinedPrompt]
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = inPipe

        let lock = NSLock()
        var lineBuffer = Data()
        var utf8TailBuffer = Data()
        var accumulated = ""
        var fallbackResultResponse = ""
        var stderrText = ""
        var cancelled = false

        /// 从字节流中提取完整有效的 UTF-8 文本，末尾被切开的 1~3 字节留到下一包再解码，避免中文流式丢字
        func drainValidUTF8(from buffer: inout Data) -> String {
            guard !buffer.isEmpty else { return "" }
            if let full = String(data: buffer, encoding: .utf8) {
                buffer.removeAll(keepingCapacity: true)
                return full
            }
            for trim in 1...min(3, buffer.count) {
                let prefix = buffer.dropLast(trim)
                if let valid = String(data: prefix, encoding: .utf8) {
                    buffer = Data(buffer.suffix(trim))
                    return valid
                }
            }
            // 若前部含非法字节，使用宽容解码并清空避免永久堵死
            let decoded = String(decoding: buffer, as: UTF8.self)
            buffer.removeAll(keepingCapacity: true)
            return decoded
        }

        func handleAgyNDJSONLine(_ line: String) -> String? {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = trimmed.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let event = json["event"] as? String else {
                return nil
            }
            if event == "step_update",
               let step = json["step_update"] as? [String: Any],
               let stepType = step["step_type"] as? String,
               stepType == "agent_response",
               let delta = step["text_delta"] as? String,
               !delta.isEmpty {
                return delta
            }
            if event == "result",
               let res = json["result"] as? [String: Any],
               let resp = res["response"] as? String,
               !resp.isEmpty {
                fallbackResultResponse = resp
            }
            return nil
        }

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if isAgyStreamJSON {
                lock.lock()
                let isCancelled = cancelled
                if isCancelled {
                    lock.unlock()
                    return
                }
                lineBuffer.append(data)
                var deltas: [String] = []
                while let nl = lineBuffer.firstIndex(of: 0x0A) {
                    let lineData = lineBuffer.subdata(in: 0..<nl)
                    lineBuffer.removeSubrange(0...nl)
                    if let line = String(data: lineData, encoding: .utf8),
                       let delta = handleAgyNDJSONLine(line) {
                        accumulated += delta
                        deltas.append(delta)
                    }
                }
                lock.unlock()
                if !deltas.isEmpty {
                    let merged = deltas.joined()
                    DispatchQueue.main.async { onDelta(merged) }
                }
                return
            }

            lock.lock()
            let isCancelled = cancelled
            if isCancelled {
                lock.unlock()
                return
            }
            utf8TailBuffer.append(data)
            let chunk = drainValidUTF8(from: &utf8TailBuffer)
            if !chunk.isEmpty { accumulated += chunk }
            lock.unlock()
            if !chunk.isEmpty {
                DispatchQueue.main.async { onDelta(chunk) }
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let chunk = String(data: data, encoding: .utf8) {
                lock.lock()
                stderrText += chunk
                lock.unlock()
            }
        }

        process.terminationHandler = { proc in
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            let remainOut = outPipe.fileHandleForReading.readDataToEndOfFile()
            let remainErr = errPipe.fileHandleForReading.readDataToEndOfFile()

            lock.lock()
            let isCancelled = cancelled
            if isAgyStreamJSON {
                if !remainOut.isEmpty { lineBuffer.append(remainOut) }
                if !lineBuffer.isEmpty, let tail = String(data: lineBuffer, encoding: .utf8) {
                    for line in tail.components(separatedBy: "\n") {
                        if let delta = handleAgyNDJSONLine(line) {
                            accumulated += delta
                            if !isCancelled {
                                DispatchQueue.main.async { onDelta(delta) }
                            }
                        }
                    }
                }
                if accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !fallbackResultResponse.isEmpty {
                    accumulated = fallbackResultResponse
                    if !isCancelled {
                        let full = fallbackResultResponse
                        DispatchQueue.main.async { onDelta(full) }
                    }
                }
            } else {
                if !remainOut.isEmpty { utf8TailBuffer.append(remainOut) }
                if !utf8TailBuffer.isEmpty {
                    let s = String(decoding: utf8TailBuffer, as: UTF8.self)
                    utf8TailBuffer.removeAll()
                    if !s.isEmpty {
                        accumulated += s
                        if !isCancelled {
                            DispatchQueue.main.async { onDelta(s) }
                        }
                    }
                }
            }
            if let s = String(data: remainErr, encoding: .utf8), !s.isEmpty {
                stderrText += s
            }
            let finalText = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            let errSummary = stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
            lock.unlock()

            if isCancelled { return }

            DispatchQueue.main.async {
                if proc.terminationStatus == 0 && !finalText.isEmpty {
                    onComplete(.success(finalText))
                } else {
                    let detail = errSummary.isEmpty ? "退出码 \(proc.terminationStatus)（请确认已在终端完成 \(config.localCLI.shortName) 登录）" : String(errSummary.prefix(240))
                    onComplete(.failure(NSError(
                        domain: "SparkDot.AI.CLI",
                        code: Int(proc.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: "\(config.localCLI.shortName) 调用失败：\(detail)"]
                    )))
                }
            }
        }

        do {
            signal(SIGPIPE, SIG_IGN)
            try process.run()
            if let data = stdinData {
                let writeHandle = inPipe.fileHandleForWriting
                DispatchQueue.global(qos: .userInitiated).async {
                    _ = try? writeHandle.write(contentsOf: data)
                    try? writeHandle.close()
                }
            } else {
                try? inPipe.fileHandleForWriting.close()
            }
        } catch {
            DispatchQueue.main.async {
                onComplete(.failure(NSError(
                    domain: "SparkDot.AI.CLI",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "无法启动 \(config.localCLI.shortName)：\(error.localizedDescription)"]
                )))
            }
            return AIStreamHandle {}
        }

        return AIStreamHandle {
            lock.lock()
            cancelled = true
            lock.unlock()
            if process.isRunning {
                process.terminate()
            }
        }
    }
}

/// 官方 `agy --input-format stream-json --output-format stream-json` 常驻暖进程管理器：
/// 避免每次点击都重复经历 ~6 秒冷启动；空闲 12 分钟自动回收、每 10 轮自动换新防上下文膨胀、退出 App 自动清理
final class AgyWarmSession {
    static let shared = AgyWarmSession()

    private let queue = DispatchQueue(label: "io.github.leeue14.sparkdot.agy.warm", qos: .userInitiated)
    private var process: Process?
    private var inPipe: Pipe?
    private var outPipe: Pipe?
    private var errPipe: Pipe?
    private var currentBinaryPath: String?
    private var turnCount = 0
    private var idleWorkItem: DispatchWorkItem?

    private var lineBuffer = Data()
    private var stderrBuffer = ""
    private var activeTurnID: UUID?
    private var activeAccumulated = ""
    private var activeOnDelta: ((String) -> Void)?
    private var activeOnComplete: ((Result<String, Error>) -> Void)?
    private let stateLock = NSLock()
    private var _isWarmReady = false

    /// 常驻进程是否已运行且完成过首轮连接（此时下一轮直接复用常驻会话，无需冷启动）
    var isWarmReady: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isWarmReady
    }

    private func setWarmReady(_ ready: Bool) {
        stateLock.lock()
        _isWarmReady = ready
        stateLock.unlock()
    }

    private init() {}

    /// 预热常驻进程（仅启动空会话进程，不消耗额外模型额度）
    func prewarmIfConfigured() {
        let cfg = ExternalToolManager.loadPreferences().effectiveAIConfig
        guard cfg.isReady, cfg.mode == .localCLI, cfg.localCLI == .agy else { return }
        let path = (cfg.localCLIPath ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = !path.isEmpty && FileManager.default.isExecutableFile(atPath: path)
            ? path
            : (ExternalToolManager.resolveLocalAICLIPath(for: .agy) ?? "")
        guard !resolved.isEmpty else { return }
        queue.async { [weak self] in
            self?.ensureRunning(binaryPath: resolved)
        }
    }

    func shutdown() {
        queue.async { [weak self] in
            self?.teardownLocked(errorMessage: nil)
        }
    }

    func send(
        binaryPath: String,
        systemPrompt: String,
        userText: String,
        onDelta: @escaping (String) -> Void,
        onComplete: @escaping (Result<String, Error>) -> Void
    ) -> AIStreamHandle {
        let turnID = UUID()
        queue.async { [weak self] in
            guard let self = self else { return }
            self.idleWorkItem?.cancel()

            // 若有上一个未完成的 turn 或已达 10 轮上限，先通知前序回调取消再干净重启进程
            if self.activeTurnID != nil {
                self.teardownLocked(errorMessage: L("已被新的 AI 请求取代", "Superseded by a newer AI request"))
            } else if self.turnCount >= 10 || self.currentBinaryPath != binaryPath {
                self.teardownLocked(errorMessage: nil)
            }

            guard self.ensureRunning(binaryPath: binaryPath), let inHandle = self.inPipe?.fileHandleForWriting else {
                DispatchQueue.main.async {
                    onComplete(.failure(NSError(
                        domain: "SparkDot.AI.CLI",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "无法启动 Antigravity (agy) 常驻会话，请确认已安装并在终端登录。"]
                    )))
                }
                return
            }

            let prompt = """
            [独立任务指令 - 请忽略本会话之前的所有历史消息，仅处理本次输入]
            \(systemPrompt)

            [待处理内容]
            \(userText)
            """
            let payloadObj: [String: Any] = [
                "event": "user",
                "message": ["content": prompt]
            ]
            guard let jsonData = try? JSONSerialization.data(withJSONObject: payloadObj),
                  var lineStr = String(data: jsonData, encoding: .utf8) else {
                DispatchQueue.main.async {
                    onComplete(.failure(NSError(domain: "SparkDot.AI.CLI", code: -2, userInfo: [NSLocalizedDescriptionKey: "构造请求失败"])))
                }
                return
            }
            lineStr.append("\n")

            self.activeTurnID = turnID
            self.activeAccumulated = ""
            self.activeOnDelta = onDelta
            self.activeOnComplete = onComplete
            self.stderrBuffer = ""
            self.turnCount += 1

            do {
                try inHandle.write(contentsOf: Data(lineStr.utf8))
            } catch {
                self.teardownLocked(errorMessage: "写入 Antigravity (agy) 会话失败：\(error.localizedDescription)")
            }
        }

        return AIStreamHandle { [weak self] in
            self?.queue.async {
                guard let self = self, self.activeTurnID == turnID else { return }
                let savedPath = self.currentBinaryPath
                self.activeTurnID = nil
                self.activeOnDelta = nil
                self.activeOnComplete = nil
                self.teardownLocked(errorMessage: nil)
                // 中断清理后立即在后台重新预热进程，避免下次再经历纯进程启动延迟
                if let p = savedPath, !p.isEmpty {
                    self.ensureRunning(binaryPath: p)
                }
            }
        }
    }

    @discardableResult
    private func ensureRunning(binaryPath: String) -> Bool {
        if let p = process, p.isRunning, currentBinaryPath == binaryPath {
            return true
        }
        teardownLocked(errorMessage: nil)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        proc.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        proc.arguments = [
            "--disable-slash-commands",
            "--model", "gemini-4-hydrogen-low",
            "--effort", "low",
            "--input-format", "stream-json",
            "--output-format", "stream-json"
        ]

        var env = ProcessInfo.processInfo.environment
        let home = AppConfig.realHomeDirectoryURL.path
        env["HOME"] = home
        let extraPaths = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        let existingPath = env["PATH"] ?? ""
        env["PATH"] = (extraPaths + [existingPath]).filter { !$0.isEmpty }.joined(separator: ":")
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        for (k, v) in AIClient.systemProxyEnvironment() where env[k] == nil {
            env[k] = v
        }
        proc.environment = env

        let inP = Pipe()
        let outP = Pipe()
        let errP = Pipe()
        proc.standardInput = inP
        proc.standardOutput = outP
        proc.standardError = errP

        outP.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.queue.async {
                self?.consumeStdoutDataLocked(data)
            }
        }

        errP.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let s = String(data: data, encoding: .utf8) {
                self?.queue.async {
                    self?.stderrBuffer += s
                }
            }
        }

        proc.terminationHandler = { [weak self] terminated in
            self?.queue.async {
                guard let self = self, self.process === terminated else { return }
                let errDetail = self.stderrBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = errDetail.isEmpty
                    ? "Antigravity (agy) 会话意外退出（状态码 \(terminated.terminationStatus)）"
                    : "Antigravity (agy) 调用失败：\(String(errDetail.prefix(240)))"
                self.teardownLocked(errorMessage: msg)
            }
        }

        do {
            try proc.run()
            self.process = proc
            self.inPipe = inP
            self.outPipe = outP
            self.errPipe = errP
            self.currentBinaryPath = binaryPath
            self.turnCount = 0
            self.lineBuffer.removeAll(keepingCapacity: false)
            scheduleIdleRecycleLocked()
            return true
        } catch {
            return false
        }
    }

    private func consumeStdoutDataLocked(_ data: Data) {
        lineBuffer.append(data)
        while let nl = lineBuffer.firstIndex(of: 0x0A) {
            let lineData = lineBuffer.subdata(in: 0..<nl)
            lineBuffer.removeSubrange(0...nl)
            guard let line = String(data: lineData, encoding: .utf8) else { continue }
            processNDJSONLineLocked(line)
        }
    }

    private func processNDJSONLineLocked(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = json["event"] as? String else {
            return
        }

        if event == "step_update",
           let step = json["step_update"] as? [String: Any],
           let stepType = step["step_type"] as? String,
           stepType == "agent_response",
           let delta = step["text_delta"] as? String,
           !delta.isEmpty,
           let onDelta = activeOnDelta {
            activeAccumulated += delta
            DispatchQueue.main.async { onDelta(delta) }
            return
        }

        if event == "result", let res = json["result"] as? [String: Any] {
            let status = (res["status"] as? String) ?? ""
            let responseText = (res["response"] as? String) ?? ""
            let errText = (res["error"] as? String) ?? ""
            let completion = activeOnComplete
            let onDelta = activeOnDelta
            var finalText = activeAccumulated.trimmingCharacters(in: .whitespacesAndNewlines)

            activeTurnID = nil
            activeOnDelta = nil
            activeOnComplete = nil
            activeAccumulated = ""
            scheduleIdleRecycleLocked()

            if status == "ERROR" || !errText.isEmpty {
                let msg = errText.isEmpty ? "Antigravity (agy) 返回错误" : "Antigravity (agy) 调用失败：\(errText)"
                DispatchQueue.main.async {
                    completion?(.failure(NSError(domain: "SparkDot.AI.CLI", code: -3, userInfo: [NSLocalizedDescriptionKey: msg])))
                }
                return
            }

            // 首轮成功返回后，底层长连接与鉴权已完全热身
            setWarmReady(true)

            if finalText.isEmpty && !responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                finalText = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async {
                    onDelta?(finalText)
                    completion?(.success(finalText))
                }
            } else {
                DispatchQueue.main.async {
                    completion?(.success(finalText))
                }
            }
        }
    }

    private func scheduleIdleRecycleLocked() {
        idleWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.teardownLocked(errorMessage: nil)
        }
        idleWorkItem = work
        queue.asyncAfter(deadline: .now() + 720, execute: work) // 12 分钟无使用自动休眠释放内存
    }

    private func teardownLocked(errorMessage: String?) {
        setWarmReady(false)
        idleWorkItem?.cancel()
        idleWorkItem = nil
        outPipe?.fileHandleForReading.readabilityHandler = nil
        errPipe?.fileHandleForReading.readabilityHandler = nil
        try? inPipe?.fileHandleForWriting.close()
        if let p = process, p.isRunning {
            p.terminate()
        }
        process = nil
        inPipe = nil
        outPipe = nil
        errPipe = nil
        currentBinaryPath = nil
        turnCount = 0
        lineBuffer.removeAll(keepingCapacity: false)

        if let completion = activeOnComplete {
            activeTurnID = nil
            activeOnDelta = nil
            activeOnComplete = nil
            activeAccumulated = ""
            if let msg = errorMessage {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "SparkDot.AI.CLI", code: -4, userInfo: [NSLocalizedDescriptionKey: msg])))
                }
            }
        }
    }
}

private final class SSEStreamDelegate: NSObject, URLSessionDataDelegate {
    private let config: AIConfig
    private let onDelta: (String) -> Void
    private let onComplete: (Result<String, Error>) -> Void

    private weak var session: URLSession?
    private weak var dataTask: URLSessionDataTask?
    private var statusCode: Int = 200
    private var lineBuffer = Data()
    private var rawResponseData = Data()
    private var accumulatedText = ""
    private var didEmitDelta = false
    private var finished = false
    private let lock = NSLock()

    init(
        config: AIConfig,
        onDelta: @escaping (String) -> Void,
        onComplete: @escaping (Result<String, Error>) -> Void
    ) {
        self.config = config
        self.onDelta = onDelta
        self.onComplete = onComplete
    }

    func attach(session: URLSession, task: URLSessionDataTask) {
        self.session = session
        self.dataTask = task
    }

    func cancel() {
        lock.lock()
        let alreadyDone = finished
        finished = true
        lock.unlock()
        if !alreadyDone {
            dataTask?.cancel()
            session?.invalidateAndCancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse {
            statusCode = http.statusCode
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        rawResponseData.append(data)
        if !(200...299).contains(statusCode) {
            lock.unlock()
            return
        }

        lineBuffer.append(data)
        var deltasToEmit: [String] = []
        while let newlineIndex = lineBuffer.firstIndex(of: 0x0A) {
            let lineData = lineBuffer.subdata(in: 0..<newlineIndex)
            lineBuffer.removeSubrange(0...newlineIndex)
            if let line = String(data: lineData, encoding: .utf8) {
                let parsed = AIClient.parseSSELine(line)
                if let delta = parsed.delta, !delta.isEmpty {
                    accumulatedText += delta
                    didEmitDelta = true
                    deltasToEmit.append(delta)
                }
            }
        }
        lock.unlock()

        if !deltasToEmit.isEmpty {
            let merged = deltasToEmit.joined()
            DispatchQueue.main.async { [onDelta] in
                onDelta(merged)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { session.finishTasksAndInvalidate() }
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let code = statusCode
        let rawData = rawResponseData
        var finalText = accumulatedText
        let emitted = didEmitDelta
        if !lineBuffer.isEmpty, let tail = String(data: lineBuffer, encoding: .utf8) {
            let parsed = AIClient.parseSSELine(tail)
            if let d = parsed.delta, !d.isEmpty {
                finalText += d
            }
        }
        lock.unlock()

        if let error = error {
            if (error as NSError).code == NSURLErrorCancelled {
                return
            }
            let msg = AIClient.friendlyNetworkError(error, config: config)
            DispatchQueue.main.async { [onComplete] in
                onComplete(.failure(NSError(domain: "SparkDot.AI", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])))
            }
            return
        }

        guard (200...299).contains(code) else {
            let msg = AIClient.friendlyErrorMessage(statusCode: code, data: rawData, config: config)
            DispatchQueue.main.async { [onComplete] in
                onComplete(.failure(NSError(domain: "SparkDot.AI", code: code, userInfo: [NSLocalizedDescriptionKey: msg])))
            }
            return
        }

        // 兜底：部分接口忽略 stream=true 直接返回完整 JSON
        if !emitted, finalText.isEmpty, let nonStreamText = AIClient.extractTextFromCompletionJSON(rawData) {
            finalText = nonStreamText
            DispatchQueue.main.async { [onDelta, onComplete] in
                onDelta(nonStreamText)
                onComplete(.success(nonStreamText))
            }
            return
        }

        DispatchQueue.main.async { [onComplete] in
            if finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                onComplete(.failure(NSError(domain: "SparkDot.AI", code: -2, userInfo: [NSLocalizedDescriptionKey: "模型未返回有效文本内容"])))
            } else {
                onComplete(.success(finalText))
            }
        }
    }
}
