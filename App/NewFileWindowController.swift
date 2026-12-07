import Cocoa

/// 原生风格新建文件窗口（继承共用标准窗口基类）
final class NewFileWindowController: MSWindowController, NSTextFieldDelegate {
    private let targetDirectory: URL
    private let onCreated: (URL) -> Void
    private let onClosed: () -> Void

    private let dirLabel = NSTextField(labelWithString: "")
    private let nameField = NSTextField()
    private let hintLabel = NSTextField(labelWithString: "")
    private let createButton = MSNativeButton(title: L("创建文件", "Create"), target: nil, action: nil)

    private let quickExtensions = [".txt", ".md", ".json", ".py", ".sh", ".ts"]

    init(
        targetDirectory: URL,
        onCreated: @escaping (URL) -> Void,
        onClosed: @escaping () -> Void
    ) {
        self.targetDirectory = targetDirectory
        self.onCreated = onCreated
        self.onClosed = onClosed

        super.init(
            title: L("新建文件", "New File"),
            contentSize: NSSize(width: 472, height: 176),
            minSize: NSSize(width: 420, height: 176),
            resizable: false,
            autosaveKey: "NewFileWindow"
        )
        setupUI()
    }

    private func setupUI() {
        let vibrancy = rootEffectView

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = MSStyle.Spacing.md
        root.translatesAutoresizingMaskIntoConstraints = false
        vibrancy.addSubview(root)

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: vibrancy.topAnchor, constant: 14),
            root.leadingAnchor.constraint(equalTo: vibrancy.leadingAnchor, constant: 20),
            root.trailingAnchor.constraint(equalTo: vibrancy.trailingAnchor, constant: -20),
            root.bottomAnchor.constraint(equalTo: vibrancy.bottomAnchor, constant: -16)
        ])

        // 顶部目录副标
        let displayPath = targetDirectory.path.replacingOccurrences(
            of: AppConfig.realHomeDirectoryURL.path,
            with: "~"
        )
        dirLabel.stringValue = L("位置：\(displayPath)", "Location: \(displayPath)")
        dirLabel.font = NSFont.systemFont(ofSize: 12)
        dirLabel.textColor = .secondaryLabelColor
        dirLabel.lineBreakMode = .byTruncatingMiddle
        dirLabel.maximumNumberOfLines = 1
        dirLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        root.addArrangedSubview(dirLabel)
        dirLabel.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // 聚焦输入框
        nameField.placeholderString = L("输入文件名（如 notes.md 或 sub/demo.txt）", "Enter filename (e.g. notes.md or sub/demo.txt)")
        nameField.font = NSFont.systemFont(ofSize: 14.5, weight: .regular)
        nameField.bezelStyle = .roundedBezel
        nameField.delegate = self
        nameField.target = self
        nameField.action = #selector(handleCreate)
        root.addArrangedSubview(nameField)
        nameField.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        nameField.heightAnchor.constraint(equalToConstant: 28).isActive = true

        // 快捷后缀行
        let extRow = NSStackView()
        extRow.orientation = .horizontal
        extRow.alignment = .centerY
        extRow.spacing = 6
        let extPrefix = NSTextField(labelWithString: L("快捷后缀", "Presets"))
        extPrefix.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        extPrefix.textColor = .secondaryLabelColor
        extRow.addArrangedSubview(extPrefix)

        for ext in quickExtensions {
            let btn = MSNativeButton(title: ext, target: self, action: #selector(applyQuickExtension(_:)))
            btn.bezelStyle = .inline
            btn.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .medium)
            extRow.addArrangedSubview(btn)
        }
        root.addArrangedSubview(extRow)

        // 底部提示 + 按钮行
        let footerRow = NSStackView()
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = MSStyle.Spacing.sm

        hintLabel.font = MSStyle.Font.caption
        hintLabel.textColor = MSStyle.Color.textSecondary
        hintLabel.stringValue = L("↩︎ 创建 · Esc 取消", "↩︎ Create · Esc Cancel")
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        footerRow.addArrangedSubview(hintLabel)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        footerRow.addArrangedSubview(spacer)

        let cancelButton = MSNativeButton.make(title: L("取消", "Cancel"), target: self, action: #selector(handleCancel), isCancel: true)
        footerRow.addArrangedSubview(cancelButton)

        createButton.title = L("创建文件", "Create")
        createButton.target = self
        createButton.action = #selector(handleCreate)
        createButton.keyEquivalent = "\r"
        createButton.bezelStyle = .rounded
        createButton.isEnabled = false
        footerRow.addArrangedSubview(createButton)

        root.addArrangedSubview(footerRow)
        footerRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    func showAndFocus() {
        let defaultExt = "txt"
        let defaultName = FileCreationHelper.uniqueURL(
            in: targetDirectory,
            baseName: L("未命名", "untitled"),
            ext: defaultExt
        ).lastPathComponent
        if nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            nameField.stringValue = defaultName
        }
        _ = validateInput()
        presentAndFocus()
        window?.makeFirstResponder(nameField)
        // 打开即选中文件名主干（不含后缀），直接敲字可替换、直接按回车立刻创建
        if let editor = nameField.currentEditor() {
            let full = nameField.stringValue
            let baseLen = (full as NSString).deletingPathExtension.count
            editor.selectedRange = NSRange(location: 0, length: baseLen > 0 ? baseLen : full.count)
        }
    }

    override func onWindowWillClose() {
        onClosed()
    }

    func controlTextDidChange(_ obj: Notification) {
        _ = validateInput()
    }

    @discardableResult
    private func validateInput() -> URL? {
        switch FileCreationHelper.validateRelativeFileName(nameField.stringValue, in: targetDirectory) {
        case .success(let targetURL):
            hintLabel.textColor = .secondaryLabelColor
            hintLabel.stringValue = L("↩︎ 创建 · Esc 取消", "↩︎ Create · Esc Cancel")
            createButton.isEnabled = true
            return targetURL
        case .failure(let err):
            if err == .empty {
                hintLabel.textColor = .secondaryLabelColor
                hintLabel.stringValue = L("↩︎ 创建 · Esc 取消", "↩︎ Create · Esc Cancel")
            } else {
                hintLabel.textColor = .systemRed
                hintLabel.stringValue = err.errorDescription ?? L("文件名不合法", "Invalid filename")
            }
            createButton.isEnabled = false
            return nil
        }
    }

    @objc private func applyQuickExtension(_ sender: NSButton) {
        let ext = sender.title
        var current = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty {
            current = "未命名\(ext)"
        } else {
            let url = URL(fileURLWithPath: current)
            let existingExt = url.pathExtension
            if existingExt.isEmpty {
                current += ext
            } else {
                let withoutExt = String(current.dropLast(existingExt.count + 1))
                current = withoutExt + ext
            }
        }
        nameField.stringValue = current
        _ = validateInput()
        window?.makeFirstResponder(nameField)
        if let editor = nameField.currentEditor() {
            let baseLen = max(0, current.count - ext.count)
            editor.selectedRange = NSRange(location: 0, length: baseLen)
        }
    }

    @objc private func handleCancel() {
        close()
    }

    @objc private func handleCreate() {
        guard let targetURL = validateInput() else { return }
        let ext = targetURL.pathExtension.lowercased()

        var initialContent = ""
        var executable = false
        if ext == "sh" {
            initialContent = "#!/bin/bash\n\n"
            executable = true
        } else if ext == "json" {
            initialContent = "{\n  \n}\n"
        }

        do {
            let data = initialContent.data(using: .utf8) ?? Data()
            try FileCreationHelper.createFile(at: targetURL, content: data, executable: executable)
            close()
            onCreated(targetURL)
        } catch {
            hintLabel.textColor = .systemRed
            hintLabel.stringValue = L("创建失败：\(error.localizedDescription)", "Failed: \(error.localizedDescription)")
        }
    }
}
