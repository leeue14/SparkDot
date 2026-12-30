import Cocoa

// Keep two replaceable ends around the immutable middle strips. Match against
// the whole captured page so a trip back through it never appends duplicates.
struct ScrollJoin {
    enum Step: Equatable { case same, revisit, extra(Int), mismatch, limit }
    private(set) var height: Int
    let width: Int
    let rows: Int
    private(set) var offset = 0
    var viewport: Range<CGFloat> {
        CGFloat(offset)/CGFloat(height)..<CGFloat(offset+rows)/CGFloat(height)
    }
    private let columns = 128
    private var page: [UInt8] = []
    private var previous: [UInt8] = []
    private var strips: [CGImage] = []
    private var first: CGImage
    private var last: CGImage
    private var topEnd: Int
    private var bottomStart: Int
    // Never grow a fixed edge into a column that has already scrolled.
    private var fixedLeft = 0
    private var fixedRight = 0

    init(_ first: CGImage) {
        self.first = first
        last = first
        topEnd = first.height/2
        bottomStart = topEnd
        height = first.height
        rows = first.height
        width = first.width
        previous = samples(first)
        page = previous
    }

    private func samples(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: columns * rows)
        let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
            guard let c = CGContext(data: ptr.baseAddress, width: columns, height: rows, bitsPerComponent: 8,
                bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        return ok ? bytes : []
    }

    mutating func add(_ image: CGImage) -> Step {
        guard image.width == width, image.height == rows, rows >= 80, !previous.isEmpty else { return .mismatch }
        let next = samples(image)
        guard !next.isEmpty else { return .mismatch }
        if previous == next { return .same }

        // A stationary sidebar is a strong but misleading match at zero offset.
        // Only narrow the comparison band when the edge has static detail.
        // Blank margins and narrow changes (caret, scrollbar) alone do not qualify.
        var left = 3, right = columns - 4
        var changes = [Int](repeating:0,count:columns)
        var detail = [Int](repeating:0,count:columns)
        let middle = rows/5..<rows-rows/5
        for y in middle {
            for x in left..<right {
                let i = y*columns+x
                if abs(Int(previous[i])-Int(next[i])) > 6 { changes[x] += 1 }
                if abs(Int(previous[i])-Int(previous[i-columns])) > 6 { detail[x] += 1 }
            }
        }
        let threshold = max(2,middle.count/160)
        let active = (left..<right).filter { changes[$0] >= threshold }
        if active.count >= 10, let start = active.first, let end = active.last, end-start >= 16 {
            if start-left >= 5, detail[left..<start].reduce(0,+) > middle.count/8 { left = start }
            if right-end >= 5, detail[(end+1)..<right].reduce(0,+) > middle.count/8 { right = end+1 }
        }
        // Shift the verification band away from fixed title and input bars.
        // 支持最高占视口 1/3 的现代网页吸顶导航栏与聊天输入栏（涵盖 #F3F5F7 等浅灰导航底色）。
        func fixedRows(fromTop: Bool) -> Int {
            var edge = 0
            let limit = rows / 3
            for i in 0..<limit {
                let base = (fromTop ? i : rows - 1 - i) * columns
                let range = (base + left)..<(base + right)
                guard previous[range].elementsEqual(next[range]) else { break }
                if next[range].contains(where: { $0 < 250 }) { edge = i + 1 }
            }
            return edge
        }
        let header = fixedRows(fromTop: true), footer = fixedRows(fromTop: false)

        // 仅在严格匹配失败时用于检测正文区域内的局部静止悬浮物（如右侧悬浮工具条、回到顶部/客服按钮），
        // 要求为较高对比度（灰度 < 220，避开浅灰聊天气泡背景）的垂直连续静止块，且占正文面积不超过 12%。
        func buildFloatingMask() -> [Bool]? {
            let bodyStart = header
            let bodyEnd = rows - footer
            guard bodyEnd - bodyStart >= 40 else { return nil }
            var mask = [Bool](repeating: false, count: columns * rows)
            var count = 0
            let minRun = max(10, (bodyEnd - bodyStart) / 30)
            for x in left..<right {
                var run = 0
                for y in bodyStart..<bodyEnd {
                    let i = y * columns + x
                    let still = abs(Int(previous[i]) - Int(next[i])) <= 6
                    let hasSolidContent = next[i] < 220
                    if still && hasSolidContent {
                        run += 1
                    } else {
                        if run >= minRun {
                            for ry in (y - run)..<y { mask[ry * columns + x] = true }
                            count += run
                        }
                        run = 0
                    }
                }
                if run >= minRun {
                    for ry in (bodyEnd - run)..<bodyEnd { mask[ry * columns + x] = true }
                    count += run
                }
            }
            let bodyArea = max(1, (right - left) * (bodyEnd - bodyStart))
            guard count > 0, count * 100 <= bodyArea * 12 else { return nil }
            return mask
        }

        // Search a middle band first. Verify the best candidates using all pixels
        // of the sampled lines and reject ambiguous matches, including blank pages.
        func score(_ origin: Int, fine: Bool, floatingMask: [Bool]?, minBand: Int) -> Double {
            let top = max(0, -origin)
            let overlap = min(rows, height - origin) - top
            let pad = min(rows / 5, overlap / 3)
            let shift = header + footer <= pad * 2 ? max(0, header - pad) - max(0, footer - pad) : 0
            var start = top + pad + shift
            var end = top + overlap - pad + shift
            // 当顶栏/底栏超过 20% 视口高度时，强制避开固定栏区域，防止污染正文比对
            if header > rows / 5 {
                start = max(start, max(header, header - origin))
            }
            if footer > rows / 5 {
                end = min(end, min(rows - footer, height - footer - origin))
            }
            guard end - start >= minBand else { return .infinity }
            let maxErrors = (end - start) * (right - left) / 500
            let step = fine ? 1 : max(1, (end - start) / 44)
            let budget = 4 * ((end - start + step - 1) / step) * ((right - left + 3) / 4)
            var cost = 0, count = 0, ink = 0, wrong = 0
            for y in stride(from: start, to: end, by: step) {
                if !fine && cost >= budget { return .infinity }
                let a = (y + origin) * columns, b = y * columns
                for x in stride(from: left, to: right, by: fine ? 1 : 4) {
                    if let fm = floatingMask {
                        if fm[b + x] { continue }
                        let py = y + origin - offset
                        if py >= 0 && py < rows && fm[py * columns + x] { continue }
                    }
                    let diff = abs(Int(page[a + x]) - Int(next[b + x]))
                    cost += diff
                    count += 1
                    if fine {
                        if diff > 12 {
                            wrong += 1
                            if wrong > maxErrors { return .infinity }
                        }
                        if abs(Int(next[b + x]) - Int(next[b + x - 1])) > 6 { ink += 1 }
                    }
                }
            }
            guard count > 0 else { return .infinity }
            // Horizontal stripes have vertical detail but no horizontal edges.
            if fine && ink < count / 600 {
                for y in (start + 1)..<end {
                    let i = y * columns + (left + right) / 2
                    if abs(Int(next[i]) - Int(next[i - columns])) > 6 { ink += right - left }
                }
            }
            if fine && (ink < max(5, count / 600) || wrong * 500 > count || wrong * 20 > ink) { return .infinity }
            return Double(cost) / Double(max(1, count))
        }
        let bottom = height - rows
        let reach = rows * 3 / 5
        let wideReach = rows * 3 / 4
        enum MatchOutcome { case hit(Int), ambiguous, none }
        func match(_ range: ClosedRange<Int>, floatingMask: [Bool]? = nil, minBand: Int = 16) -> MatchOutcome {
            var candidates = [(Int, Double)]()
            for y in range {
                let cost = score(y, fine: false, floatingMask: floatingMask, minBand: minBand)
                if cost < 4 { candidates.append((y, cost)) }
            }
            let bestFew = candidates.sorted { $0.1 < $1.1 }.prefix(20)
            let verified = bestFew.map { ($0.0, score($0.0, fine: true, floatingMask: floatingMask, minBand: minBand)) }.sorted { $0.1 < $1.1 }
            guard let best = verified.first, best.1 < 0.45 else { return .none }
            if verified.contains(where: { abs($0.0 - best.0) > 2 && $0.1 < best.1 + 0.08 }) {
                return .ambiguous
            }
            return .hit(best.0)
        }
        let local = (offset - reach)...(offset + reach)
        let full = (-reach)...(bottom + reach)
        // 主通道：严格全像素匹配；遇歧义直接拒接；仅在完全未命中时走增强兜底（完整宽跨度快滑 / 局部悬浮工具条掩码）
        let matchedY: Int? = {
            switch match(local) {
            case .hit(let y): return y
            case .ambiguous: return nil
            case .none: break
            }
            if local != full {
                switch match(full) {
                case .hit(let y): return y
                case .ambiguous: return nil
                case .none: break
                }
            }
            let wideMinBand = max(36, rows / 10)
            let wideLocal = (offset - wideReach)...(offset + wideReach)
            switch match(wideLocal, minBand: wideMinBand) {
            case .hit(let y): return y
            case .ambiguous: return nil
            case .none: break
            }
            if let fm = buildFloatingMask() {
                if case .hit(let y) = match(local, floatingMask: fm, minBand: max(32, rows / 10)) {
                    return y
                }
            }
            return nil
        }()
        guard let y = matchedY else { return .mismatch }
        guard abs(y-offset) >= 2 else { return .same }
        if (0...bottom).contains(y) {
            offset = y
            previous = next
            return .revisit
        }
        let upward = y < 0
        let delta = upward ? -y : y-bottom
        guard height+delta <= 30000, (height+delta)*width <= 42_000_000 else { return .limit }
        // Split the overlap through its middle, safely inside any header/footer.
        let cut = (rows + (upward ? -delta : delta))/2
        let start = upward ? cut : bottomStart
        let length = upward ? topEnd-cut : cut-bottomStart
        let old = upward ? first : last
        let rect = CGRect(x:0,y:0,width:width,height:length)
        let adjacent = upward ? strips.first : strips.last
        let carry = adjacent.flatMap { $0.height < 64 ? $0 : nil }
        let carried = carry?.height ?? 0
        guard length > 0, let part = old.cropping(to:rect.offsetBy(dx:0,dy:CGFloat(start))),
              let c = context(width,length+carried) else { return .limit }
        if let carry {
            c.draw(carry,in:CGRect(x:0,y:upward ? 0 : length,width:width,height:carried))
        }
        c.draw(part,in:rect.offsetBy(dx:0,dy:upward ? CGFloat(carried) : 0))
        guard let pixels = c.makeImage() else { return .limit }
        // The matching band excludes static sidebars. Keep the complete
        // original width, but paint those sidebars just once in the output.
        // Check for motion over the whole selection, including sparse columns.
        if height == rows || fixedLeft > 0 || fixedRight > 0 {
            var low = left > 3 ? left : 0
            var high = right < columns-4 ? right : columns
            for y in 0..<rows {
                let base = y*columns
                for x in 0..<low where abs(Int(previous[base+x])-Int(next[base+x])) > 6 {
                    low = x
                    break
                }
                for x in (high..<columns).reversed() where abs(Int(previous[base+x])-Int(next[base+x])) > 6 {
                    high = x+1
                    break
                }
            }
            let l = low*width/columns, r = (columns-high)*width/columns
            if height == rows {
                fixedLeft = sidebarWidth(l, onRight:false)
                fixedRight = sidebarWidth(r, onRight:true)
            } else {
                fixedLeft = min(fixedLeft,l)
                fixedRight = min(fixedRight,r)
            }
        }
        if upward {
            if carry != nil { strips.removeFirst() }
            strips.insert(pixels,at:0)
            first = image
            topEnd = cut+delta
            page = Array(next.prefix(topEnd*columns)) + page.dropFirst(cut*columns)
            offset = 0
        } else {
            if carry != nil { strips.removeLast() }
            strips.append(pixels)
            last = image
            bottomStart = cut-delta
            page = Array(page.prefix((bottom+cut)*columns)) + next.dropFirst(bottomStart*columns)
            offset = y
        }
        height += delta
        previous = next
        return .extra(upward ? -delta : delta)
    }

    private func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    // A stationary margin can belong to the document, notably under a
    // toolbar or above an input field. Refine the seam at native X resolution.
    private func sidebarWidth(_ limit: Int, onRight: Bool) -> Int {
        let n = 128
        guard limit > 0, limit < width, let c = CGContext(data:nil,width:width,height:n,
            bitsPerComponent:8,bytesPerRow:width,space:CGColorSpaceCreateDeviceGray(),
            bitmapInfo:CGImageAlphaInfo.none.rawValue), let data = c.data else { return 0 }
        c.interpolationQuality = .none
        c.draw(first,in:CGRect(x:0,y:0,width:width,height:n))
        let bytes = data.assumingMemoryBound(to:UInt8.self)
        var seam = limit, best = 7
        for distance in stride(from:limit,through:1,by:-1) {
            let x = onRight ? width-distance : distance
            var run = 0, score = 0
            for y in 0..<n {
                let i = y*width+x
                run = abs(Int(bytes[i])-Int(bytes[i-1])) > 5 ? run+1 : 0
                if run >= 8 { score += run == 8 ? 8 : 1 }
            }
            if score > best { seam = distance; best = score }
        }
        return seam
    }

    // Sample the actual panel background so that dark and light sidebars
    // continue below the first viewport without duplicating labels or icons.
    private func background(_ side: CGImage) -> CGColor? {
        guard let sample = context(40,80), let data = sample.data else { return nil }
        sample.interpolationQuality = .none
        sample.draw(side,in:CGRect(x:0,y:0,width:40,height:80))
        var frequencies: [UInt32:Int] = [:]
        var best: UInt32 = 0, maximum = 0
        for row in 0..<80 {
            let pixels = data.advanced(by:row*sample.bytesPerRow).assumingMemoryBound(to:UInt32.self)
            for col in 0..<40 {
                let key = pixels[col]
                frequencies[key,default:0] += 1
                if frequencies[key]! > maximum { maximum = frequencies[key]!; best = key }
            }
        }
        return withUnsafeBytes(of:best) { b in
            CGColor(red:CGFloat(b[0])/255,green:CGFloat(b[1])/255,blue:CGFloat(b[2])/255,alpha:1)
        }
    }

    func finish(maxWidth: Int? = nil) -> CGImage? {
        let w = min(width, maxWidth ?? width)
        let h = max(1,height*w/width)
        guard let c = context(w,h) else { return nil }
        // Map shared boundaries to the same whole preview pixel to avoid hairlines.
        func scaled(_ y: Int) -> Int { (y*h+height/2)/height }
        c.draw(last, in: CGRect(x:0,y:0,width:w,height:scaled(rows)))
        if height == rows { return c.makeImage() }
        var y = height - topEnd
        guard let head = first.cropping(to:CGRect(x:0,y:0,width:width,height:topEnd)) else { return nil }
        c.draw(head,in:CGRect(x:0,y:scaled(y),width:w,height:h-scaled(y)))
        for strip in strips {
            let top = scaled(y)
            y -= strip.height
            let bottom = scaled(y)
            if top > bottom { c.draw(strip, in:CGRect(x:0,y:bottom,width:w,height:top-bottom)) }
        }
        for side in [0..<fixedLeft, (width-fixedRight)..<width] where !side.isEmpty {
            let x = (side.lowerBound*w+width/2)/width
            let end = (side.upperBound*w+width/2)/width
            guard x < end, let panel = first.cropping(to:CGRect(x:side.lowerBound,y:0,width:side.count,height:rows)),
                  let color = background(panel) else { continue }
            let bottom = scaled(height-rows)
            c.setFillColor(color)
            c.fill(CGRect(x:x,y:0,width:end-x,height:bottom))
            c.draw(panel,in:CGRect(x:x,y:bottom,width:end-x,height:h-bottom))
        }
        return c.makeImage()
    }
}
