import Cocoa
import CryptoKit
import ImageIO

/// 右键「查看大小与详情」原生毛玻璃浮窗：
/// - 单文件：精确大小/字节数、创建与修改时间、图片像素分辨率（零全图解码）、一键异步流式计算 SHA-256 / MD5
/// - 文件夹 / 多选：后台异步实时统计总大小与文件数 + Top 12 空间占用排行（带彩色占比条，一键访达高亮定位）
final class FileInspectorWindowController: MSWindowController {
    private struct ChildBreakdownItem {
        let url: URL
        let name: String
        let isDirectory: Bool
        let sizeBytes: Int64
    }

    private let targetURLs: [URL]
    private let onCopy: (String) -> Void
    private let onClose: () -> Void

    private var cancelled = false
    private let cancelLock = NSLock()

    private let sizeHeroLabel = NSTextField(labelWithString: L("计算中…", "Calculating…"))
    private let sizeDetailLabel = NSTextField(labelWithString: "")
    private let progressSpinner = NSProgressIndicator()
    private let mainStack = NSStackView()
    private let bodyContainer = NSStackView()
    private let sha256Field = NSTextField(labelWithString: L("点击右侧按钮计算", "Click to calculate"))
    private let md5Field = NSTextField(labelWithString: L("点击右侧按钮计算", "Click to calculate"))
    private var sha256Value: String?
    private var md5Value: String?
    private var sha256InProgress = false
    private var md5InProgress = false
    private var userDidResizeWindow = false

    init(
        urls: [URL],
        onCopy: @escaping (String) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.targetURLs = urls
        self.onCopy = onCopy
        self.onClose = onClose

        let isSingleRegularFile = Self.isSingleFile(urls)
        let initialHeight: CGFloat = isSingleRegularFile ? 320 : 280

        let winTitle: String
        if urls.count == 1, let first = urls.first {
            winTitle = L("大小与详情 — \(first.lastPathComponent)", "Size & Details — \(first.lastPathComponent)")
        } else {
            winTitle = L("大小与详情（共 \(urls.count) 项）", "Size & Details (\(urls.count) items)")
        }

        super.init(
            title: winTitle,
            contentSize: NSSize(width: 600, height: initialHeight),
            minSize: NSSize(width: 520, height: 190),
            resizable: true,
            autosaveKey: nil
        )
        setupUI(isSingleFile: isSingleRegularFile)
    }

    func showAndInspect() {
        presentAndFocus()
        startInspection()
    }

    override func onWindowWillClose() {
        cancelLock.lock()
        cancelled = true
        cancelLock.unlock()
        onClose()
    }

    private func isCancelled() -> Bool {
        cancelLock.lock()
        let v = cancelled
        cancelLock.unlock()
        return v
    }

    private static func isSingleFile(_ urls: [URL]) -> Bool {
        guard urls.count == 1, let only = urls.first else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: only.path, isDirectory: &isDir) && !isDir.boolValue
    }

    private func setupUI(isSingleFile: Bool) {
        let root = rootEffectView

        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 14
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18)
        ])

        // 1. 顶部总览卡片
        let heroCard = buildHeroCard()
        mainStack.addArrangedSubview(heroCard)
        heroCard.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

        // 2. 主体详情 / 空间排行区
        bodyContainer.orientation = .vertical
        bodyContainer.alignment = .leading
        bodyContainer.spacing = 10
        bodyContainer.translatesAutoresizingMaskIntoConstraints = false
        mainStack.addArrangedSubview(bodyContainer)
        bodyContainer.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

        if isSingleFile, let fileURL = targetURLs.first {
            buildSingleFileBody(for: fileURL)
            fitWindowHeightToMainStack(animated: false)
        } else {
            buildBreakdownPlaceholder()
        }
    }

    private func buildHeroCard() -> NSView {
        let iconView = NSImageView()
        if let first = targetURLs.first {
            iconView.image = NSWorkspace.shared.icon(forFile: first.path)
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 44).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let titleText: String
        let pathText: String
        if targetURLs.count == 1, let first = targetURLs.first {
            titleText = first.lastPathComponent
            pathText = first.path
        } else {
            titleText = L("已选 \(targetURLs.count) 个项目", "\(targetURLs.count) Items Selected")
            pathText = targetURLs.first?.deletingLastPathComponent().path ?? ""
        }

        let nameLabel = NSTextField(labelWithString: titleText)
        nameLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let pathLabel = NSTextField(labelWithString: pathText)
        pathLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pathLabel.toolTip = pathText

        let copyPathBtn = MSNativeButton.make(title: L("复制路径", "Copy Path"), target: self, action: #selector(handleCopyPath), controlSize: .regular)
        let revealBtn = MSNativeButton.make(title: L("在访达中显示", "Reveal in Finder"), target: self, action: #selector(handleRevealRoot), controlSize: .regular)

        let actionRow = NSStackView(views: [copyPathBtn, revealBtn])
        actionRow.orientation = .horizontal
        actionRow.alignment = .centerY
        actionRow.spacing = 8

        let leftCol = NSStackView(views: [nameLabel, pathLabel, actionRow])
        leftCol.orientation = .vertical
        leftCol.alignment = .leading
        leftCol.spacing = 5
        leftCol.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // 右侧大号总大小（使用主文字色，精确字节数放入悬停提示）
        sizeHeroLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 22, weight: .bold)
        sizeHeroLabel.textColor = .labelColor
        sizeHeroLabel.alignment = .right

        sizeDetailLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        sizeDetailLabel.textColor = .secondaryLabelColor
        sizeDetailLabel.alignment = .right

        progressSpinner.style = .spinning
        progressSpinner.controlSize = .small
        progressSpinner.isDisplayedWhenStopped = false
        progressSpinner.startAnimation(nil)

        let sizeTopRow = NSStackView(views: [progressSpinner, sizeHeroLabel])
        sizeTopRow.orientation = .horizontal
        sizeTopRow.alignment = .centerY
        sizeTopRow.spacing = 6

        let rightCol = NSStackView(views: [sizeTopRow, sizeDetailLabel])
        rightCol.orientation = .vertical
        rightCol.alignment = .trailing
        rightCol.spacing = 2
        rightCol.setContentHuggingPriority(.required, for: .horizontal)

        let row = NSStackView(views: [iconView, leftCol, NSView(), rightCol])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return makeCard(row)
    }

    private func buildSingleFileBody(for url: URL) {
        let infoStack = NSStackView()
        infoStack.orientation = .vertical
        infoStack.alignment = .leading
        infoStack.spacing = 8

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"

        let createdStr = (attrs?[.creationDate] as? Date).map { df.string(from: $0) } ?? "—"
        let modifiedStr = (attrs?[.modificationDate] as? Date).map { df.string(from: $0) } ?? "—"
        let extStr = url.pathExtension.isEmpty ? L("无扩展名", "No Extension") : ".\(url.pathExtension.lowercased())"

        infoStack.addArrangedSubview(makeMetaRow(label: L("文件类型", "Kind"), value: extStr))
        infoStack.addArrangedSubview(makeMetaRow(label: L("创建时间", "Created"), value: createdStr))
        infoStack.addArrangedSubview(makeMetaRow(label: L("修改时间", "Modified"), value: modifiedStr))

        if let dims = Self.readImagePixelDimensions(for: url) {
            infoStack.addArrangedSubview(makeMetaRow(label: L("图片尺寸", "Dimensions"), value: "\(dims.width) × \(dims.height) px"))
        }

        let metaCard = makeCard(infoStack)
        bodyContainer.addArrangedSubview(metaCard)
        metaCard.widthAnchor.constraint(equalTo: bodyContainer.widthAnchor).isActive = true

        // 哈希校验卡片
        let hashStack = NSStackView()
        hashStack.orientation = .vertical
        hashStack.alignment = .leading
        hashStack.spacing = 10

        let hashTitle = NSTextField(labelWithString: L("文件校验", "Checksums"))
        hashTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        hashStack.addArrangedSubview(hashTitle)

        sha256Field.stringValue = L("点击右侧按钮计算", "Click to calculate")
        sha256Field.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        sha256Field.textColor = .secondaryLabelColor
        sha256Field.lineBreakMode = .byTruncatingMiddle
        sha256Field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        sha256Field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        sha256Field.isSelectable = true

        let shaCalcBtn = NSButton(title: L("计算 / 复制 SHA-256", "Compute / Copy"), target: self, action: #selector(handleSHA256))
        shaCalcBtn.bezelStyle = .rounded
        shaCalcBtn.controlSize = .small

        let shaRow = makeMetaControlRow(label: "SHA-256", valueLabel: sha256Field, button: shaCalcBtn)
        hashStack.addArrangedSubview(shaRow)
        shaRow.widthAnchor.constraint(equalTo: hashStack.widthAnchor).isActive = true

        md5Field.stringValue = L("点击右侧按钮计算", "Click to calculate")
        md5Field.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        md5Field.textColor = .secondaryLabelColor
        md5Field.lineBreakMode = .byTruncatingMiddle
        md5Field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        md5Field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        md5Field.isSelectable = true

        let md5CalcBtn = NSButton(title: L("计算 / 复制 MD5", "Compute / Copy"), target: self, action: #selector(handleMD5))
        md5CalcBtn.bezelStyle = .rounded
        md5CalcBtn.controlSize = .small

        let md5Row = makeMetaControlRow(label: "MD5", valueLabel: md5Field, button: md5CalcBtn)
        hashStack.addArrangedSubview(md5Row)
        md5Row.widthAnchor.constraint(equalTo: hashStack.widthAnchor).isActive = true

        let hashCard = makeCard(hashStack)
        bodyContainer.addArrangedSubview(hashCard)
        hashCard.widthAnchor.constraint(equalTo: bodyContainer.widthAnchor).isActive = true
    }

    private func buildBreakdownPlaceholder() {
        let lbl = NSTextField(labelWithString: L("正在后台扫描空间占用排行…", "Scanning folder space usage…"))
        lbl.font = NSFont.systemFont(ofSize: 12.5)
        lbl.textColor = .secondaryLabelColor
        bodyContainer.addArrangedSubview(lbl)
    }

    private func renderBreakdown(items: [ChildBreakdownItem], totalBytes: Int64) {
        bodyContainer.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let header = NSTextField(labelWithString: L(
            "空间占用 Top \(min(items.count, 12))（点放大镜在访达中显示）",
            "Top \(min(items.count, 12)) by Space Usage (click the magnifier to show in Finder)"
        ))
        header.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        bodyContainer.addArrangedSubview(header)

        let scrollCard = MSDynamicSurfaceView(
            fillColor: .controlBackgroundColor,
            fillAlpha: 0.72,
            borderColor: .separatorColor,
            borderWidth: 0.75,
            cornerRadius: 14
        )
        scrollCard.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scrollCard.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: scrollCard.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: scrollCard.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: scrollCard.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: scrollCard.bottomAnchor)
        ])

        let doc = InspectorFlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false

        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 8
        list.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        list.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(list)
        scroll.documentView = doc

        let topItems = Array(items.prefix(12))
        let denom = max(Double(totalBytes), 1.0)
        let accentBarColor = NSColor.controlAccentColor

        if topItems.isEmpty {
            let empty = NSTextField(labelWithString: L("该目录为空或无子项。", "This folder is empty."))
            empty.font = NSFont.systemFont(ofSize: 12.5)
            empty.textColor = .secondaryLabelColor
            list.addArrangedSubview(empty)
        } else {
            for item in topItems {
                let ratio = min(max(Double(item.sizeBytes) / denom, 0.0), 1.0)
                let row = buildBreakdownRow(
                    item: item,
                    ratio: ratio,
                    barColor: accentBarColor
                )
                list.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: list.widthAnchor, constant: -24).isActive = true
            }
        }

        bodyContainer.addArrangedSubview(scrollCard)
        let widthConstraint = scrollCard.widthAnchor.constraint(equalTo: bodyContainer.widthAnchor)
        let docWidthConstraint = doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        NSLayoutConstraint.activate([
            widthConstraint,
            docWidthConstraint,
            list.topAnchor.constraint(equalTo: doc.topAnchor),
            list.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: doc.bottomAnchor)
        ])

        // 精确测量列表真实排版高度（不再手算估算，彻底消除列表底部多余空白）
        rootEffectView.layoutSubtreeIfNeeded()
        doc.layoutSubtreeIfNeeded()
        let naturalListHeight = ceil(list.fittingSize.height)
        let maxListHeight: CGFloat = 340
        let desiredScrollHeight: CGFloat = topItems.isEmpty
            ? max(naturalListHeight + 2, 44)
            : min(max(naturalListHeight + 2, 44), maxListHeight)

        let heightConstraint = scrollCard.heightAnchor.constraint(equalToConstant: desiredScrollHeight)
        heightConstraint.priority = .defaultHigh
        heightConstraint.isActive = true

        // 窗口高度按整个 mainStack 真实拟合高度平滑贴合，最后一行下面只留正常边距
        fitWindowHeightToMainStack(animated: true)
    }

    private func fitWindowHeightToMainStack(animated: Bool) {
        guard !userDidResizeWindow else { return }
        rootEffectView.layoutSubtreeIfNeeded()
        let fittingContentH = ceil(mainStack.fittingSize.height) + 14 + 18
        adjustWindowHeightToFitContent(targetContentHeight: fittingContentH, animated: animated)
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        userDidResizeWindow = true
    }

    private func adjustWindowHeightToFitContent(targetContentHeight: CGFloat, animated: Bool = true) {
        guard let win = window else { return }
        let screenVisibleH = (win.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
        let maxH = min(580, floor(screenVisibleH * 0.72))
        let clampedH = min(max(round(targetContentHeight), 180), maxH)
        let currentFrame = win.frame
        let newFrameSize = win.frameRect(forContentRect: NSRect(x: 0, y: 0, width: win.contentLayoutRect.width, height: clampedH)).size
        let deltaH = newFrameSize.height - currentFrame.height
        guard abs(deltaH) > 2 else { return }
        var nextFrame = currentFrame
        nextFrame.size.height = newFrameSize.height
        nextFrame.origin.y -= deltaH
        win.setFrame(nextFrame, display: true, animate: animated)
    }

    private func buildBreakdownRow(item: ChildBreakdownItem, ratio: Double, barColor: NSColor) -> NSView {
        let icon = NSImageView()
        icon.image = NSWorkspace.shared.icon(forFile: item.url.path)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 18).isActive = true

        let nameLabel = NSTextField(labelWithString: item.isDirectory ? "\(item.name)/" : item.name)
        nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.toolTip = item.url.path
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.widthAnchor.constraint(equalToConstant: 170).isActive = true

        // 占比条容器
        let trackWidth: CGFloat = 140
        let track = MSDynamicSurfaceView(
            fillColor: .labelColor,
            fillAlpha: 0.08,
            borderWidth: 0,
            cornerRadius: 3.5
        )
        track.translatesAutoresizingMaskIntoConstraints = false
        track.widthAnchor.constraint(equalToConstant: trackWidth).isActive = true
        track.heightAnchor.constraint(equalToConstant: 7).isActive = true

        let fill = MSDynamicSurfaceView(
            frame: NSRect(x: 0, y: 0, width: max(3, trackWidth * CGFloat(ratio)), height: 7),
            fillColor: barColor,
            fillAlpha: 0.88,
            borderWidth: 0,
            cornerRadius: 3.5
        )
        track.addSubview(fill)

        let pctStr = ratio < 0.001 && item.sizeBytes > 0 ? "<0.1%" : String(format: "%.1f%%", ratio * 100)
        let pctLabel = NSTextField(labelWithString: pctStr)
        pctLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        pctLabel.textColor = .secondaryLabelColor
        pctLabel.alignment = .right
        pctLabel.translatesAutoresizingMaskIntoConstraints = false
        pctLabel.widthAnchor.constraint(equalToConstant: 46).isActive = true

        let sizeLabel = NSTextField(labelWithString: Self.formatByteCount(item.sizeBytes))
        sizeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        sizeLabel.alignment = .right
        sizeLabel.translatesAutoresizingMaskIntoConstraints = false
        sizeLabel.widthAnchor.constraint(equalToConstant: 78).isActive = true

        let locateBtn = MSNativeButton(title: "", target: self, action: #selector(handleLocateItem(_:)))
        locateBtn.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: L("在访达中显示", "Reveal in Finder"))
        locateBtn.imagePosition = .imageOnly
        locateBtn.bezelStyle = .rounded
        locateBtn.controlSize = .mini
        locateBtn.toolTip = L("在访达中显示：\(item.url.path)", "Reveal in Finder: \(item.url.path)")
        locateBtn.identifier = NSUserInterfaceItemIdentifier(item.url.path)

        let row = NSStackView(views: [icon, nameLabel, track, pctLabel, sizeLabel, locateBtn])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    // MARK: - Async Scanning

    private func startInspection() {
        let urls = targetURLs
        let singleFile = Self.isSingleFile(urls)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            if singleFile, let file = urls.first {
                let bytes = Self.fileSizeBytes(of: file)
                DispatchQueue.main.async {
                    self.progressSpinner.stopAnimation(nil)
                    self.sizeHeroLabel.stringValue = Self.formatByteCount(bytes)
                    let exactTip = L("\(Self.formatExactBytes(bytes)) 字节", "\(Self.formatExactBytes(bytes)) bytes")
                    self.sizeHeroLabel.toolTip = exactTip
                    self.sizeDetailLabel.stringValue = L("1 个文件", "1 file")
                    self.sizeDetailLabel.toolTip = exactTip
                }
                return
            }

            // 文件夹或多选：收集一级子项并逐个计算大小，实时更新总体积
            let fm = FileManager.default
            var entriesToMeasure: [URL] = []
            if urls.count == 1, let rootDir = urls.first {
                let children = (try? fm.contentsOfDirectory(
                    at: rootDir,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                    options: []
                )) ?? []
                entriesToMeasure = children
            } else {
                entriesToMeasure = urls
            }

            var totalBytes: Int64 = 0
            var totalFiles = 0
            var totalDirs = 0
            var breakdown: [ChildBreakdownItem] = []
            var lastUIUpdate = Date.distantPast

            for entry in entriesToMeasure {
                if self.isCancelled() { return }
                let (bytes, files, dirs, isDir) = self.measureRecursively(url: entry)
                totalBytes += bytes
                totalFiles += files
                totalDirs += dirs
                breakdown.append(ChildBreakdownItem(
                    url: entry,
                    name: entry.lastPathComponent,
                    isDirectory: isDir,
                    sizeBytes: bytes
                ))

                if Date().timeIntervalSince(lastUIUpdate) > 0.12 {
                    lastUIUpdate = Date()
                    let snapBytes = totalBytes
                    let snapFiles = totalFiles
                    let snapDirs = totalDirs
                    DispatchQueue.main.async {
                        self.sizeHeroLabel.stringValue = Self.formatByteCount(snapBytes)
                        let summary = Self.formatCountSummary(files: snapFiles, dirs: snapDirs)
                        self.sizeDetailLabel.stringValue = summary.isEmpty ? L("扫描中…", "Scanning…") : L("扫描中 · \(summary)", "Scanning · \(summary)")
                    }
                }
            }

            breakdown.sort { $0.sizeBytes > $1.sizeBytes }
            let finalBreakdown = breakdown
            let finalBytes = totalBytes
            let finalFiles = totalFiles
            let finalDirs = totalDirs

            DispatchQueue.main.async {
                if self.isCancelled() { return }
                self.progressSpinner.stopAnimation(nil)
                let exactTip = L("\(Self.formatExactBytes(finalBytes)) 字节", "\(Self.formatExactBytes(finalBytes)) bytes")
                self.sizeHeroLabel.stringValue = Self.formatByteCount(finalBytes)
                self.sizeHeroLabel.toolTip = exactTip
                self.sizeDetailLabel.stringValue = Self.formatCountSummary(files: finalFiles, dirs: finalDirs)
                self.sizeDetailLabel.toolTip = exactTip
                self.renderBreakdown(items: finalBreakdown, totalBytes: finalBytes)
            }
        }
    }

    private func measureRecursively(url: URL) -> (bytes: Int64, files: Int, dirs: Int, isDir: Bool) {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else {
            return (0, 0, 0, false)
        }
        if values.isSymbolicLink == true {
            return (Int64(values.fileSize ?? 0), 1, 0, false)
        }
        if values.isDirectory != true {
            let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            return (size, 1, 0, false)
        }

        var sum: Int64 = 0
        var fileCount = 0
        var dirCount = 1
        if let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in true }
        ) {
            for case let child as URL in enumerator {
                if isCancelled() { break }
                guard let rv = try? child.resourceValues(forKeys: keys) else { continue }
                if rv.isSymbolicLink == true {
                    fileCount += 1
                    continue
                }
                if rv.isDirectory == true {
                    dirCount += 1
                } else {
                    fileCount += 1
                    sum += Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0)
                }
            }
        }
        return (sum, fileCount, dirCount, true)
    }

    // MARK: - Actions & Utilities

    @objc private func handleCopyPath() {
        let text = targetURLs.map(\.path).joined(separator: "\n")
        onCopy(text)
        ToastHUD.shared.show(message: L("已复制路径", "Path Copied"), subtitle: targetURLs.first?.lastPathComponent, symbol: "doc.on.clipboard.fill", tint: .systemBlue)
    }

    @objc private func handleRevealRoot() {
        NSWorkspace.shared.activateFileViewerSelecting(targetURLs)
    }

    @objc private func handleLocateItem(_ sender: NSButton) {
        guard let path = sender.identifier?.rawValue else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    @objc private func handleSHA256() {
        if let cached = sha256Value {
            onCopy(cached)
            ToastHUD.shared.show(message: L("已复制 SHA-256", "SHA-256 Copied"), subtitle: String(cached.prefix(24)) + "…", symbol: "checkmark.seal.fill", tint: .systemGreen)
            return
        }
        guard !sha256InProgress, let url = targetURLs.first else { return }
        sha256InProgress = true
        sha256Field.stringValue = L("正在计算…", "Calculating…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let digest = Self.computeSHA256(for: url, isCancelled: { [weak self] in self?.isCancelled() ?? true })
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.sha256InProgress = false
                if self.isCancelled() { return }
                if let digest = digest {
                    self.sha256Value = digest
                    self.sha256Field.textColor = .labelColor
                    self.sha256Field.stringValue = digest
                    self.onCopy(digest)
                    ToastHUD.shared.show(message: L("已计算并复制 SHA-256", "SHA-256 Copied"), subtitle: String(digest.prefix(24)) + "…", symbol: "checkmark.seal.fill", tint: .systemGreen)
                } else {
                    self.sha256Field.stringValue = L("无法读取这个文件", "Can’t read this file")
                }
            }
        }
    }

    @objc private func handleMD5() {
        if let cached = md5Value {
            onCopy(cached)
            ToastHUD.shared.show(message: L("已复制 MD5", "MD5 Copied"), subtitle: cached, symbol: "checkmark.seal.fill", tint: .systemGreen)
            return
        }
        guard !md5InProgress, let url = targetURLs.first else { return }
        md5InProgress = true
        md5Field.stringValue = L("正在计算…", "Calculating…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let digest = Self.computeMD5(for: url, isCancelled: { [weak self] in self?.isCancelled() ?? true })
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.md5InProgress = false
                if self.isCancelled() { return }
                if let digest = digest {
                    self.md5Value = digest
                    self.md5Field.textColor = .labelColor
                    self.md5Field.stringValue = digest
                    self.onCopy(digest)
                    ToastHUD.shared.show(message: L("已计算并复制 MD5", "MD5 Copied"), subtitle: digest, symbol: "checkmark.seal.fill", tint: .systemGreen)
                } else {
                    self.md5Field.stringValue = L("无法读取这个文件", "Can’t read this file")
                }
            }
        }
    }

    static func fileSizeBytes(of url: URL) -> Int64 {
        let rv = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(rv?.fileSize ?? 0)
    }

    /// 统一保留 1 位小数的体积格式化（如 1.0 MB / 31.5 MB），小于 1 KB 显示字节数
    static func formatByteCount(_ bytes: Int64) -> String {
        let value = Double(max(bytes, 0))
        if value < 1000 {
            return "\(Int64(value)) B"
        }
        let units = ["KB", "MB", "GB", "TB"]
        var scaled = value / 1000.0
        var unitIdx = 0
        while scaled >= 1000.0 && unitIdx < units.count - 1 {
            scaled /= 1000.0
            unitIdx += 1
        }
        return String(format: "%.1f %@", scaled, units[unitIdx])
    }

    /// 数量摘要：为零的项（如 0 文件夹）不显示
    static func formatCountSummary(files: Int, dirs: Int) -> String {
        var parts: [String] = []
        if files > 0 {
            parts.append(L("\(files) 个文件", files == 1 ? "1 file" : "\(files) files"))
        }
        if dirs > 0 {
            parts.append(L("\(dirs) 个文件夹", dirs == 1 ? "1 folder" : "\(dirs) folders"))
        }
        return parts.joined(separator: " · ")
    }

    static func formatExactBytes(_ bytes: Int64) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        return nf.string(from: NSNumber(value: bytes)) ?? "\(bytes)"
    }

    static func readImagePixelDimensions(for url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else {
            return nil
        }
        return (w, h)
    }

    static func computeSHA256(for url: URL, isCancelled: (() -> Bool)? = nil) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var failed = false
        while autoreleasepool(invoking: {
            if isCancelled?() == true { failed = true; return false }
            do {
                guard let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty else {
                    return false
                }
                hasher.update(data: chunk)
                return true
            } catch {
                failed = true
                return false
            }
        }) {}
        return failed ? nil : hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func computeMD5(for url: URL, isCancelled: (() -> Bool)? = nil) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = Insecure.MD5()
        var failed = false
        while autoreleasepool(invoking: {
            if isCancelled?() == true { failed = true; return false }
            do {
                guard let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty else {
                    return false
                }
                hasher.update(data: chunk)
                return true
            } catch {
                failed = true
                return false
            }
        }) {}
        return failed ? nil : hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Small UI Helpers

    private func makeCard(_ inner: NSView) -> NSView {
        let card = MSDynamicSurfaceView(
            fillColor: .controlBackgroundColor,
            fillAlpha: 0.72,
            borderColor: .separatorColor,
            borderWidth: 0.7,
            cornerRadius: 14
        )
        card.translatesAutoresizingMaskIntoConstraints = false

        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12)
        ])
        return card
    }

    private func makeMetaRow(label: String, value: String) -> NSView {
        let lbl = NSTextField(labelWithString: label)
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .secondaryLabelColor
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.widthAnchor.constraint(equalToConstant: 74).isActive = true

        let val = NSTextField(labelWithString: value)
        val.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
        val.isSelectable = true

        let row = NSStackView(views: [lbl, val])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func makeMetaControlRow(label: String, valueLabel: NSTextField, button: NSButton) -> NSView {
        let lbl = NSTextField(labelWithString: label)
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .secondaryLabelColor
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.widthAnchor.constraint(equalToConstant: 62).isActive = true

        let row = NSStackView(views: [lbl, valueLabel, button])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }
}

private final class InspectorFlippedView: NSView {
    override var isFlipped: Bool { true }
}
