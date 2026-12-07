import Cocoa

/// 本地离线文字识别结果预览与导出窗口（继承共用标准窗口基类）
final class OCRResultWindowController: MSWindowController {
    private let sourceURLs: [URL]
    private let didAutoCopy: Bool
    private let onCopy: (String) -> Void
    private let onSaved: (URL) -> Void
    private let onFastTranslate: ((String) -> Void)?
    private let onAIAction: ((AITaskKind, String) -> Void)?
    private let onClosed: () -> Void

    private let badgeIcon = NSImageView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let textView = NSTextView()

    init(
        text: String,
        sourceURLs: [URL],
        didAutoCopy: Bool = false,
        onCopy: @escaping (String) -> Void,
        onSaved: @escaping (URL) -> Void,
        onFastTranslate: ((String) -> Void)? = nil,
        onAIAction: ((AITaskKind, String) -> Void)? = nil,
        onClosed: @escaping () -> Void
    ) {
        self.sourceURLs = sourceURLs
        self.didAutoCopy = didAutoCopy
        self.onCopy = onCopy
        self.onSaved = onSaved
        self.onFastTranslate = onFastTranslate
        self.onAIAction = onAIAction
        self.onClosed = onClosed

        let titleText = sourceURLs.count > 1
            ? L("识别图片文字（\(sourceURLs.count) 张图片）", "Extracted Text (\(sourceURLs.count) images)")
            : L("识别图片文字 — \(sourceURLs.first?.lastPathComponent ?? "")", "Extracted Text — \(sourceURLs.first?.lastPathComponent ?? "")")

        super.init(
            title: titleText,
            contentSize: NSSize(width: 560, height: 390),
            minSize: NSSize(width: 440, height: 280),
            resizable: true,
            autosaveKey: "OCRResultWindow"
        )
        setupUI(initialText: text)
    }

    private func setupUI(initialText: String) {
        let vibrancy = rootEffectView

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = MSStyle.Spacing.md
        root.translatesAutoresizingMaskIntoConstraints = false
        vibrancy.addSubview(root)

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: vibrancy.topAnchor, constant: 14),
            root.leadingAnchor.constraint(equalTo: vibrancy.leadingAnchor, constant: 18),
            root.trailingAnchor.constraint(equalTo: vibrancy.trailingAnchor, constant: -18),
            root.bottomAnchor.constraint(equalTo: vibrancy.bottomAnchor, constant: -16)
        ])

        // 顶部状态栏
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 6

        if let img = NSImage(systemSymbolName: didAutoCopy ? "checkmark.circle.fill" : "text.viewfinder", accessibilityDescription: nil) {
            badgeIcon.image = img
            badgeIcon.contentTintColor = didAutoCopy ? .systemGreen : .secondaryLabelColor
        }
        badgeIcon.setContentHuggingPriority(.required, for: .horizontal)
        headerRow.addArrangedSubview(badgeIcon)

        if didAutoCopy {
            statusLabel.stringValue = L(
                "共 \(initialText.count) 字，已复制到剪贴板，可以直接改",
                "\(initialText.count) chars, copied, editable"
            )
        } else {
            statusLabel.stringValue = L(
                "共 \(initialText.count) 字，可以直接改",
                "\(initialText.count) chars, editable"
            )
        }
        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headerRow.addArrangedSubview(statusLabel)

        root.addArrangedSubview(headerRow)
        headerRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // 圆角滚动文本框
        let scrollContainer = NSView()
        scrollContainer.wantsLayer = true
        scrollContainer.layer?.cornerRadius = 10
        scrollContainer.layer?.masksToBounds = true
        scrollContainer.layer?.borderWidth = 0.8
        scrollContainer.layer?.borderColor = NSColor.separatorColor.cgColor
        scrollContainer.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.78)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = NSFont.systemFont(ofSize: 13.5)
        textView.textColor = .labelColor
        textView.string = initialText

        scrollView.documentView = textView
        scrollContainer.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: scrollContainer.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: scrollContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: scrollContainer.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: scrollContainer.bottomAnchor)
        ])

        root.addArrangedSubview(scrollContainer)
        scrollContainer.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        scrollContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true

        // 底部精简操作栏：仅保留「存储…」「AI」（弹出菜单）「复制全部」（默认高亮按钮）三枚，删去与红点重复的「关闭」
        let footerRow = NSStackView()
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = MSStyle.Spacing.sm

        let saveBtn = MSNativeButton.make(title: L("存储…", "Save…"), target: self, action: #selector(handleSaveDialog))
        footerRow.addArrangedSubview(saveBtn)

        let aiReady = ExternalToolManager.loadPreferences().effectiveAIConfig.isReady && onAIAction != nil
        if onFastTranslate != nil || aiReady {
            let aiPopup = MSNativePopUpButton(frame: .zero, pullsDown: true)
            aiPopup.bezelStyle = .rounded
            aiPopup.controlSize = .regular
            aiPopup.translatesAutoresizingMaskIntoConstraints = false
            aiPopup.addItem(withTitle: L("AI", "AI"))
            if onFastTranslate != nil {
                let transItem = NSMenuItem(title: L("翻译", "Translate"), action: #selector(handleFastTranslate), keyEquivalent: "")
                transItem.target = self
                aiPopup.menu?.addItem(transItem)
            }
            if aiReady {
                let explainItem = NSMenuItem(title: L("AI 解释", "AI Explain"), action: #selector(handleAIExplain), keyEquivalent: "")
                explainItem.target = self
                aiPopup.menu?.addItem(explainItem)

                let mdItem = NSMenuItem(title: L("转为 Markdown", "Convert to Markdown"), action: #selector(handleAIToMarkdown), keyEquivalent: "")
                mdItem.target = self
                aiPopup.menu?.addItem(mdItem)
            }
            footerRow.addArrangedSubview(aiPopup)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        footerRow.addArrangedSubview(spacer)

        let copyBtn = MSNativeButton.make(title: L("复制全部", "Copy All"), target: self, action: #selector(handleCopyAll), isDefault: true)
        footerRow.addArrangedSubview(copyBtn)

        root.addArrangedSubview(footerRow)
        footerRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    func showAndFocus() {
        presentAndFocus()
        // 不强制聚焦到多行文本框，打开后直接按回车即可触发默认按钮「复制全部」
        window?.makeFirstResponder(nil)
    }

    override func onWindowWillClose() {
        onClosed()
    }

    @objc private func handleCopyAll() {
        let currentText = textView.string
        onCopy(currentText)
        if let img = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) {
            badgeIcon.image = img
            badgeIcon.contentTintColor = .systemGreen
        }
        statusLabel.stringValue = L("已复制最新全文到剪贴板 · 共 \(currentText.count) 字", "Copied \(currentText.count) chars to clipboard")
    }

    @objc private func handleSaveDialog() {
        let panel = NSSavePanel()
        panel.title = L("存储识别文字", "Save Extracted Text")
        let defaultDir = sourceURLs.first?.deletingLastPathComponent()
            ?? AppConfig.realHomeDirectoryURL.appendingPathComponent("Desktop", isDirectory: true)
        panel.directoryURL = defaultDir
        let baseName = sourceURLs.count > 1
            ? L("识别文字", "ExtractedText")
            : (sourceURLs.first?.deletingPathExtension().lastPathComponent ?? L("识别文字", "ExtractedText"))
        panel.nameFieldStringValue = "\(baseName).txt"

        // 格式选择附栏：让用户在保存时直接选 .txt 或 .md
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 34))
        let fmtLabel = NSTextField(labelWithString: L("文件格式：", "Format:"))
        fmtLabel.font = NSFont.systemFont(ofSize: 12.5)
        fmtLabel.frame = NSRect(x: 8, y: 8, width: 68, height: 18)
        let fmtPopup = NSPopUpButton(frame: NSRect(x: 78, y: 4, width: 170, height: 26), pullsDown: false)
        fmtPopup.addItems(withTitles: [
            L("纯文本 (.txt)", "Plain Text (.txt)"),
            L("Markdown (.md)", "Markdown (.md)")
        ])
        accessory.addSubview(fmtLabel)
        accessory.addSubview(fmtPopup)
        panel.accessoryView = accessory

        let finishSave: (NSApplication.ModalResponse) -> Void = { [weak self] resp in
            guard let self = self, resp == .OK, var destURL = panel.url else { return }
            let wantedExt = fmtPopup.indexOfSelectedItem == 1 ? "md" : "txt"
            if destURL.pathExtension.lowercased() != wantedExt {
                destURL = destURL.deletingPathExtension().appendingPathExtension(wantedExt)
            }
            let data = self.textView.string.data(using: .utf8) ?? Data()
            do {
                try data.write(to: destURL, options: .atomic)
                self.onSaved(destURL)
                self.statusLabel.stringValue = L("已存储为 \(destURL.lastPathComponent)", "Saved as \(destURL.lastPathComponent)")
            } catch {
                self.statusLabel.stringValue = L("存储失败：\(error.localizedDescription)", "Save failed: \(error.localizedDescription)")
            }
        }

        if let win = window {
            panel.beginSheetModal(for: win, completionHandler: finishSave)
        } else {
            finishSave(panel.runModal())
        }
    }

    @objc private func handleFastTranslate() {
        let currentText = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !currentText.isEmpty else { return }
        onFastTranslate?(currentText)
    }
    @objc private func handleAIExplain() { triggerAI(.explain) }
    @objc private func handleAIToMarkdown() { triggerAI(.toMarkdown) }

    private func triggerAI(_ kind: AITaskKind) {
        let currentText = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !currentText.isEmpty else { return }
        onAIAction?(kind, currentText)
    }
}
