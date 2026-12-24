import Cocoa

/// AI 流式输出 + 多轮追问毛玻璃浮窗：
/// - 支持实时流式呈现、原地切换动作（翻译 / 解释 / 转 MD / 速览）
/// - 底部内嵌轻量追问输入框，按回车即可带着当前上下文继续多轮提问，关窗即清理零负担
final class AIResultWindowController: MSWindowController, NSTextFieldDelegate {
    private var currentTask: AITaskKind
    private let sourceLabel: String
    private let sourceText: String
    private let imageDataURI: String?
    private let saveDirectory: URL
    private let onCopy: (String) -> Void
    private let onClose: () -> Void

    private struct CachedTabState {
        let attributedText: NSAttributedString
        let rawTranscript: String
        let history: [AIChatMessage]
        let lastReply: String
        let statusText: String
    }

    private var streamHandle: AIStreamHandle?
    private var startedAt: Date = Date()
    private var firstTokenLatency: TimeInterval?
    private var isStreaming = false
    private var conversationHistory: [AIChatMessage] = []
    private var lastAssistantReply: String = ""
    private var rawMarkdownTranscript: String = ""
    private var activeReplyStartOffset: Int = 0
    private var streamGeneration: UInt64 = 0
    private var renderedSnapshotString: String = ""
    private var taskCache: [AITaskKind: CachedTabState] = [:]

    private let modeSegment = MSNativeSegmentedControl(
        labels: [L("翻译", "Translate"), L("解释", "Explain"), L("转 MD", "Markdown"), L("总结", "Summary")],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let statusLabel = NSTextField(labelWithString: "")
    private let textView = NSTextView()
    private let followUpField = NSTextField(string: "")
    private let sendFollowUpButton = MSNativeButton(title: L("发送", "Send"), target: nil, action: nil)
    private let stopOrRetryButton = MSNativeButton(title: L("停止", "Stop"), target: nil, action: nil)
    private let saveButton = MSNativeButton(title: L("存为 .md", "Save .md"), target: nil, action: nil)
    private let copyButton = MSNativeButton(title: L("复制结果", "Copy"), target: nil, action: nil)

    private let taskOrder: [AITaskKind] = [.translate, .explain, .toMarkdown, .summarize]

    init(
        task: AITaskKind,
        sourceLabel: String,
        sourceText: String,
        imageDataURI: String? = nil,
        saveDirectory: URL,
        onCopy: @escaping (String) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.currentTask = task
        self.sourceLabel = sourceLabel
        self.sourceText = sourceText
        self.imageDataURI = imageDataURI
        self.saveDirectory = saveDirectory
        self.onCopy = onCopy
        self.onClose = onClose

        let visionTag = imageDataURI != nil ? L(" · 识图", " · Vision") : ""
        super.init(
            title: "\(task.title) — \(sourceLabel)\(visionTag)",
            contentSize: NSSize(width: 610, height: 470),
            minSize: NSSize(width: 490, height: 360),
            resizable: true,
            autosaveKey: "AIResultWindow"
        )
        setupUI()
    }

    func showAndRun() {
        presentAndFocus()
        startInitialTurn(for: currentTask)
    }

    override func onWindowWillClose() {
        streamHandle?.cancel()
        streamHandle = nil
        onClose()
    }

    private func setupUI() {
        let root = rootEffectView

        modeSegment.segmentStyle = .rounded
        modeSegment.controlSize = .small
        modeSegment.target = self
        modeSegment.action = #selector(modeSegmentChanged)
        modeSegment.translatesAutoresizingMaskIntoConstraints = false
        if let idx = taskOrder.firstIndex(of: currentTask) {
            modeSegment.selectedSegment = idx
        }

        // 中间阅读区（使用系统原生动态 textBackgroundColor，切深浅色实时同步）
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.borderType = .noBorder
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = 14
        scrollView.layer?.masksToBounds = true

        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = true
        textView.allowsUndo = true
        textView.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        textView.textColor = .labelColor
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView

        // 追问输入栏（极简轻量，按回车直接带着上下文继续问）
        let followUpBox = MSDynamicSurfaceView(
            fillColor: .textBackgroundColor,
            fillAlpha: 0.92,
            borderColor: .separatorColor,
            borderWidth: 0.75,
            cornerRadius: 9
        )
        followUpBox.translatesAutoresizingMaskIntoConstraints = false

        followUpField.placeholderString = L("继续追问，按回车发送…（如：给条修复命令 / 再精简一点）", "Ask a follow-up and press Return…")
        followUpField.font = NSFont.systemFont(ofSize: 13)
        followUpField.isBordered = false
        followUpField.drawsBackground = false
        followUpField.focusRingType = .none
        followUpField.delegate = self
        followUpField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        followUpField.translatesAutoresizingMaskIntoConstraints = false

        sendFollowUpButton.bezelStyle = .rounded
        sendFollowUpButton.controlSize = .small
        sendFollowUpButton.target = self
        sendFollowUpButton.action = #selector(handleSendFollowUp)
        sendFollowUpButton.translatesAutoresizingMaskIntoConstraints = false

        followUpBox.addSubview(followUpField)
        followUpBox.addSubview(sendFollowUpButton)

        // 底部状态与操作栏
        statusLabel.font = NSFont.systemFont(ofSize: 11.5)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        stopOrRetryButton.bezelStyle = .rounded
        stopOrRetryButton.controlSize = .regular
        stopOrRetryButton.target = self
        stopOrRetryButton.action = #selector(handleStopOrRetry)
        stopOrRetryButton.translatesAutoresizingMaskIntoConstraints = false

        saveButton.bezelStyle = .rounded
        saveButton.controlSize = .regular
        saveButton.target = self
        saveButton.action = #selector(handleSaveMarkdown)
        saveButton.translatesAutoresizingMaskIntoConstraints = false

        copyButton.bezelStyle = .rounded
        copyButton.controlSize = .regular
        copyButton.target = self
        copyButton.action = #selector(handleCopy)
        copyButton.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(modeSegment)
        root.addSubview(scrollView)
        root.addSubview(followUpBox)
        root.addSubview(statusLabel)
        root.addSubview(stopOrRetryButton)
        root.addSubview(saveButton)
        root.addSubview(copyButton)

        NSLayoutConstraint.activate([
            modeSegment.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            modeSegment.centerXAnchor.constraint(equalTo: root.centerXAnchor),

            scrollView.topAnchor.constraint(equalTo: modeSegment.bottomAnchor, constant: 12),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            scrollView.bottomAnchor.constraint(equalTo: followUpBox.topAnchor, constant: -10),

            followUpBox.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            followUpBox.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            followUpBox.bottomAnchor.constraint(equalTo: copyButton.topAnchor, constant: -10),
            followUpBox.heightAnchor.constraint(equalToConstant: 34),

            followUpField.leadingAnchor.constraint(equalTo: followUpBox.leadingAnchor, constant: 10),
            followUpField.trailingAnchor.constraint(equalTo: sendFollowUpButton.leadingAnchor, constant: -8),
            followUpField.centerYAnchor.constraint(equalTo: followUpBox.centerYAnchor),

            sendFollowUpButton.trailingAnchor.constraint(equalTo: followUpBox.trailingAnchor, constant: -6),
            sendFollowUpButton.centerYAnchor.constraint(equalTo: followUpBox.centerYAnchor),

            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            statusLabel.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: stopOrRetryButton.leadingAnchor, constant: -10),

            copyButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            copyButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            saveButton.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -8),
            saveButton.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),

            stopOrRetryButton.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -8),
            stopOrRetryButton.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor)
        ])

        updateHeader(for: currentTask)
    }

    private func updateHeader(for task: AITaskKind) {
        let visionTag = imageDataURI != nil ? L(" · 识图", " · Vision") : ""
        window?.title = "\(task.title) — \(sourceLabel)\(visionTag)"
        switch task {
        case .summarize:
            followUpField.placeholderString = L("继续问这份文件，按回车发送…", "Ask more about this file and press Return…")
        case .explain:
            followUpField.placeholderString = L("给条修复命令，或继续追问…", "Ask for a fix command or follow-up…")
        case .translate:
            followUpField.placeholderString = L("换种说法，或继续追问…", "Ask to rephrase or follow up…")
        case .toMarkdown:
            followUpField.placeholderString = L("调整排版格式，或继续追问…", "Adjust formatting or follow up…")
        case .batchRename:
            followUpField.placeholderString = L("继续调整命名规则，按回车发送…", "Refine the naming rule and press Return…")
        }
    }

    private func saveCurrentTabToCacheIfCompleted() {
        guard !isStreaming, !lastAssistantReply.isEmpty,
              let storage = textView.textStorage, storage.length > 0 else { return }
        let snapshot = NSAttributedString(attributedString: storage)
        taskCache[currentTask] = CachedTabState(
            attributedText: snapshot,
            rawTranscript: rawMarkdownTranscript,
            history: conversationHistory,
            lastReply: lastAssistantReply,
            statusText: statusLabel.stringValue
        )
    }

    private func restoreTabFromCache(_ cached: CachedTabState, for task: AITaskKind) {
        currentTask = task
        updateHeader(for: task)
        conversationHistory = cached.history
        lastAssistantReply = cached.lastReply
        rawMarkdownTranscript = cached.rawTranscript
        textView.textStorage?.setAttributedString(cached.attributedText)
        textView.scrollToEndOfDocument(nil)
        isStreaming = false
        sendFollowUpButton.isEnabled = true
        stopOrRetryButton.title = L("重新生成", "Retry")
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = cached.statusText
        window?.makeFirstResponder(followUpField)
    }

    private func startInitialTurn(for task: AITaskKind, forceRefresh: Bool = false) {
        if !forceRefresh, let cached = taskCache[task] {
            streamHandle?.cancel()
            streamHandle = nil
            restoreTabFromCache(cached, for: task)
            return
        }

        currentTask = task
        updateHeader(for: task)
        taskCache.removeValue(forKey: task)

        let promptInput: String
        if imageDataURI != nil {
            if sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                promptInput = L("请结合图片内容直接执行任务。", "Please complete the task directly from the attached image.")
            } else {
                promptInput = L(
                    "以下是图片的本地 OCR 辅助参考文字（请以图片实际画面为准）：\n\n\(sourceText)",
                    "Reference OCR text from the image (rely primarily on the visual image):\n\n\(sourceText)"
                )
            }
        } else {
            promptInput = sourceText
        }

        conversationHistory = [AIChatMessage(role: "user", text: promptInput, imageDataURI: imageDataURI)]
        rawMarkdownTranscript = ""
        textView.textStorage?.setAttributedString(NSAttributedString(string: ""))
        activeReplyStartOffset = 0
        executeStreamTurn(isFollowUp: false)
    }

    private func executeStreamTurn(isFollowUp: Bool) {
        streamGeneration &+= 1
        let gen = streamGeneration
        streamHandle?.cancel()
        streamHandle = nil

        let config = ExternalToolManager.loadPreferences().effectiveAIConfig
        let apiKey = AISecretStore.loadAPIKey()

        startedAt = Date()
        firstTokenLatency = nil
        isStreaming = true
        lastAssistantReply = ""
        activeReplyStartOffset = textView.textStorage?.length ?? 0
        stopOrRetryButton.title = L("停止", "Stop")
        sendFollowUpButton.isEnabled = false
        statusLabel.textColor = .secondaryLabelColor

        // 如实反映会话状态：常驻暖进程复用 vs 首次预热 vs API 直连
        if config.mode == .localCLI && config.localCLI == .agy {
            if AgyWarmSession.shared.isWarmReady {
                statusLabel.stringValue = L(
                    "思考中 · Antigravity (常驻会话)…",
                    "Thinking · Antigravity (warm session)…"
                )
            } else {
                statusLabel.stringValue = L(
                    "首次预热 Antigravity (agy)…",
                    "Warming up Antigravity (agy)…"
                )
            }
        } else if config.mode == .api {
            statusLabel.stringValue = L(
                "思考中 · \(config.activeDisplayName)…",
                "Thinking · \(config.activeDisplayName)…"
            )
        } else {
            statusLabel.stringValue = L(
                "正在调用 \(config.activeDisplayName)…",
                "Running \(config.activeDisplayName)…"
            )
        }

        var currentTurnBuffer = ""
        streamHandle = AIClient.streamConversation(
            config: config,
            apiKey: apiKey,
            task: currentTask,
            messages: conversationHistory,
            onDelta: { [weak self] delta in
                guard let self = self, self.streamGeneration == gen else { return }
                if self.firstTokenLatency == nil {
                    self.firstTokenLatency = Date().timeIntervalSince(self.startedAt)
                }
                currentTurnBuffer += delta
                let para = NSMutableParagraphStyle()
                para.lineSpacing = 4.2
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 13.5, weight: .regular),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: para
                ]
                self.textView.textStorage?.append(NSAttributedString(string: delta, attributes: attrs))
                self.textView.scrollToEndOfDocument(nil)
                let ttft = self.firstTokenLatency.map { String(format: "%.1fs", $0) } ?? ""
                self.statusLabel.stringValue = L(
                    "流式生成中 · 首字 \(ttft) · \(currentTurnBuffer.count) 字",
                    "Streaming · TTFT \(ttft) · \(currentTurnBuffer.count) chars"
                )
            },
            onComplete: { [weak self] result in
                guard let self = self, self.streamGeneration == gen else { return }
                self.isStreaming = false
                self.streamHandle = nil
                self.sendFollowUpButton.isEnabled = true
                self.stopOrRetryButton.title = L("重新生成", "Retry")
                let elapsed = String(format: "%.1fs", Date().timeIntervalSince(self.startedAt))

                switch result {
                case .success(let finalText):
                    self.lastAssistantReply = finalText
                    self.conversationHistory.append(AIChatMessage(role: "assistant", text: finalText))
                    if self.rawMarkdownTranscript.isEmpty {
                        self.rawMarkdownTranscript = finalText
                    } else {
                        self.rawMarkdownTranscript += "\n\n" + finalText
                    }
                    // 流式完成后即时应用原生 Markdown 富文本渲染（标题加粗、代码块高亮、列表美化）
                    if let storage = self.textView.textStorage {
                        let start = min(self.activeReplyStartOffset, storage.length)
                        let replaceRange = NSRange(location: start, length: storage.length - start)
                        let rendered = MarkdownLiteRenderer.render(finalText)
                        storage.replaceCharacters(in: replaceRange, with: rendered)
                        self.textView.scrollToEndOfDocument(nil)
                        self.renderedSnapshotString = self.textView.string
                    }
                    self.statusLabel.textColor = .secondaryLabelColor
                    self.statusLabel.stringValue = L(
                        "完成 · \(config.activeDisplayName) · \(finalText.count) 字 · \(elapsed)",
                        "Done · \(config.activeDisplayName) · \(finalText.count) chars · \(elapsed)"
                    )
                    self.saveCurrentTabToCacheIfCompleted()
                    self.window?.makeFirstResponder(self.followUpField)
                case .failure(let error):
                    self.statusLabel.textColor = .systemOrange
                    self.statusLabel.stringValue = L("请求失败：\(error.localizedDescription)", "Failed: \(error.localizedDescription)")
                    if !isFollowUp && self.textView.string.isEmpty {
                        self.textView.string = L(
                            "⚠️ \(error.localizedDescription)\n\n可以打开「设置 → AI」检查配置，点「测试连接」看看能不能连上。",
                            "⚠️ \(error.localizedDescription)\n\nOpen Settings → AI to check your setup and click Test."
                        )
                    } else if isFollowUp {
                        if self.conversationHistory.last?.role == "user" {
                            self.conversationHistory.removeLast()
                        }
                        self.appendStyled("\n⚠️ \(error.localizedDescription)\n", color: .systemOrange, weight: .medium)
                    }
                }
            }
        )
    }

    private func appendStyled(_ str: String, color: NSColor, weight: NSFont.Weight) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13.5, weight: weight),
            .foregroundColor: color
        ]
        textView.textStorage?.append(NSAttributedString(string: str, attributes: attrs))
        textView.scrollToEndOfDocument(nil)
    }

    // MARK: - NSTextFieldDelegate (回车发送追问)

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            handleSendFollowUp()
            return true
        }
        return false
    }

    // MARK: - Actions

    @objc private func handleSendFollowUp() {
        guard !isStreaming else { return }
        let question = followUpField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }

        followUpField.stringValue = ""
        conversationHistory.append(AIChatMessage(role: "user", text: question))
        if !rawMarkdownTranscript.isEmpty {
            rawMarkdownTranscript += "\n\n---\n\n**\(L("你", "You"))**: \(question)\n\n"
        }

        if !textView.string.isEmpty {
            appendStyled("\n\n──────────────\n", color: .tertiaryLabelColor, weight: .regular)
        }
        appendStyled(L("你\n", "You\n"), color: .controlAccentColor, weight: .semibold)
        appendStyled("\(question)\n\n", color: .labelColor, weight: .regular)
        appendStyled("AI\n", color: .secondaryLabelColor, weight: .semibold)

        executeStreamTurn(isFollowUp: true)
    }

    @objc private func modeSegmentChanged() {
        let idx = modeSegment.selectedSegment
        guard idx >= 0, idx < taskOrder.count else { return }
        let nextTask = taskOrder[idx]
        guard nextTask != currentTask else { return }
        saveCurrentTabToCacheIfCompleted()
        startInitialTurn(for: nextTask, forceRefresh: false)
    }

    @objc private func handleStopOrRetry() {
        if isStreaming {
            streamGeneration &+= 1
            streamHandle?.cancel()
            streamHandle = nil
            isStreaming = false
            sendFollowUpButton.isEnabled = true
            stopOrRetryButton.title = L("重新生成", "Retry")
            statusLabel.stringValue = L("已停止生成", "Stopped")
        } else {
            startInitialTurn(for: currentTask, forceRefresh: true)
        }
    }

    @objc private func handleCopy() {
        let userEdited = !renderedSnapshotString.isEmpty && textView.string != renderedSnapshotString
        let raw = userEdited ? textView.string : (lastAssistantReply.isEmpty ? textView.string : lastAssistantReply)
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onCopy(text)
        ToastHUD.shared.show(
            message: L("已复制 AI 结果", "Copied AI Response"),
            subtitle: L("共 \(text.count) 字", "\(text.count) chars"),
            symbol: "doc.on.clipboard.fill",
            tint: .systemPurple
        )
    }

    @objc private func handleSaveMarkdown() {
        let userEdited = !renderedSnapshotString.isEmpty && textView.string != renderedSnapshotString
        let raw = userEdited ? textView.string : (rawMarkdownTranscript.isEmpty ? textView.string : rawMarkdownTranscript)
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        let baseName = "\(currentTask.title)-\(fmt.string(from: Date()))"
        let targetURL = FileCreationHelper.uniqueURL(in: saveDirectory, baseName: baseName, ext: "md")
        do {
            let saved = try FileCreationHelper.createFile(at: targetURL, content: Data(text.utf8))
            NSWorkspace.shared.activateFileViewerSelecting([saved])
            ToastHUD.shared.show(
                message: L("已保存为 Markdown", "Saved as Markdown"),
                subtitle: saved.lastPathComponent,
                symbol: "doc.badge.plus",
                tint: .systemGreen
            )
        } catch {
            ToastHUD.shared.show(
                message: L("保存失败", "Save Failed"),
                subtitle: error.localizedDescription,
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange
            )
        }
    }
}

/// 零第三方依赖的轻量原生 Markdown 富文本渲染器（支持标题、代码块、行内代码、加粗、列表、引用）
enum MarkdownLiteRenderer {
    static func render(_ markdown: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        var inCodeBlock = false
        var codeBlockLines: [String] = []

        func flushCodeBlock() {
            guard !codeBlockLines.isEmpty else { return }
            let codeText = codeBlockLines.joined(separator: "\n")
            let para = NSMutableParagraphStyle()
            para.lineSpacing = 3.2
            para.headIndent = 10
            para.firstLineHeadIndent = 10
            para.tailIndent = -10
            para.paragraphSpacingBefore = 5
            para.paragraphSpacing = 6

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 12.2, weight: .regular),
                .foregroundColor: NSColor.systemTeal,
                .backgroundColor: NSColor.quaternaryLabelColor.withAlphaComponent(0.28),
                .paragraphStyle: para
            ]
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            result.append(NSAttributedString(string: codeText, attributes: attrs))
            codeBlockLines.removeAll()
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCodeBlock {
                    flushCodeBlock()
                    inCodeBlock = false
                } else {
                    inCodeBlock = true
                }
                continue
            }

            if inCodeBlock {
                codeBlockLines.append(rawLine)
                continue
            }

            if result.length > 0 {
                result.append(NSAttributedString(string: "\n"))
            }

            if trimmed.isEmpty {
                continue
            }

            // 标题行（# / ## / ### / ####）
            if let heading = parseHeading(trimmed) {
                let para = NSMutableParagraphStyle()
                para.lineSpacing = 3.5
                para.paragraphSpacingBefore = result.length > 0 ? 7 : 0
                para.paragraphSpacing = 3
                let size: CGFloat = heading.level == 1 ? 16 : (heading.level == 2 ? 15 : 14)
                let baseAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: size, weight: .bold),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: para
                ]
                result.append(renderInline(heading.text, baseAttrs: baseAttrs, boldFont: NSFont.systemFont(ofSize: size, weight: .heavy)))
                continue
            }

            // 引用块（> ...）
            if trimmed.hasPrefix("> ") {
                let content = String(trimmed.dropFirst(2))
                let para = NSMutableParagraphStyle()
                para.lineSpacing = 4
                para.headIndent = 14
                para.firstLineHeadIndent = 4
                para.paragraphSpacing = 3
                let barAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 13.5, weight: .bold),
                    .foregroundColor: NSColor.systemPurple,
                    .paragraphStyle: para
                ]
                let bodyAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 13.2, weight: .regular),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: para
                ]
                result.append(NSAttributedString(string: "▎ ", attributes: barAttrs))
                result.append(renderInline(content, baseAttrs: bodyAttrs, boldFont: NSFont.systemFont(ofSize: 13.2, weight: .semibold)))
                continue
            }

            // 无序列表（- / *）
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let leadingSpaces = rawLine.prefix(while: { $0 == " " }).count
                let indentLevel = min(leadingSpaces / 2, 3)
                let content = String(trimmed.dropFirst(2))
                let para = NSMutableParagraphStyle()
                para.lineSpacing = 4.2
                para.firstLineHeadIndent = CGFloat(indentLevel) * 14 + 4
                para.headIndent = CGFloat(indentLevel) * 14 + 16
                para.paragraphSpacing = 2.5

                let bulletAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 13.5, weight: .semibold),
                    .foregroundColor: NSColor.systemBlue,
                    .paragraphStyle: para
                ]
                let bodyAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 13.5, weight: .regular),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: para
                ]
                result.append(NSAttributedString(string: "• ", attributes: bulletAttrs))
                result.append(renderInline(content, baseAttrs: bodyAttrs, boldFont: NSFont.systemFont(ofSize: 13.5, weight: .semibold)))
                continue
            }

            // 普通段落与有序列表
            let para = NSMutableParagraphStyle()
            para.lineSpacing = 4.2
            para.paragraphSpacing = 3
            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13.5, weight: .regular),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: para
            ]
            result.append(renderInline(rawLine, baseAttrs: bodyAttrs, boldFont: NSFont.systemFont(ofSize: 13.5, weight: .semibold)))
        }

        if inCodeBlock {
            flushCodeBlock()
        }
        return result
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        var hashes = 0
        for ch in line {
            if ch == "#" { hashes += 1 } else { break }
        }
        guard (1...4).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        return (hashes, rest.trimmingCharacters(in: .whitespaces))
    }

    /// 轻量扫描行内 `` `code` `` 与 `**bold**`
    private static func renderInline(
        _ text: String,
        baseAttrs: [NSAttributedString.Key: Any],
        boldFont: NSFont
    ) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let chars = Array(text)
        let n = chars.count
        var i = 0
        var plainBuf = ""

        func flushPlain() {
            if !plainBuf.isEmpty {
                out.append(NSAttributedString(string: plainBuf, attributes: baseAttrs))
                plainBuf.removeAll(keepingCapacity: true)
            }
        }

        while i < n {
            // 行内代码 `...`
            if chars[i] == "`" {
                var j = i + 1
                while j < n && chars[j] != "`" { j += 1 }
                if j < n && j > i + 1 {
                    flushPlain()
                    let codeStr = String(chars[(i + 1)..<j])
                    var codeAttrs = baseAttrs
                    codeAttrs[.font] = NSFont.monospacedSystemFont(ofSize: 12.3, weight: .medium)
                    codeAttrs[.foregroundColor] = NSColor.systemTeal
                    codeAttrs[.backgroundColor] = NSColor.quaternaryLabelColor.withAlphaComponent(0.32)
                    out.append(NSAttributedString(string: " \(codeStr) ", attributes: codeAttrs))
                    i = j + 1
                    continue
                }
            }

            // 加粗 **...**
            if i + 1 < n && chars[i] == "*" && chars[i + 1] == "*" {
                var j = i + 2
                while j + 1 < n && !(chars[j] == "*" && chars[j + 1] == "*") { j += 1 }
                if j + 1 < n && j > i + 2 {
                    flushPlain()
                    let boldStr = String(chars[(i + 2)..<j])
                    var boldAttrs = baseAttrs
                    boldAttrs[.font] = boldFont
                    out.append(NSAttributedString(string: boldStr, attributes: boldAttrs))
                    i = j + 2
                    continue
                }
            }

            plainBuf.append(chars[i])
            i += 1
        }
        flushPlain()
        return out
    }
}
