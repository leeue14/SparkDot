import Cocoa
import Vision

enum LocalOCRError: LocalizedError {
    case unreadableImage
    case noTextFound

    var errorDescription: String? {
        switch self {
        case .unreadableImage:
            return "无法读取图片内容"
        case .noTextFound:
            return "未在图片中识别到文字"
        }
    }
}

struct OCRTextBlock {
    let text: String
    /// Vision 归一化坐标（原点在左下角，0...1），与 AppKit NSView 坐标系方向一致
    let boundingBox: CGRect
}

struct OCRDetailedResult {
    /// 主结果文本：图片含文字时仅返回纯净文字，绝不混入二维码；仅当图片无文字（纯二维码图）时兜底返回二维码内容
    let primaryText: String
    let primaryBlocks: [OCRTextBlock]
    /// 识别到的所有二维码/条形码内容（独立保存，便于结果弹窗一键直达链接而不污染正文复制）
    let barcodePayloads: [String]
    let isBarcodeOnly: Bool
}

/// 纯本地离线 OCR（调用 macOS 原生 Vision 框架，支持中/英/日/韩高精度识别，零网络请求）
enum LocalOCR {
    /// 合并主结果策略：有正文文字时保持纯净不混入二维码，纯二维码图才以二维码块作为主结果
    static func composePrimaryBlocks(
        textBlocks: [OCRTextBlock],
        barcodeBlocks: [OCRTextBlock]
    ) -> (blocks: [OCRTextBlock], isBarcodeOnly: Bool) {
        if !textBlocks.isEmpty {
            return (textBlocks, false)
        }
        if !barcodeBlocks.isEmpty {
            return (barcodeBlocks, true)
        }
        return ([], false)
    }

    /// 直接从内存 CGImage 执行离线 Vision OCR（零磁盘 PNG 编解码，用于截图提字与原位覆译；可选一并识别二维码）
    static func recognizeBlocks(
        from cgImage: CGImage,
        includeBarcodes: Bool = true,
        completion: @escaping (Result<[OCRTextBlock], Error>) -> Void
    ) {
        recognizeDetailed(from: cgImage, includeBarcodes: includeBarcodes) { result in
            completion(result.map(\.primaryBlocks))
        }
    }

    static func recognizeDetailed(
        from cgImage: CGImage,
        includeBarcodes: Bool = true,
        completion: @escaping (Result<OCRDetailedResult, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let detail = try recognizeDetailedSync(cgImage: cgImage, includeBarcodes: includeBarcodes)
                DispatchQueue.main.async {
                    if detail.primaryBlocks.isEmpty {
                        completion(.failure(LocalOCRError.noTextFound))
                    } else {
                        completion(.success(detail))
                    }
                }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    static func recognizeBlocks(
        from imageURL: URL,
        includeBarcodes: Bool = true,
        completion: @escaping (Result<[OCRTextBlock], Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let detail = try recognizeSingleDetailed(url: imageURL, includeBarcodes: includeBarcodes)
                DispatchQueue.main.async {
                    if detail.primaryBlocks.isEmpty {
                        completion(.failure(LocalOCRError.noTextFound))
                    } else {
                        completion(.success(detail.primaryBlocks))
                    }
                }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    static func recognizeText(from imageURLs: [URL], completion: @escaping (Result<String, Error>) -> Void) {
        recognizeDetailed(from: imageURLs) { result in
            completion(result.map(\.primaryText))
        }
    }

    static func recognizeDetailed(from imageURLs: [URL], completion: @escaping (Result<OCRDetailedResult, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var sections: [String] = []
            var allPrimaryBlocks: [OCRTextBlock] = []
            var allBarcodes: [String] = []
            var seenBarcodes = Set<String>()
            var allBarcodeOnly = true

            for url in imageURLs {
                do {
                    let detail = try recognizeSingleDetailed(url: url, includeBarcodes: true)
                    for code in detail.barcodePayloads where seenBarcodes.insert(code).inserted {
                        allBarcodes.append(code)
                    }
                    if !detail.primaryText.isEmpty {
                        allPrimaryBlocks.append(contentsOf: detail.primaryBlocks)
                        if !detail.isBarcodeOnly {
                            allBarcodeOnly = false
                        }
                        if imageURLs.count > 1 {
                            sections.append("### \(url.lastPathComponent)\n\(detail.primaryText)")
                        } else {
                            sections.append(detail.primaryText)
                        }
                    }
                } catch {
                    if imageURLs.count == 1 {
                        DispatchQueue.main.async { completion(.failure(error)) }
                        return
                    }
                }
            }
            let combined = sections.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                if combined.isEmpty {
                    completion(.failure(LocalOCRError.noTextFound))
                } else {
                    completion(.success(OCRDetailedResult(
                        primaryText: combined,
                        primaryBlocks: allPrimaryBlocks,
                        barcodePayloads: allBarcodes,
                        isBarcodeOnly: allBarcodeOnly
                    )))
                }
            }
        }
    }

    /// 从识别结果文本中提取首个合法 http/https 链接（用于二维码或网页截图一键在浏览器打开）
    static func extractFirstWebURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        for match in detector.matches(in: trimmed, options: [], range: range) {
            if let url = match.url,
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               let host = url.host, !host.isEmpty {
                return url
            }
        }
        return nil
    }

    private static func recognizeSingleDetailed(url: URL, includeBarcodes: Bool = true) throws -> OCRDetailedResult {
        guard let image = NSImage(contentsOf: url),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw LocalOCRError.unreadableImage
        }
        return try recognizeDetailedSync(cgImage: cgImage, includeBarcodes: includeBarcodes)
    }

    private static func recognizeDetailedSync(cgImage: CGImage, includeBarcodes: Bool = true) throws -> OCRDetailedResult {
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        textRequest.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]

        var requests: [VNRequest] = [textRequest]
        var barcodeRequest: VNDetectBarcodesRequest? = nil
        if includeBarcodes {
            let qr = VNDetectBarcodesRequest()
            qr.symbologies = [.qr, .ean13, .ean8, .code128, .pdf417, .aztec, .dataMatrix]
            barcodeRequest = qr
            requests.append(qr)
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform(requests)

        let textBlocks: [OCRTextBlock] = (textRequest.results ?? []).compactMap { obs in
            guard let text = obs.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            return OCRTextBlock(text: text, boundingBox: obs.boundingBox)
        }

        var barcodeBlocks: [OCRTextBlock] = []
        var barcodePayloads: [String] = []
        if let qrObservations = barcodeRequest?.results, !qrObservations.isEmpty {
            var seenPayloads = Set<String>()
            for obs in qrObservations {
                guard let payload = obs.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !payload.isEmpty,
                      seenPayloads.insert(payload).inserted else { continue }
                barcodePayloads.append(payload)
                barcodeBlocks.append(OCRTextBlock(text: payload, boundingBox: obs.boundingBox))
            }
        }

        let composed = composePrimaryBlocks(textBlocks: textBlocks, barcodeBlocks: barcodeBlocks)
        let primaryText = composed.blocks.map(\.text).joined(separator: "\n")
        return OCRDetailedResult(
            primaryText: primaryText,
            primaryBlocks: composed.blocks,
            barcodePayloads: barcodePayloads,
            isBarcodeOnly: composed.isBarcodeOnly
        )
    }
}
