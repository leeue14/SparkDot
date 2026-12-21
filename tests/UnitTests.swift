import Foundation

@main
struct TestRunner {
    static var passed = 0
    static var failed = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
        if condition() {
            passed += 1
        } else {
            failed += 1
            fputs("FAIL [line \(line)]: \(message)\n", stderr)
        }
    }

    static func main() {
        let fm = FileManager.default
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sparkdot_unit_tests_\(UUID().uuidString)", isDirectory: true)
        try! fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let existingFile = tempDir.appendingPathComponent("exists.txt")
        try! "hello".write(to: existingFile, atomically: true, encoding: .utf8)

        // 1. validateRelativeFileName 合法用例
        switch FileCreationHelper.validateRelativeFileName("notes.md", in: tempDir) {
        case .success(let url): expect(url.lastPathComponent == "notes.md", "notes.md ok")
        case .failure(let e): expect(false, "notes.md unexpected error: \(e)")
        }

        switch FileCreationHelper.validateRelativeFileName("a..b.txt", in: tempDir) {
        case .success(let url): expect(url.lastPathComponent == "a..b.txt", "a..b.txt allowed")
        case .failure(let e): expect(false, "a..b.txt failed: \(e)")
        }

        switch FileCreationHelper.validateRelativeFileName(".env", in: tempDir) {
        case .success(let url): expect(url.lastPathComponent == ".env", ".env allowed")
        case .failure(let e): expect(false, ".env failed: \(e)")
        }

        switch FileCreationHelper.validateRelativeFileName("sub/中文 空格+1#2&.py", in: tempDir) {
        case .success(let url): expect(url.path.hasSuffix("/sub/中文 空格+1#2&.py"), "nested special chars ok")
        case .failure(let e): expect(false, "nested special chars failed: \(e)")
        }

        // 2. validateRelativeFileName 非法用例
        let invalidCases: [(String, FileValidationError)] = [
            ("", .empty),
            ("   ", .empty),
            ("/etc/passwd", .invalidPath("文件名不能以 / 开头或结尾")),
            ("folder/", .invalidPath("文件名不能以 / 开头或结尾")),
            ("a:b.txt", .invalidPath("文件名不能包含冒号 : 或空字符")),
            ("a//b.txt", .invalidPath("路径中不能包含连续的 //")),
            (".", .invalidPath("路径段不能为 . 或 ..")),
            ("..", .invalidPath("路径段不能为 . 或 ..")),
            ("../escape.txt", .invalidPath("路径段不能为 . 或 ..")),
            ("a/../b.txt", .invalidPath("路径段不能为 . 或 ..")),
            ("exists.txt", .alreadyExists),
            ("exists.txt/child.txt", .parentIsFile)
        ]

        for (input, expectedErr) in invalidCases {
            switch FileCreationHelper.validateRelativeFileName(input, in: tempDir) {
            case .success(let u):
                expect(false, "input '\(input)' should fail, got \(u.path)")
            case .failure(let err):
                expect(err == expectedErr, "input '\(input)' expected \(expectedErr), got \(err)")
            }
        }

        // 3. uniqueURL 重名递增
        let u1 = FileCreationHelper.uniqueURL(in: tempDir, baseName: "未命名", ext: "txt")
        expect(u1.lastPathComponent == "未命名.txt", "first unique name")
        try! Data().write(to: u1)
        let u2 = FileCreationHelper.uniqueURL(in: tempDir, baseName: "未命名", ext: "txt")
        expect(u2.lastPathComponent == "未命名 2.txt", "second unique name")
        try! Data().write(to: u2)
        let u3 = FileCreationHelper.uniqueURL(in: tempDir, baseName: "未命名", ext: "txt")
        expect(u3.lastPathComponent == "未命名 3.txt", "third unique name")

        // 4. createFile 自动建目录 & 可执行权限 & 防覆盖
        let nestedScript = tempDir.appendingPathComponent("deep/dir/run.sh")
        let scriptData = "#!/bin/bash\necho ok\n".data(using: .utf8)!
        try! FileCreationHelper.createFile(at: nestedScript, content: scriptData, executable: true)
        let attrs = try! fm.attributesOfItem(atPath: nestedScript.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        expect((perms & 0o777) == 0o755, "script should have 0755 perms")

        var threwOnOverwrite = false
        do {
            try FileCreationHelper.createFile(at: nestedScript, content: Data(), executable: false)
        } catch {
            threwOnOverwrite = true
        }
        expect(threwOnOverwrite, "createFile must refuse overwriting")

        // 5. URL Scheme 特殊字符往返编解码
        let trickyPaths = [
            "/Users/test/中文 目录/07-06-拍照识别",
            "/Users/test/a+b&c=d#e%20f?g'h\"i.txt",
            "/Users/test/line1\n/Users/test/line2"
        ]
        for text in trickyPaths {
            guard let url = FileCreationHelper.makeActionURL(
                action: "copy-path",
                queryItems: [URLQueryItem(name: "text", value: text)]
            ),
            let parsed = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let decoded = parsed.queryItems?.first(where: { $0.name == "text" })?.value else {
                expect(false, "URL roundtrip failed for \(text)")
                continue
            }
            expect(decoded == text, "URL roundtrip mismatch")
        }

        // 6. AIContextPacker 打包、敏感密钥保护与目录树测试
        let projectDir = tempDir.appendingPathComponent("demo_proj", isDirectory: true)
        let srcDir = projectDir.appendingPathComponent("src", isDirectory: true)
        let ignoredDir = projectDir.appendingPathComponent("node_modules/pkg", isDirectory: true)
        try! fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try! fm.createDirectory(at: ignoredDir, withIntermediateDirectories: true)

        try! "func hello() { print(\"hi\") }\n".write(to: srcDir.appendingPathComponent("main.swift"), atomically: true, encoding: .utf8)
        try! "API_KEY=example_only\n".write(to: projectDir.appendingPathComponent(".env.example"), atomically: true, encoding: .utf8)
        try! "SECRET_KEY=top_secret_123\n".write(to: projectDir.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
        try! "PROD_SECRET=abc\n".write(to: projectDir.appendingPathComponent(".env.production"), atomically: true, encoding: .utf8)
        try! "PRIVATE KEY".write(to: projectDir.appendingPathComponent("server.key"), atomically: true, encoding: .utf8)
        try! "RSA KEY".write(to: projectDir.appendingPathComponent("id_rsa"), atomically: true, encoding: .utf8)
        try! "console.log('ignored')\n".write(to: ignoredDir.appendingPathComponent("index.js"), atomically: true, encoding: .utf8)
        try! Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01]).write(to: srcDir.appendingPathComponent("raw.custom"))

        let packed = AIContextPacker.pack(urls: [projectDir])
        expect(packed.fileCount == 2, "pack should include main.swift + .env.example, got \(packed.fileCount)")
        expect(packed.sensitiveSkippedCount == 4, "pack should protect 4 secret files, got \(packed.sensitiveSkippedCount)")
        expect(!packed.markdown.contains("top_secret_123"), "must never leak .env secret")
        expect(!packed.markdown.contains("PROD_SECRET"), "must never leak .env.production")
        expect(!packed.markdown.contains("PRIVATE KEY"), "must never leak .key")
        expect(packed.markdown.contains("example_only"), ".env.example should be included")
        expect(packed.markdown.contains("```swift"), "pack tags swift code block")
        expect(!packed.markdown.contains("node_modules"), "pack ignores node_modules")

        let tree = AIContextPacker.buildTree(for: projectDir)
        expect(tree.treeText.contains("demo_proj/"), "tree has root")
        expect(tree.treeText.contains("main.swift"), "tree has main.swift")
        expect(!tree.treeText.contains("node_modules"), "tree ignores node_modules")

        let atRefs = AIContextPacker.formatAtReferences(for: [
            URL(fileURLWithPath: "/tmp/a.swift"),
            URL(fileURLWithPath: "/tmp/my dir/b.md")
        ])
        expect(atRefs == "@/tmp/a.swift\n@\"/tmp/my dir/b.md\"", "at references formatting")

        // 7. ExternalToolManager Shell/AppleScript 安全转义、多终端探测与偏好优先级
        expect(ExternalToolManager.shellEscape("/tmp/a'b c") == "'/tmp/a'\\''b c'", "shellEscape single quote")
        expect(ExternalToolManager.appleScriptEscape("cd \"a\\b\"") == "cd \\\"a\\\\b\\\"", "appleScriptEscape")
        let detected = ExternalToolManager.detectInstalledTools()
        expect(detected.contains(where: { $0.id == "terminal" }), "must always detect macOS Terminal")
        let mockTools = [
            ExternalTool(id: "terminal", name: "终端", category: .terminal, kind: .app, targetPath: "/System/Applications/Utilities/Terminal.app", sfSymbol: "terminal"),
            ExternalTool(id: "cmux", name: "cmux", category: .terminal, kind: .app, targetPath: "/Applications/cmux.app", sfSymbol: "terminal"),
            ExternalTool(id: "iterm", name: "iTerm2", category: .terminal, kind: .app, targetPath: "/Applications/iTerm.app", sfSymbol: "terminal")
        ]
        let autoPicked = ExternalToolManager.resolvePreferredTerminal(from: mockTools, prefs: .empty)
        expect(autoPicked?.id == "cmux", "auto-prefer third-party terminal cmux over Terminal")
        let manualPicked = ExternalToolManager.resolvePreferredTerminal(
            from: mockTools,
            prefs: UserPreferences(preferredTerminalID: "iterm", customApps: [])
        )
        expect(manualPicked?.id == "iterm", "respect user preferred terminal override")

        // 8. ClipboardFileSaver 智能后缀推断
        expect(ClipboardFileSaver.inferFileType(for: "{\"ok\": true}").ext == "json", "infer JSON")
        expect(ClipboardFileSaver.inferFileType(for: "# Title\n\nhello").ext == "md", "infer Markdown")
        expect(ClipboardFileSaver.inferFileType(for: "plain text line").ext == "txt", "infer plain text")

        // 9. WindowLayoutEngine 坐标换算、单窗分屏与多应用排布测试
        let primaryMaxY: CGFloat = 1080
        // 主屏 visibleFrame（顶部 25px 菜单栏 + 底部 55px Dock -> y=55, h=1000）
        let axMain = WindowLayoutEngine.cocoaVisibleFrameToAXRect(
            CGRect(x: 0, y: 55, width: 1920, height: 1000),
            primaryScreenMaxY: primaryMaxY
        )
        expect(axMain == CGRect(x: 0, y: 25, width: 1920, height: 1000), "primary Cocoa->AX conversion")

        // 外接副屏位于主屏右侧（x=1920, y=0, w=2560, h=1440）
        let axExt = WindowLayoutEngine.cocoaVisibleFrameToAXRect(
            CGRect(x: 1920, y: 0, width: 2560, height: 1415),
            primaryScreenMaxY: primaryMaxY
        )
        expect(axExt == CGRect(x: 1920, y: -335, width: 2560, height: 1415), "secondary monitor Cocoa->AX conversion")

        let leftF = WindowLayoutEngine.frame(for: .leftHalf, in: axMain, gap: 0)
        let rightF = WindowLayoutEngine.frame(for: .rightHalf, in: axMain, gap: 0)
        expect(leftF == CGRect(x: 0, y: 25, width: 960, height: 1000), "left half frame")
        expect(rightF == CGRect(x: 960, y: 25, width: 960, height: 1000), "right half frame")

        let topF = WindowLayoutEngine.frame(for: .topHalf, in: axMain, gap: 0)
        let botF = WindowLayoutEngine.frame(for: .bottomHalf, in: axMain, gap: 0)
        expect(topF == CGRect(x: 0, y: 25, width: 1920, height: 500), "top half frame")
        expect(botF == CGRect(x: 0, y: 525, width: 1920, height: 500), "bottom half frame")

        let twoLR = WindowLayoutEngine.multiWindowFrames(for: .arrangeTwoLeftRight, count: 2, in: axMain, gap: 0)
        expect(twoLR.count == 2 && twoLR[0] == leftF && twoLR[1] == rightF, "two apps left/right")

        let twoTB = WindowLayoutEngine.multiWindowFrames(for: .arrangeTwoTopBottom, count: 2, in: axMain, gap: 0)
        expect(twoTB.count == 2 && twoTB[0] == topF && twoTB[1] == botF, "two apps top/bottom")

        let tile3 = WindowLayoutEngine.multiWindowFrames(for: .arrangeAutoTile, count: 3, in: axMain, gap: 0)
        expect(tile3.count == 3 && tile3[0] == leftF && tile3[1].minX == 960 && tile3[2].minY == 525, "3-window auto tile")

        let tile4 = WindowLayoutEngine.multiWindowFrames(for: .arrangeAutoTile, count: 4, in: axMain, gap: 0)
        expect(tile4.count == 4 && tile4[3] == CGRect(x: 960, y: 525, width: 960, height: 500), "4-window grid tile")

        // 单窗口时不暴力最大化
        let oneLR = WindowLayoutEngine.multiWindowFrames(for: .arrangeTwoLeftRight, count: 1, in: axMain, gap: 0)
        expect(oneLR == [leftF], "1 window left/right should place on left half")
        let oneTB = WindowLayoutEngine.multiWindowFrames(for: .arrangeTwoTopBottom, count: 1, in: axMain, gap: 0)
        expect(oneTB == [topF], "1 window top/bottom should place on top half")
        let oneAuto = WindowLayoutEngine.multiWindowFrames(for: .arrangeAutoTile, count: 1, in: axMain, gap: 0)
        expect(oneAuto == [WindowLayoutEngine.frame(for: .center, in: axMain, gap: 0)], "1 window auto tile should center instead of maximize")

        // 模拟右半屏窗口被最小宽度撑大到 1100px（960+1100 > 1920）时自动左拉防越界
        let clamped = WindowLayoutEngine.clampedOrigin(
            desiredOrigin: CGPoint(x: 960, y: 25),
            actualSize: CGSize(width: 1100, height: 1000),
            in: axMain,
            gap: 0
        )
        expect(clamped == CGPoint(x: 820, y: 25), "right overflow window must clamp inside screen")

        // 模拟右窗（访达）最小宽度 880px 超过 1512px 屏幕半屏时，右窗贴右、左窗自动让出剩余宽度不重叠
        let macScreen = CGRect(x: 0, y: 33, width: 1512, height: 949)
        let negotiated = WindowLayoutEngine.negotiateLeftRightFrames(
            leftActualWidth: 744,
            rightActualWidth: 880,
            in: macScreen,
            gap: 8
        )
        expect(negotiated.right.maxX == macScreen.maxX - 8, "right window must align flush with right safe edge")
        expect(negotiated.left.maxX + 8 == negotiated.right.minX, "left and right windows must not overlap")

        // 模拟上下两窗：下窗（微信）最小高度 520px，自动把上窗压到剩余高度避免重叠
        let colBounds = CGRect(x: 760, y: 41, width: 744, height: 933)
        let negV = WindowLayoutEngine.negotiateTopBottomFrames(
            topActualHeight: 450,
            bottomActualHeight: 520,
            in: colBounds,
            gap: 8
        )
        expect(negV.bottom.maxY == colBounds.maxY, "bottom window aligns with bottom safe edge")
        expect(negV.top.maxY + 8 == negV.bottom.minY, "top and bottom windows must not overlap")

        // 3 窗布局选出最难压矮的窗口放到全高列
        expect(WindowLayoutEngine.preferredFullHeightIndexForThreeWindows(actualHeights: [360, 460, 520]) == 2, "tallest min-height window gets full height slot")

        // 10. UserPreferences 菜单开关与窗口间距边界测试
        let customPrefs = UserPreferences(
            preferredTerminalID: "cmux",
            customApps: [],
            windowHotkeysEnabled: true,
            windowGap: 12,
            menuVisibility: MenuVisibility(
                showCopyPath: true,
                showNewFile: true,
                showOCR: false,
                showMoreCopy: false,
                showOpenWith: true,
                showWindowArrange: true
            )
        )
        let encodedPrefs = try! JSONEncoder().encode(customPrefs)
        let decodedPrefs = try! JSONDecoder().decode(UserPreferences.self, from: encodedPrefs)
        expect(decodedPrefs.effectiveWindowGap == 12, "decoded windowGap == 12")
        expect(decodedPrefs.effectiveMenuVisibility.showOCR == false, "decoded showOCR == false")
        expect(UserPreferences(windowGap: 99).effectiveWindowGap == 24, "clamp oversized gap to 24")

        // 11. UpdateChecker 语义化版本号对比测试
        expect(UpdateChecker.isVersion("v1.1.0", newerThan: "1.0.0"), "v1.1.0 > 1.0.0")
        expect(UpdateChecker.isVersion("1.10.0", newerThan: "1.2.0"), "1.10.0 > 1.2.0")
        expect(!UpdateChecker.isVersion("v1.1.0", newerThan: "1.1.0"), "v1.1.0 == 1.1.0")
        expect(!UpdateChecker.isVersion("1.0.9", newerThan: "1.1.0"), "1.0.9 < 1.1.0")

        // 12. 隐藏文件偏好解析与旧版 MenuVisibility JSON 向后兼容测试
        expect(FinderHiddenFilesHelper.parsePreferenceValue(true) == true, "parse bool true")
        expect(FinderHiddenFilesHelper.parsePreferenceValue(false) == false, "parse bool false")
        expect(FinderHiddenFilesHelper.parsePreferenceValue("YES") == true, "parse YES")
        expect(FinderHiddenFilesHelper.parsePreferenceValue("0") == false, "parse 0")
        expect(FinderHiddenFilesHelper.parsePreferenceValue(nil) == nil, "parse nil")
        let legacyMenuJSON = """
        {"showCopyPath":true,"showNewFile":true,"showOCR":false,"showMoreCopy":true,"showOpenWith":true,"showWindowArrange":false}
        """.data(using: .utf8)!
        let decodedLegacyMenu = try! JSONDecoder().decode(MenuVisibility.self, from: legacyMenuJSON)
        expect(decodedLegacyMenu.showOCR == false, "legacy decode keeps showOCR")
        expect(decodedLegacyMenu.showToggleHiddenFiles == true, "legacy decode defaults showToggleHiddenFiles to true")
        expect(decodedLegacyMenu.showAIAssistant == true, "legacy decode defaults showAIAssistant to true")
        expect(decodedLegacyMenu.showFileInspector == true, "legacy decode defaults showFileInspector to true")

        // 13. BYOK AI 配置、本机 CLI 模式、URL 规范化、SSE 解析与批量智能重命名安全清洗测试
        expect(!AIConfig.default.isReady, "default AIConfig is disabled")
        expect(AIProviderPreset.deepseek.defaultModel == "deepseek-flash", "DeepSeek defaults to latest deepseek-flash")
        let ollamaReady = AIConfig(enabled: true, mode: .api, preset: .ollama, baseURL: "http://localhost:11434/v1", model: "qwen3:8b", hasAPIKey: false)
        expect(ollamaReady.isReady, "Ollama does not require API key")
        let deepseekNoKey = AIConfig(enabled: true, mode: .api, preset: .deepseek, baseURL: "https://api.deepseek.com", model: "deepseek-flash", hasAPIKey: false)
        expect(!deepseekNoKey.isReady, "DeepSeek requires API key")
        let deepseekReady = AIConfig(enabled: true, mode: .api, preset: .deepseek, baseURL: "https://api.deepseek.com", model: "deepseek-flash", hasAPIKey: true)
        expect(deepseekReady.isReady, "DeepSeek ready with API key")
        let cliNoPath = AIConfig(enabled: true, mode: .localCLI, localCLI: .agy, localCLIPath: nil)
        expect(!cliNoPath.isReady, "local CLI needs detected path")
        let cliReady = AIConfig(enabled: true, mode: .localCLI, localCLI: .agy, localCLIPath: "/opt/homebrew/bin/agy")
        expect(cliReady.isReady && cliReady.activeDisplayName == "Antigravity (agy)", "local CLI agy ready without API key")

        expect(AIClient.resolveChatCompletionsURL(from: "https://api.deepseek.com")?.absoluteString == "https://api.deepseek.com/v1/chat/completions", "bare domain appends /v1/chat/completions")
        expect(AIClient.resolveChatCompletionsURL(from: "https://api.deepseek.com/v1/")?.absoluteString == "https://api.deepseek.com/v1/chat/completions", "/v1/ appends /chat/completions")
        expect(AIClient.resolveChatCompletionsURL(from: "https://ark.cn-beijing.volces.com/api/v3")?.absoluteString == "https://ark.cn-beijing.volces.com/api/v3/chat/completions", "ark /api/v3 appends /chat/completions")
        expect(AIClient.resolveChatCompletionsURL(from: "https://generativelanguage.googleapis.com/v1beta/openai")?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", "gemini openai compat appends /chat/completions")
        expect(AIClient.resolveChatCompletionsURL(from: "https://example.com/v1/chat/completions")?.absoluteString == "https://example.com/v1/chat/completions", "full endpoint kept as-is")
        expect(AIClient.resolveChatCompletionsURL(from: "not-a-url") == nil, "invalid URL rejected")

        let sseChunk = #"data: {"choices":[{"delta":{"content":"你好"}}]}"#
        let parsedSSE = AIClient.parseSSELine(sseChunk)
        expect(parsedSSE.delta == "你好" && !parsedSSE.done, "SSE delta parsed")
        expect(AIClient.parseSSELine("data: [DONE]").done, "SSE [DONE] parsed")

        let rawRenameJSON = """
        ```json
        ["2026-12_滴滴发票_48元.pdf", "报错/截图:测试", "../evil.txt"]
        ```
        """
        let renamed = AIClient.parseBatchRenameSuggestions(
            from: rawRenameJSON,
            originalNames: ["12345.pdf", "IMG_001.png", "note.txt"]
        )
        expect(renamed.count == 3, "batch rename preserves count")
        expect(renamed[0] == "2026-12_滴滴发票_48元.pdf", "valid suggested name kept")
        expect(renamed[1].hasSuffix(".png") && !renamed[1].contains("/") && !renamed[1].contains(":"), "illegal chars sanitized & ext preserved")
        expect(renamed[2] == "note.txt" || (!renamed[2].contains("/") && !renamed[2].contains("..") && renamed[2].hasSuffix(".txt")), "path traversal sanitized")

        // 14. 文件详情 SHA-256 / MD5 真实流式哈希计算校验
        let hashFile = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sparkdot_hash_test_\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: hashFile) }
        try! "SparkDot".data(using: .utf8)!.write(to: hashFile)
        expect(FileInspectorWindowController.computeSHA256(for: hashFile)?.count == 64, "SHA-256 length == 64")
        expect(FileInspectorWindowController.computeMD5(for: hashFile)?.count == 32, "MD5 length == 32")
        expect(FileInspectorWindowController.fileSizeBytes(of: hashFile) == 8, "fileSizeBytes == 8")

        // 15. 免 Key 极速翻译语言判定与响应解析测试
        expect(FastTranslator.isMostlyChinese("这是一段中文说明 hello"), "detects mostly Chinese")
        expect(!FastTranslator.isMostlyChinese("Hello world, fast translation test"), "detects mostly English")
        let mockGTX = #"[[["你好世界\n","Hello world\n",null,null,10],["第二行","Second line",null,null,10]]]"#.data(using: .utf8)!
        let parsedGTX = FastTranslator.parseGoogleGTXResponse(mockGTX)
        expect(parsedGTX == "你好世界\n第二行", "parseGoogleGTXResponse concatenates segments")
        let aligned = FastTranslator.alignTranslatedLines("你好世界\n第二行", expectedCount: 2, fallbackOriginals: ["A", "B"])
        expect(aligned == ["你好世界", "第二行"], "alignTranslatedLines maps 1:1")

        // 16. 国际化 AppLanguage 编解码兼容 + AI 多轮追问请求构造测试
        let emptyDecodedPrefs = try! JSONDecoder().decode(UserPreferences.self, from: "{\"customApps\":[]}".data(using: .utf8)!)
        expect(emptyDecodedPrefs.effectiveAppLanguage == .system, "default appLanguage falls back to .system")
        var enPrefs = UserPreferences()
        enPrefs.appLanguage = .en
        let roundTripPrefs = try! JSONDecoder().decode(UserPreferences.self, from: try! JSONEncoder().encode(enPrefs))
        expect(roundTripPrefs.effectiveAppLanguage == .en, "appLanguage .en round-trip")

        let multiReq = try! AIClient.buildMultiTurnRequest(
            config: deepseekReady,
            apiKey: "sk-test",
            systemPrompt: "You are helpful.",
            messages: [
                AIChatMessage(role: "user", text: "What is this error?", imageDataURI: nil),
                AIChatMessage(role: "assistant", text: "It is a timeout error.", imageDataURI: nil),
                AIChatMessage(role: "user", text: "How do I fix it?", imageDataURI: nil)
            ],
            stream: true,
            maxTokens: 1024
        )
        if let body = multiReq.httpBody,
           let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let msgs = obj["messages"] as? [[String: Any]] {
            expect(msgs.count == 4, "multi-turn payload has system + 3 messages")
        } else {
            expect(false, "multi-turn payload json decodable")
        }

        // 17. 原生 Markdown 富文本渲染测试（标题、粗体、行内代码、代码块与列表）
        let mdSample = """
        ### 根因分析
        - 请检查 **代理设置** 与 `HTTP_PROXY`
        ```bash
        echo "ok"
        ```
        """
        let renderedMD = MarkdownLiteRenderer.render(mdSample).string
        expect(renderedMD.contains("根因分析") && !renderedMD.contains("###"), "heading hashes stripped")
        expect(renderedMD.contains("• 请检查 代理设置") && !renderedMD.contains("**"), "bold markers stripped & bullet formatted")
        expect(renderedMD.contains("HTTP_PROXY") && !renderedMD.contains("`"), "inline code & fences stripped")
        expect(renderedMD.contains("echo \"ok\""), "code block content preserved")

        // 18. IPC 随机鉴权令牌校验 + 提字自动复制默认关闭测试
        let tok = IPCAuthToken.ensureToken()
        expect(tok.count >= 64, "ipc auth token has >= 64 hex chars")
        expect(IPCAuthToken.isValid(tok), "ipc auth token validates exact match")
        expect(!IPCAuthToken.isValid(nil), "ipc auth rejects nil token")
        expect(!IPCAuthToken.isValid(""), "ipc auth rejects empty token")
        expect(!IPCAuthToken.isValid(String(tok.dropLast()) + (tok.hasSuffix("a") ? "b" : "a")), "ipc auth rejects tampered token")
        if let actionURL = FileCreationHelper.makeActionURL(action: "copy-path", queryItems: [URLQueryItem(name: "path", value: "/tmp/a.txt")]),
           let comps = URLComponents(url: actionURL, resolvingAgainstBaseURL: false) {
            let embedded = comps.queryItems?.first(where: { $0.name == "token" })?.value
            expect(embedded == tok, "makeActionURL automatically embeds shared token")
        } else {
            expect(false, "makeActionURL produces valid URL")
        }
        expect(!emptyDecodedPrefs.effectiveAutoCopyOCRResult, "autoCopyOCRResult defaults to false")
        var ocrAutoPrefs = UserPreferences()
        ocrAutoPrefs.autoCopyOCRResult = true
        let decodedOCRAuto = try! JSONDecoder().decode(UserPreferences.self, from: try! JSONEncoder().encode(ocrAutoPrefs))
        expect(decodedOCRAuto.effectiveAutoCopyOCRResult, "autoCopyOCRResult round-trip true")
        // 自定义快捷键：老设置兼容、录制保存、关闭、规则校验
        let ctrlCmdA = HotkeyCombo(keyCode: 0, modifiers: HotkeyCombo.control | HotkeyCombo.command)
        let ctrlCmdS = HotkeyCombo(keyCode: 1, modifiers: HotkeyCombo.control | HotkeyCombo.command)
        let optS = HotkeyCombo(keyCode: 1, modifiers: HotkeyCombo.option)
        let optD = HotkeyCombo(keyCode: 2, modifiers: HotkeyCombo.option)
        expect(emptyDecodedPrefs.effectiveHotkey(.capture) == ctrlCmdA, "default capture is ⌃⌘A")
        expect(emptyDecodedPrefs.effectiveHotkey(.ocr) == ctrlCmdS, "default OCR is ⌃⌘S")
        expect(emptyDecodedPrefs.effectiveOCRCopyOnly, "ocrCopyOnly defaults to true")
        let legacyOptS = try! JSONDecoder().decode(UserPreferences.self, from: "{\"customApps\":[],\"captureShortcut\":\"optionS\"}".data(using: .utf8)!)
        expect(legacyOptS.effectiveHotkey(.capture)?.displayString == "⌥S", "legacy ⌥S preset carried over")
        let legacyOff = try! JSONDecoder().decode(UserPreferences.self, from: "{\"customApps\":[],\"captureShortcut\":\"disabled\"}".data(using: .utf8)!)
        expect(legacyOff.effectiveHotkey(.capture) == nil, "legacy disabled capture stays off")
        expect(legacyOff.effectiveHotkey(.ocr) == nil, "legacy disabled also keeps OCR off, like the old version")
        expect(legacyOff.effectiveHotkey(.translate) == nil, "legacy disabled also keeps translate off")
        var legacyOffEdit = legacyOff
        legacyOffEdit.setHotkey(optD, for: .capture)
        expect(legacyOffEdit.effectiveHotkey(.capture) == optD, "legacy off then record capture works")
        expect(legacyOffEdit.effectiveHotkey(.ocr) == nil, "recording capture does not re-enable OCR")
        legacyOffEdit.resetHotkey(.ocr)
        expect(legacyOffEdit.effectiveHotkey(.ocr) == ctrlCmdS, "reset OCR after legacy off restores ⌃⌘S")
        expect(legacyOffEdit.effectiveHotkey(.translate) == nil, "resetting OCR leaves translate off")
        var legacyOffResetCap = legacyOff
        legacyOffResetCap.resetHotkey(.capture)
        expect(legacyOffResetCap.effectiveHotkey(.capture) == ctrlCmdA, "reset capture after legacy off gives ⌃⌘A")
        expect(legacyOffResetCap.effectiveHotkey(.ocr) == nil, "reset capture does not re-enable OCR")
        var legacyOptSEdit = legacyOptS
        legacyOptSEdit.setHotkey(optD, for: .ocr)
        expect(legacyOptSEdit.effectiveHotkey(.capture)?.displayString == "⌥S", "editing OCR keeps legacy ⌥S capture")
        var hkPrefs = UserPreferences()
        hkPrefs.setHotkey(optD, for: .ocr)
        hkPrefs.setHotkey(nil, for: .translate)
        hkPrefs.ocrCopyOnly = false
        let hkDecoded = try! JSONDecoder().decode(UserPreferences.self, from: try! JSONEncoder().encode(hkPrefs))
        expect(hkDecoded.effectiveHotkey(.ocr) == optD, "custom OCR hotkey round-trip ⌥D")
        expect(hkDecoded.effectiveHotkey(.translate) == nil, "turned-off translate hotkey round-trip")
        expect(hkDecoded.effectiveHotkeys.count == 2, "effectiveHotkeys skips turned-off ones")
        expect(!hkDecoded.effectiveOCRCopyOnly, "ocrCopyOnly round-trip false")
        var resetPrefs = hkDecoded
        resetPrefs.resetHotkey(.ocr)
        expect(resetPrefs.effectiveHotkey(.ocr) == ctrlCmdS, "reset OCR hotkey back to ⌃⌘S")
        var resetCapture = legacyOptS
        resetCapture.resetHotkey(.capture)
        expect(resetCapture.effectiveHotkey(.capture) == ctrlCmdA, "reset capture clears legacy preset to ⌃⌘A")
        expect(ctrlCmdS.displayString == "⌃⌘S", "display ⌃⌘S")
        expect(HotkeyCombo(keyCode: 1, modifiers: HotkeyCombo.command | HotkeyCombo.shift | HotkeyCombo.option | HotkeyCombo.control).displayString == "⌃⌥⇧⌘S", "modifier order ⌃⌥⇧⌘")
        expect(HotkeyCombo(keyCode: 96, modifiers: 0).displayString == "F5", "display F5")
        expect(optD.menuKeyEquivalent == "d", "menu key equivalent lowercase letter")
        let others: [HotkeyAction: HotkeyCombo] = [.capture: ctrlCmdA, .translate: HotkeyAction.translate.defaultCombo]
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 2, modifiers: 0), for: .ocr, others: others) == .needsModifier, "plain letter rejected")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 2, modifiers: HotkeyCombo.shift), for: .ocr, others: others) == .needsModifier, "shift+letter rejected")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 96, modifiers: 0), for: .ocr, others: others) == nil, "bare F5 allowed")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 8, modifiers: HotkeyCombo.command), for: .ocr, others: others) == .systemReserved, "⌘C rejected")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 21, modifiers: HotkeyCombo.shift | HotkeyCombo.command), for: .ocr, others: others) == .systemReserved, "⇧⌘4 rejected")
        expect(HotkeyRules.validate(HotkeyRules.settingsCombo, for: .ocr, others: others) == .usedBySettingsShortcut, "⌃⌥, rejected")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 8, modifiers: HotkeyCombo.control | HotkeyCombo.option), for: .ocr, others: others) == .usedByWindowHotkeys, "⌃⌥C window hotkey rejected")
        expect(HotkeyRules.validate(ctrlCmdA, for: .ocr, others: others) == .usedByOtherAction(.capture), "duplicate of capture rejected")
        expect(HotkeyRules.validate(optS, for: .ocr, others: others) == nil, "⌥S accepted for OCR")
        expect(HotkeyRules.validate(optD, for: .ocr, others: others) == nil, "⌥D accepted")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 51, modifiers: HotkeyCombo.option), for: .ocr, others: others) == .textEditing, "⌥⌫ rejected")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 123, modifiers: HotkeyCombo.option), for: .ocr, others: others) == .textEditing, "⌥← rejected")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 124, modifiers: HotkeyCombo.option | HotkeyCombo.shift), for: .ocr, others: others) == .textEditing, "⇧⌥→ rejected")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 126, modifiers: HotkeyCombo.option), for: .ocr, others: others) == .textEditing, "⌥↑ rejected")
        expect(HotkeyRules.validate(HotkeyCombo(keyCode: 123, modifiers: HotkeyCombo.option | HotkeyCombo.command), for: .ocr, others: others) == nil, "⌥⌘← still allowed")
        expect(HotkeyRules.validate(ctrlCmdS, for: .ocr, others: others) == nil, "default ⌃⌘S accepted")
        for action in HotkeyAction.allCases {
            var rest = Dictionary(uniqueKeysWithValues: HotkeyAction.allCases.map { ($0, $0.defaultCombo) })
            rest[action] = nil
            expect(HotkeyRules.validate(action.defaultCombo, for: action, others: rest) == nil, "default \(action.rawValue) passes its own rules")
        }

        // 19. 老用户平滑迁移测试（MenuSpark → SparkDot）：偏好、模板、隐藏状态、0600 密钥与 LaunchAgent，且保留旧目录
        let migRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("sparkdot_mig_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: migRoot) }
        let oldSup = migRoot.appendingPathComponent("oldSupport", isDirectory: true)
        let newSup = migRoot.appendingPathComponent("newSupport", isDirectory: true)
        let oldPriv = migRoot.appendingPathComponent("oldPrivate", isDirectory: true)
        let newPriv = migRoot.appendingPathComponent("newPrivate", isDirectory: true)
        let agentsDir = migRoot.appendingPathComponent("LaunchAgents", isDirectory: true)
        let oldAgent = agentsDir.appendingPathComponent("io.github.menuspark.MenuSpark.plist")
        let newAgent = agentsDir.appendingPathComponent("io.github.leeue14.SparkDot.plist")
        try! FileManager.default.createDirectory(at: oldSup.appendingPathComponent("Templates", isDirectory: true), withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: oldPriv, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        try! "{\"appLanguage\":\"en\"}".data(using: .utf8)!.write(to: oldSup.appendingPathComponent("preferences.json"))
        try! "{\"showHidden\":true}".data(using: .utf8)!.write(to: oldSup.appendingPathComponent("hidden_files_state.json"))
        try! "print('hi')\n".data(using: .utf8)!.write(to: oldSup.appendingPathComponent("Templates/demo.py"))
        try! "sk-legacy-secret-123".data(using: .utf8)!.write(to: oldPriv.appendingPathComponent("ai_api_key.secret"))
        try! "<plist/>".data(using: .utf8)!.write(to: oldAgent)

        let migSummary = LegacyMigrationHelper.migrateFromMenuSparkIfNeeded(
            sourceSupportDir: oldSup,
            targetSupportDir: newSup,
            sourcePrivateDir: oldPriv,
            targetPrivateDir: newPriv,
            legacyLaunchAgent: oldAgent,
            newLaunchAgent: newAgent,
            newExecutablePath: "/Applications/SparkDot.app/Contents/MacOS/SparkDot"
        )
        expect(migSummary.migratedPreferences, "migrates preferences.json")
        expect(migSummary.migratedHiddenState, "migrates hidden_files_state.json")
        expect(migSummary.migratedTemplatesCount == 1, "migrates Templates count == 1")
        expect(migSummary.migratedAPIKey, "migrates ai_api_key.secret")
        expect(migSummary.migratedLaunchAgent, "migrates LaunchAgent plist")
        expect(FileManager.default.fileExists(atPath: oldSup.appendingPathComponent("preferences.json").path), "preserves legacy support directory")
        expect(FileManager.default.fileExists(atPath: oldPriv.appendingPathComponent("ai_api_key.secret").path), "preserves legacy private key file")
        expect(!FileManager.default.fileExists(atPath: oldAgent.path), "removes legacy LaunchAgent plist")
        expect(FileManager.default.fileExists(atPath: newAgent.path), "creates new SparkDot LaunchAgent plist")
        let migratedKey = try? String(contentsOf: newPriv.appendingPathComponent("ai_api_key.secret"), encoding: .utf8)
        expect(migratedKey == "sk-legacy-secret-123", "migrated API key matches exact content")
        let keyPerms = (try? FileManager.default.attributesOfItem(atPath: newPriv.appendingPathComponent("ai_api_key.secret").path)[.posixPermissions] as? Int) ?? 0
        expect((keyPerms & 0o777) == 0o600, "migrated API key keeps 0600 permissions")
        let migSecond = LegacyMigrationHelper.migrateFromMenuSparkIfNeeded(
            sourceSupportDir: oldSup,
            targetSupportDir: newSup,
            sourcePrivateDir: oldPriv,
            targetPrivateDir: newPriv,
            legacyLaunchAgent: oldAgent,
            newLaunchAgent: newAgent,
            newExecutablePath: "/Applications/SparkDot.app/Contents/MacOS/SparkDot"
        )
        expect(migSecond == LegacyMigrationHelper.MigrationSummary(), "migration is idempotent on second launch")

        // 20. 自更新 SHA256SUMS 解析与文件流式校验测试
        let sampleSums = """
        3b8a85056c8a15ebde774f6601358e15ab88b7d37a1c72d066923dacbe2d3ee4  SparkDot-v1.3.0-universal.dmg
        5336030ad6fa8a8160155e74dc975ccae940b909151804628e023c536de7697b *SparkDot-v1.3.0-universal.zip
        """
        expect(
            UpdateChecker.parseExpectedSHA256(from: sampleSums, fileName: "SparkDot-v1.3.0-universal.zip") == "5336030ad6fa8a8160155e74dc975ccae940b909151804628e023c536de7697b",
            "parseExpectedSHA256 matches zip entry with leading star"
        )
        expect(
            UpdateChecker.parseExpectedSHA256(from: sampleSums, fileName: "SparkDot-v1.3.0-universal.dmg") == "3b8a85056c8a15ebde774f6601358e15ab88b7d37a1c72d066923dacbe2d3ee4",
            "parseExpectedSHA256 matches dmg entry"
        )
        expect(UpdateChecker.parseExpectedSHA256(from: sampleSums, fileName: "missing.zip") == nil, "parseExpectedSHA256 returns nil on missing file")
        expect(UpdateChecker.computeFileSHA256(at: hashFile)?.count == 64, "UpdateChecker.computeFileSHA256 computes 64-char sha256")

        // 21. 长文本翻译自动分块与 POST 表单编码测试（彻底消除 480 字截断）
        let longBlocks = (1...25).map { "Line \($0): An electric vehicle stores electrical energy in a rechargeable battery pack." }
        let gtxChunks = FastTranslator.splitIntoChunks(longBlocks, maxChars: 1600, maxItems: 22)
        expect(gtxChunks.count == 2, "25 long lines split into 2 GTX chunks")
        expect(gtxChunks[0].startIndex == 0 && gtxChunks[0].blocks.count <= 22, "first chunk starts at 0 within limit")
        expect(gtxChunks.reduce(0) { $0 + $1.blocks.count } == longBlocks.count, "all blocks preserved across chunks")
        let mmChunks = FastTranslator.splitIntoChunks(longBlocks, maxChars: 420, maxItems: 6)
        expect(mmChunks.count >= 5, "MyMemory splits long text into <=420 char chunks")
        expect(mmChunks.reduce(0) { $0 + $1.blocks.count } == longBlocks.count, "MyMemory chunks lose 0 blocks")
        let superLong = String(repeating: "Electric vehicles require less routine maintenance. ", count: 25)
        let splitParts = FastTranslator.splitLongText(superLong, maxChars: 420)
        expect(splitParts.count >= 3 && splitParts.allSatisfy { $0.count <= 420 }, "splitLongText bounds every segment <= 420 chars")
        let encoded = FastTranslator.formURLEncoded("a+b&c=d\ne")
        expect(!encoded.contains("+") && !encoded.contains("&") && !encoded.contains("\n"), "formURLEncoded escapes +, &, and newline")

        // 22. 自动更新签名证书锚点解析与 Homebrew Cask 识别测试
        let drSelfSigned = #"designated => identifier "io.github.leeue14.SparkDot" and certificate root = H"e6461ec922d9cc7082450f88a3698ed366dbd2d4""#
        expect(
            UpdateChecker.extractCertificateAnchor(from: drSelfSigned) == "e6461ec922d9cc7082450f88a3698ed366dbd2d4",
            "extracts self-signed certificate root hash"
        )
        let drAppleDev = #"designated => identifier "io.github.leeue14.SparkDot" and certificate leaf[subject.OU] = "AB12CD34EF""#
        expect(
            UpdateChecker.extractCertificateAnchor(from: drAppleDev) == "ab12cd34ef",
            "extracts Apple Developer subject.OU"
        )
        let drAdHoc = #"designated => cdhash H"11223344556677889900aabbccddeeff00112233""#
        expect(UpdateChecker.extractCertificateAnchor(from: drAdHoc) == nil, "ad-hoc cdhash returns nil certificate anchor")

        let fakeBrewDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sparkdot_brew_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeBrewDir) }
        expect(!UpdateChecker.isManagedByHomebrew(caskroomDirs: [fakeBrewDir.path]), "missing caskroom returns false")
        try! FileManager.default.createDirectory(at: fakeBrewDir, withIntermediateDirectories: true)
        expect(UpdateChecker.isManagedByHomebrew(caskroomDirs: [fakeBrewDir.path]), "existing caskroom returns true")

        // 23. 更新弹窗纯文本清洗测试（去掉 ##、**、反引号、代码块，列表转为 “· ”）
        let rawMD = """
        ## 闪点 · SparkDot v1.3.2
        ### 本次更新内容
        - **安全升级**：校验 `SHA-256` 与同源证书
        - 去掉了 [冗余说明](https://example.com)
        ```bash
        brew upgrade --cask leeue14/tap/sparkdot
        ```
        ---
        ### English Summary
        - **Cert-Pinned**: verifies `SHA-256`
        """
        let cleanZH = UpdateChecker.plainTextReleaseNotes(from: rawMD, isEnglish: false)
        expect(!cleanZH.contains("##") && !cleanZH.contains("**") && !cleanZH.contains("`"), "ZH release notes strip markdown syntax")
        expect(cleanZH.contains("· 安全升级：校验 SHA-256") && cleanZH.contains("· 去掉了 冗余说明"), "ZH release notes format bullets and strip links")
        expect(!cleanZH.contains("brew upgrade"), "ZH release notes skip fenced code blocks")
        let cleanEN = UpdateChecker.plainTextReleaseNotes(from: rawMD, isEnglish: true)
        expect(cleanEN.contains("· Cert-Pinned: verifies SHA-256") && !cleanEN.contains("**"), "EN release notes select English section")

        // 24. 「在此处打开」默认精选（1 终端 + 1 编辑器）与最多 5 项上限测试
        let openWithTools: [ExternalTool] = [
            ExternalTool(id: "cmux", name: "cmux", category: .terminal, kind: .app, targetPath: "/Applications/cmux.app", sfSymbol: "terminal"),
            ExternalTool(id: "terminal", name: "Terminal", category: .terminal, kind: .app, targetPath: "/System/Applications/Utilities/Terminal.app", sfSymbol: "terminal"),
            ExternalTool(id: "cli-claude", name: "Claude Code", category: .aiCLI, kind: .terminalCLI, targetPath: "/usr/local/bin/claude", sfSymbol: "wand.and.stars", cliCommand: "/usr/local/bin/claude"),
            ExternalTool(id: "cursor", name: "Cursor", category: .editor, kind: .app, targetPath: "/Applications/Cursor.app", sfSymbol: "chevron.left.forwardslash.chevron.right"),
            ExternalTool(id: "vscode", name: "VS Code", category: .editor, kind: .app, targetPath: "/Applications/Visual Studio Code.app", sfSymbol: "chevron.left.forwardslash.chevron.right"),
            ExternalTool(id: "idea", name: "IntelliJ IDEA", category: .editor, kind: .app, targetPath: "/Applications/IntelliJ IDEA.app", sfSymbol: "chevron.left.forwardslash.chevron.right"),
            ExternalTool(id: "obsidian", name: "Obsidian", category: .editor, kind: .app, targetPath: "/Applications/Obsidian.app", sfSymbol: "book.closed")
        ]
        let defaultOpenWith = ExternalToolManager.resolveMenuOpenWithTools(from: openWithTools, preferences: .empty)
        expect(defaultOpenWith.count == 2, "default Open With selects 1 terminal + 1 editor")
        expect(defaultOpenWith.contains(where: { $0.category == .terminal }) && defaultOpenWith.contains(where: { $0.category == .editor }), "default Open With has both terminal and editor")
        var capPrefs = UserPreferences.empty
        capPrefs.enabledOpenWithToolIDs = openWithTools.map(\.id)
        let cappedOpenWith = ExternalToolManager.resolveMenuOpenWithTools(from: openWithTools, preferences: capPrefs)
        expect(cappedOpenWith.count == 5, "Open With caps explicit selections at 5 tools")
        capPrefs.enabledOpenWithToolIDs = []
        expect(ExternalToolManager.resolveMenuOpenWithTools(from: openWithTools, preferences: capPrefs).isEmpty, "Open With respects empty explicit selection")

        // 24b. 默认编辑器按常用程度挑（Antigravity 排在 VS Code、Cursor 后面）；老用户升级保留终端、AI 命令行和编辑器
        let toolsWithAntigravity = [ExternalTool(id: "antigravity", name: "Antigravity", category: .editor, kind: .app, targetPath: "/Applications/Antigravity.app", sfSymbol: "sparkles")] + openWithTools
        let defaultEditorIDs = ExternalToolManager.defaultSelectedOpenWithToolIDs(from: toolsWithAntigravity, preferences: .empty)
        expect(defaultEditorIDs.contains("vscode") && !defaultEditorIDs.contains("antigravity"), "default editor prefers VS Code over Antigravity")
        let manyTerminals = [
            ExternalTool(id: "orcaterm", name: "OrcaTerm", category: .terminal, kind: .app, targetPath: "/Applications/OrcaTerm.app", sfSymbol: "terminal"),
            ExternalTool(id: "xterminal", name: "XTerminal", category: .terminal, kind: .app, targetPath: "/Applications/XTerminal.app", sfSymbol: "terminal")
        ] + toolsWithAntigravity
        let upgradeIDs = ExternalToolManager.legacyUpgradeOpenWithToolIDs(from: manyTerminals, preferences: .empty)
        expect(upgradeIDs.count == 5, "upgrade migration selects 5 tools")
        let upgradeTools = manyTerminals.filter { upgradeIDs.contains($0.id) }
        expect(upgradeTools.contains(where: { $0.category == .terminal })
               && upgradeTools.contains(where: { $0.category == .aiCLI })
               && upgradeTools.filter({ $0.category == .editor }).count >= 2, "upgrade migration keeps terminal, AI CLI and editors")
        expect(Set(ExternalToolManager.legacyUpgradeOpenWithToolIDs(from: Array(openWithTools.prefix(3)), preferences: .empty)) == Set(["cmux", "terminal", "cli-claude"]), "upgrade migration keeps everything when 5 or fewer tools")

        // 25. 大小与详情：统一 1 位小数与零值项省略测试
        expect(FileInspectorWindowController.formatByteCount(1_000_000) == "1.0 MB", "1,000,000 bytes formats with 1 decimal place as 1.0 MB")
        expect(FileInspectorWindowController.formatByteCount(31_500_000) == "31.5 MB", "31.5 MB keeps 1 decimal place")
        expect(FileInspectorWindowController.formatCountSummary(files: 3, dirs: 0) == "3 个文件" || FileInspectorWindowController.formatCountSummary(files: 3, dirs: 0) == "3 files", "zero folder count omitted")
        expect(!FileInspectorWindowController.formatCountSummary(files: 3, dirs: 0).contains("0"), "summary contains no 0 item")

        // 26. Office / iWork 空白模板配置、新旧 Bundle ID 兼容与开关默认值测试
        expect(OfficeTemplateKind.officeCases == [.docx, .xlsx, .pptx], "office template cases are docx, xlsx, pptx")
        expect(OfficeTemplateKind.iWorkCases == [.pages, .numbers, .key], "iWork template cases are pages, numbers, key")
        expect(UserPreferences.empty.effectiveShowIWorkTemplates == false, "iWork templates default to off")
        expect(OfficeTemplateKind.docx.templateFileName == "Blank.docx" && OfficeTemplateKind.pptx.templateFileName == "Blank.pptx", "template filenames match")
        expect(OfficeTemplateKind.numbers.iWorkBundleIDs == ["com.apple.Numbers", "com.apple.iWork.Numbers"], "Numbers checks new Creator Studio ID then legacy ID")
        expect(OfficeTemplateKind.pages.iWorkBundleIDs == ["com.apple.Pages", "com.apple.iWork.Pages"], "Pages checks new then legacy ID")
        expect(OfficeTemplateKind.key.iWorkBundleIDs == ["com.apple.Keynote", "com.apple.iWork.Keynote"], "Keynote checks new then legacy ID")
        expect(OfficeTemplateKind.docx.iWorkBundleIDs.isEmpty, "Office templates have no iWork bundle IDs")
        let newIWork = OfficeTemplateKind.numbers.resolveInstalledIWorkApp { bid in
            bid == "com.apple.Numbers" ? URL(fileURLWithPath: "/Applications/Numbers Creator Studio.app") : nil
        }
        expect(newIWork?.bundleID == "com.apple.Numbers", "Creator Studio v16 Numbers resolved")
        let legacyIWork = OfficeTemplateKind.pages.resolveInstalledIWorkApp { bid in
            bid == "com.apple.iWork.Pages" ? URL(fileURLWithPath: "/Applications/Pages.app") : nil
        }
        expect(legacyIWork?.bundleID == "com.apple.iWork.Pages", "Legacy iWork Pages fallback resolved")
        let missingIWork = OfficeTemplateKind.key.resolveInstalledIWorkApp { _ in nil }
        expect(missingIWork == nil, "Uninstalled Keynote resolves to nil")

        // 27. 常用文件夹（Favorite Folders）数据管理、排序、去重与安全移动/复制测试
        expect(MenuVisibility.allEnabled.showFavoriteFolders == true, "showFavoriteFolders defaults to true")
        expect(UserPreferences.empty.effectiveFavoriteFolders.isEmpty, "default favoriteFolders is empty")
        if let legacyVisData = "{\"showCopyPath\":true}".data(using: .utf8),
           let decodedVis = try? JSONDecoder().decode(MenuVisibility.self, from: legacyVisData) {
            expect(decodedVis.showFavoriteFolders == true, "legacy MenuVisibility decodes showFavoriteFolders as true")
        } else {
            expect(false, "decode legacy MenuVisibility")
        }

        var favList: [FavoriteFolderEntry] = []
        let add1 = FavoriteFolderManager.addFolder(path: "/tmp/projA/src/", to: &favList)
        let addDup = FavoriteFolderManager.addFolder(path: "/tmp/projA/src", to: &favList)
        let add2 = FavoriteFolderManager.addFolder(path: "/tmp/projB/src", to: &favList)
        expect(add1.added && !addDup.added && add2.added && favList.count == 2, "addFavorite deduplicates normalized paths")
        expect(FavoriteFolderManager.isFavorite("/tmp/projA/src///", in: favList), "isFavorite normalizes trailing slashes")
        expect(FavoriteFolderManager.displayTitle(for: favList[0], in: favList) == "src (projA)", "duplicate folder names disambiguated with parent")
        expect(FavoriteFolderManager.moveFolder(id: favList[1].id, offset: -1, in: &favList) && favList[0].path == "/tmp/projB/src", "moveFolder reorders correctly")
        expect(FavoriteFolderManager.removeFolder(path: "/tmp/projA/src", from: &favList) && favList.count == 1, "removeFolder removes matching entry")

        let favTmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("sparkdot_fav_test_\(UUID().uuidString)", isDirectory: true)
        let favSubDir = favTmpDir.appendingPathComponent("sub", isDirectory: true)
        try! FileManager.default.createDirectory(at: favSubDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: favTmpDir) }
        expect(!FavoriteFolderManager.canTransfer(sourceURL: favTmpDir, toDestinationDir: favSubDir, isMove: true).allowed, "blocks moving parent folder into its own subfolder")
        expect(!FavoriteFolderManager.canTransfer(sourceURL: favSubDir, toDestinationDir: favTmpDir, isMove: true).allowed, "skips moving item already inside destination folder")
        expect(FavoriteFolderManager.canTransfer(sourceURL: favSubDir, toDestinationDir: favTmpDir, isMove: false).allowed, "allows copying item into same folder with rename")

        let favExistingFile = favTmpDir.appendingPathComponent("note.md")
        try! "hi".data(using: .utf8)!.write(to: favExistingFile)
        let unique1 = FavoriteFolderManager.uniqueDestinationURL(in: favTmpDir, preferredName: "note.md")
        expect(unique1.lastPathComponent == "note (2).md", "uniqueDestinationURL appends (2) to avoid overwriting")

        // 28. 访达剪切队列、干净 ZIP 参数与冲突访达扩展解析测试
        expect(MenuVisibility.allEnabled.showCutAndMove == true && MenuVisibility.allEnabled.showCleanZip == true, "new menu switches default to true")
        if let legacyVisData2 = "{\"showCopyPath\":true}".data(using: .utf8),
           let decodedVis2 = try? JSONDecoder().decode(MenuVisibility.self, from: legacyVisData2) {
            expect(decodedVis2.showCutAndMove == true && decodedVis2.showCleanZip == true, "legacy MenuVisibility decodes cut & cleanZip as true")
        } else {
            expect(false, "decode legacy MenuVisibility for cut & cleanZip")
        }

        let cutFileURL = favTmpDir.appendingPathComponent("cut_buffer_test.json")
        let favSecondFile = favTmpDir.appendingPathComponent("note2.md")
        try! "hi2".data(using: .utf8)!.write(to: favSecondFile)
        FinderCutBuffer.save(paths: [favExistingFile.path, "/tmp/nonexistent_sparkdot_xyz"], to: cutFileURL, now: 1000)
        expect(FinderCutBuffer.loadValidPaths(from: cutFileURL, now: 1060) == [FavoriteFolderManager.normalizePath(favExistingFile.path)], "FinderCutBuffer returns only existing paths within TTL")
        expect(FinderCutBuffer.loadValidPaths(from: cutFileURL, now: 1000 + FinderCutBuffer.expirationSeconds + 1).isEmpty, "FinderCutBuffer expires after TTL")

        // 移动粘贴部分失败时：只保留失败项；若期间已被新剪切覆盖则不动新队列；全部成功才清空
        FinderCutBuffer.save(paths: [favExistingFile.path, favSecondFile.path], to: cutFileURL, now: 2000)
        FinderCutBuffer.reconcileAfterMove(expectedCreatedAt: 2000, remainingFailedPaths: [favSecondFile.path], at: cutFileURL)
        expect(FinderCutBuffer.loadValidPaths(from: cutFileURL, now: 2010) == [FavoriteFolderManager.normalizePath(favSecondFile.path)], "reconcileAfterMove retains only failed paths for retry")
        FinderCutBuffer.save(paths: [favExistingFile.path], to: cutFileURL, now: 3000)
        FinderCutBuffer.reconcileAfterMove(expectedCreatedAt: 2000, remainingFailedPaths: [], at: cutFileURL)
        expect(FinderCutBuffer.loadValidPaths(from: cutFileURL, now: 3010) == [FavoriteFolderManager.normalizePath(favExistingFile.path)], "stale reconcileAfterMove does not clobber newer cut queue")
        FinderCutBuffer.reconcileAfterMove(expectedCreatedAt: 3000, remainingFailedPaths: [], at: cutFileURL)
        expect(FinderCutBuffer.loadValidPaths(from: cutFileURL, now: 3010).isEmpty, "reconcileAfterMove clears queue when all items succeeded")

        FinderCutBuffer.clear(at: cutFileURL)
        expect(FinderCutBuffer.loadValidPaths(from: cutFileURL, now: 1060).isEmpty, "FinderCutBuffer clear removes file")

        expect(AppConfig.maxBatchActionFiles == 100, "maxBatchActionFiles constant is 100")
        expect(FavoriteFolderManager.directoryExists(atPath: favSubDir.path), "directoryExists returns true for real directory")
        expect(!FavoriteFolderManager.directoryExists(atPath: favExistingFile.path), "directoryExists returns false for regular file")
        expect(!FavoriteFolderManager.directoryExists(atPath: favTmpDir.appendingPathComponent("missing_dir").path), "directoryExists returns false for missing path")

        expect(CleanZipHelper.preferredArchiveBaseName(for: [favExistingFile]) == "note", "clean zip single file base name strips ext")
        expect(CleanZipHelper.preferredArchiveBaseName(for: [favSubDir]) == "sub", "clean zip single dir keeps dir name")
        let zipArgs = CleanZipHelper.zipArguments(outputZipPath: "/tmp/out.zip", relativeNames: ["-dash.txt", "a[1].txt", "dir"])
        expect(zipArgs.contains("./-dash.txt") && zipArgs.contains("./a[1].txt") && zipArgs.contains("./dir"), "clean zip prefixes relative paths with ./ to guard leading dash and brackets")
        expect(zipArgs.contains(".DS_Store") && zipArgs.contains("*/__MACOSX") && zipArgs.contains("*/__MACOSX/*"), "clean zip excludes .DS_Store and __MACOSX")

        // 28b. 跨目录打包 ZIP 规划测试（直接子目录放行、嵌套去重、共同父目录为主目录或高两层以上拒绝硬打）
        let fakeHome = "/Users/tester"
        let directChildPlan = CleanZipHelper.resolveBatchPlan(
            for: [URL(fileURLWithPath: "/Users/tester/proj/a.txt"), URL(fileURLWithPath: "/Users/tester/proj/sub/b.txt")],
            homeDirectoryPath: fakeHome
        )
        if case .ready(let dir, let rels, _) = directChildPlan {
            expect(dir.path == "/Users/tester/proj" && rels == ["a.txt", "sub/b.txt"], "direct subfolder multi-select zips cleanly from common parent")
        } else {
            expect(false, "expected .ready for direct subfolder multi-select")
        }

        let nestedPlan = CleanZipHelper.resolveBatchPlan(
            for: [URL(fileURLWithPath: "/Users/tester/proj/sub"), URL(fileURLWithPath: "/Users/tester/proj/sub/b.txt")],
            homeDirectoryPath: fakeHome
        )
        if case .ready(let dir, let rels, _) = nestedPlan {
            expect(dir.path == "/Users/tester/proj" && rels == ["sub"], "nested child pruned when parent dir is also selected")
        } else {
            expect(false, "expected .ready with pruned nested selection")
        }

        let homeCommonPlan = CleanZipHelper.resolveBatchPlan(
            for: [URL(fileURLWithPath: "/Users/tester/Desktop/a.txt"), URL(fileURLWithPath: "/Users/tester/Documents/b.txt")],
            homeDirectoryPath: fakeHome
        )
        expect(homeCommonPlan == .tooSpreadOut, "blocks zipping when common parent is user home directory")

        let tooDeepPlan = CleanZipHelper.resolveBatchPlan(
            for: [URL(fileURLWithPath: "/Users/tester/proj/a.txt"), URL(fileURLWithPath: "/Users/tester/proj/sub/deep/c.txt")],
            homeDirectoryPath: fakeHome
        )
        expect(tooDeepPlan == .tooSpreadOut, "blocks zipping when common parent is >= 2 levels above a selected file parent")

        // 29. OCR 正文与二维码分离策略测试（图文混合不污染正文，纯二维码图自动兜底）
        let sampleTextBlocks = [OCRTextBlock(text: "正文第一行", boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.5, height: 0.1))]
        let sampleQRBlocks = [OCRTextBlock(text: "https://leeue14.github.io/SparkDot/", boundingBox: CGRect(x: 0.7, y: 0.1, width: 0.2, height: 0.2))]
        let mixedOCR = LocalOCR.composePrimaryBlocks(textBlocks: sampleTextBlocks, barcodeBlocks: sampleQRBlocks)
        expect(!mixedOCR.isBarcodeOnly && mixedOCR.blocks.map(\.text) == ["正文第一行"], "mixed image keeps OCR text clean without appending QR payload")
        let qrOnlyOCR = LocalOCR.composePrimaryBlocks(textBlocks: [], barcodeBlocks: sampleQRBlocks)
        expect(qrOnlyOCR.isBarcodeOnly && qrOnlyOCR.blocks.map(\.text) == ["https://leeue14.github.io/SparkDot/"], "QR-only image falls back to barcode payload")
        expect(LocalOCR.extractFirstWebURL(from: "访问 https://leeue14.github.io/SparkDot/ 下载")?.host == "leeue14.github.io", "extractFirstWebURL extracts valid https URL")
        expect(LocalOCR.extractFirstWebURL(from: "javascript:alert(1)") == nil, "extractFirstWebURL ignores non-http schemes")

        // 30. 免 API 403 限流更新兜底解析测试（302 跳转提取 Tag、构造下载与校验地址、Atom XML 日志提取）
        expect(
            UpdateChecker.extractTag(fromReleaseRedirectURL: URL(string: "https://github.com/leeue14/SparkDot/releases/tag/v1.3.7")) == "v1.3.7",
            "extractTag parses tag from releases/latest redirect URL"
        )
        expect(
            UpdateChecker.extractTag(fromReleaseRedirectURL: URL(string: "https://github.com/leeue14/SparkDot/releases")) == nil,
            "extractTag returns nil for non-tag URL"
        )
        let fallbackInfo = UpdateChecker.buildFallbackReleaseInfo(tag: "v1.3.7", releaseNotes: "- 新增取色放大镜")
        expect(fallbackInfo.version == "1.3.7", "fallback info strips leading v")
        expect(fallbackInfo.zipFileName == "SparkDot-v1.3.7-universal.zip", "fallback zip filename matches convention")
        expect(fallbackInfo.zipURL?.absoluteString == "https://github.com/leeue14/SparkDot/releases/download/v1.3.7/SparkDot-v1.3.7-universal.zip", "fallback zip URL points to github.com download")
        expect(fallbackInfo.checksumsURL?.absoluteString == "https://github.com/leeue14/SparkDot/releases/download/v1.3.7/SHA256SUMS.txt", "fallback checksums URL points to SHA256SUMS.txt")

        let mockAtom = """
        <feed><entry>
          <id>tag:github.com,2008:Repository/1/v1.3.7</id>
          <link rel="alternate" href="https://github.com/leeue14/SparkDot/releases/tag/v1.3.7"/>
          <content type="html">&lt;h2&gt;本次更新（v1.3.7）&lt;/h2&gt;&lt;ul&gt;&lt;li&gt;&lt;strong&gt;像素取色&lt;/strong&gt;：支持 120Hz 放大镜&lt;/li&gt;&lt;/ul&gt;&lt;pre&gt;brew upgrade&lt;/pre&gt;</content>
        </entry></feed>
        """
        let atomNotes = UpdateChecker.extractReleaseNotesFromAtom(mockAtom, tag: "v1.3.7")
        let cleanAtomNotes = UpdateChecker.plainTextReleaseNotes(from: atomNotes, isEnglish: false)
        expect(cleanAtomNotes.contains("· 像素取色：支持 120Hz 放大镜"), "atom notes parsed and cleaned to bullet text")
        expect(!cleanAtomNotes.contains("brew upgrade") && !cleanAtomNotes.contains("<li>"), "atom notes strip pre blocks and HTML tags")

        let mockPluginkit = """
             com.kingsoft.wpsoffice.mac.WPSFinderMenu(12.1)\tUUID1\t2026-12-11\t/Applications/wpsoffice.app/Contents/PlugIns/WPSFinderMenu.appex
        +    io.github.leeue14.SparkDot.FinderSync(1.3.7)\tUUID2\t2026-12-12\t/Applications/SparkDot.app/Contents/PlugIns/SparkDotFinderSync.appex
        +    com.apple.CloudDocs.MobileDocumentsFileProvider\tUUID3\t2026-12-12\t/System/Library/CoreServices/Finder.app/Contents/PlugIns/iCloud.appex
        +    com.tencent.inputmethod.wetype.FinderSync(3.0.3)\tUUID4\t2026-12-09\t/Library/Input Methods/WeType.app/Contents/PlugIns/WeTypeFinderSync.appex
        +    com.example.RightClickTool.FinderSync(1.0)\tUUID5\t2026-12-09\t/Applications/RightClickTool.app/Contents/PlugIns/Ext.appex
        """
        let conflicts = FinderExtensionConflictDetector.parseConflictingExtensions(from: mockPluginkit)
        expect(conflicts == ["WeType", "RightClickTool"], "conflict detector ignores disabled, SparkDot, and Apple built-in extensions")

        print("Unit tests finished: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
