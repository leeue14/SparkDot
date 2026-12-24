import Cocoa
import ScreenCaptureKit
import CoreMedia
import CoreVideo

// Snapshot only a bounded number of gesture boundaries. ScrollJoin shares its
// immutable strips. Each extra checkpoint holds one full viewport and samples.
struct ScrollHistory {
    private(set) var image: ScrollJoin
    private var previous: [ScrollJoin] = []
    private var lastChange = -Double.infinity
    private let capacity: Int
    private var lastDirection = 0
    var canUndo: Bool { !previous.isEmpty }
    init(_ first: CGImage) {
        image = ScrollJoin(first)
        capacity = min(12, max(1, 48_000_000 / (first.bytesPerRow * first.height + 128 * 30_000)))
    }

    mutating func append(_ frame: CGImage, at time: Double) -> ScrollJoin.Step {
        let before = image
        let step = image.add(frame)
        if step == .revisit { lastChange = -.infinity }
        if case .extra(let delta) = step {
            if previous.isEmpty || time - lastChange > 0.32 || lastDirection != delta.signum() {
                previous.append(before)
                if previous.count > capacity { previous.removeFirst() }
            }
            lastDirection = delta.signum()
            lastChange = time
        }
        return step
    }

    mutating func undo() {
        guard let last = previous.popLast() else { return }
        image = last
        lastChange = -.infinity
    }
}

@available(macOS 14.0, *)
final class ScrollFrames: NSObject, SCStreamOutput, SCStreamDelegate {
    struct Frame {
        let pixels: CGImage
        let time: Double
    }
    let frames: AsyncThrowingStream<Frame, Error>
    private let producer: AsyncThrowingStream<Frame, Error>.Continuation
    private var stream: SCStream?
    private let samples = DispatchQueue(label: "SparkDot.scroll.frames", qos: .userInitiated)
    private var watchdog: Task<Void,Never>?
    private let lock = NSLock()
    private var lastStreamFrame: Double?
    private var motionUntil = 0.0
    private let w: Int
    private let h: Int

    init(width: Int, height: Int) {
        w = width
        h = height
        // Do not pin ScreenCaptureKit surfaces while registration is busy.
        let depth = min(8, max(1, 48_000_000 / (width * height * 4)))
        (frames, producer) = AsyncThrowingStream.makeStream(bufferingPolicy: .bufferingNewest(depth))
        super.init()
    }

    func start(displayID: CGDirectDisplayID, rect: CGRect, overlays: Set<CGWindowID>) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else { throw ImageWorkError.unreadable }
        let filter: SCContentFilter
        if let own = content.applications.first(where: { $0.processID == getpid() }) {
            filter = SCContentFilter(display: display, excludingApplications: [own], exceptingWindows: [])
        } else {
            let windows = content.windows.filter { overlays.contains($0.windowID) }
            guard windows.count == overlays.count else { throw ImageWorkError.unreadable }
            filter = SCContentFilter(display: display, excludingWindows: windows)
        }
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = w
        config.height = h
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = false
        config.capturesAudio = false
        config.scalesToFit = true
        config.minimumFrameInterval = CMTime(value: 1, timescale: w*h > 6_000_000 ? 15 : 30)
        config.queueDepth = 4
        let source = SCStream(filter: filter, configuration: config, delegate: self)
        try source.addStreamOutput(self, type: .screen, sampleHandlerQueue: samples)
        try await source.startCapture()
        stream = source
        let still = SCStreamConfiguration()
        still.sourceRect = rect
        still.width = w
        still.height = h
        still.showsCursor = false
        still.scalesToFit = true
        still.colorSpaceName = CGColorSpace.sRGB
        watchdog = Task { [weak self] in
            // A stream can start successfully without any usable samples.
            // Reuse the same filter and selection. Never fall back to a full display.
            try? await Task.sleep(nanoseconds: 380_000_000)
            var failures = 0
            while !Task.isCancelled, let self {
                let time = ProcessInfo.processInfo.systemUptime
                let needed = self.lock.withLock {
                    Self.needsStill(last:self.lastStreamFrame, now:time, motionUntil:self.motionUntil)
                }
                if needed {
                    do {
                        let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:still)
                        guard !Task.isCancelled else { return }
                        guard image.width == self.w && image.height == self.h else { throw ImageWorkError.unreadable }
                        failures = 0
                        self.lock.withLock {
                            // Discard a late still if streaming already caught up.
                            if (self.lastStreamFrame ?? -.infinity) < time {
                                self.producer.yield(Frame(pixels:image,time:time))
                            }
                        }
                    } catch {
                        failures += 1
                        if failures >= 3 {
                            self.producer.finish(throwing:error)
                            return
                        }
                    }
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
        }
    }

    static func needsStill(last: Double?, now: Double, motionUntil: Double) -> Bool {
        guard let last else { return true }
        return now < motionUntil && now-last > 0.14
    }

    func hintMotion() {
        lock.withLock { motionUntil = ProcessInfo.processInfo.systemUptime + 0.55 }
    }

    func stop() {
        watchdog?.cancel()
        watchdog = nil
        producer.finish()
        stream?.stopCapture(completionHandler: { _ in })
        stream = nil
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        producer.finish(throwing: error)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid,
              let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],
              let status = info.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let pixel = buffer.imageBuffer else { return }
        publish(pixel)
    }

    func publish(_ pixel: CVPixelBuffer) {
        guard CVPixelBufferGetWidth(pixel) == w, CVPixelBufferGetHeight(pixel) == h,
              let image = Self.copyImage(pixel) else { return } // watchdog handles unsupported buffers
        lock.withLock {
            let time = ProcessInfo.processInfo.systemUptime
            lastStreamFrame = time
            producer.yield(Frame(pixels:image,time:time))
        }
    }

    static func copyImage(_ pixel: CVPixelBuffer) -> CGImage? {
        guard CVPixelBufferGetPixelFormatType(pixel) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixel, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixel, .readOnly) }
        let stride = CVPixelBufferGetBytesPerRow(pixel), height = CVPixelBufferGetHeight(pixel)
        guard let base = CVPixelBufferGetBaseAddress(pixel),
              let provider = CGDataProvider(data: Data(bytes: base,count: stride * height) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmap = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        return CGImage(width: CVPixelBufferGetWidth(pixel), height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: stride, space: space, bitmapInfo: bitmap, provider: provider, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)
    }
}
