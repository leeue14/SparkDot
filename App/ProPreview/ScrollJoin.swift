import Cocoa

// Keep two replaceable ends around the immutable middle strips. Match against
// the whole captured page so a trip back through it never appends duplicates.
struct ScrollJoin {
    enum Step: Equatable { case same, revisit, extra(Int), mismatch, limit }
    private static let sRGBSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let graySpace = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2) ?? CGColorSpaceCreateDeviceGray()
    static let sampleColumns = 128

    private(set) var height: Int
    let width: Int
    let rows: Int
    private(set) var offset = 0
    var viewport: Range<CGFloat> {
        CGFloat(offset) / CGFloat(height) ..< CGFloat(offset + rows) / CGFloat(height)
    }
    private let columns = ScrollJoin.sampleColumns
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
        let normalized = Self.normalizedSRGB(first)
        self.first = normalized
        last = normalized
        topEnd = normalized.height / 2
        bottomStart = topEnd
        height = normalized.height
        rows = normalized.height
        width = normalized.width
        previous = Self.sampleBytes(normalized, columns: columns)
        page = previous
    }

    /// 统一将非 sRGB 图像（如广色域 Display P3 冻结图）转换到 sRGB，
    /// 已是 sRGB 的流帧直接零拷贝返回，彻底消除广色域屏首帧色差。
    static func normalizedSRGB(_ image: CGImage) -> CGImage {
        if image.colorSpace?.name == CGColorSpace.sRGB { return image }
        guard let c = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: sRGBSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        c.interpolationQuality = .none
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return c.makeImage() ?? image
    }

    /// 统一色彩空间后的 128 列灰度采样，可供拼接引擎与撤回后画面变化检测共用。
    static func sampleBytes(_ image: CGImage, columns: Int = ScrollJoin.sampleColumns) -> [UInt8] {
        let normalized = normalizedSRGB(image)
        let rows = normalized.height
        guard rows > 0, columns > 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: columns * rows)
        let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
            guard let c = CGContext(
                data: ptr.baseAddress,
                width: columns,
                height: rows,
                bitsPerComponent: 8,
                bytesPerRow: columns,
                space: graySpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            c.interpolationQuality = .medium
            c.draw(normalized, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        return ok ? bytes : []
    }

    /// 判断两帧灰度采样是否发生实质性内容变化（用于撤回后响应滚动条拖拽或键盘翻页，过滤光标闪烁/微抖动）。
    static func hasMeaningfulChange(from a: [UInt8], to b: [UInt8], rows: Int, width: Int, columns: Int = ScrollJoin.sampleColumns) -> Bool {
        guard a.count == b.count, a.count == rows * columns, rows >= 20 else { return false }
        let left = 3
        let right = columns - scrollbarColumns(width: width, columns: columns)
        guard right - left >= 16 else { return false }
        let yStart = rows / 8
        let yEnd = rows - rows / 8
        let stepY = max(1, (yEnd - yStart) / 64)
        var changed = 0
        var total = 0
        var changedRows = 0
        var sampledRows = 0
        for y in stride(from: yStart, to: yEnd, by: stepY) {
            sampledRows += 1
            let base = y * columns
            var rowDiff = 0
            for x in left..<right {
                total += 1
                if abs(Int(a[base + x]) - Int(b[base + x])) > 10 {
                    changed += 1
                    rowDiff += 1
                }
            }
            if rowDiff * 100 >= (right - left) * 4 {
                changedRows += 1
            }
        }
        guard total > 0, sampledRows > 0 else { return false }
        // 至少 2% 像素明显变化且波及多行，避免单个闪烁光标或时间秒数误触发
        return changed * 100 >= total * 2 && changedRows * 100 >= sampledRows * 8
    }

    /// 根据物理宽度动态排除右侧滚动条安全边距（覆盖窄聊天窗 14-16pt 滚动条，同时不吃掉极窄图的正文）
    private static func scrollbarColumns(width: Int, columns: Int) -> Int {
        let safePx = min(34.0, Double(width) * 0.08)
        let needed = Int(ceil(Double(columns) * safePx / Double(max(width, 1))))
        return min(12, max(4, needed))
    }

    mutating func add(_ rawImage: CGImage, precomputedSamples: [UInt8]? = nil) -> Step {
        guard rawImage.width == width, rawImage.height == rows, rows >= 80, !previous.isEmpty else { return .mismatch }
        let image = Self.normalizedSRGB(rawImage)
        let next: [UInt8]
        if let pre = precomputedSamples, pre.count == columns * rows {
            next = pre
        } else {
            next = Self.sampleBytes(image, columns: columns)
        }
        guard !next.isEmpty else { return .mismatch }
        if previous == next { return .same }

        // A stationary sidebar is a strong but misleading match at zero offset.
        // Only narrow the comparison band when the edge has static detail.
        // Blank margins and narrow changes (caret, scrollbar) alone do not qualify.
        let leftBase = 3
        let rightBase = columns - Self.scrollbarColumns(width: width, columns: columns)
        var left = leftBase, right = rightBase
        var changes = [Int](repeating: 0, count: columns)
        var detail = [Int](repeating: 0, count: columns)
        let middle = rows / 5 ..< rows - rows / 5
        for y in middle {
            let base = y * columns
            for x in left..<right {
                let i = base + x
                if abs(Int(previous[i]) - Int(next[i])) > 6 { changes[x] += 1 }
                if abs(Int(previous[i]) - Int(previous[i - columns])) > 6 { detail[x] += 1 }
            }
        }
        let threshold = max(2, middle.count / 160)
        let active = (left..<right).filter { changes[$0] >= threshold }
        if active.count >= 10, let start = active.first, let end = active.last, end - start >= 16 {
            if start - left >= 5, detail[left..<start].reduce(0, +) > middle.count / 8 { left = start }
            if right - end >= 5, detail[(end + 1)..<right].reduce(0, +) > middle.count / 8 { right = end + 1 }
        }

        // 识别实色固定顶底栏（允许光标/时钟等极小局部动效）与半透明毛玻璃吸顶栏（底层低频渗色但顶栏边缘纹丝不动）。
        // 支持最高占视口 1/3 的现代网页吸顶导航栏与聊天输入栏。
        func fixedRows(fromTop: Bool) -> Int {
            let limit = rows / 3
            let span = right - left
            guard span >= 8 else { return 0 }
            var solidEdge = 0
            var solidBroken = false
            var glassEdge = 0
            var glassMissStreak = 0
            var glassStaticEdges = 0
            var glassHasContent = false

            for i in 0..<limit {
                let base = (fromTop ? i : rows - 1 - i) * columns
                var exactLike = 0
                var softLike = 0
                var diffSum = 0
                var gradNear = 0
                var gradDiffSum = 0
                var rowStaticEdges = 0
                var rowHasContent = false

                for x in left..<right {
                    let p = Int(previous[base + x])
                    let n = Int(next[base + x])
                    if n < 250 { rowHasContent = true }
                    let d = abs(p - n)
                    diffSum += d
                    if d <= 3 { exactLike += 1 }
                    if d <= 18 { softLike += 1 }
                    if x > left {
                        let gp = p - Int(previous[base + x - 1])
                        let gn = n - Int(next[base + x - 1])
                        let gd = abs(gp - gn)
                        gradDiffSum += gd
                        if gd <= 4 { gradNear += 1 }
                        if abs(gp) > 6 && gd <= 4 { rowStaticEdges += 1 }
                    }
                }

                let gradSpan = max(1, span - 1)
                let isSolid = exactLike * 100 >= span * 92 && diffSum <= span * 3
                let isGlass = softLike * 100 >= span * 92
                    && diffSum <= span * 10
                    && gradNear * 100 >= gradSpan * 92
                    && gradDiffSum <= gradSpan * 2

                if !solidBroken {
                    if isSolid {
                        if rowHasContent { solidEdge = i + 1 }
                    } else {
                        solidBroken = true
                    }
                }

                if isSolid || isGlass {
                    glassMissStreak = 0
                    glassStaticEdges += rowStaticEdges
                    if rowHasContent {
                        glassHasContent = true
                        glassEdge = i + 1
                    }
                } else {
                    glassMissStreak += 1
                    // 允许跨过 1px 毛玻璃底部分割阴影线，连续 2 行破裂立刻终止
                    if glassMissStreak >= 2 { break }
                }
            }

            // 只有当毛玻璃区域内确实存在明显的静止水平边缘结构（文字、图标、按钮边框）时才启用毛玻璃扩展，
            // 防止纯水平条纹或极慢纯色滚动被误判。
            let minGlassEdges = max(8, span / 5)
            if glassHasContent && glassEdge > solidEdge && glassStaticEdges >= minGlassEdges {
                return glassEdge
            }
            return solidEdge
        }
        let header = fixedRows(fromTop: true), footer = fixedRows(fromTop: false)

        // 仅在严格匹配失败时用于检测正文区域内的局部静止悬浮物（如右侧悬浮工具条、回到顶部/客服按钮），
        // 要求为较高对比度（灰度 < 220，避开浅灰聊天气泡背景）的垂直连续静止块，且占正文面积不超过 14%。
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
            guard count > 0, count * 100 <= bodyArea * 14 else { return nil }
            return mask
        }

        func bandBounds(_ origin: Int, minBand: Int) -> (start: Int, end: Int)? {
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
            guard end - start >= minBand else { return nil }
            return (start, end)
        }

        /// 估算极小全局亮度/色域偏移（例如原彩显示/P3 转换造成的 1-4 级均匀偏移），夹紧在 [-limit, limit]。
        func estimateBias(_ origin: Int, start: Int, end: Int, limit: Int, floatingMask: [Bool]?) -> Int {
            let stepY = max(1, (end - start) / 16)
            let stepX = max(1, (right - left) / 16)
            var diffs = [Int]()
            diffs.reserveCapacity(256)
            for y in stride(from: start, to: end, by: stepY) {
                let a = (y + origin) * columns, b = y * columns
                for x in stride(from: left, to: right, by: stepX) {
                    if let fm = floatingMask {
                        if fm[b + x] { continue }
                        let py = y + origin - offset
                        if py >= 0 && py < rows && fm[py * columns + x] { continue }
                    }
                    diffs.append(Int(page[a + x]) - Int(next[b + x]))
                }
            }
            guard diffs.count >= 16 else { return 0 }
            diffs.sort()
            let med = diffs[diffs.count / 2]
            guard med != 0, abs(med) <= limit else { return 0 }
            // 仅当整体分布紧密围绕该偏置时才采纳，防止错位图被强行平移
            let q1 = diffs[diffs.count / 4]
            let q3 = diffs[(diffs.count * 3) / 4]
            guard q3 - q1 <= 4 else { return 0 }
            return med
        }

        // 主通道打分：快速精准，对极微全局色偏容错，并通过行级干净率严防相似列表错位。
        func score(_ origin: Int, fine: Bool, floatingMask: [Bool]?, minBand: Int) -> Double {
            guard let (start, end) = bandBounds(origin, minBand: minBand) else { return .infinity }
            let area = (end - start) * (right - left)
            let maxErrors = max(2, area / 350)
            let step = fine ? 1 : max(1, (end - start) / 44)
            let budget = 4 * ((end - start + step - 1) / step) * ((right - left + 3) / 4)
            let bias = fine ? estimateBias(origin, start: start, end: end, limit: 4, floatingMask: floatingMask) : 0
            var cost = 0, count = 0, ink = 0, wrong = 0
            var contentRows = 0, dirtyContentRows = 0
            for y in stride(from: start, to: end, by: step) {
                if !fine && cost >= budget { return .infinity }
                let a = (y + origin) * columns, b = y * columns
                var rowWrong = 0, rowInk = 0
                for x in stride(from: left, to: right, by: fine ? 1 : 4) {
                    if let fm = floatingMask {
                        if fm[b + x] { continue }
                        let py = y + origin - offset
                        if py >= 0 && py < rows && fm[py * columns + x] { continue }
                    }
                    let diff = abs(Int(page[a + x]) - Int(next[b + x]) - bias)
                    cost += diff
                    count += 1
                    if fine {
                        if diff > 13 {
                            wrong += 1
                            rowWrong += 1
                            if wrong > maxErrors { return .infinity }
                        }
                        if abs(Int(next[b + x]) - Int(next[b + x - 1])) > 6 {
                            ink += 1
                            rowInk += 1
                        }
                    }
                }
                if fine && rowInk > 0 {
                    contentRows += 1
                    if rowWrong > 0 { dirtyContentRows += 1 }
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
            if fine {
                if ink < max(5, count / 600) || wrong * 350 > count || wrong * 18 > ink { return .infinity }
                // 若有明显比例的内容行都带错点，说明是相似列表/表格全局错位而非孤立噪点
                if contentRows >= 12 && dirtyContentRows * 100 > contentRows * 15 { return .infinity }
            }
            return Double(cost) / Double(max(1, count))
        }

        // 鲁棒通道打分（截断差值 + 干净内容行占比 + 边缘对齐率）：
        // 容忍空间局部的 hover 高亮、闪烁光标、时间跳动等 1%-8% 噪声；
        // 但要求绝大部分内容行（>= 82%）完全干净对齐，彻底封杀“每行仅序号不同”的列表错位拼接。
        func robustScore(_ origin: Int, fine: Bool, floatingMask: [Bool]?, minBand: Int) -> Double {
            guard let (start, end) = bandBounds(origin, minBand: minBand) else { return .infinity }
            let step = fine ? 1 : max(1, (end - start) / 44)
            let bias = fine ? estimateBias(origin, start: start, end: end, limit: 6, floatingMask: floatingMask) : 0
            let budget = 6 * ((end - start + step - 1) / step) * ((right - left + 3) / 4)
            var clampedCost = 0, inlierCost = 0, count = 0, inliers = 0, outliers = 0
            var edgeTotal = 0, edgeAligned = 0
            var contentRows = 0, cleanContentRows = 0
            var dirtyRows = 0, dirtyRuns = 0, inDirtyRun = false
            for y in stride(from: start, to: end, by: step) {
                if !fine && clampedCost >= budget { return .infinity }
                let a = (y + origin) * columns, b = y * columns
                var rowWrong = 0, rowEdge = 0, rowEdgeAligned = 0
                for x in stride(from: left, to: right, by: fine ? 1 : 4) {
                    if let fm = floatingMask {
                        if fm[b + x] { continue }
                        let py = y + origin - offset
                        if py >= 0 && py < rows && fm[py * columns + x] { continue }
                    }
                    let diff = abs(Int(page[a + x]) - Int(next[b + x]) - bias)
                    clampedCost += min(diff, 22)
                    count += 1
                    if fine {
                        if diff <= 10 {
                            inliers += 1
                            inlierCost += diff
                        } else if diff > 14 {
                            outliers += 1
                            rowWrong += 1
                        }
                        let nextEdge = abs(Int(next[b + x]) - Int(next[b + x - 1])) > 8
                        let pageEdge = abs(Int(page[a + x]) - Int(page[a + x - 1])) > 8
                        if nextEdge || pageEdge {
                            edgeTotal += 1
                            rowEdge += 1
                            if diff <= 14 {
                                edgeAligned += 1
                                rowEdgeAligned += 1
                            }
                        }
                    }
                }
                if fine {
                    let isRowDirty = rowWrong >= 1 || (rowEdge > 0 && rowEdgeAligned * 100 < rowEdge * 88)
                    if isRowDirty {
                        dirtyRows += 1
                        if !inDirtyRun {
                            dirtyRuns += 1
                            inDirtyRun = true
                        }
                    } else {
                        inDirtyRun = false
                    }
                    if rowEdge > 0 {
                        contentRows += 1
                        if !isRowDirty {
                            cleanContentRows += 1
                        }
                    }
                }
            }
            guard count > 0 else { return .infinity }
            if !fine {
                return Double(clampedCost) / Double(count)
            }
            // 纯水平条纹兜底检测垂直边缘
            if edgeTotal < max(8, count / 600) {
                for y in (start + 1)..<end {
                    let a = (y + origin) * columns + (left + right) / 2
                    let b = y * columns + (left + right) / 2
                    let nEdge = abs(Int(next[b]) - Int(next[b - columns])) > 8
                    let pEdge = abs(Int(page[a]) - Int(page[a - columns])) > 8
                    if nEdge || pEdge {
                        edgeTotal += right - left
                        if abs(Int(page[a]) - Int(next[b]) - bias) <= 14 {
                            edgeAligned += right - left
                        }
                    }
                }
            }
            guard edgeTotal >= max(8, count / 600) else { return .infinity }
            // 内点率 >= 91%，异常点 <= 7%，文字/图形边缘对齐率 >= 88%
            guard inliers * 100 >= count * 91,
                  outliers * 100 <= count * 7,
                  edgeAligned * 100 >= edgeTotal * 88 else { return .infinity }
            // 空间局部性约束：至少 68% 的内容行完全干净，且异常行必须集中在 1-2 个紧凑局部块（总高 <= 22%），
            // 既能容忍局部 hover 按钮/闪烁光标，又彻底封杀列表或气泡错位。
            if contentRows >= 8 {
                guard cleanContentRows * 100 >= contentRows * 68 else { return .infinity }
            }
            let totalRows = max(1, end - start)
            guard dirtyRows * 100 <= totalRows * 22, dirtyRuns <= 2 else { return .infinity }
            let inlierMean = Double(inlierCost) / Double(max(1, inliers))
            let clampedMean = Double(clampedCost) / Double(count)
            guard inlierMean < 0.85, clampedMean < 1.9 else { return .infinity }
            return clampedMean
        }

        let bottom = height - rows
        let reach = rows * 3 / 5
        let wideReach = rows * 4 / 5
        enum MatchOutcome { case hit(Int), ambiguous, none }

        func match(_ range: ClosedRange<Int>, floatingMask: [Bool]? = nil, minBand: Int = 16, robust: Bool = false) -> MatchOutcome {
            var candidates = [(Int, Double)]()
            let coarseLimit = robust ? 5.0 : 4.2
            // 粗搜步进 2 提速约 2 倍，随后按局部谷底去重取 Top 24 谷底，再对 +/-1 邻域全量精排
            for y in stride(from: range.lowerBound, through: range.upperBound, by: 2) {
                let cost = robust
                    ? robustScore(y, fine: false, floatingMask: floatingMask, minBand: minBand)
                    : score(y, fine: false, floatingMask: floatingMask, minBand: minBand)
                if cost < coarseLimit { candidates.append((y, cost)) }
            }
            if range.upperBound != range.lowerBound, (range.upperBound - range.lowerBound) % 2 != 0 {
                let y = range.upperBound
                let cost = robust
                    ? robustScore(y, fine: false, floatingMask: floatingMask, minBand: minBand)
                    : score(y, fine: false, floatingMask: floatingMask, minBand: minBand)
                if cost < coarseLimit { candidates.append((y, cost)) }
            }
            guard !candidates.isEmpty else { return .none }
            let sorted = candidates.sorted { $0.1 < $1.1 }
            // 非极大值抑制：不同谷底至少间隔 3px，防止单个宽谷底挤掉周期重复行的其他候选谷底
            var distinctValleys = [Int]()
            distinctValleys.reserveCapacity(24)
            for (y, _) in sorted {
                if !distinctValleys.contains(where: { abs($0 - y) <= 3 }) {
                    distinctValleys.append(y)
                    if distinctValleys.count >= 24 { break }
                }
            }
            var refineSet = Set<Int>()
            refineSet.reserveCapacity(72)
            for y in distinctValleys {
                for dy in -1...1 {
                    let ny = y + dy
                    if range.contains(ny) { refineSet.insert(ny) }
                }
            }
            let verified = refineSet.map { y -> (Int, Double) in
                let c = robust
                    ? robustScore(y, fine: true, floatingMask: floatingMask, minBand: minBand)
                    : score(y, fine: true, floatingMask: floatingMask, minBand: minBand)
                return (y, c)
            }.filter { $0.1.isFinite }.sorted { $0.1 < $1.1 }

            let acceptLimit = robust ? 1.9 : 0.55
            guard let best = verified.first, best.1 < acceptLimit else { return .none }
            let margin = robust ? max(0.35, best.1 * 0.45) : max(0.10, best.1 * 0.35 + 0.08)
            if verified.contains(where: { abs($0.0 - best.0) > 2 && $0.1 < best.1 + margin }) {
                return .ambiguous
            }
            return .hit(best.0)
        }

        let local = (offset - reach)...(offset + reach)
        let full = (-reach)...(bottom + reach)
        // 主通道：精确匹配；遇歧义直接拒接；未命中时依次尝试全局范围、宽跨度快滑、鲁棒抗噪与局部悬浮条掩码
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
            let wideMinBand = max(36, rows / 12)
            let wideLocal = (offset - wideReach)...(offset + wideReach)
            switch match(wideLocal, minBand: wideMinBand) {
            case .hit(let y): return y
            case .ambiguous: return nil
            case .none: break
            }
            // 鲁棒抗噪通道（仅在重叠正文充足 >= 25% 视口时启用，绝不在只剩单条气泡的窄缝里硬凑）
            let robustMinBand = max(96, rows / 4)
            switch match(local, minBand: robustMinBand, robust: true) {
            case .hit(let y): return y
            case .ambiguous: return nil
            case .none: break
            }
            if local != full {
                switch match(full, minBand: robustMinBand, robust: true) {
                case .hit(let y): return y
                case .ambiguous: return nil
                case .none: break
                }
            }
            if let fm = buildFloatingMask() {
                if case .hit(let y) = match(local, floatingMask: fm, minBand: max(32, rows / 10)) {
                    return y
                }
                if case .hit(let y) = match(local, floatingMask: fm, minBand: robustMinBand, robust: true) {
                    return y
                }
            }
            return nil
        }()
        guard let y = matchedY else { return .mismatch }
        guard abs(y - offset) >= 2 else { return .same }
        if (0...bottom).contains(y) {
            offset = y
            previous = next
            return .revisit
        }
        let upward = y < 0
        let delta = upward ? -y : y - bottom
        guard height + delta <= 30000, (height + delta) * width <= 42_000_000 else { return .limit }

        // 切缝放在重叠正文区域中点，安全避开固定吸顶栏和固定底栏，避免高顶栏被切进正文中间。
        let cut: Int = {
            let fallback = (rows + (upward ? -delta : delta)) / 2
            if upward {
                let lo = header
                let hi = rows - footer - delta
                let preferred = hi > lo ? (lo + hi) / 2 : fallback
                if preferred > 0 && preferred < topEnd { return preferred }
                return fallback
            } else {
                let lo = delta + header
                let hi = rows - footer
                let preferred = hi > lo ? (lo + hi) / 2 : fallback
                if preferred > bottomStart && preferred < rows { return preferred }
                return fallback
            }
        }()
        let start = upward ? cut : bottomStart
        let length = upward ? topEnd - cut : cut - bottomStart
        let old = upward ? first : last
        let rect = CGRect(x: 0, y: 0, width: width, height: length)
        let adjacent = upward ? strips.first : strips.last
        let carry = adjacent.flatMap { $0.height < 64 ? $0 : nil }
        let carried = carry?.height ?? 0
        guard length > 0, let part = old.cropping(to: rect.offsetBy(dx: 0, dy: CGFloat(start))),
              let c = context(width, length + carried) else { return .limit }
        if let carry {
            c.draw(carry, in: CGRect(x: 0, y: upward ? 0 : length, width: width, height: carried))
        }
        c.draw(part, in: rect.offsetBy(dx: 0, dy: upward ? CGFloat(carried) : 0))
        guard let pixels = c.makeImage() else { return .limit }

        // The matching band excludes static sidebars. Keep the complete
        // original width, but paint those sidebars just once in the output.
        // Check for motion over the whole selection, including sparse columns.
        if height == rows || fixedLeft > 0 || fixedRight > 0 {
            var low = left > leftBase ? left : 0
            var high = right < rightBase ? right : columns
            for y in 0..<rows {
                let base = y * columns
                for x in 0..<low where abs(Int(previous[base + x]) - Int(next[base + x])) > 6 {
                    low = x
                    break
                }
                for x in (high..<columns).reversed() where abs(Int(previous[base + x]) - Int(next[base + x])) > 6 {
                    high = x + 1
                    break
                }
            }
            let l = low * width / columns, r = (columns - high) * width / columns
            if height == rows {
                fixedLeft = sidebarWidth(l, onRight: false)
                fixedRight = sidebarWidth(r, onRight: true)
            } else {
                fixedLeft = min(fixedLeft, l)
                fixedRight = min(fixedRight, r)
            }
        }
        if upward {
            if carry != nil { strips.removeFirst() }
            strips.insert(pixels, at: 0)
            first = image
            topEnd = cut + delta
            page.replaceSubrange(0..<(cut * columns), with: next.prefix(topEnd * columns))
            offset = 0
        } else {
            if carry != nil { strips.removeLast() }
            strips.append(pixels)
            last = image
            bottomStart = cut - delta
            page.replaceSubrange(((bottom + cut) * columns)..<page.count, with: next.dropFirst(bottomStart * columns))
            offset = y
        }
        height += delta
        previous = next
        return .extra(upward ? -delta : delta)
    }

    private func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: Self.sRGBSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    // A stationary margin can belong to the document, notably under a
    // toolbar or above an input field. Refine the seam at native X resolution.
    private func sidebarWidth(_ limit: Int, onRight: Bool) -> Int {
        let n = 128
        guard limit > 0, limit < width, let c = CGContext(data: nil, width: width, height: n,
            bitsPerComponent: 8, bytesPerRow: width, space: Self.graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue), let data = c.data else { return 0 }
        c.interpolationQuality = .none
        c.draw(first, in: CGRect(x: 0, y: 0, width: width, height: n))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var seam = limit, best = 7
        for distance in stride(from: limit, through: 1, by: -1) {
            let x = onRight ? width - distance : distance
            var run = 0, score = 0
            for y in 0..<n {
                let i = y * width + x
                run = abs(Int(bytes[i]) - Int(bytes[i - 1])) > 5 ? run + 1 : 0
                if run >= 8 { score += run == 8 ? 8 : 1 }
            }
            if score > best { seam = distance; best = score }
        }
        return seam
    }

    // Sample the actual panel background so that dark and light sidebars
    // continue below the first viewport without duplicating labels or icons.
    private func background(_ side: CGImage) -> CGColor? {
        guard let sample = context(40, 80), let data = sample.data else { return nil }
        sample.interpolationQuality = .none
        sample.draw(side, in: CGRect(x: 0, y: 0, width: 40, height: 80))
        var frequencies: [UInt32: Int] = [:]
        var best: UInt32 = 0, maximum = 0
        for row in 0..<80 {
            let pixels = data.advanced(by: row * sample.bytesPerRow).assumingMemoryBound(to: UInt32.self)
            for col in 0..<40 {
                let key = pixels[col]
                let freq = frequencies[key, default: 0] + 1
                frequencies[key] = freq
                if freq > maximum { maximum = freq; best = key }
            }
        }
        return withUnsafeBytes(of: best) { b in
            CGColor(red: CGFloat(b[0]) / 255, green: CGFloat(b[1]) / 255, blue: CGFloat(b[2]) / 255, alpha: 1)
        }
    }

    func finish(maxWidth: Int? = nil) -> CGImage? {
        let w = min(width, maxWidth ?? width)
        let h = max(1, height * w / width)
        guard let c = context(w, h) else { return nil }
        // Map shared boundaries to the same whole preview pixel to avoid hairlines.
        func scaled(_ y: Int) -> Int { (y * h + height / 2) / height }
        c.draw(last, in: CGRect(x: 0, y: 0, width: w, height: scaled(rows)))
        if height == rows { return c.makeImage() }
        var y = height - topEnd
        guard let head = first.cropping(to: CGRect(x: 0, y: 0, width: width, height: topEnd)) else { return nil }
        c.draw(head, in: CGRect(x: 0, y: scaled(y), width: w, height: h - scaled(y)))
        for strip in strips {
            let top = scaled(y)
            y -= strip.height
            let bottom = scaled(y)
            if top > bottom { c.draw(strip, in: CGRect(x: 0, y: bottom, width: w, height: top - bottom)) }
        }
        for side in [0..<fixedLeft, (width - fixedRight)..<width] where !side.isEmpty {
            let x = (side.lowerBound * w + width / 2) / width
            let end = (side.upperBound * w + width / 2) / width
            guard x < end, let panel = first.cropping(to: CGRect(x: side.lowerBound, y: 0, width: side.count, height: rows)),
                  let color = background(panel) else { continue }
            let bottom = scaled(height - rows)
            c.setFillColor(color)
            c.fill(CGRect(x: x, y: 0, width: end - x, height: bottom))
            c.draw(panel, in: CGRect(x: x, y: bottom, width: end - x, height: h - bottom))
        }
        return c.makeImage()
    }

    /// O(1) 渲染当前视口附近的清晰预览片段（长图变长后不再压扁成细条，且彻底避免长图预览阻塞收帧管线）。
    /// 短图（<= maxScreens 屏）直接输出完整预览；超长图输出围绕当前视口的高清窗口及在全图中的归一化范围。
    func viewportPreview(maxWidth: Int = 360, maxScreens: CGFloat = 2.4) -> (image: CGImage, range: Range<CGFloat>)? {
        let windowHeight = max(rows, Int(CGFloat(rows) * maxScreens))
        if height <= windowHeight {
            guard let full = finish(maxWidth: maxWidth) else { return nil }
            return (full, 0..<1)
        }
        // 以当前视口为中心取 [winTop, winBottom)（坐标自顶向下：0 为全图顶部，height 为全图底部）
        let halfExtra = (windowHeight - rows) / 2
        var winTop = max(0, offset - halfExtra)
        var winBottom = winTop + windowHeight
        if winBottom > height {
            winBottom = height
            winTop = max(0, height - windowHeight)
        }
        let spanH = winBottom - winTop
        let w = min(width, maxWidth)
        let h = max(1, spanH * w / width)
        guard let c = context(w, h) else { return nil }

        // 将全局自顶向下坐标 [srcTop, srcBottom) 映射到局部 CGContext（左下为原点）
        func mapY(_ globalTop: Int) -> Int {
            let localFromBottom = winBottom - globalTop
            return (localFromBottom * h + spanH / 2) / spanH
        }
        func drawSegment(_ img: CGImage, globalTop: Int, globalBottom: Int) {
            let visTop = max(globalTop, winTop)
            let visBottom = min(globalBottom, winBottom)
            guard visBottom > visTop else { return }
            let cropY = visTop - globalTop
            let cropH = visBottom - visTop
            guard cropY >= 0, cropY + cropH <= img.height,
                  let part = img.cropping(to: CGRect(x: 0, y: cropY, width: img.width, height: cropH)) else { return }
            let dstTop = mapY(visTop)
            let dstBottom = mapY(visBottom)
            guard dstTop > dstBottom else { return }
            c.draw(part, in: CGRect(x: 0, y: dstBottom, width: w, height: dstTop - dstBottom))
        }

        // 先画尾部 last（覆盖全图底部 [height - rows, height)）
        drawSegment(last, globalTop: height - rows, globalBottom: height)
        // 再画头部 head（覆盖全图顶部 [0, topEnd)）
        if let head = first.cropping(to: CGRect(x: 0, y: 0, width: width, height: topEnd)) {
            drawSegment(head, globalTop: 0, globalBottom: topEnd)
        }
        // 按自顶向下顺序绘制与窗口相交的 strips
        var curTop = topEnd
        for strip in strips {
            let nextTop = curTop + strip.height
            if nextTop > winTop && curTop < winBottom {
                drawSegment(strip, globalTop: curTop, globalBottom: nextTop)
            }
            curTop = nextTop
            if curTop >= winBottom { break }
        }
        // 补齐固定侧边栏，避免局部预览里侧栏重复
        for side in [0..<fixedLeft, (width - fixedRight)..<width] where !side.isEmpty {
            let x = (side.lowerBound * w + width / 2) / width
            let end = (side.upperBound * w + width / 2) / width
            guard x < end, let panel = first.cropping(to: CGRect(x: side.lowerBound, y: 0, width: side.count, height: rows)),
                  let color = background(panel) else { continue }
            c.setFillColor(color)
            c.fill(CGRect(x: x, y: 0, width: end - x, height: h))
            let visTop = max(0, winTop)
            let visBottom = min(rows, winBottom)
            if visBottom > visTop,
               let part = panel.cropping(to: CGRect(x: 0, y: visTop, width: panel.width, height: visBottom - visTop)) {
                let dstTop = mapY(visTop)
                let dstBottom = mapY(visBottom)
                if dstTop > dstBottom {
                    c.draw(part, in: CGRect(x: x, y: dstBottom, width: end - x, height: dstTop - dstBottom))
                }
            }
        }
        guard let result = c.makeImage() else { return nil }
        let range = CGFloat(winTop) / CGFloat(height) ..< CGFloat(winBottom) / CGFloat(height)
        return (result, range)
    }
}
