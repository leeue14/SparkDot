import Cocoa

/// AI 批量重命名撤销管理器：记录最近一次批量改名映射，支持 Toast 一键撤销或菜单栏随时撤回
final class AIRenameUndoManager {
    static let shared = AIRenameUndoManager()
    static let didChangeNotification = Notification.Name("SparkDot.AIRenameUndoDidChange")

    struct RenamePair {
        let originalURL: URL
        let renamedURL: URL
    }

    private var lastBatch: [RenamePair] = []

    private init() {}

    var hasUndoableBatch: Bool { !lastBatch.isEmpty }
    var lastBatchCount: Int { lastBatch.count }

    func record(_ pairs: [RenamePair]) {
        lastBatch = pairs
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// 逆序安全撤回上一批重命名
    func undoLastBatch() {
        guard !lastBatch.isEmpty else {
            ToastHUD.shared.show(
                message: L("暂无可撤销的重命名记录", "Nothing to Undo"),
                symbol: "arrow.uturn.backward",
                tint: .systemOrange
            )
            return
        }

        let batch = lastBatch
        lastBatch = []
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)

        let fm = FileManager.default
        var restoredURLs: [URL] = []
        var skippedCount = 0

        for pair in batch.reversed() {
            guard fm.fileExists(atPath: pair.renamedURL.path) else {
                skippedCount += 1
                continue
            }
            if pair.originalURL.path.lowercased() != pair.renamedURL.path.lowercased(),
               fm.fileExists(atPath: pair.originalURL.path) {
                skippedCount += 1
                continue
            }
            do {
                try fm.moveItem(at: pair.renamedURL, to: pair.originalURL)
                restoredURLs.append(pair.originalURL)
            } catch {
                skippedCount += 1
            }
        }

        if !restoredURLs.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(restoredURLs)
            ToastHUD.shared.show(
                message: L("已撤销 \(restoredURLs.count) 项重命名", "Undid \(restoredURLs.count) Rename(s)"),
                subtitle: skippedCount > 0
                    ? L("另有 \(skippedCount) 项因文件已移动或重名跳过", "\(skippedCount) skipped")
                    : restoredURLs.first?.lastPathComponent,
                symbol: "arrow.uturn.backward.circle.fill",
                tint: .systemBlue,
                duration: 2.0
            )
        } else {
            ToastHUD.shared.show(
                message: L("未能撤销重命名", "Unable to Undo Rename"),
                subtitle: L("原文件可能已被移动或覆盖", "Files may have been moved or modified"),
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange,
                duration: 2.2
            )
        }
    }
}

/// AI 智能重命名预览确认窗：支持单选与多选批量，先预览、可逐条勾选与手改，确认后再安全执行改名
final class AIRenameWindowController: MSWindowController {
    private struct RowControls {
        let originalURL: URL
        let checkbox: NSButton
        let newNameField: NSTextField
    }

    private let fileURLs: [URL]
    private let onClose: () -> Void

    private var rows: [RowControls] = []
    private let statusLabel = NSTextField(labelWithString: "")
    private let listStack = NSStackView()
    private let retryButton = MSNativeButton(title: L("重新生成", "Regenerate"), target: nil, action: nil)
    private let applyButton = MSNativeButton(title: L("应用重命名", "Apply Rename"), target: nil, action: nil)

    init(fileURLs: [URL], onClose: @escaping () -> Void) {
        self.fileURLs = Array(fileURLs.prefix(20))
        self.onClose = onClose

        let initialH = min(max(CGFloat(self.fileURLs.count) * 40 + 116, 220), 460)
        super.init(
            title: L("AI 智能重命名预览（共 \(self.fileURLs.count) 项）", "AI Smart Rename Preview (\(self.fileURLs.count) items)"),
            contentSize: NSSize(width: 660, height: initialH),
            minSize: NSSize(width: 560, height: 220),
            resizable: true,
            autosaveKey: "AIRenameWindow"
        )
        setupUI()
    }

    func showAndGenerate() {
        presentAndFocus()
        generateSuggestions()
    }

    override func onWindowWillClose() {
        onClose()
    }

    private func setupUI() {
        let root = rootEffectView

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 14
        scroll.layer?.masksToBounds = true

        let docView = FlippedContentView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 10
        listStack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        listStack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(listStack)
        scroll.documentView = docView

        statusLabel.font = NSFont.systemFont(ofSize: 11.5)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let cancelBtn = MSNativeButton.make(title: L("取消", "Cancel"), target: self, action: #selector(handleCancel), isCancel: true)
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false

        retryButton.title = L("重新生成", "Regenerate")
        retryButton.bezelStyle = .rounded
        retryButton.target = self
        retryButton.action = #selector(handleRetry)
        retryButton.translatesAutoresizingMaskIntoConstraints = false

        applyButton.title = L("应用重命名", "Apply Rename")
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"
        applyButton.target = self
        applyButton.action = #selector(handleApply)
        applyButton.isEnabled = false
        applyButton.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(scroll)
        root.addSubview(statusLabel)
        root.addSubview(retryButton)
        root.addSubview(cancelBtn)
        root.addSubview(applyButton)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            scroll.bottomAnchor.constraint(equalTo: applyButton.topAnchor, constant: -14),

            docView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            listStack.topAnchor.constraint(equalTo: docView.topAnchor),
            listStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            listStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),

            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            statusLabel.centerYAnchor.constraint(equalTo: applyButton.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: retryButton.leadingAnchor, constant: -10),

            applyButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            applyButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),

            cancelBtn.trailingAnchor.constraint(equalTo: applyButton.leadingAnchor, constant: -8),
            cancelBtn.centerYAnchor.constraint(equalTo: applyButton.centerYAnchor),

            retryButton.trailingAnchor.constraint(equalTo: cancelBtn.leadingAnchor, constant: -8),
            retryButton.centerYAnchor.constraint(equalTo: applyButton.centerYAnchor)
        ])

        renderInitialRows(suggestions: nil)
    }

    private func renderInitialRows(suggestions: [String]?) {
        listStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows.removeAll()

        for (idx, url) in fileURLs.enumerated() {
            let origName = url.lastPathComponent
            let suggested: String
            if let suggestions, suggestions.indices.contains(idx) {
                suggested = suggestions[idx]
            } else {
                suggested = origName
            }

            let rowView = NSStackView()
            rowView.orientation = .horizontal
            rowView.alignment = .centerY
            rowView.spacing = 8
            rowView.translatesAutoresizingMaskIntoConstraints = false

            let cb = NSButton(checkboxWithTitle: "", target: self, action: #selector(rowSelectionChanged))
            cb.state = (suggested != origName) ? .on : .off
            cb.setContentHuggingPriority(.required, for: .horizontal)

            let origLabel = NSTextField(labelWithString: origName)
            origLabel.font = NSFont.systemFont(ofSize: 12.5)
            origLabel.textColor = .secondaryLabelColor
            origLabel.lineBreakMode = .byTruncatingMiddle
            origLabel.toolTip = origName
            origLabel.translatesAutoresizingMaskIntoConstraints = false
            origLabel.widthAnchor.constraint(equalToConstant: 210).isActive = true

            let arrow = NSTextField(labelWithString: "→")
            arrow.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
            arrow.textColor = .tertiaryLabelColor
            arrow.setContentHuggingPriority(.required, for: .horizontal)

            let field = NSTextField(string: suggested)
            field.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
            field.isBezeled = true
            field.bezelStyle = .roundedBezel
            field.placeholderString = L("输入新文件名…", "Enter new filename…")
            field.translatesAutoresizingMaskIntoConstraints = false

            rowView.addArrangedSubview(cb)
            rowView.addArrangedSubview(origLabel)
            rowView.addArrangedSubview(arrow)
            rowView.addArrangedSubview(field)

            listStack.addArrangedSubview(rowView)
            rowView.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -24).isActive = true

            rows.append(RowControls(originalURL: url, checkbox: cb, newNameField: field))
        }
        updateApplyButtonState()
    }

    private func generateSuggestions() {
        retryButton.isEnabled = false
        applyButton.isEnabled = false
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L(
            "正在本地提取 \(fileURLs.count) 个文件内容摘要…",
            "Extracting previews from \(fileURLs.count) file(s) locally…"
        )

        let urls = self.fileURLs
        let config = ExternalToolManager.loadPreferences().effectiveAIConfig
        let apiKey = AISecretStore.loadAPIKey()

        DispatchQueue.global(qos: .userInitiated).async {
            var itemDescriptions: [String] = []
            for (idx, url) in urls.enumerated() {
                let preview = DocumentExtractor.extractShortPreviewSync(for: url, maxChars: 1200)
                let cleaned = preview.trimmingCharacters(in: .whitespacesAndNewlines)
                let body = cleaned.isEmpty ? "(无可读文本，仅依据原文件名推断)" : cleaned
                itemDescriptions.append("[\(idx + 1)] 原文件名：\(url.lastPathComponent)\n内容摘要：\n\(body)")
            }
            let prompt = "请为以下 \(urls.count) 个文件生成规范的新文件名 JSON 数组：\n\n" + itemDescriptions.joined(separator: "\n\n---\n\n")

            DispatchQueue.main.async { [weak self] in
                self?.statusLabel.stringValue = L(
                    "正在请求 \(config.activeDisplayName) 生成命名建议…",
                    "Asking \(config.activeDisplayName) for filename suggestions…"
                )
            }

            AIClient.completeOnce(
                config: config,
                apiKey: apiKey,
                task: .batchRename,
                userText: prompt
            ) { [weak self] result in
                guard let self = self else { return }
                self.retryButton.isEnabled = true

                switch result {
                case .success(let rawText):
                    let originals = urls.map(\.lastPathComponent)
                    let suggestions = AIClient.parseBatchRenameSuggestions(from: rawText, originalNames: originals)
                    self.renderInitialRows(suggestions: suggestions)
                    let changedCount = zip(originals, suggestions).filter { $0 != $1 }.count
                    self.statusLabel.textColor = .secondaryLabelColor
                    self.statusLabel.stringValue = changedCount > 0
                        ? L("已生成 \(changedCount) 条建议，可直接双击微调后点击应用", "Generated \(changedCount) suggestion(s). Edit inline or click Apply.")
                        : L("模型建议保持原文件名，也可手动输入后应用", "Model suggests keeping current names; you can still edit manually.")
                case .failure(let error):
                    self.statusLabel.textColor = .systemOrange
                    self.statusLabel.stringValue = L("生成失败：\(error.localizedDescription)", "Failed: \(error.localizedDescription)")
                    self.updateApplyButtonState()
                }
            }
        }
    }

    private func updateApplyButtonState() {
        let selectedCount = rows.filter { $0.checkbox.state == .on }.count
        applyButton.title = selectedCount > 0
            ? L("应用重命名 (\(selectedCount) 项)", "Apply Rename (\(selectedCount))")
            : L("应用重命名", "Apply Rename")
        applyButton.isEnabled = selectedCount > 0
    }

    @objc private func rowSelectionChanged() {
        updateApplyButtonState()
    }

    @objc private func handleRetry() {
        generateSuggestions()
    }

    @objc private func handleCancel() {
        window?.close()
    }

    @objc private func handleApply() {
        let fm = FileManager.default
        var renamedURLs: [URL] = []
        var renamedPairs: [AIRenameUndoManager.RenamePair] = []
        var failedMessages: [String] = []

        for row in rows {
            guard row.checkbox.state == .on else { continue }
            let origURL = row.originalURL
            let origName = origURL.lastPathComponent
            let desiredName = row.newNameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

            if desiredName.isEmpty || desiredName == origName { continue }
            if desiredName.contains("/") {
                failedMessages.append("\(origName)：新文件名不能包含路径分隔符 /")
                continue
            }
            let dir = origURL.deletingLastPathComponent()
            if case .failure(let err) = FileCreationHelper.validateRelativeFileName(desiredName, in: dir) {
                failedMessages.append("\(origName)：\(err.localizedDescription)")
                continue
            }
            var destURL = dir.appendingPathComponent(desiredName)
            // 防意外覆盖已有文件：若同名目标已存在（且不是大小写改名自身），自动追加序号
            if destURL.path.lowercased() != origURL.path.lowercased(), fm.fileExists(atPath: destURL.path) {
                let base = (desiredName as NSString).deletingPathExtension
                let ext = (desiredName as NSString).pathExtension
                destURL = FileCreationHelper.uniqueURL(in: dir, baseName: base, ext: ext)
            }

            do {
                try fm.moveItem(at: origURL, to: destURL)
                renamedURLs.append(destURL)
                renamedPairs.append(AIRenameUndoManager.RenamePair(originalURL: origURL, renamedURL: destURL))
            } catch {
                failedMessages.append("\(origName)：\(error.localizedDescription)")
            }
        }

        window?.close()

        if !renamedURLs.isEmpty {
            AIRenameUndoManager.shared.record(renamedPairs)
            NSWorkspace.shared.activateFileViewerSelecting(renamedURLs)
            ToastHUD.shared.show(
                message: L("已重命名 \(renamedURLs.count) 个文件", "Renamed \(renamedURLs.count) File(s)"),
                subtitle: failedMessages.isEmpty ? renamedURLs.first?.lastPathComponent : L("另有 \(failedMessages.count) 项跳过", "\(failedMessages.count) skipped"),
                symbol: "pencil.line",
                tint: .systemGreen,
                duration: 30.0,
                actionTitle: L("撤销", "Undo"),
                onAction: {
                    AIRenameUndoManager.shared.undoLastBatch()
                }
            )
        } else if !failedMessages.isEmpty {
            ToastHUD.shared.show(
                message: L("重命名没有成功", "Rename Failed"),
                subtitle: failedMessages.first,
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange,
                duration: 2.2
            )
        }
    }
}

private final class FlippedContentView: NSView {
    override var isFlipped: Bool { true }
}
