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

/// 纯本地离线 OCR（调用 macOS 原生 Vision 框架，支持中/英/日/韩高精度识别，零网络请求）
enum LocalOCR {
    /// 直接从内存 CGImage 执行离线 Vision OCR（零磁盘 PNG 编解码，用于截图提字与原位覆译）
    static func recognizeBlocks(from cgImage: CGImage, completion: @escaping (Result<[OCRTextBlock], Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let blocks = try recognizeBlocksSync(cgImage: cgImage)
                DispatchQueue.main.async {
                    if blocks.isEmpty {
                        completion(.failure(LocalOCRError.noTextFound))
                    } else {
                        completion(.success(blocks))
                    }
                }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    static func recognizeBlocks(from imageURL: URL, completion: @escaping (Result<[OCRTextBlock], Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let blocks = try recognizeSingleBlocks(url: imageURL)
                DispatchQueue.main.async {
                    if blocks.isEmpty {
                        completion(.failure(LocalOCRError.noTextFound))
                    } else {
                        completion(.success(blocks))
                    }
                }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    static func recognizeText(from imageURLs: [URL], completion: @escaping (Result<String, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var blocks: [String] = []
            for url in imageURLs {
                do {
                    let text = try recognizeSingleBlocks(url: url).map(\.text).joined(separator: "\n")
                    if !text.isEmpty {
                        if imageURLs.count > 1 {
                            blocks.append("### \(url.lastPathComponent)\n\(text)")
                        } else {
                            blocks.append(text)
                        }
                    }
                } catch {
                    if imageURLs.count == 1 {
                        DispatchQueue.main.async { completion(.failure(error)) }
                        return
                    }
                }
            }
            let combined = blocks.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                if combined.isEmpty {
                    completion(.failure(LocalOCRError.noTextFound))
                } else {
                    completion(.success(combined))
                }
            }
        }
    }

    private static func recognizeSingleBlocks(url: URL) throws -> [OCRTextBlock] {
        guard let image = NSImage(contentsOf: url),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw LocalOCRError.unreadableImage
        }
        return try recognizeBlocksSync(cgImage: cgImage)
    }

    private static func recognizeBlocksSync(cgImage: CGImage) throws -> [OCRTextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        return observations.compactMap { obs in
            guard let text = obs.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            return OCRTextBlock(text: text, boundingBox: obs.boundingBox)
        }
    }
}
