import Cocoa
import CoreImage
import CoreText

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
        print("Passed \(count) preview checks.")
    }
}
