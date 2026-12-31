import Cocoa
import CoreImage
import CoreText
import CryptoKit

@main
struct PreviewTests {

    static let w = 720, h = 600
    static func draw(_ kind:String,_ position:Int, _ top:Int=0, _ bottom:Int=0) -> CGImage {
        let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        func box(_ x:Int,_ y:Int,_ width:Int,_ height:Int,_ shade:CGFloat){
            ctx.setFillColor(gray:shade,alpha:1);ctx.fill(CGRect(x:x,y:h-y-height,width:width,height:height))
        }
        func label(_ value:String,_ x:Int,_ y:Int){
            ctx.textPosition=CGPoint(x:x,y:h-y)
            let a=NSAttributedString(string:value,attributes:[.font:NSFont.systemFont(ofSize:17),.foregroundColor:NSColor.black])
            CTLineDraw(CTLineCreateWithAttributedString(a),ctx)
        }
        box(0,0,w,h,1)
        for i in 0..<150 {
            if kind == "chat" {
                let y=i*90-position
                if y < -90 || y>h { continue }
                let x=i%2==0 ? 40:360
                box(x,y+10,290,48,0.91)
                label("测试对话 \(i)  " + String(repeating:"好",count:(i*17)%6),x+12,y+42)
            } else {
                let y=i*34-position
                if y < -32 || y>h { continue }
                if kind == "list" {label("第 \(i) 行     上海    记录待处理      点击查看详情",18,y+22)}
                else if kind == "same" { label("上海    记录待处理      点击查看详情",18,y+22)}
                else { label("第 \(i) 段  " + String("框选网页正文后慢慢向下滚动。测试长截图时，观察文字能不能连续对齐。".prefix(7+(i*19)%24)),18,y+22) }
            }
        }
        if top>0 {box(0,0,w,top,0.2);box(20,16,220,24,0.8)}
        if bottom>0 {box(0,h-bottom,w,bottom,0.8);box(15,h-bottom+8,540,bottom-16,1)}
        return ctx.makeImage()!
    }
    static var count = 0
    static func check(_ yes: Bool, _ label: String) {
        guard yes else { fputs("Failed: \(label)\n", stderr); exit(1) }
        count += 1
        print("OK",label)
    }
    @MainActor @available(macOS 14.0, *)
    static func previewFlow() async throws {
        let live = ScrollSession()
        let feed = ScrollFrames(width:w,height:h)
        defer { feed.stop() }
        let bounds = CGRect(x:0,y:0,width:w,height:h)
        live.prepare(draw("chat",600,82,108),rect:bounds)
        let initialHeight = live.preview!.height
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,nil,&buffer)
        let buf = buffer!
        var frames = feed.frames.makeAsyncIterator()
        func send(_ y: Int) async throws {
            CVPixelBufferLockBaseAddress(buf,[])
            let c = CGContext(data:CVPixelBufferGetBaseAddress(buf),width:w,height:h,bitsPerComponent:8,
                bytesPerRow:CVPixelBufferGetBytesPerRow(buf),space:CGColorSpace(name:CGColorSpace.sRGB)!,
                bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
            c.draw(draw("chat",y,82,108),in:bounds)
            CVPixelBufferUnlockBaseAddress(buf,[])
            feed.publish(buf)
            let frame = try await frames.next()!
            await live.receive(frame)
        }
        try await send(600)
        check(live.preview!.height == initialHeight && live.viewport == 0..<1,"unchanged screen")
        try await send(450)
        check(live.preview!.height > initialHeight && live.message.contains("750") && live.direction == .up,"no wheel notification required")
        try await send(300)
        check(live.message.contains("900") && live.viewport.lowerBound == 0,"live top growth")
        let grown = live.preview!.height
        try await send(450)
        check(live.preview!.height == grown && live.viewport.lowerBound > 0 && live.viewport.upperBound < 1,"review moves only the viewport")
        try await Task.sleep(nanoseconds:910_000_000)
        try await send(750)
        check(live.message.contains("1050") && live.preview!.height > grown && live.viewport.upperBound == 1,"refresh after idle and reversal")
        live.undo()
        try await send(750)
        check(live.preview!.height == grown,"late frame cannot reapply undo")
        // 问题 2 回归：撤回后不发任何滚轮事件，先来一帧原地静止帧仍不重拼；过防抖期后画面实质滚动（如拖滚条/按方向键）自动恢复接图
        try await send(750)
        check(live.preview!.height == grown,"stationary frame after undo stays undone")
        let viewportBeforeMotion = live.viewport
        try await Task.sleep(nanoseconds: 260_000_000)
        try await send(540)
        check(live.viewport != viewportBeforeMotion && live.viewport.lowerBound > 0 && live.viewport.upperBound < 1,"undo recovers automatically on scrollbar/keyboard motion without wheel event")
        try await send(750)
        check(live.capturedHeight == 1050 && live.preview!.height > grown,"continue extending after undo recovery")

        // 问题 5 回归：悬浮通知遮挡选区中心时暂停拼接但不杀会话，遮挡消失后自动继续；目标窗口真关闭才中止
        var mockPresence: ScrollTarget.Presence = .clear
        live.targetPresenceOverride = { mockPresence }
        mockPresence = .occluded
        try await send(900)
        check(live.occluded && live.capturedHeight == 1050, "occlusion pauses stitching without killing session")
        mockPresence = .clear
        try await send(900)
        check(!live.occluded && live.capturedHeight == 1200, "clearing occlusion resumes stitching seamlessly")
        live.targetPresenceOverride = nil

        check(ScrollFrames.needsStill(last:nil,now:2,motionUntil:0),"fallback when no valid frames")
        check(!ScrollFrames.needsStill(last:1.95,now:2,motionUntil:3),"healthy stream suppresses fallback")
        check(ScrollFrames.needsStill(last:1,now:2,motionUntil:3),"stalled stream during wheel input")
        check(!ScrollFrames.needsStill(last:1,now:2,motionUntil:1.5),"idle stream avoids polling")
    }

    @MainActor static func testRecordingPause(board: NSPasteboard, folder: URL) {
        let name = "RecordingTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let state = ClipboardRecording(defaults: defaults)
        let history = ClipboardHistory(board: board, defaults: defaults, recording: state)
        let shelf = ProShelf(board: board, defaults: defaults, folder: folder, recording: state)
        func copyAndPoll(_ text: String) {
            board.clearContents()
            board.setString(text, forType: .string)
            history.poll()
            shelf.poll()
        }
        history.enable(true)
        shelf.enable(true)
        copyAndPoll("before")
        check(history.items == ["before"] && shelf.entries.first?.text == "before", "both recording")
        shelf.favorite(shelf.entries[0].id)
        shelf.flush()
        var excerpts = [String]()
        history.collect { excerpts.append($0) }
        state.setPaused(true)
        check(history.enabled && shelf.enabled, "pause keeps independent choices")
        copyAndPoll("paused")
        check(history.items == ["before"] && shelf.entries.count == 1 && shelf.entries[0].favorite, "pause preserves records and favorites")
        check(history.copy("internal") && history.items == ["before"], "internal copy during pause is not recorded")
        check(excerpts.isEmpty, "pause stops collection callbacks")
        do {
            let restored = ClipboardRecording(defaults: defaults)
            let temporary = ClipboardHistory(board: board, defaults: defaults, recording: restored)
            let saved = ProShelf(board: board, defaults: defaults, folder: folder, recording: restored)
            copyAndPoll("still paused")
            saved.poll()
            temporary.poll()
            check(restored.paused && temporary.items.isEmpty && saved.entries.count == 1, "restart stays paused")
        }
        state.setPaused(false)
        history.poll()
        shelf.poll()
        check(history.items == ["before"] && shelf.entries.count == 1 && excerpts.isEmpty, "never backfill paused content")
        copyAndPoll("after")
        check(history.items == ["after", "before"] && shelf.entries.first?.text == "after" && excerpts == ["after"], "both resume with next copy")
        history.collect(nil)
        history.enable(false)
        check(history.items.isEmpty && shelf.entries.count == 2, "turning off text only clears temporary history")
        state.setPaused(true)
        copyAndPoll("blocked")
        state.setPaused(false)
        copyAndPoll("persistent")
        check(!history.enabled && history.items.isEmpty && shelf.entries.count == 3, "resume does not enable temporary text")
        shelf.enable(false)
        history.enable(true)
        state.setPaused(true)
        state.setPaused(false)
        copyAndPoll("temporary")
        check(!shelf.enabled && shelf.entries.count == 3 && history.items == ["temporary"], "resume preserves disabled persistent storage")
        shelf.clear()
        check(history.items == ["temporary"] && shelf.entries.isEmpty, "clearing saved history leaves temporary text intact")
        check(board.string(forType: .string) == "temporary", "clearing saved history does not replace clipboard")
    }

    @MainActor static func main() async throws {
        if #available(macOS 14.0, *) { try await previewFlow() }
        let fm = FileManager.default
        let name = "PreviewTests.\(UUID().uuidString)"
        let root = fm.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let prefs = UserDefaults(suiteName: name)!
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            prefs.removePersistentDomain(forName: name)
            try? fm.removeItem(at: root)
        }
        testRecordingPause(board: board, folder: root.appendingPathComponent("pause"))
        let dir = root.appendingPathComponent("history")
        let model = ProShelf(board: board, defaults: prefs, folder: dir)
        func record(_ text: String) {
            board.clearContents(); board.setString(text, forType: .string); model.poll()
        }
        record("before")
        check(model.entries.isEmpty, "default off")
        model.enable(true); model.poll()
        check(model.entries.isEmpty, "no clipboard backfill")
        record("青苹果"); record("青苹果")
        check(model.entries.count == 1 && model.entries[0].matches("苹果"), "dedup/search")
        board.clearContents()
        board.setString("secret", forType: .string)
        board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        model.poll()
        check(model.entries.count == 1, "concealed text skipped")
        model.favorite(model.entries[0].id)
        let c = CGContext(data: nil, width: 320, height: 760, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for y in 0..<760 {
            let value: Int = ((y * y) * 13 + (y * 137) + 31) % 1009
            c.setFillColor(gray: CGFloat(value) / 1008.0, alpha: 1)
            c.fill(CGRect(x: 0,y: y,width: 320,height: 1))
        }
        let image = c.makeImage()!
        func crop(_ y: Int) -> CGImage { image.cropping(to: CGRect(x: 0,y: y,width: 320,height: 400))! }
        var join = ScrollJoin(crop(0))
        check(join.add(crop(0)) == .same, "repeated frame")
        check(join.add(crop(140)) == .extra(140), "first join")
        check(join.add(crop(360)) == .extra(220), "second join")
        let complete = join.finish()!
        var tooFar = ScrollJoin(crop(0))
        check(tooFar.add(crop(360)) == .mismatch && tooFar.height == 400,"refuse too little overlap")
        check(tooFar.add(crop(110)) == .extra(110),"recover from overscroll")
        let repeated = CGContext(data:nil,width:320,height:760,bitsPerComponent:8,bytesPerRow:320,
            space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)!
        for y in stride(from:0,to:760,by:40) {
            repeated.setFillColor(gray:1,alpha:1)
            repeated.fill(CGRect(x:12,y:y,width:250,height:18))
        }
        let rows = repeated.makeImage()!
        var ambiguous = ScrollJoin(rows.cropping(to:CGRect(x:0,y:0,width:320,height:400))!)
        let step = ambiguous.add(rows.cropping(to:CGRect(x:0,y:103,width:320,height:400))!)
        check(step == .mismatch && ambiguous.height == 400,"reject ambiguous rows")
        check(complete.height == 760, "scroll height")
        func pixels(_ img: CGImage) -> [UInt8] {
            let ctx = CGContext(data:nil,width:img.width,height:img.height,bitsPerComponent:8,bytesPerRow:img.width,
                space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)!
            ctx.draw(img,in:CGRect(x:0,y:0,width:img.width,height:img.height))
            return Array(UnsafeBufferPointer(start:ctx.data!.assumingMemoryBound(to:UInt8.self),count:img.width*img.height))
        }
        check(pixels(complete) == pixels(image), "pixel perfect stitch")
        check(PrivateRegions.ranges("电话 +86 138-0013-8000 邮箱 demo@example.org").count == 2, "phone/mail")
        check(PrivateRegions.ranges("Mac 13.0").isEmpty, "ordinary text")
        let covered = try PrivateRegions.render(image, boxes: [CGRect(x:0,y:0,width:1,height:0.5)])
        check(pixels(covered).prefix(320*380).allSatisfy { $0 == 0 }, "opaque top mask")
        check(pixels(covered).suffix(320*380) == pixels(image).suffix(320*380), "rest unchanged")
        let data = try BatchRecipe.encode(image, jpeg: false)
        board.clearContents(); board.setData(data, forType: .png); model.poll()
        check(model.entries.first?.image == data, "image history")
        let file = root.appendingPathComponent("图片 样本.png")
        try data.write(to: file)
        board.clearContents(); board.writeObjects([file as NSURL]); model.poll()
        check(model.entries.first?.paths == [file.path], "file history")
        check(model.entries.first?.copy(to: board) == true, "copy file")
        model.enable(false); model.flush()
        record("not recorded")
        let read = ProShelf(board: board, defaults: prefs, folder: dir)
        check(read.entries.count == 3 && read.entries.last?.favorite == true, "restored favorites while paused")
        check(read.entries[1].copy(to: board), "copy image")
        check(read.entries[2].copy(to: board) && board.string(forType:.string) == "青苹果","copy text")
        read.remove(read.entries[1].id)
        check(read.entries.count == 2, "remove")
        read.clear()
        check(try fm.contentsOfDirectory(atPath: dir.path).isEmpty, "clear on disk")
        let recipe = BatchRecipe(jpeg:true, edge:380, quality:0.87, maxKB:25)
        let a = try recipe.convert(file, to:root)
        let b = try recipe.convert(file, to:root)
        check(a != b && (try? Data(contentsOf:file)) == data, "no overwrite")
        check(try Data(contentsOf:a).count <= 25 * 1024, "file budget")
        let resized = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(a as CFURL,nil)!,0,nil)!
        check(resized.width == 160 && resized.height == 380,"scale")
        let png = try BatchRecipe(jpeg:false).convert(file,to:root)
        check(png.pathExtension == "png", "PNG export")
        try data.write(to: root.appendingPathComponent("test.part"))
        check(Set(RecentFiles.list([root,root]).files.map { $0.resolvingSymlinksInPath().path }) == Set([a,b,png,file].map { $0.resolvingSymlinksInPath().path }), "recent files exclude directories/incomplete")
        try fm.removeItem(at:file)
        check(!ShelfItem(paths:[file.path]).copy(to: board) && board.string(forType:.string) == "青苹果", "missing file preserves board")
        let qr = CIFilter(name:"CIQRCodeGenerator",parameters:["inputMessage":Data("test".utf8)])!.outputImage!.transformed(by:.init(scaleX:12,y:12))
        let qrCG = CIContext().createCGImage(qr, from:qr.extent)!
        check(try !PrivateRegions.scan(qrCG).isEmpty, "Vision QR")
        let page = CGContext(data:nil,width:900,height:340,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        page.setFillColor(gray:1,alpha:1)
        page.fill(CGRect(x:0,y:0,width:900,height:340))
        for (i,text) in ["13800138000","demo@example.org"].enumerated() {
            let line = NSAttributedString(string:text, attributes:[.font:NSFont.systemFont(ofSize:44), .foregroundColor:NSColor.black])
            page.textPosition = CGPoint(x:42,y:240-130*i)
            CTLineDraw(CTLineCreateWithAttributedString(line),page)
        }
        let detected = try PrivateRegions.scan(page.makeImage()!)
        check(detected.count >= 2,"Vision phone and e-mail")
        let gps = root.appendingPathComponent("gps.jpg")
        let destination = CGImageDestinationCreateWithURL(gps as CFURL, "public.jpeg" as CFString,1,nil)!
        CGImageDestinationAddImage(destination,image,[kCGImagePropertyGPSDictionary:[kCGImagePropertyGPSLatitude:12.0,kCGImagePropertyGPSLatitudeRef:"N"]] as CFDictionary)
        check(CGImageDestinationFinalize(destination),"GPS fixture")
        func hasGPS(_ location:URL) -> Bool {
            let src = CGImageSourceCreateWithURL(location as CFURL,nil)!
            let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil)! as NSDictionary
            return props[kCGImagePropertyGPSDictionary] != nil
        }
        let stripped = try recipe.convert(gps,to:root)
        check(hasGPS(gps) && !hasGPS(stripped),"strip GPS")

        func withSidebar(_ y:Int, right:Bool) -> CGImage {
            let c = CGContext(data:nil,width:w+200,height:h,bitsPerComponent:8,bytesPerRow:0,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(draw("list",0),in:CGRect(x:right ? w : 0,y:0,width:200,height:h))
            c.draw(draw("page",y,62,56),in:CGRect(x:right ? 0 : 200,y:0,width:w,height:h))
            return c.makeImage()!
        }
        for right in [true,false] {
            var mixed = ScrollJoin(withSidebar(600,right:right))
            check(mixed.add(withSidebar(660,right:right)) == .extra(60),"fixed side + header + footer")
            check(mixed.add(withSidebar(620,right:right)) == .revisit,"fixed side reverse scroll")
            check(mixed.add(withSidebar(510,right:right)) == .extra(-90),"fixed side extend above")
            check(mixed.add(withSidebar(1500,right:right)) == .mismatch,"sidebar alone cannot bridge a gap")
            let output = mixed.finish()!
            let sidebar = CGRect(x:right ? w : 0,y:0,width:200,height:h)
            check(output.width == w+200 && output.height == h+150, "keep original width and both scroll directions")
            check(pixels(output.cropping(to:sidebar)!) == pixels(withSidebar(510,right:right).cropping(to:sidebar)!), "fixed panel appears intact at top")
            let tail = output.cropping(to:CGRect(x:sidebar.minX,y:CGFloat(h),width:200,height:150))!
            check(pixels(tail).allSatisfy { $0 > 245 }, "no duplicated side labels under viewport")
            var plain = ScrollJoin(draw("page",600,62,56))
            for pos in [660,620,510] { _ = plain.add(draw("page",pos,62,56)) }
            let main = output.cropping(to:CGRect(x:right ? 0 : 200,y:0,width:w,height:h+150))!
            check(pixels(main) == pixels(plain.finish()!), "retained scrolling columns are pixel exact")
            let mini = mixed.finish(maxWidth:328)!
            let smallTail = mini.cropping(to:CGRect(x:right ? 268 : 2,y:mini.height-40,width:58,height:38))!
            check(pixels(smallTail).allSatisfy { $0 > 245 }, "sidebar fixes also reach live preview")
        }
        var pageJoin = ScrollJoin(draw("page",0,88))
        for y in [120,240,360,480] {
            check(pageJoin.add(draw("page",y,88)) == .extra(120),"sticky header \(y)")
        }
        var chat = ScrollJoin(draw("chat",0,82,108))
        for y in [150,300,450,600] {
            check(chat.add(draw("chat",y,82,108)) == .extra(150),"chat input bar \(y)")
        }
        check(chat.finish(maxWidth:114)?.width == 114,"scaled progress preview")
        var footer = ScrollJoin(draw("page",0,0,46))
        for y in [180,360,540,720] { check(footer.add(draw("page",y,0,46)) == .extra(180),"footer \(y)") }
        let f = footer.finish()!
        let foot = pixels(f)
        let grayRows = (0..<f.height).filter { y in
            (0..<w).filter { abs(Int(foot[y*w+$0])-204)<5 }.count > 600
        }
        check(grayRows.count == 16 && grayRows.first == 1274, "only one fixed footer")
        var fast = ScrollJoin(draw("page",0))
        check(fast.add(draw("page",160)) == .extra(160),"normal movement")
        check(fast.add(draw("page",660)) == .mismatch && fast.height == 760,"500px overshoot never counted as 330")
        check(fast.add(draw("page",160)) == .same && fast.add(draw("page",320)) == .extra(160),"scroll back and resume")
        // Similar-looking chat bubbles and table rows used to cause false joins.
        for (kind,top,bottom) in [("page",0,0),("chat",50,52),("list",0,0),("page",88,0),("chat",82,108)] {
            let initial = draw(kind,0,top,bottom)
            var correct = 0
            for distance in [12,24,30,60,90,120,144,150,180,210,240,270,300,330,360,380,400,420,450,480,500,540,600,740,900] {
                var trial = ScrollJoin(initial)
                let step = trial.add(draw(kind,distance,top,bottom))
                if case .extra(let dy) = step {
                    if dy != distance { fatalError("Incorrect join at \(distance) for \(kind)") }
                    correct += 1
                }
            }
            check(correct >= 12,"safe offsets \(kind), insets \(top)/\(bottom)")
        }
        // The driver is ticked with synthetic observations. No OS input.
        var drive = ScrollDriver(height:600)
        check(!drive.automatic && drive.observe(.same) == .wait && drive.observe(.mismatch) == .wait,"manual by default")
        check(drive.start(repair:false) == .wheel(108),"explicit auto only")
        check(drive.observe(.mismatch) == .manual && !drive.automatic,"auto never reverses on its own")
        _ = drive.start(repair:false)
        check(drive.observe(.extra(108)) == .wheel(108),"auto advances on verified movement")
        check(drive.observe(.same) == .wait && drive.observe(.same) == .wait && drive.observe(.same) == .finish,"stop at bottom")
        _ = drive.start(repair:true)
        for _ in 0..<10 { _ = drive.observe(.mismatch) }
        check(!drive.automatic,"bound recovery attempts")
        var repair = ScrollJoin(draw("page",0))
        var position = 660
        var command = drive.start(repair:true)
        for _ in 0..<22 {
            guard case .wheel(let delta) = command else { break }
            position += delta
            command = drive.observe(repair.add(draw("page",position)))
        }
        check(position == 660 && repair.height == 1260 && command == .finish, "repair missing frames then return to original position")
        _ = drive.start(repair:true)
        drive.stop()
        check(drive.observe(.mismatch) == .wait, "user interrupts repair")
        var chatRepair = ScrollJoin(draw("chat",0,82,108))
        var chatY = 420
        check(chatRepair.add(draw("chat",chatY,82,108)) == .mismatch,"reject jump past sticky chat footer")
        var chatCommand = drive.start(repair:true)
        for _ in 0..<22 {
            guard case .wheel(let delta) = chatCommand else { break }
            chatY += delta
            chatCommand = drive.observe(chatRepair.add(draw("chat",chatY,82,108)))
        }
        check(chatCommand == .finish && chatY == 420 && chatRepair.height == 1020,"explicit recovery on sticky chat footer")
        var fastChat = ScrollJoin(draw("chat",1500,82,108))
        for jump in 1...5 {
            check(fastChat.add(draw("chat",1500-jump*300,82,108)) == .extra(-300),"fast upward chat \(jump)")
        }
        for jump in 1...10 {
            let step = fastChat.add(draw("chat",jump*300,82,108))
            check(step == (jump <= 5 ? .revisit : .extra(300)), "cross fixed chat bars \(jump)")
        }
        check(fastChat.height == 3600,"no duplicates in fast chat")
        var repeatedRepair = ScrollJoin(draw("chat",0,82,108))
        for jump in 1...10 {
            let goal = jump * 420
            var y = goal
            if repeatedRepair.add(draw("chat",y,82,108)) == .mismatch {
                var command = drive.start(repair:true)
                for _ in 0..<22 {
                    guard case .wheel(let delta) = command else { break }
                    y += delta
                    command = drive.observe(repeatedRepair.add(draw("chat",y,82,108)))
                }
            }
            check(y == goal && repeatedRepair.height == 600+goal, "sticky chat recovery \(jump)")
        }
        var burst = ScrollHistory(crop(0))
        for i in 1...6 { _ = burst.append(crop(i*60),at:Double(i)/30) }
        check(pixels(burst.image.finish()!) == pixels(image), "fast flick assembled from intermediate frames")
        burst.undo()
        check(!burst.canUndo && pixels(burst.image.finish()!) == pixels(crop(0)), "one undo removes a whole gesture")
        _ = burst.append(crop(120),at:1)
        _ = burst.append(crop(300),at:2)
        burst.undo()
        check(burst.image.height == 520 && burst.canUndo, "pause splits undo groups")
        check(burst.append(crop(360),at:3) == .extra(240), "continue after undo")
        func slice(_ y: Int) -> CGImage {
            image.cropping(to:CGRect(x:0,y:y,width:96,height:104))!
        }
        var slow = ScrollJoin(slice(0))
        for step in 1...218 {
            guard slow.add(slice(step*3)) == .extra(3) else { fatalError("Short movement lost at step \(step)") }
        }
        check(pixels(slow.finish()!) == pixels(image.cropping(to:CGRect(x:0,y:0,width:96,height:758))!),
              "218 tiny movements retain every pixel")
        // Start halfway down. Alternate edges and cross both old boundaries
        // without copying a previously seen pixel twice.
        var both = ScrollJoin(crop(180))
        check(both.add(crop(60)) == .extra(-120) && both.offset == 0,"first move grows the top")
        check(both.add(crop(110)) == .revisit && both.offset == 50 && both.height == 520,"reverse within capture")
        check(both.add(crop(240)) == .extra(60) && both.offset == 180,"only new bottom rows")
        check(both.add(crop(0)) == .extra(-60),"only new top rows")
        check(both.add(crop(360)) == .extra(120),"cross to opposite edge")
        check(both.add(crop(0)) == .revisit && both.viewport.lowerBound == 0,"return to top across cached rows")
        check(both.add(crop(360)) == .revisit && both.viewport.upperBound == 1,"return to bottom across cached rows")
        check(both.height == image.height && pixels(both.finish()!) == pixels(image),"two-ended stitching is pixel exact")
        var backwards = ScrollJoin(slice(654))
        for i in (0..<218).reversed() {
            guard backwards.add(slice(i*3)) == .extra(-3) else { fatalError("Upward step \(i)") }
        }
        check(pixels(backwards.finish()!) == pixels(image.cropping(to:CGRect(x:0,y:0,width:96,height:758))!),
              "upward short strips retain vertical order")
        var flip = ScrollHistory(crop(180))
        _ = flip.append(crop(90),at:0)
        _ = flip.append(crop(270),at:0.1)
        flip.undo()
        check(flip.image.height == 490 && flip.image.offset == 0 && flip.canUndo,"reverse flick has separate undo")
        check(flip.append(crop(180),at:0.2) == .revisit,"return after undo doesn't duplicate")
        flip.undo()
        check(!flip.canUndo && pixels(flip.image.finish()!) == pixels(crop(180)),"undo top restores first screen")
        var stationary = ScrollJoin(draw("chat",900,82,108))
        for y in [750,600,450,300,150,0,900,1050,1200,450,0,1200] {
            let step = stationary.add(draw("chat",y,82,108))
            check(step != .mismatch && step != .limit,"chat bidirectional position \(y)")
        }
        var fromTop = ScrollJoin(draw("chat",0,82,108))
        for y in stride(from:150,through:1200,by:150) { _ = fromTop.add(draw("chat",y,82,108)) }
        check(stationary.height == 1800 && pixels(stationary.finish()!) == pixels(fromTop.finish()!),"fixed chat bars occur once")
        check(drive.start(repair:false,direction:.up) == .wheel(-108),"auto goes up after upward gesture")
        check(drive.observe(.revisit) == .wheel(-108),"auto can cross known content")
        check(drive.observe(.mismatch) == .manual && !drive.automatic, "upward gap does not force reverse")
        var upwardRepair = ScrollJoin(draw("page",960))
        var upY = 300
        check(upwardRepair.add(draw("page",upY)) == .mismatch && upwardRepair.height == h,"upward gap keeps first viewport")
        var upCommand = drive.start(repair:true,direction:.up)
        check(upCommand == .wheel(108),"explicit upward recovery first returns downward")
        for _ in 0..<22 {
            guard case .wheel(let delta) = upCommand else { break }
            upY += delta
            upCommand = drive.observe(upwardRepair.add(draw("page",upY)))
        }
        check(upY == 300 && upwardRepair.height == 1260 && upCommand == .finish,"recover upward gap then refill toward the top")
        let upper = ScrollCrop.apply(CGRect(x:0,y:0,width:1,height:0.5),to:image)!
        check(upper.height == 380 && pixels(upper) == Array(pixels(image).prefix(320*380)), "crop from the top without inversion")
        check(ScrollCrop.apply(CGRect(x:1.1,y:0,width:1,height:1),to:image) == nil, "invalid crop not exported")
        check(ScrollSession.copy(NSImage(cgImage:image,size:.zero),to:board) && NSImage(pasteboard:board) != nil,"copy image to isolated clipboard")
        let screen = CGRect(x:-1440,y:-200,width:1440,height:900)
        let area = CGRect(x:-900,y:20,width:860,height:620)
        let left = ScrollLayout.panel(for:area,in:screen)
        check(left.maxX < area.minX && screen.contains(left),"preview flips left on second screen")
        let smaller = ScrollLayout.resize(area,edge:.maxXEdge,delta:CGPoint(x:-410,y:0),screen:screen,scale:2)
        check(ScrollLayout.panel(for:smaller,in:screen).minX > smaller.maxX,"preview returns right after resizing")
        check(ScrollLayout.source(smaller,screen:screen) == CGRect(x:540,y:60,width:450,height:620),"screen-local capture coordinates")
        let short = ScrollLayout.resize(area,edge:.minYEdge,delta:CGPoint(x:0,y:900),screen:screen,scale:2)
        check(short.height == 80 && short.maxY == area.maxY,"minimum height for retina resizing")
        if #available(macOS 14.0, *) {
            var pixel: CVPixelBuffer?
            CVPixelBufferCreate(nil,320,400,kCVPixelFormatType_32BGRA,nil,&pixel)
            let buf = pixel!
            CVPixelBufferLockBaseAddress(buf,[])
            let ctx = CGContext(data:CVPixelBufferGetBaseAddress(buf),width:320,height:400,bitsPerComponent:8,
                bytesPerRow:CVPixelBufferGetBytesPerRow(buf),space:CGColorSpace(name:CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
            ctx.draw(crop(0),in:CGRect(x:0,y:0,width:320,height:400))
            CVPixelBufferUnlockBaseAddress(buf,[])
            let frozen = ScrollFrames.copyImage(buf)!
            CVPixelBufferLockBaseAddress(buf,[])
            ctx.clear(CGRect(x:0,y:0,width:320,height:400))
            CVPixelBufferUnlockBaseAddress(buf,[])
            check(pixels(frozen) == pixels(crop(0)),"capture frame survives reuse of stream buffer")
        }
        var focus = QuickSelection()
        focus.move(1,count:3)
        check(focus.selected(["one","two","three"]) == "two", "keyboard selection")
        focus.move(100,count:3); check(focus.index == 2,"bottom boundary")
        focus.move(-1,count:0); check(focus.selected([String]()) == nil,"empty query")
        check(PasteDestination.mayPaste(pid:1,currentPID:1,sameField:true,change:5,now:5),"same target")
        check(!PasteDestination.mayPaste(pid:1,currentPID:2,sameField:true,change:5,now:5),"changed app")
        check(!PasteDestination.mayPaste(pid:1,currentPID:1,sameField:false,change:5,now:5),"changed field")
        check(!PasteDestination.mayPaste(pid:1,currentPID:1,sameField:true,change:5,now:6),"changed clipboard")
        check(PrivateRegions.ranges("13800138000@foo.cn").count == 1,"one mask for phone email")
        check(PrivateRegions.ranges("62313800138000").isEmpty,"long number not substring")
        check(PrivateRegions.ranges("return @State.value").isEmpty,"Swift property wrapper not email")
        check(PrivateRegions.ranges("hi @alice.bob").isEmpty,"chat mention not email")
        let nestedBox = CGRect(x:0.1,y:0.1,width:0.15,height:0.15)
        check(PrivateRegions.merged([nestedBox,PrivateRegions.unit]).count == 1,"merge nested detections")
        // 验证超级剪贴板图片复用（PNG 直写 + ignoreCurrentChange）不再产生重复条目
        let dedupDir = root.appendingPathComponent("dedup_shelf")
        let dedupPrefs = UserDefaults(suiteName: name + ".dedup")!
        let dedupShelf = ProShelf(board: board, defaults: dedupPrefs, folder: dedupDir)
        dedupShelf.enable(true)
        board.clearContents(); board.setData(data, forType: .png); dedupShelf.poll()
        check(dedupShelf.entries.count == 1, "shelf records initial png")
        check(dedupShelf.entries[0].copy(to: board), "shelf copies png back")
        check(board.data(forType: .png) == data, "shelf writes original png without tiff inflation")
        dedupShelf.ignoreCurrentChange()
        dedupShelf.poll()
        check(dedupShelf.entries.count == 1, "shelf click-reuse does not duplicate image")
        // 验证临时文字复制后同步 ignoreCurrentChange 不会被超级剪贴板扫走落盘
        board.clearContents(); board.setString("temp_only_secret", forType: .string)
        dedupShelf.ignoreCurrentChange()
        dedupShelf.poll()
        check(!dedupShelf.entries.contains(where: { $0.text == "temp_only_secret" }), "temporary text not persisted to shelf")
        dedupPrefs.removePersistentDomain(forName: name + ".dedup")
        // 验证长截图复制优先写入 PNG 而非未压缩 TIFF
        let scrollImg = NSImage(cgImage: crop(0), size: NSSize(width: 320, height: 400))
        check(ScrollSession.copy(scrollImg, to: board) && board.data(forType: .png) != nil, "scroll copy writes compressed png")
        let folder = root.appendingPathComponent("成片/导出")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        try Data().write(to:folder.appendingPathComponent("旧成片.mov"))
        for n in 1...105 {
            let file = root.appendingPathComponent("素材\(n).txt")
            try Data().write(to:file)
            try fm.setAttributes([.modificationDate:Date().addingTimeInterval(Double(n))],ofItemAtPath:file.path)
        }
        check(RecentFiles.list([root]).files.count == 100,"bounded result")
        check(RecentFiles.list([root],query:"旧成片").files.count == 1,"search before limiting in nested directory")
        try Data().write(to:folder.appendingPathComponent("截图-123.png"))
        check(RecentFiles.list([root],kind:.screenshots).files.count == 1,"screenshot filter")
        let source = root.appendingPathComponent("long.png")
        try BatchRecipe.encode(draw("page",0),jpeg:false).write(to:source)
        for kb in [200,50,20] {
            let plan = BatchRecipe(maxKB:kb)
            let preview = try plan.prepare(source)
            let copy = try plan.convert(source,to:root)
            let saved = try Data(contentsOf:copy)
            check(saved.count == preview.data.count && saved.count <= kb*1024, "preview and export \(kb) KB")
        }

        // 第一波回归：高吸顶导航栏（24% 视口）、右侧悬浮工具条、64% 视口快滑拼接
        do {
            let sw = 800, sViewH = 500, sTotalH = 2200
            let sctx = CGContext(data: nil, width: sw, height: sTotalH, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            sctx.setFillColor(gray: 1, alpha: 1)
            sctx.fill(CGRect(x: 0, y: 0, width: sw, height: sTotalH))
            for row in 0..<(sTotalH / 34) {
                sctx.textPosition = CGPoint(x: 36, y: sTotalH - 30 - row * 34)
                let attr = NSAttributedString(string: "第一波回归测试正文第 \(row) 行 编号 #\(row * 73)",
                                              attributes: [.font: NSFont.systemFont(ofSize: 19), .foregroundColor: NSColor.black])
                CTLineDraw(CTLineCreateWithAttributedString(attr), sctx)
            }
            let longPage = sctx.makeImage()!
            func makeFrame(_ y: Int, floating: Bool, stickyH: Int) -> CGImage {
                let cropped = longPage.cropping(to: CGRect(x: 0, y: y, width: sw, height: sViewH))!
                let fc = CGContext(data: nil, width: sw, height: sViewH, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                fc.draw(cropped, in: CGRect(x: 0, y: 0, width: sw, height: sViewH))
                if stickyH > 0 {
                    fc.setFillColor(red: 0.94, green: 0.95, blue: 0.97, alpha: 1)
                    fc.fill(CGRect(x: 0, y: sViewH - stickyH, width: sw, height: stickyH))
                    fc.setFillColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1)
                    fc.fill(CGRect(x: 20, y: sViewH - stickyH + 18, width: 220, height: 18))
                }
                if floating {
                    fc.setFillColor(red: 0.15, green: 0.5, blue: 0.95, alpha: 1)
                    fc.fill(CGRect(x: sw - 80, y: 120, width: 52, height: 160))
                }
                return fc.makeImage()!
            }
            var tallHeader = ScrollJoin(makeFrame(0, floating: false, stickyH: 120))
            for stepIdx in 1...4 {
                check(tallHeader.add(makeFrame(stepIdx * 150, floating: false, stickyH: 120)) == .extra(150),
                      "tall sticky header 120px step \(stepIdx)")
            }
            check(tallHeader.height == sViewH + 600, "tall sticky header final height")

            var floatBar = ScrollJoin(makeFrame(0, floating: true, stickyH: 0))
            for stepIdx in 1...4 {
                check(floatBar.add(makeFrame(stepIdx * 150, floating: true, stickyH: 0)) == .extra(150),
                      "floating right toolbar step \(stepIdx)")
            }
            check(floatBar.height == sViewH + 600, "floating toolbar final height")

            var fastFlick = ScrollJoin(makeFrame(0, floating: false, stickyH: 0))
            for stepIdx in 1...4 {
                check(fastFlick.add(makeFrame(stepIdx * 320, floating: false, stickyH: 0)) == .extra(320),
                      "fast flick 64% viewport step \(stepIdx)")
            }
            check(fastFlick.height == sViewH + 1280, "fast flick final height")
        }

        // 第一波回归：超级剪贴板图片分文件落盘、分类筛选、色值识别与部分有效文件复制
        do {
            let splitDir = root.appendingPathComponent("split_shelf")
            let splitPrefs = UserDefaults(suiteName: name + ".split")!
            defer { splitPrefs.removePersistentDomain(forName: name + ".split") }
            let splitShelf = ProShelf(board: board, defaults: splitPrefs, folder: splitDir)
            splitShelf.enable(true)
            board.clearContents(); board.setString("#FF6B00", forType: .string); splitShelf.poll()
            board.clearContents(); board.setData(data, forType: .png); splitShelf.poll()
            splitShelf.flush()

            let idxData = try Data(contentsOf: splitDir.appendingPathComponent("history.bin"))
            let imgFiles = try fm.contentsOfDirectory(atPath: splitDir.appendingPathComponent("images").path)
            check(imgFiles.count == 1 && idxData.count < data.count, "image split storage keeps index tiny")
            check(splitShelf.entries.first?.imageWidth == 320 && splitShelf.entries.first?.imageHeight == 760, "image dimensions recorded")
            check(splitShelf.entries.last?.hexColor != nil, "hex color swatch parsed")
            check(splitShelf.entries.filter { $0.matches(category: .image) }.count == 1, "category image filter")
            check(splitShelf.entries.filter { $0.matches(category: .text) }.count == 1, "category text filter")

            let reloaded = ProShelf(board: board, defaults: splitPrefs, folder: splitDir)
            check(reloaded.entries.count == 2 && reloaded.entries.first?.image == data, "reloaded split image intact")
            reloaded.clear()
            check(try fm.contentsOfDirectory(atPath: splitDir.path).isEmpty, "clear removes split images and index")

            let keepFile = root.appendingPathComponent("still_here.txt")
            try Data("ok".utf8).write(to: keepFile)
            let ghostFile = root.appendingPathComponent("gone.txt")
            check(ShelfItem(paths: [ghostFile.path, keepFile.path]).copy(to: board), "partial valid files still copy")
        }

        // 第二波回归：双向长截图 6 项核心短板全覆盖验证
        do {
            // 1. 广色域 Display P3 首帧 + sRGB 后续流帧（带彩色高饱和度元素）
            let pw = 720, ph = 520, pTotal = 1800
            let p3Space = CGColorSpace(name: CGColorSpace.displayP3)!
            let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!
            func renderColorfulPage(space: CGColorSpace, brightnessShift: CGFloat = 0) -> CGImage {
                let ctx = CGContext(data: nil, width: pw, height: pTotal, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.setFillColor(red: max(0, min(1, 0.98 + brightnessShift)),
                                 green: max(0, min(1, 0.98 + brightnessShift)),
                                 blue: max(0, min(1, 0.99 + brightnessShift)), alpha: 1)
                ctx.fill(CGRect(x: 0, y: 0, width: pw, height: pTotal))
                for i in 0..<(pTotal / 44) {
                    let y = pTotal - 38 - i * 44
                    // 高饱和度 P3 彩色标签（红/绿/蓝交替，最易暴露 P3 与 sRGB 灰度差）
                    let r: CGFloat = (i % 3 == 0) ? 0.95 : 0.12
                    let g: CGFloat = (i % 3 == 1) ? 0.78 : 0.22
                    let b: CGFloat = (i % 3 == 2) ? 0.96 : 0.18
                    ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
                    ctx.fill(CGRect(x: 24, y: y - 4, width: 64, height: 24))
                    ctx.textPosition = CGPoint(x: 104, y: y)
                    let attr = NSAttributedString(string: "广色域长截图测试条目 #\(i * 37 + 11) 色彩一致验证",
                                                  attributes: [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black])
                    CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
                }
                return ctx.makeImage()!
            }
            let p3Page = renderColorfulPage(space: p3Space)
            let srgbPage = renderColorfulPage(space: srgbSpace, brightnessShift: -0.008) // 模拟 ~2 级原彩微偏
            var p3Join = ScrollJoin(p3Page.cropping(to: CGRect(x: 0, y: 0, width: pw, height: ph))!)
            for stepY in [160, 320, 480, 640] {
                let srgbFrame = srgbPage.cropping(to: CGRect(x: 0, y: stepY, width: pw, height: ph))!
                check(p3Join.add(srgbFrame) == .extra(160), "Display P3 first frame matches sRGB stream at \(stepY)")
            }
            check(p3Join.height == ph + 640, "Display P3 + sRGB final height exact")

            // 2. 半透明毛玻璃吸顶栏（底层滚过文字透出 2-12 级低频亮度波动，顶栏标题/按钮静止）
            let gw = 760, gh = 540, gTotal = 2000, glassH = 92
            let gBaseCtx = CGContext(data: nil, width: gw, height: gTotal, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            gBaseCtx.setFillColor(gray: 1, alpha: 1)
            gBaseCtx.fill(CGRect(x: 0, y: 0, width: gw, height: gTotal))
            for i in 0..<(gTotal / 38) {
                let y = gTotal - 30 - i * 38
                if i % 4 == 0 {
                    gBaseCtx.setFillColor(red: 0.25, green: 0.35, blue: 0.55, alpha: 1)
                    gBaseCtx.fill(CGRect(x: 32, y: y - 4, width: 680, height: 26))
                }
                gBaseCtx.textPosition = CGPoint(x: 40, y: y)
                let attr = NSAttributedString(string: "毛玻璃穿透正文行 \(i) 编号 #\(i * 97 + 5) 测试半透明顶栏",
                                              attributes: [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black])
                CTLineDraw(CTLineCreateWithAttributedString(attr), gBaseCtx)
            }
            let gBase = gBaseCtx.makeImage()!
            func makeGlassFrame(_ y: Int) -> CGImage {
                let cropped = gBase.cropping(to: CGRect(x: 0, y: y, width: gw, height: gh))!
                let fc = CGContext(data: nil, width: gw, height: gh, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                fc.draw(cropped, in: CGRect(x: 0, y: 0, width: gw, height: gh))
                // 半透明毛玻璃蒙层（alpha = 0.86，底层深色色块透出造成顶栏每帧 4-14 级亮度变化）
                let tintShift = CGFloat((y / 30) % 5) * 0.008
                fc.setFillColor(red: 0.96 - tintShift, green: 0.97 - tintShift, blue: 0.98 - tintShift, alpha: 0.86)
                fc.fill(CGRect(x: 0, y: gh - glassH, width: gw, height: glassH))
                // 静止顶栏标题文字与按钮边框
                fc.setFillColor(red: 0.12, green: 0.14, blue: 0.18, alpha: 1)
                fc.fill(CGRect(x: 28, y: gh - glassH + 34, width: 140, height: 20))
                fc.fill(CGRect(x: gw - 140, y: gh - glassH + 30, width: 96, height: 28))
                fc.setFillColor(gray: 0.82, alpha: 1)
                fc.fill(CGRect(x: 0, y: gh - glassH, width: gw, height: 1))
                return fc.makeImage()!
            }
            var glassJoin = ScrollJoin(makeGlassFrame(0))
            for stepY in [160, 320, 480, 640] {
                check(glassJoin.add(makeGlassFrame(stepY)) == .extra(160), "translucent glass sticky header at \(stepY)")
            }
            check(glassJoin.height == gh + 640, "translucent glass sticky header final height")

            // 3. 窄聊天窗（420px）+ 14px 动态滚动条滑块上下移动
            let nw = 420, nh = 540, nTotal = 1600
            let nCtx = CGContext(data: nil, width: nw, height: nTotal, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            nCtx.setFillColor(gray: 0.96, alpha: 1)
            nCtx.fill(CGRect(x: 0, y: 0, width: nw, height: nTotal))
            for i in 0..<(nTotal / 64) {
                let y = nTotal - 54 - i * 64
                nCtx.setFillColor(gray: 1, alpha: 1)
                nCtx.fill(CGRect(x: 20, y: y, width: 320, height: 42))
                nCtx.textPosition = CGPoint(x: 32, y: y + 14)
                let attr = NSAttributedString(string: "窄窗消息 \(i) · 内容编号 \(i * 41)",
                                              attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.black])
                CTLineDraw(CTLineCreateWithAttributedString(attr), nCtx)
            }
            let nBase = nCtx.makeImage()!
            func makeNarrowScrollbarFrame(_ y: Int) -> CGImage {
                let cropped = nBase.cropping(to: CGRect(x: 0, y: y, width: nw, height: nh))!
                let fc = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                fc.draw(cropped, in: CGRect(x: 0, y: 0, width: nw, height: nh))
                // 右侧 14px 宽动态滚动条槽 + 随滚动位置移动的深灰滑块
                fc.setFillColor(gray: 0.92, alpha: 1)
                fc.fill(CGRect(x: nw - 16, y: 0, width: 16, height: nh))
                let thumbY = max(20, nh - 120 - (y * (nh - 160)) / max(1, nTotal - nh))
                fc.setFillColor(gray: 0.45, alpha: 1)
                fc.fill(CGRect(x: nw - 14, y: thumbY, width: 10, height: 110))
                return fc.makeImage()!
            }
            var narrowJoin = ScrollJoin(makeNarrowScrollbarFrame(0))
            for stepY in [140, 280, 420, 560] {
                check(narrowJoin.add(makeNarrowScrollbarFrame(stepY)) == .extra(140), "narrow window moving scrollbar at \(stepY)")
            }
            check(narrowJoin.height == nh + 560, "narrow scrollbar final height")

            // 4. 深色代码编辑器（闪烁光标 + 局部 hover 高亮按钮）
            let cw = 820, ch = 560, cTotal = 1800
            let cCtx = CGContext(data: nil, width: cw, height: cTotal, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            cCtx.setFillColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1)
            cCtx.fill(CGRect(x: 0, y: 0, width: cw, height: cTotal))
            for i in 0..<(cTotal / 28) {
                let y = cTotal - 22 - i * 28
                cCtx.textPosition = CGPoint(x: 24, y: y)
                let code = String(format: "%3d  func computeScrollStep_%02d(delta: Int) -> Int { return delta * %d }", i + 1, i, (i * 7 + 3) % 97)
                let attr = NSAttributedString(string: code,
                                              attributes: [.font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular),
                                                           .foregroundColor: NSColor(white: 0.88, alpha: 1)])
                CTLineDraw(CTLineCreateWithAttributedString(attr), cCtx)
            }
            let cBase = cCtx.makeImage()!
            func makeDarkCodeFrame(_ y: Int, caretOn: Bool, hoverBtn: Bool) -> CGImage {
                let cropped = cBase.cropping(to: CGRect(x: 0, y: y, width: cw, height: ch))!
                let fc = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                fc.draw(cropped, in: CGRect(x: 0, y: 0, width: cw, height: ch))
                if caretOn {
                    fc.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
                    fc.fill(CGRect(x: 210, y: 260, width: 3, height: 22))
                }
                if hoverBtn {
                    // 模拟鼠标 hover 在某小按钮上产生 46x24 高亮色块
                    fc.setFillColor(red: 0.25, green: 0.55, blue: 0.95, alpha: 1)
                    fc.fill(CGRect(x: cw - 120, y: 180, width: 46, height: 24))
                }
                return fc.makeImage()!
            }
            var darkCode = ScrollJoin(makeDarkCodeFrame(0, caretOn: true, hoverBtn: false))
            check(darkCode.add(makeDarkCodeFrame(180, caretOn: false, hoverBtn: true)) == .extra(180), "dark editor caret blink + hover button step 1")
            check(darkCode.add(makeDarkCodeFrame(360, caretOn: true, hoverBtn: false)) == .extra(180), "dark editor caret blink + hover button step 2")
            check(darkCode.add(makeDarkCodeFrame(760, caretOn: false, hoverBtn: false)) == .extra(400), "dark editor 71% fast flick jump")
            check(darkCode.height == ch + 760, "dark editor final height")

            // 5. ScrollTarget.presence 区分 clear / occluded / gone（忽略全透明窗口）
            let targetWin = ScrollTarget(pid: 4242, window: 100, point: CGPoint(x: 300, y: 300))
            let winRect = CGRect(x: 100, y: 100, width: 600, height: 500).dictionaryRepresentation as NSDictionary
            let popupRect = CGRect(x: 250, y: 250, width: 200, height: 120).dictionaryRepresentation as NSDictionary
            let clearList: [[String: Any]] = [
                [kCGWindowOwnerPID as String: Int32(9999), kCGWindowNumber as String: UInt32(5), kCGWindowBounds as String: popupRect, kCGWindowLayer as String: 20, kCGWindowAlpha as String: 0.0],
                [kCGWindowOwnerPID as String: Int32(4242), kCGWindowNumber as String: UInt32(100), kCGWindowBounds as String: winRect, kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0]
            ]
            check(targetWin.presence(in: clearList) == .clear, "transparent overlay does not occlude target")
            let occludedList: [[String: Any]] = [
                [kCGWindowOwnerPID as String: Int32(9999), kCGWindowNumber as String: UInt32(8), kCGWindowBounds as String: popupRect, kCGWindowLayer as String: 25, kCGWindowAlpha as String: 1.0],
                [kCGWindowOwnerPID as String: Int32(4242), kCGWindowNumber as String: UInt32(100), kCGWindowBounds as String: winRect, kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0]
            ]
            check(targetWin.presence(in: occludedList) == .occluded, "notification or tooltip reports occluded instead of gone")
            let movedAwayRect = CGRect(x: 1200, y: 100, width: 600, height: 500).dictionaryRepresentation as NSDictionary
            let goneList: [[String: Any]] = [
                [kCGWindowOwnerPID as String: Int32(4242), kCGWindowNumber as String: UInt32(100), kCGWindowBounds as String: movedAwayRect, kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0]
            ]
            check(targetWin.presence(in: goneList) == .gone, "target moved away reports gone")
            check(targetWin.presence(in: []) == .gone, "target closed reports gone")

            // 6. 超长图局部高清预览（> 2.4 屏时锁定切片高度不再压扁，且 previewRange 准确跟踪当前视口）
            var longPreviewJoin = ScrollJoin(draw("page", 0))
            for stepY in stride(from: 240, through: 2400, by: 240) {
                _ = longPreviewJoin.add(draw("page", stepY))
            }
            check(longPreviewJoin.height == 3000, "5-screen long capture height")
            let bottomVP = longPreviewJoin.viewportPreview(maxWidth: 360, maxScreens: 2.4)!
            check(bottomVP.range.upperBound == 1.0 && bottomVP.range.lowerBound > 0.4, "bottom viewportPreview focuses near bottom")
            check(bottomVP.image.height <= 360 * 3, "long capture viewportPreview stays readable instead of squashing into thin strip")
            _ = longPreviewJoin.add(draw("page", 0)) // 回看到顶部
            let topVP = longPreviewJoin.viewportPreview(maxWidth: 360, maxScreens: 2.4)!
            check(topVP.range.lowerBound == 0.0 && topVP.range.upperBound < 0.6, "top revisit viewportPreview shifts back to top")
        }

        // 第三波回归：超级剪贴板本机 AES-256-GCM 加密、旧明文无缝升级、敏感内容防护与微信/飞书/Chrome/Cursor 真机边界
        do {
            // 1. 本机 AES-256-GCM 加密落盘（无明文落盘）与错误密钥保护
            let secDir = root.appendingPathComponent("encrypted_shelf")
            let secPrefs = UserDefaults(suiteName: name + ".sec")!
            defer { secPrefs.removePersistentDomain(forName: name + ".sec") }
            let secRec = ClipboardRecording(defaults: secPrefs)
            let secShelf = ProShelf(board: board, defaults: secPrefs, folder: secDir, recording: secRec)
            secShelf.enable(true)

            let openAIKey = "export OPENAI_API_KEY=sk-proj-AbCdEfGhIjKlMnOpQrStUvWxYz123456"
            board.clearContents(); board.setString(openAIKey, forType: .string); secShelf.poll()
            board.clearContents(); board.setData(data, forType: .png); secShelf.poll()
            secShelf.flush()

            let rawHistoryBytes = try Data(contentsOf: secDir.appendingPathComponent("history.bin"))
            check(ShelfCrypto.isEncrypted(rawHistoryBytes), "history.bin encrypted with SPKC1 AES-GCM header")
            check(rawHistoryBytes.range(of: Data("sk-proj-".utf8)) == nil &&
                  rawHistoryBytes.range(of: Data("OPENAI_API_KEY".utf8)) == nil,
                  "history.bin contains zero plaintext secret bytes on disk")
            let secImgFiles = try fm.contentsOfDirectory(atPath: secDir.appendingPathComponent("images").path)
            let rawEncryptedImg = try Data(contentsOf: secDir.appendingPathComponent("images").appendingPathComponent(secImgFiles[0]))
            check(ShelfCrypto.isEncrypted(rawEncryptedImg) && !rawEncryptedImg.starts(with: [0x89, 0x50, 0x4E, 0x47]),
                  "split image file encrypted on disk without raw PNG header")

            // 错误密钥无法解密，自动保护停用不崩溃
            let wrongKeyShelf = ProShelf(board: board, defaults: secPrefs, folder: secDir,
                                         recording: secRec, encryptionKey: .init(size: .bits256))
            check(wrongKeyShelf.entries.isEmpty && !wrongKeyShelf.enabled && !wrongKeyShelf.notice.isEmpty,
                  "wrong encryption key refuses load safely")

            // 正确密钥重新加载完整还原文字、图片与自动敏感标记
            let unlockedShelf = ProShelf(board: board, defaults: secPrefs, folder: secDir, recording: secRec)
            check(unlockedShelf.entries.count == 2 && unlockedShelf.entries[0].image == data, "correct key restores encrypted image")
            let secretEntry = unlockedShelf.entries[1]
            check(secretEntry.sensitive && secretEntry.sensitiveTag != nil, "API key entry auto-tagged as sensitive")
            let maskedLine = secretEntry.displayTitle(shielded: false)
            check(maskedLine.contains("OPENAI_API_KEY=") && !maskedLine.contains("AbCdEfGhIjKlMnOpQrSt"),
                  "masked display keeps env key name while hiding secret value")

            // 写回敏感条目时保留完整可粘贴原文并自动打上 ConcealedType + TransientType
            check(secretEntry.copy(to: board) && board.string(forType: .string) == openAIKey, "sensitive paste writes full secret")
            check(board.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) == true &&
                  board.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) == true,
                  "sensitive copy marks pasteboard concealed and transient against third-party sniffers")

            // 2. 旧版未加密且不含新字段（如 sensitive）的明文 history.bin 与明文 PNG 自动原地升级为 AES-256-GCM 密文
            struct LegacyV1Record: Codable {
                var id = UUID()
                var text: String?
                var paths: [String] = []
                var favorite = false
                var imageWidth: Int?
                var imageHeight: Int?
                var imageFile: String?
                var imageByteCount: Int?
            }
            let legacyDir = root.appendingPathComponent("legacy_plaintext_shelf")
            let legacyImgs = legacyDir.appendingPathComponent("images", isDirectory: true)
            try fm.createDirectory(at: legacyImgs, withIntermediateDirectories: true)
            try data.write(to: legacyImgs.appendingPathComponent("legacy.png"))
            let legacyItems = [
                LegacyV1Record(text: "老版本无sensitive键记录"),
                LegacyV1Record(imageWidth: 320, imageHeight: 760, imageFile: "legacy.png", imageByteCount: data.count)
            ]
            try PropertyListEncoder().encode(legacyItems).write(to: legacyDir.appendingPathComponent("history.bin"))
            let legacyPrefs = UserDefaults(suiteName: name + ".legacy")!
            defer { legacyPrefs.removePersistentDomain(forName: name + ".legacy") }
            let upgraded = ProShelf(board: board, defaults: legacyPrefs, folder: legacyDir)
            upgraded.flush()
            check(upgraded.entries.count == 2 && upgraded.entries[1].image == data, "legacy plaintext records and PNG loaded intact")
            let upgradedStoreBytes = try Data(contentsOf: legacyDir.appendingPathComponent("history.bin"))
            let upgradedImgBytes = try Data(contentsOf: legacyImgs.appendingPathComponent("legacy.png"))
            check(ShelfCrypto.isEncrypted(upgradedStoreBytes) && ShelfCrypto.isEncrypted(upgradedImgBytes),
                  "legacy plaintext store and PNG upgraded in-place to AES-256-GCM")

            // 3. 敏感凭据检测覆盖度与防误报，以及 .skip 拦截模式、单条加锁、过期自动清理
            check(ClipboardPrivacyGuard.detectSensitiveText("ghp_1234567890abcdefghijklmnopqrstuv") == "Token", "detect GitHub token")
            check(ClipboardPrivacyGuard.detectSensitiveText("AKIAIOSFODNN7EXAMPLE") == "API Key", "detect AWS key")
            check(ClipboardPrivacyGuard.detectSensitiveText("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U") == "JWT", "detect JWT")
            check(ClipboardPrivacyGuard.detectSensitiveText("postgres://admin:SuperSecret99@db.internal:5432/prod") != nil, "detect DB URI password")
            check(ClipboardPrivacyGuard.detectSensitiveText("OPENAI_API_KEY=your_api_key_here") == nil, "ignore placeholder env value")
            check(ClipboardPrivacyGuard.detectSensitiveText("const apiKey = process.env.OPENAI_API_KEY") == nil, "ignore code env reference")
            check(ClipboardPrivacyGuard.isProtectedSourceApp("com.lastpass.LastPass") &&
                  ClipboardPrivacyGuard.isProtectedSourceApp("me.proton.pass.macos"), "expanded password manager blocklist")

            secRec.setSensitivePolicy(.skip)
            let tempHist = ClipboardHistory(board: board, defaults: secPrefs, recording: secRec)
            tempHist.enable(true)
            board.clearContents(); board.setString("sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345", forType: .string)
            tempHist.poll(); unlockedShelf.poll()
            check(tempHist.items.isEmpty && unlockedShelf.entries.count == 2 && !unlockedShelf.notice.isEmpty,
                  "skip policy blocks secret from both temporary and persistent histories with notice")

            let dotEnvFile = root.appendingPathComponent(".env")
            try Data("SECRET=1".utf8).write(to: dotEnvFile)
            board.clearContents(); board.writeObjects([dotEnvFile as NSURL]); unlockedShelf.poll()
            check(unlockedShelf.entries.count == 2, "skip policy blocks sensitive .env file")

            secRec.setSensitivePolicy(.mask)
            board.clearContents(); board.setString("普通会议备忘", forType: .string); unlockedShelf.poll()
            let memoID = unlockedShelf.entries[0].id
            check(!unlockedShelf.entries[0].sensitive, "ordinary memo not flagged")
            unlockedShelf.toggleSensitive(memoID)
            check(unlockedShelf.entries[0].sensitive && unlockedShelf.entries[0].displayTitle(shielded: false) == "••••••••",
                  "manual one-click lock masks ordinary text")

            // 自动过期清理：仅淘汰超时未收藏条目，收藏项永久保留
            secRec.setRetentionPolicy(.hours24)
            unlockedShelf.favorite(unlockedShelf.entries[0].id) // 收藏第 0 条
            unlockedShelf.pruneExpiredEntries(now: Date().addingTimeInterval(30 * 3600), saveImmediately: false)
            check(unlockedShelf.entries.count == 1 && unlockedShelf.entries[0].id == memoID,
                  "retention policy prunes expired unstarred entries while keeping favorites")

            // 4. 微信/飞书临时图片 vs 访达文件复制边界、JPEG 采集、⇧↩ 路径直贴与跨应用焦点判定
            let wechatTempDir = root.appendingPathComponent("com.tencent.xinWeChat/MessageTemp", isDirectory: true)
            try fm.createDirectory(at: wechatTempDir, withIntermediateDirectories: true)
            let wechatPic = wechatTempDir.appendingPathComponent("1735540000.pic.jpg")
            let jpegData = try BatchRecipe.encode(crop(0), jpeg: true)
            try jpegData.write(to: wechatPic)

            check(ProShelf.shouldPreferImageOverFile(
                files: [wechatPic],
                sourceBundleID: "com.tencent.xinWeChat",
                types: [.fileURL, .tiff]
            ), "WeChat copied chat image prefers image storage over ephemeral temp path")
            check(!ProShelf.shouldPreferImageOverFile(
                files: [wechatPic],
                sourceBundleID: "com.apple.finder",
                types: [.fileURL, .tiff, NSPasteboard.PasteboardType("com.apple.icns")]
            ), "Finder copied image file stays a file reference")

            // 即使微信随后删掉 MessageTemp 缓存文件，已采集进超级剪贴板的图片依然完好可贴
            board.clearContents()
            board.writeObjects([wechatPic as NSURL])
            unlockedShelf.poll()
            try fm.removeItem(at: wechatPic)
            check(unlockedShelf.entries[0].kind == .image && unlockedShelf.entries[0].copy(to: board),
                  "captured WeChat image survives temp cache deletion and copies as PNG bitmap")

            // 纯 public.jpeg 剪贴板数据同样能采入并规范化为 PNG
            let jpegOnlyBoard = NSPasteboard.withUniqueName()
            defer { jpegOnlyBoard.releaseGlobally() }
            let jpegShelf = ProShelf(board: jpegOnlyBoard, defaults: secPrefs, folder: root.appendingPathComponent("jpeg_shelf"))
            jpegShelf.enable(true)
            jpegOnlyBoard.clearContents()
            jpegOnlyBoard.setData(jpegData, forType: NSPasteboard.PasteboardType("public.jpeg"))
            jpegShelf.poll()
            check(jpegShelf.entries.first?.kind == .image && jpegShelf.entries.first?.imageWidth == 320,
                  "public.jpeg pasteboard item normalized into PNG image entry")

            // 文件条目按 ⇧↩（plainTextOnly）直接输出完整路径文本（方便在 Cursor / 终端直贴路径）
            let codeFile = root.appendingPathComponent("main.swift")
            try Data("print(1)".utf8).write(to: codeFile)
            let fileEntry = ShelfItem(paths: [codeFile.path])
            check(fileEntry.copy(to: board, plainTextOnly: true) && board.string(forType: .string) == codeFile.path,
                  "Shift-Return plain paste copies file path string directly")

            // 临时文字条目确定性 UUID 不随刷新抖动
            check(ShelfItem.temporaryItem(text: "hello").id == ShelfItem.temporaryItem(text: "hello").id &&
                  ShelfItem.temporaryItem(text: "hello").id != ShelfItem.temporaryItem(text: "world").id,
                  "temporary text items keep deterministic UUID across view refreshes")

            // 跨应用焦点判定覆盖 Chrome / Cursor / 飞书(含 com.bytedance.macos.feishu) / 微信 与原生 AppKit
            check(PasteDestination.isHybridOrWebBundle("com.google.Chrome") &&
                  PasteDestination.isHybridOrWebBundle("com.todesktop.230313mzl4w4u92") &&
                  PasteDestination.isHybridOrWebBundle("com.bytedance.macos.feishu") &&
                  PasteDestination.isHybridOrWebBundle("com.tencent.xinWeChat"),
                  "Chrome, Cursor, Feishu and WeChat recognized as hybrid/web paste hosts")
            check(PasteDestination.evaluateSameField(trackedIsNative: false, isWebOrHybridHost: true,
                                                     currentRole: "AXTextArea", elementsEqual: false),
                  "hybrid/web host allows paste across rebuilt AX nodes")
            check(!PasteDestination.evaluateSameField(trackedIsNative: true, isWebOrHybridHost: false,
                                                      currentRole: "AXButton", elementsEqual: false),
                  "native AppKit blocks accidental paste when focus jumped to a button")
            check(!PasteDestination.evaluateSameField(trackedIsNative: true, isWebOrHybridHost: false,
                                                      currentRole: "AXTextField", elementsEqual: false),
                  "native AppKit blocks paste when focus moved to a different native text field")
        }

        // 第四波回归：自动打码（API Key / Token / 内网 IP / 微信号 / 身份证号 + 马赛克/高斯模糊/纯黑块）与批量处理图片（文件夹拖入 + 原位前后对比预览）
        do {
            func kinds(in sample: String) -> Set<PrivateKind> {
                Set(PrivateRegions.taggedRanges(sample).map(\.kind))
            }
            func matchedSubstrings(in sample: String) -> [String] {
                PrivateRegions.ranges(sample).map { String(sample[$0]) }
            }

            // 1. API Key 与 Token 识别及占位符过滤
            check(kinds(in: "Key: sk-proj-AbCdEfGhIjKlMnOpQrStUvWx123456") == [.apiKey], "detect OpenAI sk-proj key")
            check(kinds(in: "Anthropic sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345") == [.apiKey], "detect Anthropic key")
            check(kinds(in: "Gemini AIzaSyDaGmWKa4JsXZ-HjGw7ISLn_3namBGewQe") == [.apiKey], "detect Google AIza key")
            check(kinds(in: "AWS AKIAIOSFODNN7EXAMPLE") == [.apiKey], "detect AWS AKIA key")
            check(kinds(in: "Aliyun LTAI5t8x9y0zAbCdEfGhIjKl") == [.apiKey], "detect Aliyun LTAI key")
            check(matchedSubstrings(in: #"DEEPSEEK_API_KEY="9f8e7d6c5b4a3210fedcba98""#) == ["9f8e7d6c5b4a3210fedcba98"],
                  "key-value API key masks value only and keeps key name readable")
            check(PrivateRegions.ranges("OPENAI_API_KEY=your_api_key_here").isEmpty &&
                  PrivateRegions.ranges("const k = process.env.OPENAI_API_KEY").isEmpty,
                  "placeholder API keys ignored without false positive")

            check(kinds(in: "ghp_1234567890abcdefghijklmnopqrstuv") == [.token], "detect GitHub ghp token")
            check(kinds(in: "glpat-1234567890abcdefghij") == [.token], "detect GitLab glpat token")
            check(kinds(in: "xoxb-1234567890-1234567890-abcdef") == [.token], "detect Slack xoxb token")
            check(kinds(in: "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U") == [.token],
                  "detect JWT token")
            check(matchedSubstrings(in: "Authorization: Bearer prod_live_token_9988776655") == ["prod_live_token_9988776655"],
                  "Bearer header masks token value")
            check(matchedSubstrings(in: "postgres://admin:SuperDbPass99@db.example.com:5432/main") == ["SuperDbPass99"],
                  "DB connection URI masks password segment")

            // 2. 内网 IP 识别与公网/回环/版本号防误报
            check(matchedSubstrings(in: "ssh root@192.168.31.42:2222") == ["192.168.31.42:2222"], "detect 192.168 private IP with port")
            check(matchedSubstrings(in: "internal 10.24.8.105 and 172.20.0.12 and 100.88.12.5") == ["10.24.8.105", "172.20.0.12", "100.88.12.5"],
                  "detect 10/8, 172.16/12 and Tailscale 100.64/10 private IPs")
            check(PrivateRegions.ranges("local 127.0.0.1:3000 bind 0.0.0.0:8080 dns 8.8.8.8 public 172.32.0.1 ver v10.0.0.1 macOS 14.2.1").isEmpty,
                  "loopback, public IPs and version strings never misclassified as private IP")

            // 3. 微信号识别（含引导词、wxid_ 原始目录 ID 与普通英文防误报）
            check(matchedSubstrings(in: "微信号：leeue_2026") == ["leeue_2026"], "detect Chinese labeled WeChat ID")
            check(matchedSubstrings(in: "WeChat ID: spark_dot88") == ["spark_dot88"], "detect English WeChat ID")
            check(matchedSubstrings(in: "加V my_wx-007 聊细节") == ["my_wx-007"], "detect colloquial VX/WeChat prompt")
            check(matchedSubstrings(in: "/Users/demo/WeChat Files/wxid_a1b2c3d4e5f6g7/FileStorage") == ["wxid_a1b2c3d4e5f6g7"],
                  "detect bare wxid_ directory identifier")
            check(PrivateRegions.ranges("Open WeChat Desktop and check WeChat Settings version 4.0").isEmpty,
                  "ordinary WeChat English UI phrases not misclassified as WeChat ID")

            // 4. 18 位身份证号（国标校验位 + 日期 + 省码三重验证，零误判流水号）
            check(PrivateRegions.isValidChineseIDCard("11010519491231002X"), "valid MOD 11-2 ID card checksum with X")
            check(matchedSubstrings(in: "证件 110105 19491231 002X 已核验") == ["110105 19491231 002X"],
                  "detect spaced 18-digit valid ID card")
            check(matchedSubstrings(in: "身份证号：11010519900307****") == ["11010519900307****"],
                  "detect explicitly labeled partially masked ID card")
            check(PrivateRegions.ranges("订单号 110105194912310021 流水 202612301644071234 非法日期 11010519990229002X").isEmpty,
                  "invalid checksum, invalid calendar date and 18-digit order numbers ignored")

            // 5. Vision OCR 扫描（含跨框「微信号：」+ 右侧账号名排版）与马赛克/高斯模糊/纯黑块三种样式反 OCR 校验
            let redactW = 1200, redactH = 520
            let rctx = CGContext(data: nil, width: redactW, height: redactH, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            rctx.setFillColor(gray: 1, alpha: 1)
            rctx.fill(CGRect(x: 0, y: 0, width: redactW, height: redactH))
            let font = NSFont.systemFont(ofSize: 30, weight: .medium)
            let sampleLines: [(String, CGFloat, CGFloat)] = [
                ("OPENAI_API_KEY=sk-proj-AbCdEfGhIjKlMnOpQrSt123456", 36, 430),
                ("Host: 192.168.31.42:8080", 36, 330),
                ("身份证 11010519491231002X", 36, 230),
                ("微信号：", 36, 120),
                ("leeue_dev88", 240, 120)
            ]
            for (str, x, y) in sampleLines {
                let attr = NSAttributedString(string: str, attributes: [.font: font, .foregroundColor: NSColor.black])
                rctx.textPosition = CGPoint(x: x, y: y)
                CTLineDraw(CTLineCreateWithAttributedString(attr), rctx)
            }
            let secretSheet = rctx.makeImage()!
            let detailScan = try PrivateRegions.scanDetailed(secretSheet)
            check(detailScan.boxes.count >= 4 &&
                  detailScan.kinds.contains(.apiKey) &&
                  detailScan.kinds.contains(.privateIP) &&
                  detailScan.kinds.contains(.idCard) &&
                  detailScan.kinds.contains(.wechatID),
                  "Vision OCR detects API key, private IP, ID card and split-column WeChat ID")

            let solidOut = try PrivateRegions.render(secretSheet, boxes: detailScan.boxes, style: .solid)
            let mosaicOut = try PrivateRegions.render(secretSheet, boxes: detailScan.boxes, style: .mosaic)
            let blurOut = try PrivateRegions.render(secretSheet, boxes: detailScan.boxes, style: .blur)

            let solidPx = pixels(solidOut)
            let mosaicPx = pixels(mosaicOut)
            let blurPx = pixels(blurOut)
            check(solidPx != mosaicPx && mosaicPx != blurPx && blurPx != pixels(secretSheet),
                  "solid, mosaic and gaussian blur produce distinct visual masks")

            // 区域外像素（例如顶部空白带与底部空白带）在三种样式下均 100% 保持原样
            let untouchedBottomCount = redactW * 50
            let origPx = pixels(secretSheet)
            check(Array(mosaicPx.suffix(untouchedBottomCount)) == Array(origPx.suffix(untouchedBottomCount)) &&
                  Array(blurPx.suffix(untouchedBottomCount)) == Array(origPx.suffix(untouchedBottomCount)),
                  "mosaic and blur strictly preserve pixels outside redaction boxes")

            // 反 OCR 强度校验：任一样式打码后再次扫描，原先的敏感文本均已无法被 Vision OCR 认出
            check(try PrivateRegions.scan(solidOut).isEmpty, "solid mask defeats re-OCR")
            check(try PrivateRegions.scan(mosaicOut).isEmpty, "mosaic mask defeats re-OCR")
            check(try PrivateRegions.scan(blurOut).isEmpty, "blur mask defeats re-OCR")

            // 6. 批量处理图片：文件夹递归拖入、去重、非图片跳过、单批上限截断与原位前后对比真实解码
            let dropRoot = root.appendingPathComponent("batch_drop_suite", isDirectory: true)
            let nestedA = dropRoot.appendingPathComponent("产品图/子目录", isDirectory: true)
            let ignoredNodeModules = dropRoot.appendingPathComponent("node_modules/pkg", isDirectory: true)
            try fm.createDirectory(at: nestedA, withIntermediateDirectories: true)
            try fm.createDirectory(at: ignoredNodeModules, withIntermediateDirectories: true)

            // 造一张带透明边缘与细节图案的 PNG 用于测试拖入与透明填白预览
            let alphaW = 640, alphaH = 480
            let actx = CGContext(data: nil, width: alphaW, height: alphaH, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            actx.clear(CGRect(x: 0, y: 0, width: alphaW, height: alphaH))
            actx.setFillColor(red: 0.12, green: 0.46, blue: 0.88, alpha: 1.0)
            actx.fill(CGRect(x: 120, y: 80, width: 400, height: 320))
            let alphaPNGData = try BatchRecipe.encode(actx.makeImage()!, jpeg: false)

            let img1 = dropRoot.appendingPathComponent("01-cover.png")
            let img2 = nestedA.appendingPathComponent("02-detail.jpg")
            let ignoredImg = ignoredNodeModules.appendingPathComponent("skip.png")
            let nonImgTxt = dropRoot.appendingPathComponent("readme.txt")
            let tempPart = dropRoot.appendingPathComponent("half.png.part")

            try alphaPNGData.write(to: img1)
            try BatchRecipe.encode(draw("chat", 0), jpeg: true, quality: 0.92).write(to: img2)
            try alphaPNGData.write(to: ignoredImg)
            try Data("notes".utf8).write(to: nonImgTxt)
            try Data("partial".utf8).write(to: tempPart)

            let importReport = BatchInputResolver.collectImages(from: [dropRoot, nonImgTxt, img1])
            check(importReport.urls.count == 2 &&
                  importReport.urls[0].lastPathComponent == "01-cover.png" &&
                  importReport.urls[1].lastPathComponent == "02-detail.jpg" &&
                  importReport.skippedNonImages == 1 &&
                  importReport.truncatedCount == 0,
                  "folder drag recursively collects images, skips node_modules/non-images and deduplicates")

            let appendDup = BatchInputResolver.collectImages(from: [img2], existing: importReport.urls)
            check(appendDup.urls.count == 2 && appendDup.addedCount == 0, "re-dropping existing image does not duplicate")

            let cappedReport = BatchInputResolver.collectImages(from: [dropRoot], existing: [], limit: 1)
            check(cappedReport.urls.count == 1 && cappedReport.truncatedCount == 1,
                  "folder drag enforces batch limit cleanly and reports truncated count")

            let compareRecipe = BatchRecipe(jpeg: true, edge: 320, quality: 0.75, maxKB: 40)
            let pair = try compareRecipe.makePreviewComparison(img1)
            check(pair.beforeWidth == 640 && pair.beforeHeight == 480 &&
                  pair.afterWidth == 320 && pair.afterHeight == 240 &&
                  pair.afterBytes <= 40 * 1024 &&
                  pair.afterImage.width == 320 && pair.afterImage.height == 240,
                  "in-place preview decodes actual resized JPEG output matching export dimensions and budget")
            // 原图左上角为全透明，转 JPEG 后原位预览图左上角应真实反映白色填充背景
            let cornerCrop = pair.afterImage.cropping(to: CGRect(x: 0, y: 0, width: 16, height: 16))!
            check(pixels(cornerCrop).allSatisfy { $0 > 245 },
                  "in-place JPEG preview accurately shows white background fill on transparent PNG areas")

            // 7. ProGate 门禁与超级剪贴板、解锁视图模型及激活码隐私保护联动校验
            let gateSuiteDir = root.appendingPathComponent("pro_shelf_gate", isDirectory: true)
            let gateKey = Curve25519.Signing.PrivateKey()
            var gateTime = Date(timeIntervalSince1970: 1_805_000_000)
            let isolatedGate = ProGate(
                privateDirectory: gateSuiteDir.appendingPathComponent("Private", isDirectory: true),
                sharedSupportDirectory: gateSuiteDir.appendingPathComponent("Shared", isDirectory: true),
                majorVersion: 1,
                publicKey: gateKey.publicKey,
                licenseRequired: true,
                nowProvider: { gateTime }
            )
            let gatedBoard = NSPasteboard.withUniqueName()
            let gatedDefaultsName = "SparkDotGatedShelf." + UUID().uuidString
            let gatedDefaults = UserDefaults(suiteName: gatedDefaultsName)!
            defer {
                gatedDefaults.removePersistentDomain(forName: gatedDefaultsName)
                gatedBoard.releaseGlobally()
            }
            let gatedShelf = ProShelf(
                board: gatedBoard,
                defaults: gatedDefaults,
                folder: gateSuiteDir.appendingPathComponent("Shelf", isDirectory: true),
                gate: isolatedGate
            )

            // 未解锁时无法开启超级剪贴板
            gatedShelf.enable(true)
            check(!gatedShelf.enabled, "locked ProGate prevents enabling ProShelf without unlock")

            // 开启 7 天免费试用后可正常开启并加密采集
            check((try? isolatedGate.startTrial().get()) != nil, "isolatedGate starts 7-day trial")
            gatedShelf.enable(true)
            check(gatedShelf.enabled, "trial ProGate allows enabling ProShelf")
            gatedBoard.clearContents()
            gatedBoard.setString("试用期保留的剪贴板记录", forType: .string)
            gatedShelf.poll()
            check(gatedShelf.entries.count == 1, "trial ProShelf records clipboard entry")

            // 7 天试用到期后自动暂停采集新条目，但完整保留已有历史不丢失
            gateTime = gateTime.addingTimeInterval(8 * 86_400)
            gatedBoard.clearContents()
            gatedBoard.setString("过期后不应静默采集的新内容", forType: .string)
            gatedShelf.poll()
            check(!isolatedGate.isUnlocked && gatedShelf.entries.count == 1,
                  "expired trial pauses new ProShelf capture while preserving existing history")

            // 通过 ProUnlockViewModel 自动识别剪贴板中的 SPK1 激活码一键解锁并触发续接回调
            let buyerID = UUID()
            let buyerSig = try gateKey.signature(for: OfflineLicense.payload(major: 1, id: buyerID))
            let spkDashCode = "SPK1-\(buyerID.uuidString).\(buyerSig.base64EncodedString())"
            let spkDotCode = "SPK1.\(buyerID.uuidString).\(buyerSig.base64EncodedString())"

            check(!ClipboardHistory.eligible(spkDotCode) && !ClipboardHistory.eligible(spkDashCode),
                  "temporary clipboard skips both SPK1. and SPK1- activation codes")
            check(ClipboardPrivacyGuard.detectSensitiveText("激活码 \(spkDotCode)") == "Token",
                  "ClipboardPrivacyGuard masks canonical SPK1. activation code")

            gatedBoard.clearContents()
            gatedBoard.setString("您的卡密 \(spkDashCode) 请查收", forType: .string)
            let unlockVM = ProUnlockViewModel(gate: isolatedGate, feature: .superClipboard)
            unlockVM.refreshClipboardDetection(from: gatedBoard)
            check(unlockVM.detectedLicense?.id == buyerID, "ProUnlockViewModel detects SPK1- license in clipboard")

            var continuationRan = false
            unlockVM.onUnlockedSuccess = { continuationRan = true }
            unlockVM.unlockWithDetectedClipboard()
            check(isolatedGate.isPaid && continuationRan,
                  "one-click clipboard unlock activates ProGate and fires continuation")

            // 激活后超级剪贴板无缝恢复采集
            gatedBoard.clearContents()
            gatedBoard.setString("正式激活后恢复记录的内容", forType: .string)
            gatedShelf.poll()
            check(gatedShelf.entries.count == 2, "activated ProGate seamlessly resumes ProShelf capture")
        }
        print("Passed \(count) preview checks.")
    }
}
