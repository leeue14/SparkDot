import Cocoa
import Foundation
import PDFKit
import Vision

struct ExtractedDocumentContext {
    let text: String
    let sourceLabel: String
    let skippedSensitiveNames: [String]
}

/// 统一、安全的本地内容提取器（PDFKit + 离线 Vision OCR + 文本/目录上下文）
/// 严格复用 AIContextPacker 的敏感密钥拦截规则，禁止将 .env / .key / .pem 等文件发往云端模型
enum DocumentExtractor {
    static let maxSingleFileChars = 12_000
    static let maxTotalChars = 24_000

    static func extractContext(
        from urls: [URL],
        maxCharsPerFile: Int = maxSingleFileChars,
        completion: @escaping (Result<ExtractedDocumentContext, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            var sections: [String] = []
            var skippedSensitive: [String] = []
            var totalChars = 0

            for url in urls {
                if totalChars >= maxTotalChars { break }
                if AIContextPacker.isSensitiveFile(url) {
                    skippedSensitive.append(url.lastPathComponent)
                    continue
                }

                if let snippet = extractSingleURLSync(url, maxChars: min(maxCharsPerFile, maxTotalChars - totalChars)),
                   !snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let header = urls.count > 1 ? "=== \(url.lastPathComponent) ===\n" : ""
                    let block = header + snippet
                    sections.append(block)
                    totalChars += block.count
                }
            }

            if sections.isEmpty {
                let message: String
                if !skippedSensitive.isEmpty {
                    message = L("为了安全，敏感文件（\(skippedSensitive.joined(separator: "、"))）已经拦下，不会发给云端模型。", "For safety, sensitive files (\(skippedSensitive.joined(separator: ", "))) were skipped and won’t be sent to the cloud model.")
                } else {
                    message = L("没能从选中的文件里读出可以分析的文字。", "No readable text could be extracted from the selected files.")
                }
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "SparkDot.Extractor", code: 1, userInfo: [NSLocalizedDescriptionKey: message])))
                }
                return
            }

            let label: String
            if urls.count == 1, let first = urls.first {
                label = first.lastPathComponent
            } else {
                label = "\(urls.count) 个文件"
            }

            let context = ExtractedDocumentContext(
                text: sections.joined(separator: "\n\n"),
                sourceLabel: label,
                skippedSensitiveNames: skippedSensitive
            )
            DispatchQueue.main.async {
                completion(.success(context))
            }
        }
    }

    /// 供批量智能重命名使用：提取单个文件的短摘要（约 1500 字以内）
    static func extractShortPreviewSync(for url: URL, maxChars: Int = 1400) -> String {
        if AIContextPacker.isSensitiveFile(url) {
            return "[敏感密钥文件，已保护不读取内容]"
        }
        return extractSingleURLSync(url, maxChars: maxChars) ?? ""
    }

    private static func extractSingleURLSync(_ url: URL, maxChars: Int) -> String? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return nil }

        if isDir.boolValue {
            let tree = AIContextPacker.buildTree(for: url).treeText
            let packed = AIContextPacker.pack(urls: [url])
            let combined = "目录结构：\n\(tree)\n\n主要文件内容：\n\(packed.markdown)"
            return truncate(combined, limit: maxChars)
        }

        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            return extractPDFSync(url, maxChars: maxChars)
        }
        if AppConfig.ocrImageExtensions.contains(ext) {
            return ocrImageSync(url, maxChars: maxChars)
        }
        if AIContextPacker.binaryExtensions.contains(ext) {
            return nil
        }

        if let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
            let maxBytes = maxChars * 4
            let slice = data.count > maxBytes ? data.prefix(maxBytes) : data
            if let text = decodeTextSafely(slice) {
                return truncate(text, limit: maxChars)
            }
        }
        return nil
    }

    /// 安全解码截断后的字节切片：
    /// 1) UTF-16 BOM 直接按 UTF-16 解码；
    /// 2) 含 NUL 字节的非 UTF-16 数据视为二进制文件直接跳过；
    /// 3) UTF-8 截断时向前回退最多 3 字节避开被腰斩的多字节汉字，绝不把 UTF-8 误解为 UTF-16 乱码。
    static func decodeTextSafely(_ slice: Data) -> String? {
        guard !slice.isEmpty else { return "" }
        if slice.count >= 2 {
            let b0 = slice[slice.startIndex]
            let b1 = slice[slice.index(after: slice.startIndex)]
            if (b0 == 0xFF && b1 == 0xFE) || (b0 == 0xFE && b1 == 0xFF) {
                let evenCount = slice.count - (slice.count % 2)
                return String(data: slice.prefix(evenCount), encoding: .utf16)
            }
        }
        // 非 UTF-16 BOM 数据若前 4KB 含 NUL 字节，判定为二进制文件
        if slice.prefix(4096).contains(0x00) {
            return nil
        }
        if let utf8 = String(data: slice, encoding: .utf8) {
            return utf8
        }
        // 回退 1~3 字节避开末尾被硬截断的 UTF-8 多字节字符（中文 3 字节 / Emoji 4 字节）
        for trim in 1...min(3, slice.count) {
            let candidate = slice.dropLast(trim)
            if let utf8 = String(data: candidate, encoding: .utf8) {
                return utf8
            }
        }
        return nil
    }

    private static func extractPDFSync(_ url: URL, maxChars: Int) -> String? {
        guard let pdf = PDFDocument(url: url) else { return nil }
        let pageLimit = min(pdf.pageCount, 15)
        var textParts: [String] = []
        var count = 0

        for idx in 0..<pageLimit {
            guard let page = pdf.page(at: idx), let pageText = page.string else { continue }
            let cleaned = pageText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                textParts.append(cleaned)
                count += cleaned.count
                if count >= maxChars { break }
            }
        }

        let merged = textParts.joined(separator: "\n\n")
        if merged.count >= 40 {
            return truncate(merged, limit: maxChars)
        }

        // 兜底：纯扫描版 PDF，将前 2 页栅格化后走原生离线 Vision OCR
        var ocrParts: [String] = []
        let scanPages = min(pdf.pageCount, 2)
        for idx in 0..<scanPages {
            guard let page = pdf.page(at: idx) else { continue }
            let box = page.bounds(for: .mediaBox)
            let scale: CGFloat = min(2.0, 1800.0 / max(box.width, box.height, 1))
            let targetSize = NSSize(width: max(1, box.width * scale), height: max(1, box.height * scale))
            let thumbnail = page.thumbnail(of: targetSize, for: .mediaBox)
            if let cgImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil),
               let recognized = ocrCGImageSync(cgImage), !recognized.isEmpty {
                ocrParts.append(recognized)
            }
        }
        let ocrMerged = ocrParts.joined(separator: "\n\n")
        return ocrMerged.isEmpty ? (merged.isEmpty ? nil : merged) : truncate(ocrMerged, limit: maxChars)
    }

    private static func ocrImageSync(_ url: URL, maxChars: Int) -> String? {
        guard let image = NSImage(contentsOf: url),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let text = ocrCGImageSync(cgImage) else {
            return nil
        }
        return truncate(text, limit: maxChars)
    }

    private static func ocrCGImageSync(_ cgImage: CGImage) -> String? {
        var lines: [String] = []
        let request = VNRecognizeTextRequest { req, _ in
            guard let observations = req.results as? [VNRecognizedTextObservation] else { return }
            for obs in observations {
                if let candidate = obs.topCandidates(1).first?.string {
                    lines.append(candidate)
                }
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    private static func truncate(_ text: String, limit: Int) -> String {
        if text.count <= limit { return text }
        let idx = text.index(text.startIndex, offsetBy: limit)
        return String(text[..<idx]) + "\n…（内容过长已自动截断）"
    }
}
