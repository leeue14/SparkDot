import Cocoa
import SwiftUI
import Vision
import UniformTypeIdentifiers

enum RedactionStyle: String, CaseIterable {
    case mosaic
    case blur
    case solid

    var title: String {
        switch self {
        case .mosaic: return L("马赛克", "Mosaic")
        case .blur:   return L("高斯模糊", "Blur")
        case .solid:  return L("纯黑块", "Black")
        }
    }
}

enum PrivateKind: String, CaseIterable, Hashable {
    case phone
    case email
    case qrCode
    case apiKey
    case token
    case privateIP
    case wechatID
    case idCard

    var title: String {
        switch self {
        case .phone:     return L("手机号", "Phone")
        case .email:     return L("邮箱", "Email")
        case .qrCode:    return L("二维码", "QR Code")
        case .apiKey:    return "API Key"
        case .token:     return "Token"
        case .privateIP: return L("内网 IP", "Private IP")
        case .wechatID:  return L("微信号", "WeChat ID")
        case .idCard:    return L("身份证号", "ID Card")
        }
    }
}

struct PrivateScanResult {
    let boxes: [CGRect]
    let kinds: [PrivateKind]
}

enum PrivateRegions {
    // 1. 中国大陆手机号
    static let phone = try! NSRegularExpression(
        pattern: #"(?<![0-9A-Za-z])(?:\+?86[\s\-]*)?1[3-9][0-9](?:[\s\-]*[0-9]){8}(?![0-9])"#
    )
    // 2. 电子邮箱（兼容 OCR 全角＠与句号）
    static let mail = try! NSRegularExpression(
        pattern: #"[A-Za-z0-9._%+\-]+[@＠][A-Za-z0-9.\-]+\s*[.。]\s*[A-Za-z]{2,}"#
    )
    // 3. 明确前缀型 API Key（OpenAI / Anthropic / Stripe / Google AIza / AWS AKIA / 阿里云 LTAI / 腾讯云 AKID / 火山 AKLT）
    static let directAPIKey = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_\-])(?:sk-(?:ant-|proj-|live-|test-|or-v1-)?[A-Za-z0-9_\-]{16,}|(?:rk|sk)_(?:live|test)_[A-Za-z0-9]{16,}|AIza[0-9A-Za-z\-_]{30,45}|A(?:KIA|SIA)[0-9A-Z]{16}|LTAI[A-Za-z0-9]{12,26}|AKID[A-Za-z0-9]{20,42}|AK(?:LT|TP)[A-Za-z0-9]{20,56})(?![A-Za-z0-9_\-])"#
    )
    // 4. 明确前缀型平台 Token / JWT / 激活码 / Telegram Bot Token
    static let directToken = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_\-])(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|glpat-[A-Za-z0-9\-_]{16,}|xox[baprs]-[0-9A-Za-z\-]{16,}|hf_[A-Za-z0-9]{20,}|npm_[A-Za-z0-9]{20,}|pypi-[A-Za-z0-9_\-]{20,}|r8_[A-Za-z0-9]{20,}|SPK1[.\-][0-9A-Fa-f\-]{36}[.\-][A-Za-z0-9+/_=\-]{20,}|SPK1-[A-Za-z0-9_\-]{12,}|eyJ[A-Za-z0-9_\-]{10,}\.eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}|[0-9]{8,11}:AA[A-Za-z0-9_\-]{30,})(?![A-Za-z0-9_\-])"#
    )
    // 5. 键值配置型 API Key / Secret（仅遮盖 group 1 的密钥值；兼容 OCR 将 API 识别为 APL/AP1 的字形误差）
    static let kvAPIKey = try! NSRegularExpression(
        pattern: #"(?i)(?:[A-Za-z0-9_.\-]*(?:ap[il1][_-]?key|secret[_-]?key|access[_-]?key|app[_-]?secret|client[_-]?secret|private[_-]?key)|(?<![A-Za-z0-9_])(?:ap[il1]Key|secretKey|accessKey|appSecret|clientSecret))(?:\s*["']?\s*[:=：]\s*["']?)([A-Za-z0-9._\-+/=]{8,})"#
    )
    // 6. Bearer 请求头、Token/Password 键值配置与数据库连接串密码（仅遮盖 group 1 的敏感凭据值）
    static let bearerToken = try! NSRegularExpression(
        pattern: #"(?i)\b(?:Authorization\s*[:：]\s*)?Bearer\s+([A-Za-z0-9._\-+/=]{12,})"#
    )
    static let kvTokenOrPassword = try! NSRegularExpression(
        pattern: #"(?i)(?:[A-Za-z0-9_.\-]*(?:auth[_-]?token|access[_-]?token|refresh[_-]?token|api[_-]?token|bot[_-]?token|session[_-]?token|password|passwd)|(?<![A-Za-z0-9_])(?:token|password|passwd))(?:\s*["']?\s*[:=：]\s*["']?)([A-Za-z0-9._\-+/=!@#$%^&*]{8,})"#
    )
    static let connURIPassword = try! NSRegularExpression(
        pattern: #"(?i)\b(?:postgres|postgresql|mysql|mongodb(?:\+srv)?|redis|rediss|amqp|amqps)://[^:\s/@]+:([^@\s]{4,})@"#
    )
    // 7. 内网 IP（RFC 1918 + Tailscale/CGNAT 100.64-127 + Link-Local 169.254，可选附带端口）
    static let privateIP = try! NSRegularExpression(
        pattern: #"(?<![0-9A-Za-z.])(?:10(?:\.(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])){3}|172\.(?:1[6-9]|2[0-9]|3[01])(?:\.(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])){2}|192\.168(?:\.(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])){2}|100\.(?:6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])(?:\.(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])){2}|169\.254(?:\.(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])){2})(?::([1-9][0-9]{0,4}))?(?![0-9.])"#
    )
    // 8. 微信号（wxid_ 原始 ID 直出；强引导词支持冒号或空格；弱引导词「微信/WeChat」必须带冒号，避免误伤 WeChat Desktop 等词组）
    static let directWeChatRawID = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_\-])wxid_[A-Za-z0-9_\-]{6,28}(?![A-Za-z0-9_\-])"#
    )
    static let wechatStrongPrefix = try! NSRegularExpression(
        pattern: #"(?i)(?:微信号|微信\s*ID|WeChat\s*ID|V信|加微|加\s*V|[+＋]\s*V|(?<![A-Za-z0-9])(?:VX|WX))(?:\s*[:：号]\s*|\s+)([A-Za-z_][A-Za-z0-9_\-]{5,23})(?![A-Za-z0-9_\-])"#
    )
    static let wechatColonPrefix = try! NSRegularExpression(
        pattern: #"(?i)(?:微信|(?<![A-Za-z0-9])WeChat)\s*[:：]\s*([A-Za-z_][A-Za-z0-9_\-]{5,23})(?![A-Za-z0-9_\-])"#
    )
    private static let standaloneWeChatLabel = try! NSRegularExpression(
        pattern: #"^(?i)\s*(?:微信号|微信\s*ID|WeChat\s*ID)\s*[:：]?\s*$"#
    )
    private static let bareWeChatValue = try! NSRegularExpression(
        pattern: #"^\s*([A-Za-z_][A-Za-z0-9_\-]{5,19})\s*$"#
    )
    // 9. 中国大陆 18 位居民身份证号（含省码、公历日期与 ISO 7064 MOD 11-2 校验位验证；带明确标签时兼容已部分脱敏号）
    static let idCardCandidate = try! NSRegularExpression(
        pattern: #"(?<![0-9A-Za-z])([1-8][0-9]{5})[\s\-]*((?:19|20)[0-9]{2})[\s\-]*(0[1-9]|1[0-2])[\s\-]*(0[1-9]|[12][0-9]|3[01])[\s\-]*([0-9]{3}[0-9Xx])(?![0-9A-Za-z])"#
    )
    static let labeledIDCard = try! NSRegularExpression(
        pattern: #"(?:身份证(?:号|号码)?|ID\s*Card(?:\s*No\.?)?)\s*[:：]?\s*([1-8][0-9]{5}[\s\-*]*(?:19|20)?[0-9*]{4,8}[\s\-*]*[0-9Xx*]{4})(?![0-9A-Za-z])"#
    )

    private static let validProvinceCodes: Set<Int> = [
        11, 12, 13, 14, 15,
        21, 22, 23,
        31, 32, 33, 34, 35, 36, 37,
        41, 42, 43, 44, 45, 46,
        50, 51, 52, 53, 54,
        61, 62, 63, 64, 65,
        71, 81, 82, 83
    ]

    private static let placeholderWords: Set<String> = [
        "example", "placeholder", "changeme", "change_me", "your_key", "your_api_key",
        "your_api_key_here", "your_token", "your_secret", "your_password", "replace_me",
        "undefined", "null", "none", "true", "false", "password", "12345678", "abcdefgh"
    ]

    private static let nonWeChatCommonWords: Set<String> = [
        "desktop", "client", "version", "update", "message", "messages", "settings",
        "account", "official", "support", "download", "windows", "android", "iphone",
        "macbook", "browser", "plugin", "service", "channel", "article", "payment",
        "devtools", "platform", "miniapp", "miniprogram"
    ]

    private static func isPlaceholderSecret(_ raw: String) -> Bool {
        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "'\"`<>"))
        let lower = cleaned.lowercased()
        if cleaned.count < 8 { return true }
        if placeholderWords.contains(lower) { return true }
        if lower.hasPrefix("your_") || lower.hasPrefix("your-") || lower.hasPrefix("my_") ||
           lower.hasPrefix("$") || lower.hasPrefix("${") || lower.hasPrefix("process.env") ||
           lower.hasPrefix("os.environ") || lower.hasPrefix("os.getenv") || lower.hasPrefix("env.") {
            return true
        }
        if Set(lower).count <= 2 { return true }
        return false
    }

    static func isValidChineseIDCard(_ raw: String) -> Bool {
        let compact = raw.uppercased().filter { $0.isNumber || $0 == "X" }
        guard compact.count == 18 else { return false }
        let chars = Array(compact)
        guard let province = Int(String(chars[0...1])), validProvinceCodes.contains(province),
              let year = Int(String(chars[6...9])), (1900...2099).contains(year),
              let month = Int(String(chars[10...11])),
              let day = Int(String(chars[12...13])) else { return false }

        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.year = year
        comps.month = month
        comps.day = day
        guard comps.isValidDate else { return false }

        let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
        let checkMap: [Character] = ["1", "0", "X", "9", "8", "7", "6", "5", "4", "3", "2"]
        var sum = 0
        for i in 0..<17 {
            guard let digit = chars[i].wholeNumberValue else { return false }
            sum += digit * weights[i]
        }
        return chars[17] == checkMap[sum % 11]
    }

    static func taggedRanges(_ text: String) -> [(range: Range<String.Index>, kind: PrivateKind)] {
        let full = NSRange(text.startIndex..., in: text)
        var rawHits: [(range: Range<String.Index>, kind: PrivateKind)] = []

        func collect(_ regex: NSRegularExpression, kind: PrivateKind, group: Int = 0,
                     filter: ((String, NSTextCheckingResult) -> Range<String.Index>?)? = nil) {
            for m in regex.matches(in: text, range: full) {
                let targetNS = group < m.numberOfRanges ? m.range(at: group) : m.range
                guard targetNS.location != NSNotFound, let r = Range(targetNS, in: text) else { continue }
                if let filter {
                    if let adjusted = filter(String(text[r]), m) {
                        rawHits.append((adjusted, kind))
                    }
                } else {
                    rawHits.append((r, kind))
                }
            }
        }

        collect(phone, kind: .phone)
        collect(mail, kind: .email) { matched, m in
            guard let r = Range(m.range, in: text) else { return nil }
            // 排除数据库连接串等 URI 中的 password@host（同一无空白串前部含 ://）及 git@host:owner/repo
            var cursor = r.lowerBound
            while cursor > text.startIndex {
                let prev = text.index(before: cursor)
                let ch = text[prev]
                if ch.isWhitespace || ch == "\"" || ch == "'" || ch == "<" || ch == "(" || ch == "[" {
                    break
                }
                cursor = prev
            }
            let prefix = text[cursor..<r.lowerBound].lowercased()
            if prefix.contains("://") { return nil }
            if matched.lowercased().hasPrefix("git@"),
               r.upperBound < text.endIndex, text[r.upperBound] == ":" {
                return nil
            }
            return r
        }
        collect(directAPIKey, kind: .apiKey)
        collect(directToken, kind: .token)

        collect(kvAPIKey, kind: .apiKey, group: 1) { val, m in
            guard !isPlaceholderSecret(val), let r = Range(m.range(at: 1), in: text) else { return nil }
            return r
        }
        collect(bearerToken, kind: .token, group: 1) { val, m in
            guard !isPlaceholderSecret(val), let r = Range(m.range(at: 1), in: text) else { return nil }
            return r
        }
        collect(kvTokenOrPassword, kind: .token, group: 1) { val, m in
            guard !isPlaceholderSecret(val), let r = Range(m.range(at: 1), in: text) else { return nil }
            return r
        }
        collect(connURIPassword, kind: .token, group: 1)

        collect(privateIP, kind: .privateIP) { _, m in
            guard let whole = Range(m.range, in: text) else { return nil }
            if m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound,
               let portRange = Range(m.range(at: 1), in: text),
               let port = Int(text[portRange]), port > 65_535 {
                // 端口号超出 65535 时仅遮盖前面的 IP 主体（去掉 ":port"）
                let colonIdx = text.index(portRange.lowerBound, offsetBy: -1)
                return whole.lowerBound..<colonIdx
            }
            return whole
        }

        let wechatFilter: (String, NSTextCheckingResult) -> Range<String.Index>? = { val, m in
            guard !nonWeChatCommonWords.contains(val.lowercased()),
                  let r = Range(m.range(at: 1), in: text) else { return nil }
            return r
        }
        collect(directWeChatRawID, kind: .wechatID)
        collect(wechatStrongPrefix, kind: .wechatID, group: 1, filter: wechatFilter)
        collect(wechatColonPrefix, kind: .wechatID, group: 1, filter: wechatFilter)

        collect(idCardCandidate, kind: .idCard) { val, m in
            guard isValidChineseIDCard(val), let r = Range(m.range, in: text) else { return nil }
            return r
        }
        collect(labeledIDCard, kind: .idCard, group: 1)

        return rawHits.sorted {
            if $0.range.lowerBound != $1.range.lowerBound {
                return $0.range.lowerBound < $1.range.lowerBound
            }
            return $0.range.upperBound > $1.range.upperBound
        }
    }

    static func ranges(_ text: String) -> [Range<String.Index>] {
        let hits = taggedRanges(text).map(\.range)
        var mergedRanges: [Range<String.Index>] = []
        for hit in hits {
            if let last = mergedRanges.last, last.overlaps(hit) {
                mergedRanges[mergedRanges.count - 1] = last.lowerBound..<max(hit.upperBound, last.upperBound)
            } else {
                mergedRanges.append(hit)
            }
        }
        return mergedRanges
    }

    static func merged(_ boxes: [CGRect]) -> [CGRect] {
        var result: [CGRect] = []
        for box in boxes where !box.isEmpty {
            var mask = box
            while let i = result.firstIndex(where: { old in
                let overlap = old.intersection(mask)
                return !overlap.isEmpty && overlap.width * overlap.height >=
                    min(old.width * old.height, mask.width * mask.height) * 0.55
            }) { mask = mask.union(result.remove(at: i)) }
            result.append(mask)
        }
        return result
    }

    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)

    // Normalized top-left origin in the editor. Vision and CGContext use bottom-left.
    static func flip(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    static func scanDetailed(_ image: CGImage) throws -> PrivateScanResult {
        let textReq = VNRecognizeTextRequest()
        textReq.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        textReq.usesLanguageCorrection = false
        textReq.recognitionLevel = .accurate
        let codesReq = VNDetectBarcodesRequest()
        codesReq.symbologies = [.qr, .microQR]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([textReq, codesReq])

        var boxes: [CGRect] = []
        var foundKinds = Set<PrivateKind>()

        let qrBoxes = (codesReq.results ?? []).map(\.boundingBox)
        if !qrBoxes.isEmpty {
            boxes.append(contentsOf: qrBoxes)
            foundKinds.insert(.qrCode)
        }

        let observations = textReq.results ?? []
        var candidates: [(obs: VNRecognizedTextObservation, top: VNRecognizedText)] = []
        candidates.reserveCapacity(observations.count)
        for obs in observations {
            if let top = obs.topCandidates(1).first {
                candidates.append((obs, top))
            }
        }

        for (obs, top) in candidates {
            let tagged = taggedRanges(top.string)
            guard !tagged.isEmpty else { continue }
            var mergedLocal: [(range: Range<String.Index>, kinds: Set<PrivateKind>)] = []
            for item in tagged {
                foundKinds.insert(item.kind)
                if let last = mergedLocal.last, last.range.overlaps(item.range) {
                    let combined = last.range.lowerBound..<max(last.range.upperBound, item.range.upperBound)
                    mergedLocal[mergedLocal.count - 1] = (combined, last.kinds.union([item.kind]))
                } else {
                    mergedLocal.append((item.range, [item.kind]))
                }
            }
            for item in mergedLocal {
                boxes.append((try? top.boundingBox(for: item.range))?.boundingBox ?? obs.boundingBox)
            }
        }

        // 补偿微信资料卡跨框排版（左侧标签「微信号：」与右侧微信号分为两个独立 OCR 框）
        for (labelObs, labelTop) in candidates {
            let s = labelTop.string
            let ns = NSRange(s.startIndex..., in: s)
            guard standaloneWeChatLabel.firstMatch(in: s, range: ns) != nil else { continue }
            let lb = labelObs.boundingBox
            for (valObs, valTop) in candidates where valObs !== labelObs {
                let ob = valObs.boundingBox
                let sameRow = abs(ob.midY - lb.midY) <= max(lb.height, ob.height) * 0.85
                let onRight = ob.minX >= lb.maxX - lb.height * 0.5 && (ob.minX - lb.maxX) <= max(lb.width * 3.5, 0.25)
                guard sameRow && onRight else { continue }
                let vs = valTop.string
                let vns = NSRange(vs.startIndex..., in: vs)
                if let m = bareWeChatValue.firstMatch(in: vs, range: vns),
                   let r = Range(m.range(at: 1), in: vs) {
                    let token = String(vs[r]).lowercased()
                    if !nonWeChatCommonWords.contains(token) {
                        boxes.append((try? valTop.boundingBox(for: r))?.boundingBox ?? ob)
                        foundKinds.insert(.wechatID)
                    }
                }
            }
        }

        let padX = -4 / CGFloat(max(1, image.width))
        let padY = -4 / CGFloat(max(1, image.height))
        let normalized = merged(boxes.map {
            flip($0).insetBy(dx: padX, dy: padY).intersection(unit)
        })
        let orderedKinds = PrivateKind.allCases.filter { foundKinds.contains($0) }
        return PrivateScanResult(boxes: normalized, kinds: orderedKinds)
    }

    static func scan(_ image: CGImage) throws -> [CGRect] {
        try scanDetailed(image).boxes
    }

    private static func topLeftPixelRect(_ region: CGRect, width: Int, height: Int) -> CGRect {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let scaled = CGRect(
            x: region.minX * CGFloat(width),
            y: region.minY * CGFloat(height),
            width: region.width * CGFloat(width),
            height: region.height * CGFloat(height)
        ).integral
        return scaled.intersection(bounds)
    }

    static func render(_ image: CGImage, boxes: [CGRect], style: RedactionStyle = .solid) throws -> CGImage {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { throw ImageWorkError.encoding }
        let strideBytes = w * 4
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: strideBytes,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let rawPtr = context.data else {
            throw ImageWorkError.encoding
        }

        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard !boxes.isEmpty else {
            guard let untouched = context.makeImage() else { throw ImageWorkError.encoding }
            return untouched
        }

        let dst = rawPtr.assumingMemoryBound(to: UInt8.self)
        let pixelRects = boxes
            .map { topLeftPixelRect($0, width: w, height: h) }
            .filter { !$0.isEmpty && Int($0.width) > 0 && Int($0.height) > 0 }

        guard !pixelRects.isEmpty else {
            guard let untouched = context.makeImage() else { throw ImageWorkError.encoding }
            return untouched
        }

        switch style {
        case .solid:
            for rect in pixelRects {
                let minX = Int(rect.minX), maxX = Int(rect.maxX)
                let minY = Int(rect.minY), maxY = Int(rect.maxY)
                for y in minY..<maxY {
                    let rowBase = y * strideBytes
                    for x in minX..<maxX {
                        let o = rowBase + x * 4
                        dst[o] = 0
                        dst[o + 1] = 0
                        dst[o + 2] = 0
                        dst[o + 3] = 255
                    }
                }
            }

        case .mosaic:
            // 从原图快照采样块均值，确保重叠框不会二次污染且框外像素 100% 零改动
            let srcSnap = Array(UnsafeBufferPointer(start: dst, count: strideBytes * h))
            let baseCell = max(12, min(28, Int(round(Double(max(w, h)) / 60.0))))
            for rect in pixelRects {
                let minX = Int(rect.minX), maxX = Int(rect.maxX)
                let minY = Int(rect.minY), maxY = Int(rect.maxY)
                let cell = max(10, min(baseCell, max(10, Int(rect.height))))
                var gy = minY
                while gy < maxY {
                    let byEnd = min(gy + cell, maxY)
                    var gx = minX
                    while gx < maxX {
                        let bxEnd = min(gx + cell, maxX)
                        var sumR = 0, sumG = 0, sumB = 0, sumA = 0, count = 0
                        for y in gy..<byEnd {
                            let rowBase = y * strideBytes
                            for x in gx..<bxEnd {
                                let o = rowBase + x * 4
                                sumR += Int(srcSnap[o])
                                sumG += Int(srcSnap[o + 1])
                                sumB += Int(srcSnap[o + 2])
                                sumA += Int(srcSnap[o + 3])
                                count += 1
                            }
                        }
                        if count > 0 {
                            let r = UInt8(sumR / count)
                            let g = UInt8(sumG / count)
                            let b = UInt8(sumB / count)
                            let a = UInt8(max(sumA / count, 255))
                            for y in gy..<byEnd {
                                let rowBase = y * strideBytes
                                for x in gx..<bxEnd {
                                    let o = rowBase + x * 4
                                    dst[o] = r
                                    dst[o + 1] = g
                                    dst[o + 2] = b
                                    dst[o + 3] = a
                                }
                            }
                        }
                        gx += cell
                    }
                    gy += cell
                }
            }

        case .blur:
            // 先以细网格微混洗打散高频字形边缘，再执行 3 遍可分离高斯近似盒式模糊，视觉丝滑且彻底不可逆
            let srcSnap = Array(UnsafeBufferPointer(start: dst, count: strideBytes * h))
            let globalRadius = max(12, min(32, Int(round(Double(max(w, h)) / 52.0))))
            for rect in pixelRects {
                let minX = Int(rect.minX), maxX = Int(rect.maxX)
                let minY = Int(rect.minY), maxY = Int(rect.maxY)
                let rw = maxX - minX, rh = maxY - minY
                guard rw > 0, rh > 0 else { continue }

                var bufA = [UInt8](repeating: 255, count: rw * rh * 4)
                let grain = max(3, min(6, min(rw, rh) / 4))
                if grain >= 3 {
                    var ly = 0
                    while ly < rh {
                        let yEnd = min(ly + grain, rh)
                        var lx = 0
                        while lx < rw {
                            let xEnd = min(lx + grain, rw)
                            var sr = 0, sg = 0, sb = 0, cnt = 0
                            for dy in ly..<yEnd {
                                let srcRow = (minY + dy) * strideBytes
                                for dx in lx..<xEnd {
                                    let so = srcRow + (minX + dx) * 4
                                    sr += Int(srcSnap[so])
                                    sg += Int(srcSnap[so + 1])
                                    sb += Int(srcSnap[so + 2])
                                    cnt += 1
                                }
                            }
                            let mr = UInt8(sr / cnt), mg = UInt8(sg / cnt), mb = UInt8(sb / cnt)
                            for dy in ly..<yEnd {
                                for dx in lx..<xEnd {
                                    let bo = (dy * rw + dx) * 4
                                    bufA[bo] = mr; bufA[bo + 1] = mg; bufA[bo + 2] = mb; bufA[bo + 3] = 255
                                }
                            }
                            lx += grain
                        }
                        ly += grain
                    }
                } else {
                    for dy in 0..<rh {
                        let srcRow = (minY + dy) * strideBytes
                        for dx in 0..<rw {
                            let so = srcRow + (minX + dx) * 4
                            let bo = (dy * rw + dx) * 4
                            bufA[bo] = srcSnap[so]
                            bufA[bo + 1] = srcSnap[so + 1]
                            bufA[bo + 2] = srcSnap[so + 2]
                            bufA[bo + 3] = 255
                        }
                    }
                }

                let radius = max(8, min(globalRadius, max(Int(round(Double(rh) * 0.55)), 10)))
                var bufB = bufA
                let kernel = 2 * radius + 1

                for _ in 0..<3 {
                    // 水平滑窗（边缘像素延拓）
                    for y in 0..<rh {
                        let rowOffset = y * rw
                        var sr = 0, sg = 0, sb = 0
                        for k in -radius...radius {
                            let cx = min(max(k, 0), rw - 1)
                            let idx = (rowOffset + cx) * 4
                            sr += Int(bufA[idx])
                            sg += Int(bufA[idx + 1])
                            sb += Int(bufA[idx + 2])
                        }
                        for x in 0..<rw {
                            let outIdx = (rowOffset + x) * 4
                            bufB[outIdx] = UInt8(sr / kernel)
                            bufB[outIdx + 1] = UInt8(sg / kernel)
                            bufB[outIdx + 2] = UInt8(sb / kernel)
                            bufB[outIdx + 3] = 255

                            let removeX = max(x - radius, 0)
                            let addX = min(x + radius + 1, rw - 1)
                            let remIdx = (rowOffset + removeX) * 4
                            let addIdx = (rowOffset + addX) * 4
                            sr += Int(bufA[addIdx]) - Int(bufA[remIdx])
                            sg += Int(bufA[addIdx + 1]) - Int(bufA[remIdx + 1])
                            sb += Int(bufA[addIdx + 2]) - Int(bufA[remIdx + 2])
                        }
                    }
                    // 垂直滑窗（边缘像素延拓）
                    for x in 0..<rw {
                        var sr = 0, sg = 0, sb = 0
                        for k in -radius...radius {
                            let cy = min(max(k, 0), rh - 1)
                            let idx = (cy * rw + x) * 4
                            sr += Int(bufB[idx])
                            sg += Int(bufB[idx + 1])
                            sb += Int(bufB[idx + 2])
                        }
                        for y in 0..<rh {
                            let outIdx = (y * rw + x) * 4
                            bufA[outIdx] = UInt8(sr / kernel)
                            bufA[outIdx + 1] = UInt8(sg / kernel)
                            bufA[outIdx + 2] = UInt8(sb / kernel)
                            bufA[outIdx + 3] = 255

                            let removeY = max(y - radius, 0)
                            let addY = min(y + radius + 1, rh - 1)
                            let remIdx = (removeY * rw + x) * 4
                            let addIdx = (addY * rw + x) * 4
                            sr += Int(bufB[addIdx]) - Int(bufB[remIdx])
                            sg += Int(bufB[addIdx + 1]) - Int(bufB[remIdx + 1])
                            sb += Int(bufB[addIdx + 2]) - Int(bufB[remIdx + 2])
                        }
                    }
                }

                for dy in 0..<rh {
                    let dstRow = (minY + dy) * strideBytes
                    for dx in 0..<rw {
                        let bo = (dy * rw + dx) * 4
                        let doff = dstRow + (minX + dx) * 4
                        dst[doff] = bufA[bo]
                        dst[doff + 1] = bufA[bo + 1]
                        dst[doff + 2] = bufA[bo + 2]
                        dst[doff + 3] = 255
                    }
                }
            }
        }

        guard let result = context.makeImage() else { throw ImageWorkError.encoding }
        return result
    }
}

enum ScrollCrop {
    static func apply(_ unitRect: CGRect?, to image: CGImage) -> CGImage? {
        guard let unitRect else { return image }
        let r = unitRect.standardized.intersection(PrivateRegions.unit)
        guard !r.isEmpty else { return nil }
        let pixels = r.applying(CGAffineTransform(scaleX: CGFloat(image.width), y: CGFloat(image.height))).integral
        return image.cropping(to: pixels)
    }
}

struct ImageReview: View {
    let original: CGImage
    let redact: Bool
    @AppStorage("preview.redactionStyle") private var styleRaw = RedactionStyle.mosaic.rawValue
    @State private var boxes: [CGRect] = []
    @State private var undoStack: [[CGRect]] = []
    @State private var draft: CGRect?
    @State private var crop: CGRect?
    @State private var cropMode = false
    @State private var fit = false
    @State private var note = ""
    @State private var scanning = false
    @State private var started = false
    @State private var zoom = false
    @State private var checked = false
    @State private var exporting = false
    @State private var previewImage: CGImage?

    private var style: RedactionStyle {
        RedactionStyle(rawValue: styleRaw) ?? .mosaic
    }

    private var styleBinding: Binding<RedactionStyle> {
        Binding(
            get: { RedactionStyle(rawValue: styleRaw) ?? .mosaic },
            set: { newValue in
                styleRaw = newValue.rawValue
                refreshPreview()
            }
        )
    }

    private func refreshPreview() {
        guard redact else { return }
        if boxes.isEmpty {
            previewImage = nil
            return
        }
        previewImage = try? PrivateRegions.render(original, boxes: boxes, style: style)
    }

    func scan() {
        guard !started else { return }
        started = true
        guard redact else { return }
        scanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Result { try PrivateRegions.scanDetailed(original) }
            DispatchQueue.main.async {
                scanning = false
                switch found {
                case .success(let detail):
                    boxes = detail.boxes
                    refreshPreview()
                    if detail.boxes.isEmpty {
                        note = L("未自动识别到敏感项，可直接拖动框选打码。", "No sensitive items auto-detected. Drag to cover manually.")
                    } else {
                        let summary = detail.kinds.map(\.title).joined(separator: L("、", ", "))
                        if summary.isEmpty {
                            note = L("找到 \(boxes.count) 处，可能漏掉，请逐处核对。", "\(boxes.count) detected. Review for missed items.")
                        } else {
                            note = L("找到 \(boxes.count) 处（\(summary)），请逐处核对。",
                                     "\(boxes.count) detected (\(summary)). Review before export.")
                        }
                    }
                case .failure:
                    note = L("识别失败，请手动框选。", "Detection failed. Drag to cover manually.")
                }
            }
        }
    }

    func export(_ copy: Bool) {
        var output: URL?
        if !copy {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = (redact ? "Redacted-" : "Scroll-") + ScreenshotManager.makeTimestampedFileName() + ".png"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            output = url
        }
        let target = output
        guard let source = ScrollCrop.apply(crop, to: original) else {
            note = L("请重新框选裁剪范围", "Select another crop")
            return
        }
        let chosenStyle = style
        exporting = true
        DispatchQueue.global(qos: .userInitiated).async { [boxes] in
            do {
                let flattened = try boxes.isEmpty ? source : PrivateRegions.render(source, boxes: boxes, style: chosenStyle)
                let png = try BatchRecipe.encode(flattened, jpeg: false)
                if let target { try png.write(to: target, options: .atomic) }
                DispatchQueue.main.async {
                    exporting = false
                    if copy {
                        NSPasteboard.general.clearContents()
                        let ok = NSPasteboard.general.setData(png, forType: .png)
                        note = ok ? L("已复制图片", "Copied") : L("复制失败", "Copy failed")
                        if ok {
                            SparkUsageCounter.increment()
                            ToastHUD.shared.show(message: L("已复制图片", "Copied"), symbol: "checkmark.circle.fill", tint: .systemGreen)
                        }
                    } else {
                        SparkUsageCounter.increment()
                        note = L("已保存", "Saved")
                        ToastHUD.shared.show(message: L("已保存图片", "Saved"), symbol: "checkmark.circle.fill", tint: .systemGreen)
                    }
                }
            } catch {
                DispatchQueue.main.async { exporting = false; note = error.localizedDescription }
            }
        }
    }

    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { move in
                let a = move.startLocation, b = move.location
                let clipped = CGRect(x: min(a.x, b.x) / size.width, y: min(a.y, b.y) / size.height,
                                     width: abs(b.x - a.x) / size.width, height: abs(b.y - a.y) / size.height)
                    .intersection(PrivateRegions.unit)
                draft = (!clipped.isNull && !clipped.isEmpty) ? clipped : nil
            }.onEnded { move in
                if let draft, !draft.isNull, draft.width * size.width > 3, draft.height * size.height > 3 {
                    if redact {
                        undoStack.append(boxes)
                        boxes.append(draft)
                        refreshPreview()
                    } else { crop = draft; note = "" }
                } else if redact, let i = boxes.lastIndex(where: { $0.contains(CGPoint(x: move.location.x / size.width, y: move.location.y / size.height)) }) {
                    undoStack.append(boxes)
                    boxes.remove(at: i)
                    refreshPreview()
                }
                self.draft = nil
                checked = false
            }
    }

    private func canvas(_ size: CGSize) -> some View {
        let displayCG = (redact ? previewImage : nil) ?? original
        return ZStack(alignment: .topLeading) {
            Image(decorative: displayCG, scale: 1)
                .resizable()
                .frame(width: size.width, height: size.height)
            if !redact, let selection = draft ?? crop {
                let cut = selection.applying(CGAffineTransform(scaleX: size.width, y: size.height))
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: size))
                    path.addRect(cut)
                }.fill(Color.black.opacity(0.52), style: FillStyle(eoFill: true))
                Rectangle().stroke(Color.accentColor, lineWidth: 2)
                    .frame(width: cut.width, height: cut.height).offset(x: cut.minX, y: cut.minY)
            }
            if redact {
                ForEach(Array(boxes.enumerated()), id: \.offset) { _, region in
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(
                            style == .solid ? Color.white.opacity(0.35) : Color.accentColor.opacity(0.7),
                            style: StrokeStyle(lineWidth: 1.2, dash: style == .solid ? [] : [4, 3])
                        )
                        .frame(width: max(2, size.width * region.width), height: max(2, size.height * region.height))
                        .offset(x: size.width * region.minX, y: size.height * region.minY)
                }
                if let draft {
                    ZStack {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(style == .solid ? Color.black.opacity(0.82) : Color.accentColor.opacity(0.22))
                        RoundedRectangle(cornerRadius: 2)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                    }
                    .frame(width: max(2, size.width * draft.width), height: max(2, size.height * draft.height))
                    .offset(x: size.width * draft.minX, y: size.height * draft.minY)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(gesture(size), including: (redact || cropMode) ? .all : .none)
        .allowsHitTesting(!scanning && !exporting)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text(redact ? L("拖动补遮 · 点击打码块取消", "Drag to cover · Click a mask to remove")
                            : (cropMode ? L("拖动框选要保留的区域（关闭裁剪即可自由滚动）", "Drag to crop (toggle off to scroll)")
                                        : L("滚轮浏览整张长图 · 点击「框选裁剪」再裁切", "Scroll to inspect · Turn on Crop to trim")))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Text("\(original.width) × \(original.height)").font(.caption).foregroundStyle(.secondary)
                if redact {
                    Picker(L("样式", "Style"), selection: styleBinding) {
                        ForEach(RedactionStyle.allCases, id: \.rawValue) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 216)

                    Toggle(L("放大", "Enlarge"), isOn: $zoom).toggleStyle(.button)
                    Button(L("撤销", "Undo")) {
                        if let prev = undoStack.popLast() {
                            boxes = prev
                            checked = false
                            refreshPreview()
                        }
                    }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(undoStack.isEmpty || exporting)

                    Button(L("清空", "Clear")) {
                        guard !boxes.isEmpty else { return }
                        undoStack.append(boxes)
                        boxes = []
                        checked = false
                        refreshPreview()
                    }.disabled(boxes.isEmpty || exporting)
                } else {
                    Toggle(L("框选裁剪", "Crop"), isOn: $cropMode).toggleStyle(.button)
                    Toggle(L("查看全图", "Fit image"), isOn: $fit).toggleStyle(.button)
                    Button(L("清除裁剪", "Reset crop")) { crop = nil; note = "" }
                        .disabled(crop == nil || exporting)
                    Button(ProGate.buttonTitle(L("自动打码", "Redact"))) {
                        let source = ScrollCrop.apply(crop, to: original) ?? original
                        let nsImg = NSImage(cgImage: source, size: NSSize(width: source.width, height: source.height))
                        PreviewTools.shared.review(nsImg, redact: true)
                    }.disabled(exporting)
                }
            }
            GeometryReader { geo in
                let width = CGFloat(original.width), height = CGFloat(original.height)
                let factor = min(geo.size.width / width, (redact || fit) ? geo.size.height / height : 1.0) * (zoom ? 2 : 1)
                ScrollView([.horizontal, .vertical]) {
                    canvas(CGSize(width: width * factor, height: height * factor))
                        .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                }.background(.black.opacity(0.12))
            }
            HStack {
                if scanning || exporting { ProgressView().controlSize(.small) }
                Text(scanning ? L("正在本机识别…", "Detecting locally…") : note)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if redact { Toggle(L("已核对", "Reviewed"), isOn: $checked).disabled(scanning) }
                Group {
                    Button(L("保存…", "Save…")) { export(false) }
                        .keyboardShortcut("s", modifiers: .command)
                    Button(L("复制图片", "Copy image")) { export(true) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut("c", modifiers: .command)
                }.disabled(scanning || exporting || (redact && !checked))
            }
        }.padding(16).onAppear(perform: scan)
    }
}
