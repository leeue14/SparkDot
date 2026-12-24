import Cocoa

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

        let languageURL = tempDir.appendingPathComponent("language.json")
        let languageReader = LanguagePreference(url: languageURL)
        expect(languageReader.read() == .system, "missing language settings")
        try! Data(#"{"appLanguage":"en"}"#.utf8).write(to: languageURL, options: .atomic)
        expect(languageReader.read() == .en && languageReader.read() == .en, "read and reuse language")
        try! Data(#"{"appLanguage":"zh-Hans"}"#.utf8).write(to: languageURL, options: .atomic)
        expect(languageReader.read() == .zhHans, "language follows external atomic write")
        try! Data("broken".utf8).write(to: languageURL)
        expect(languageReader.read() == .system, "invalid language settings")
        try! Data(#"{"appLanguage":"en"}"#.utf8).write(to: languageURL)
        expect(languageReader.read() == .en, "language recovers after invalid settings")
        try! fm.removeItem(at: languageURL)
        expect(languageReader.read() == .system, "deleted language settings")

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

        // 从不同显示器的菜单栏打开关于页。屏幕内的已有位置应原样保留。
        let settingsFrame = CGRect(x: 100, y: 140, width: 886, height: 682)
        let laptop = CGRect(x: 0, y: 24, width: 1512, height: 920)
        expect(PreferencesPlacement.frame(settingsFrame, in: laptop) == settingsFrame, "preserve settings location")
        expect(PreferencesPlacement.frame(settingsFrame, in: .zero) == settingsFrame, "ignore a disappearing screen")
        for display in [CGRect(x: -223, y: 982, width: 1920, height: 1050),
                        CGRect(x: -1920, y: -221, width: 1920, height: 1000),
                        CGRect(x: 1512, y: 0, width: 1280, height: 700),
                        CGRect(x: -240, y: -768, width: 1024, height: 645)] {
            let moved = PreferencesPlacement.frame(settingsFrame, in: display)
            expect(display.contains(moved), "About is on the requested screen")
            expect(abs(moved.midX - display.midX) < 1 && abs(moved.midY - display.midY) < 1, "center on the new screen")
            expect(PreferencesPlacement.frame(moved, in: display) == moved, "do not drift after repeated opens")
            expect(laptop.contains(PreferencesPlacement.frame(moved, in: laptop)), "return to laptop screen")
        }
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
        for bounds in [macScreen, CGRect(x: -223, y: -1056, width: 1920, height: 1056)] {
            for count in [3, 4] {
                let slots = WindowLayoutEngine.multiWindowFrames(for: .arrangeAutoTile, count: count, in: bounds, gap: 8)
                let shuffled = Array(slots.reversed())
                expect(WindowLayoutEngine.tileOrder(shuffled).map { shuffled[$0] } == slots, "tile order independent of z order")
                expect(WindowLayoutEngine.tileOrder(slots) == Array(slots.indices), "repeat arrange keeps all corners")
                for i in slots.indices {
                    var actual = slots
                    actual[i].size.width += 156
                    let result = WindowLayoutEngine.adjustedTiles(actual: actual, in: bounds, gap: 8)
                    expect(result[i].width == actual[i].width, "respect actual width in each column")
                    expect(result[0].maxX + 8 == result[1].minX && result[1].minX == result.last!.minX, "move whole right column")
                    expect(!WindowLayoutEngine.hasOverlap(result) && result.allSatisfy { bounds.contains($0) }, "negotiated tiles fit screen")
                    expect(WindowLayoutEngine.tileOrder(result) == Array(result.indices), "unequal column widths remain stable")
                }
            }
        }
        expect(WindowLayoutEngine.hasOverlap([leftF, leftF]), "refuse unresolved overlap")
        expect(!WindowLayoutEngine.matches(nil, leftF), "closed window is not restored")
        expect(!WindowLayoutEngine.matches(rightF, leftF), "unmoved window is not restored")
        expect(WindowLayoutEngine.matches(leftF.offsetBy(dx: 0.5, dy: 0), leftF), "allow rounding on retina displays")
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
        let aligned = FastTranslator.alignTranslatedLines("你好世界\n第二行", originals: ["A", "B"])
        expect(aligned == ["你好世界", "第二行"], "alignTranslatedLines maps 1:1")
        expect(FastTranslator.alignTranslatedLines("只返回一条", originals: ["A", "B"]) == nil, "incomplete batch is not a translation")
        expect(FastTranslator.alignTranslatedLines("甲\n乙", originals: ["A", "", "B"]) == ["甲", "", "乙"], "empty blocks preserve layout")
        expect(FastTranslator.alignTranslatedLines("甲\n乙", originals: ["A"]) == ["甲\n乙"], "keep all lines in one block")
        expect(FastTranslator.alignTranslatedLines("  ", originals: ["A"]) == nil, "empty response")
        let okBackup = Data(#"{"responseStatus":200,"responseData":{"translatedText":"你好"}}"#.utf8)
        let badBackup = Data(#"{"responseStatus":"429","responseData":{"translatedText":"LIMIT REACHED"}}"#.utf8)
        expect(FastTranslator.parseBackupTranslation(okBackup, httpStatus: 200) == "你好", "backup translation")
        expect(FastTranslator.parseBackupTranslation(okBackup, httpStatus: 503) == nil, "HTTP error cannot be copied")
        expect(FastTranslator.parseBackupTranslation(badBackup, httpStatus: 200) == nil, "quota error is not a translation")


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
        // 用独立剪贴板跑回归，不读取或覆盖系统剪贴板。
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally(); defaults.removePersistentDomain(forName: suite) }
        let history = ClipboardHistory(board: board, defaults: defaults)
        func pushHistory(_ text: String, secret: Bool = false) {
            board.clearContents()
            board.setString(text, forType: .string)
            if secret { board.setString("1", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) }
            history.poll()
        }
        pushHistory("before")
        history.enable(true)
        history.poll()
        expect(history.items.isEmpty, "do not import the previous clipboard")
        for i in 0..<26 { pushHistory("示例 \(i)") }
        expect(history.items.count == 20 && history.items.last == "示例 6", "history retains last 20")
        pushHistory("示例 17")
        expect(history.items.first == "示例 17" && history.matches(" 17 ") == ["示例 17"], "deduplicate and trim search")
        pushHistory("secret", secret: true)
        pushHistory("SPK1.sample")
        pushHistory(String(repeating: "a", count: 131073))
        expect(history.items.first == "示例 17", "exclude protected and oversized text")
        pushHistory("SparkDot")
        expect(history.matches("spark") == ["SparkDot"], "case-insensitive search")
        expect(history.copy("示例 10") && board.string(forType: .string) == "示例 10", "copy to isolated pasteboard")
        history.remove("示例 10")
        expect(history.matches("示例 10").isEmpty, "remove from history")
        board.clearContents()
        board.setString("pending", forType: .string)
        history.clear()
        history.poll()
        expect(history.items.isEmpty, "clear skips the change still waiting for the next poll")
        expect(board.string(forType: .string) == "pending", "clearing history leaves pasteboard intact")
        pushHistory("pending")
        expect(history.items == ["pending"], "a new copy of the same text is recorded")
        var collected: [String] = []
        history.collect { collected.append($0) }
        board.clearContents()
        board.setString("also collecting", forType: .string)
        history.clear()
        history.poll()
        expect(history.items.isEmpty && collected == ["also collecting"], "history clear does not drop or repeat a collection")
        history.collect(nil)
        history.enable(false)
        expect(history.items.isEmpty, "clear on disable")

        var clipboardPrefs = UserPreferences()
        expect(clipboardPrefs.effectiveHotkey(.capture) == ctrlCmdA, "fresh install and decoded defaults match")
        expect(clipboardPrefs.effectiveHotkey(.clipboard) == nil, "clipboard picker is opt-in")
        clipboardPrefs.setHotkey(HotkeyAction.clipboard.defaultCombo, for: .clipboard)
        expect(clipboardPrefs.effectiveHotkey(.clipboard)?.keyCode == 9, "clipboard hotkey can be assigned")
        expect(HotkeyRules.validate(ctrlCmdA, for: .clipboard, others: clipboardPrefs.effectiveHotkeys) != nil, "picker rejects capture conflict")
        clipboardPrefs.setHotkey(nil, for: .clipboard)
        expect(clipboardPrefs.effectiveHotkey(.clipboard) == nil, "clipboard shortcut can be removed")

        var menu = try! JSONDecoder().decode(MenuVisibility.self, from: Data(#"{"showOCR":false}"#.utf8))
        expect(!menu.showSmartCapture && !menu.showOCR, "preserve legacy disabled OCR and screenshot")
        menu.showOCR = true
        expect(!menu.showSmartCapture, "image OCR toggle is independent")
        expect(!menu.visible(.selection, image: false, ai: true, tools: true).contains(.ocr), "no OCR on normal files")
        expect(menu.visible(.selection, image: true, ai: true, tools: true).contains(.ocr), "show OCR on images")
        expect(menu.visible(.background, image: false, ai: false, tools: false) == [.path, .create, .favorites],
               "no unavailable AI, tools, capture in preview")
        for group in FinderGroup.allCases {
            let original = group.commands
            expect(menu.ordered(group) == original, "default order \(group)")
            menu.reorder(group, visible: Array(original.reversed()))
            let decoded = try! JSONDecoder().decode(MenuVisibility.self, from: JSONEncoder().encode(menu))
            expect(decoded.ordered(group) == Array(original.reversed()), "saved Finder order \(group)")
            menu.reorder(group, visible: original)
        }
        menu.reorder(.selection, visible: [.open, .path])
        expect(menu.ordered(.selection) == [.open, .create, .ocr, .copy, .path, .favorites, .ai], "hidden items retain their positions")
        menu.finderOrder = ["selection": ["ai", "ai", "windows", "unknown"]]
        expect(menu.ordered(.selection) == [.ai, .path, .create, .ocr, .copy, .open, .favorites], "ignore duplicate and invalid commands")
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
        expect(zipArgs.contains(".DS_Store") && zipArgs.contains("__MACOSX"), "clean zip excludes .DS_Store and __MACOSX")
        do {
            let source = tempDir.appendingPathComponent("zip-test", isDirectory: true)
            let file = source.appendingPathComponent("@中文 [1].txt")
            let ignored = source.appendingPathComponent("__MACOSX/skip.txt")
            let archive = source.appendingPathComponent("out.zip")
            let payload = Data("hello".utf8)
            try FileCreationHelper.createFile(at: file, content: payload)
            try FileCreationHelper.createFile(at: ignored, content: payload)
            try FileCreationHelper.createFile(at: source.appendingPathComponent(".DS_Store"), content: payload)
            try CleanZipHelper.createArchive(in: source, relativeNames: [file.lastPathComponent, ".DS_Store", "__MACOSX"], output: archive)
            let bytes = try Data(contentsOf: archive)
            // ZIP 条目头及目录项中的第 11 位都应明确标出 UTF-8。
            for signature in [Data([0x50,0x4b,3,4]), Data([0x50,0x4b,1,2])] {
                let offset = signature.last == 4 ? 7 : 9
                if let i = bytes.range(of: signature)?.lowerBound, i+offset < bytes.count {
                    expect(bytes[i+offset] & 8 != 0, "ZIP Unicode name flag")
                } else { expect(false, "missing ZIP header") }
            }
            expect(bytes.range(of: Data(file.lastPathComponent.utf8)) != nil, "ZIP literal @ and bracket names")
            expect(bytes.range(of: Data("skip.txt".utf8)) == nil && bytes.range(of: Data(".DS_Store".utf8)) == nil, "ZIP skips Finder metadata")
            do {
                try CleanZipHelper.createArchive(in: source, relativeNames: [file.lastPathComponent], output: archive)
                expect(false, "archive must not overwrite")
            } catch { expect((try? Data(contentsOf: archive)) == bytes, "existing archive preserved") }
            let partial = source.appendingPathComponent("partial.zip")
            do {
                try CleanZipHelper.createArchive(in: source, relativeNames: [file.lastPathComponent, "missing"], output: partial)
                expect(false, "missing file must fail")
            } catch { expect(!fm.fileExists(atPath: partial.path), "failed archive never published") }
            let entries = try fm.contentsOfDirectory(atPath: source.path)
            expect(!entries.contains { $0.hasPrefix(".sparkdot-") }, "ZIP staging removed on both paths")
        } catch { expect(false, "real ZIP failed \(error)") }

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

        // 31. 刘海屏第二排毛玻璃胶囊收纳逻辑测试（配置兼容、过滤、分区、排序、彻底隐藏、胶囊安全区定位与冲突检测）
        let legacyPrefsJSON = Data("{\"customApps\":[],\"windowGap\":10}".utf8)
        let decodedLegacy = try! JSONDecoder().decode(UserPreferences.self, from: legacyPrefsJSON)
        expect(!decodedLegacy.effectiveMenuBarOrganizer.enabled, "legacy preferences default menuBarOrganizer to disabled")
        expect(!decodedLegacy.effectiveMenuBarOrganizer.hoverToExpand, "new organizer opens on click")
        let oldBar = try! JSONDecoder().decode(MenuBarOrganizerConfig.self, from: Data(#"{"enabled":true,"hoverToExpand":true}"#.utf8))
        expect(oldBar.hoverToExpand && oldBar.rowMode == .automatic, "preserve explicit old hover setting")
        var doubleBar = oldBar
        doubleBar.rowMode = .double
        let restoredBar = try! JSONDecoder().decode(MenuBarOrganizerConfig.self, from: JSONEncoder().encode(doubleBar))
        expect(restoredBar == doubleBar, "row mode persists")
        let secondary = CapsuleClick(itemID: "a", rightButton: true, controlDown: false)
        let primary = CapsuleClick(itemID: "a", rightButton: false, controlDown: false)
        let controlClick = CapsuleClick(itemID: "a", rightButton: false, controlDown: true)
        expect(secondary.resolve(itemID: "a", rightButton: true, inside: true, dragged: false) == true, "right click requests application menu")
        expect(primary.resolve(itemID: "a", rightButton: false, inside: true, dragged: false) == false, "primary click unchanged")
        expect(controlClick.resolve(itemID: "a", rightButton: false, inside: true, dragged: false) == true, "control at mouse down requests menu")
        expect(secondary.resolve(itemID: "a", rightButton: true, inside: false, dragged: false) == nil, "release outside cancels")
        expect(secondary.resolve(itemID: "b", rightButton: true, inside: true, dragged: false) == nil, "slot changed during scan")
        expect(secondary.resolve(itemID: "a", rightButton: false, inside: true, dragged: false) == nil, "ignore mismatched button")
        expect(controlClick.resolve(itemID: "a", rightButton: false, inside: true, dragged: true) == nil, "control drag is not a click")
        for (count, expected) in [(0,1),(1,1),(13,13),(16,16),(17,16),(24,16),(32,16),(33,16)] {
            expect(MenuBarRowMode.automatic.columns(count: count, availableWidth: 1512) == expected, "stable columns \(count)")
        }
        expect(MenuBarRowMode.double.columns(count: 13, availableWidth: 1400) == 7, "two rows for 13")
        expect(MenuBarRowMode.single.columns(count: 19, availableWidth: 1400) == 19, "single fits")
        expect(MenuBarRowMode.single.columns(count: 19, availableWidth: 480) == 10, "wrap on narrow display")
        let sorted = MenuBarOrganizerLogic.reordered(["a","b","c"], moving: "c", to: 0, stored: ["a","offline","b"])
        expect(sorted == ["c","offline","a","b"], "drag keeps absent items")
        let hiddenOrder = MenuBarOrganizerLogic.reordered(["h1", "h2"], moving: "h2", to: 0,
            stored: ["a", "h1", "offline", "b", "h2"])
        expect(hiddenOrder == ["a", "h2", "offline", "b", "h1"], "sorting hidden items keeps visible and offline slots")
        expect(MenuBarOrganizerLogic.reordered(["a","b"], moving: "b", to: 4, stored: sorted) == sorted, "out of bounds drag")
        expect(decodedLegacy.effectiveMenuBarOrganizer.effectiveAutoHideDelay == .normal, "default auto-hide delay is normal (2s)")

        expect(MenuBarOrganizerLogic.shouldExclude(bundleID: AppConfig.appBundleID, size: CGSize(width: 24, height: 24)), "excludes SparkDot itself")
        expect(MenuBarOrganizerLogic.shouldExclude(bundleID: "com.apple.controlcenter", size: CGSize(width: 24, height: 24)), "excludes ControlCenter")
        expect(MenuBarOrganizerLogic.shouldExclude(bundleID: "com.example.demo", size: CGSize(width: 0, height: 0)), "excludes zero-size ghost item")
        expect(MenuBarOrganizerLogic.shouldExclude(bundleID: "com.example.hider", size: CGSize(width: 5000, height: 24)), "excludes ultra-wide spacer bar")
        expect(!MenuBarOrganizerLogic.shouldExclude(bundleID: "com.tencent.qq", size: CGSize(width: 23, height: 24)), "includes normal third-party status item")

        expect(MenuBarOrganizerLogic.classifySection(itemMinX: -4113, dividerMinX: 920) == .capsule, "offscreen left item classified as capsule")
        expect(MenuBarOrganizerLogic.classifySection(itemMinX: 973, dividerMinX: 920) == .mainBar, "right-side item classified as mainBar")
        // 重启后 QQ 和 Clash Verge 曾落在箭头和隐藏占位条之间。两块屏幕都要以占位条为准。
        expect(MenuBarOrganizerLogic.spacerPosition(nextTo: 599, saved: 674) == 623, "repair stale 75pt preference")
        expect(MenuBarOrganizerLogic.spacerPosition(nextTo: 599, saved: 622) == 622, "keep attached spacer")
        expect(MenuBarOrganizerLogic.spacerPosition(nextTo: 599, saved: 555) > 599, "do not hide toggle")
        let edge = CGRect(x: 1697, y: 2032, width: 27, height: 30)
        let anchor = CGRect(x: 1350, y: 2032, width: 27, height: 30)
        let initial = CGRect(x: 1697, y: 2032, width: 5, height: 30)
        let adjacent = CGRect(x: 1345, y: 2032, width: 5, height: 30)
        expect(!MenuBarOrganizerLogic.canExtendSpacer(toggle: edge, spacer: initial), "two placeholders at display edge")
        expect(!MenuBarOrganizerLogic.canExtendSpacer(toggle: anchor, spacer: initial), "only toggle has arrived")
        expect(!MenuBarOrganizerLogic.canExtendSpacer(toggle: anchor, spacer: adjacent.offsetBy(dx: 0, dy: -62)), "do not extend across rows")
        expect(MenuBarOrganizerLogic.canExtendSpacer(toggle: anchor, spacer: adjacent), "safe to hide after placement")
        let transient = CGRect(x: 1697, y: 2032, width: 5005, height: 30)
        expect(MenuBarOrganizerLogic.spacerGap(toggle: edge, spacer: transient, hiddenWidth: 5000) == nil, "never repair offscreen placeholders")
        for (x, y) in [(921.5, 4.5), (1104.5, -1077.0), (1104.5, -1139.0)] {
            let toggle = CGRect(x: x, y: y, width: 24, height: 24)
            let spacer = CGRect(x: x - 5053, y: y, width: 5002, height: 24)
            expect(MenuBarOrganizerLogic.spacerGap(toggle: toggle, spacer: spacer, hiddenWidth: 5000) == 51, "two exposed items in gap")
            expect(MenuBarOrganizerLogic.spacerGap(toggle: toggle, spacer: spacer.offsetBy(dx: 51, dy: 0), hiddenWidth: 5000) == 0, "repaired spacer touches toggle")
            expect(MenuBarOrganizerLogic.spacerGap(toggle: toggle, spacer: spacer.offsetBy(dx: 0, dy: -62), hiddenWidth: 5000) == nil, "ignore transient different rows")
            let cutoff = MenuBarOrganizerLogic.sectionBoundary(toggleX: toggle.minX, spacer: spacer, hiddenWidth: 5000)
            for left in [x - 51, x - 29.5, x + 24] {
                expect(MenuBarOrganizerLogic.classifySection(itemMinX: left, dividerMinX: cutoff) == .mainBar, "never duplicate exposed item")
            }
            expect(MenuBarOrganizerLogic.classifySection(itemMinX: spacer.minX - 24, dividerMinX: cutoff) == .capsule, "still list hidden neighbors")
            let waiting = MenuBarOrganizerLogic.sectionBoundary(toggleX: toggle.minX, spacer: nil, hiddenWidth: 5000)
            expect(MenuBarOrganizerLogic.classifySection(itemMinX: x - 51, dividerMinX: waiting) == .mainBar, "no duplication while status window loads")
            let revealed = CGRect(x: x - 56, y: y, width: 5, height: 24)
            let expanded = MenuBarOrganizerLogic.sectionBoundary(toggleX: toggle.minX, spacer: revealed, hiddenWidth: 0)
            expect(MenuBarOrganizerLogic.classifySection(itemMinX: x - 80, dividerMinX: expanded) == .capsule, "temporary reveal retains membership")
            expect(MenuBarOrganizerLogic.classifySection(itemMinX: x - 51, dividerMinX: expanded) == .mainBar, "revealed spacer still defines boundary")
            expect(MenuBarOrganizerLogic.spacerGap(toggle: toggle, spacer: revealed, hiddenWidth: 5000) == nil, "do not repair while menu is open")
        }

        let mockBarItems: [MenuBarAppItem] = [
            MenuBarAppItem(id: "com.tencent.xinWeChat", pid: 10, bundleID: "com.tencent.xinWeChat", appName: "微信", detailTitle: "", indexInApp: 0, cgFrame: CGRect(x: 973, y: 4, width: 29, height: 24), section: .mainBar, hasAXPress: true),
            MenuBarAppItem(id: "com.tencent.qq", pid: 11, bundleID: "com.tencent.qq", appName: "QQ", detailTitle: "", indexInApp: 0, cgFrame: CGRect(x: -4113, y: 4, width: 23, height: 24), section: .capsule, hasAXPress: true),
            MenuBarAppItem(id: "com.electron.dockerdesktop", pid: 12, bundleID: "com.electron.dockerdesktop", appName: "Docker Desktop", detailTitle: "", indexInApp: 0, cgFrame: CGRect(x: -4291, y: 4, width: 36, height: 24), section: .capsule, hasAXPress: true),
            MenuBarAppItem(id: "com.baidu.netdisk", pid: 13, bundleID: "com.baidu.netdisk", appName: "百度网盘", detailTitle: "", indexInApp: 0, cgFrame: CGRect(x: -4257, y: 4, width: 27, height: 24), section: .capsule, hasAXPress: true)
        ]
        let upperDisplay = CGRect(x: -223, y: -1080, width: 1920, height: 1080)
        expect(MenuBarOrganizerLogic.isOnMenuBar(CGRect(x: 1100, y: -1077, width: 24, height: 24), screen: upperDisplay), "active external menu bar")
        expect(!MenuBarOrganizerLogic.isOnMenuBar(CGRect(x: 1100, y: -1139, width: 24, height: 24), screen: upperDisplay), "hidden external bar is not actionable")
        expect(!MenuBarOrganizerLogic.isOnMenuBar(CGRect(x: 950, y: 4, width: 24, height: 24), screen: upperDisplay), "reject a different display")
        let track = MenuBarOrganizerLogic.menuBarTrack(screen: upperDisplay, rightInsetX: nil)
        let livePoint = CGPoint(x: 1088, y: -1065)
        expect(!MenuBarOrganizerLogic.stableMenuPoint(livePoint, previous: nil, track: track), "no drag on first sample")
        expect(MenuBarOrganizerLogic.stableMenuPoint(livePoint, previous: CGPoint(x: 1088.5, y: -1064.5), track: track), "subpixel changes settle")
        expect(!MenuBarOrganizerLogic.stableMenuPoint(livePoint, previous: CGPoint(x: 1088, y: -1127), track: track), "hidden to visible needs confirmation")
        expect(!MenuBarOrganizerLogic.stableMenuPoint(livePoint, previous: CGPoint(x: 987, y: 16), track: track), "ignore samples on another display")
        let notchTrack = MenuBarOrganizerLogic.menuBarTrack(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), rightInsetX: 852)
        expect(!notchTrack.contains(CGPoint(x: 836, y: 16)), "notch excluded")
        expect(notchTrack.contains(CGPoint(x: 855, y: 16)), "safe edge beside notch")
        expect(!notchTrack.contains(livePoint), "external row not part of laptop track")
        let dual = [CGRect(x:0,y:0,width:1512,height:982), CGRect(x:-223,y:-1080,width:1920,height:1080)]
        let toggleFrame = CGRect(x:944,y:4,width:24,height:24)
        let upperCursor = CGPoint(x:100,y:-300)
        expect(MenuBarOrganizerLogic.displayIndex(for:toggleFrame,screens:dual,pointer:upperCursor) == 0, "divider beats wider monitor")
        expect(MenuBarOrganizerLogic.displayIndex(for:toggleFrame.offsetBy(dx:0,dy:-1080),screens:dual,pointer:.zero) == 1, "external divider")
        expect(MenuBarOrganizerLogic.displayIndex(for:.zero,screens:dual,pointer:upperCursor) == 1, "hidden bar uses cursor display")
        expect(MenuBarOrganizerLogic.dropIndex(["c","a","b"],moving:"c",anchor:"b",after:false) == 1, "insert before anchor after cross-group rescan")
        expect(MenuBarOrganizerLogic.dropIndex(["a","b","c"],moving:"a",anchor:"b",after:true) == 1, "insert after anchor")
        expect(MenuBarOrganizerLogic.reordered(["a","c","b"],moving:"c",to:1,stored:["a","offline","b"]) == ["a","offline","c","b"], "commit even if system happened to place icon correctly")
        var tracker = MenuBarOrganizerLogic.DividerTracker()
        let shown = CGRect(x: 1126, y: -1077, width: 27, height: 24)
        let hiddenStrip = CGRect(x: -4087, y: 4, width: 5002, height: 24)
        let span = MenuBarOrganizerLogic.revealRange(items: mockBarItems, spacer: hiddenStrip, dividerX: 918)
        expect(span == 699...918, "cover the revealed items through the divider, not pinned apps")
        expect(MenuBarOrganizerLogic.revealRange(items: [mockBarItems[0]], spacer: hiddenStrip, dividerX: 918) == nil, "no hidden items")
        expect(MenuBarOrganizerLogic.revealRange(items: mockBarItems, spacer: .zero, dividerX: 918) == nil, "missing spacer must not expose the row")
        expect(MenuBarOrganizerLogic.canClick(frame: shown, previous: shown, track: track), "stable target on active display")
        expect(!MenuBarOrganizerLogic.canClick(frame: shown, previous: shown.offsetBy(dx: 2, dy: 0), track: track), "moving icon is unsafe")
        expect(!MenuBarOrganizerLogic.canClick(frame: shown, previous: shown, track: notchTrack), "wrong display is unsafe")
        expect(!MenuBarOrganizerLogic.canClick(frame: hiddenStrip, previous: hiddenStrip, track: track), "spacer is never an icon")
        expect(MenuBarOrganizerLogic.canRestorePointer(current: livePoint, target: livePoint, idle: 0.1), "idle cursor at synthesized point")
        expect(!MenuBarOrganizerLogic.canRestorePointer(current: livePoint, target: livePoint, idle: 0.005), "no warp during real motion")
        expect(!MenuBarOrganizerLogic.canRestorePointer(current: .zero, target: livePoint, idle: 3), "user moved away")
        var lifetime = MenuBarOrganizerLogic.MenuLifetime()
        expect((0..<160).allSatisfy { _ in !lifetime.shouldClose(visible: true) }, "no hard expiry during a long menu")
        expect(!lifetime.shouldClose(visible: false), "tolerate a transient submenu gap")
        expect(!lifetime.shouldClose(visible: true), "submenu continues original session")
        expect(!lifetime.shouldClose(visible: false) && lifetime.shouldClose(visible: false), "close after dismissal")
        testStatusMenu()
        testHardeningAndProGate(tempDir: tempDir)
        testIndicatorAndDisplayChange(items: mockBarItems)
        expect(!tracker.observe(shown, screen: upperDisplay), "first boundary is not stable")
        expect(!tracker.observe(shown.offsetBy(dx: 3, dy: 0), screen: upperDisplay), "moving boundary not ready")
        expect(!tracker.observe(.zero, screen: upperDisplay), "no fabricated boundary if window disappears")
        expect(!tracker.observe(shown, screen: upperDisplay), "new boundary after display change")
        expect(!tracker.observe(shown.offsetBy(dx: 0, dy: -62), screen: upperDisplay), "bar hides during activation")
        expect(!tracker.observe(shown, screen: upperDisplay), "reveal needs a new confirmation")
        expect(tracker.observe(shown, screen: upperDisplay), "stable after disclosure")
        let wechat = mockBarItems[0].id
        let qq = mockBarItems[1].id
        expect(!MenuBarOrganizerLogic.matchesPlacement(mockBarItems, id: qq, section: .mainBar, adjacentTo: nil, after: false), "wrong side is not success")
        expect(!MenuBarOrganizerLogic.matchesPlacement([], id: qq, section: .capsule, adjacentTo: nil, after: false), "missing icon is not success")
        expect(MenuBarOrganizerLogic.matchesPlacement(mockBarItems, id: qq, section: .capsule, adjacentTo: nil, after: false), "observed section agrees")
        let beside = mockBarItems + [MenuBarAppItem(id: "next", pid: 22, bundleID: "next", appName: "next", detailTitle: "", indexInApp: 0, cgFrame: CGRect(x: 1050, y: 4, width: 26, height: 24), section: .mainBar, hasAXPress: true)]
        expect(MenuBarOrganizerLogic.matchesPlacement(beside, id: wechat, section: .mainBar, adjacentTo: "next", after: false), "check actual order")
        expect(!MenuBarOrganizerLogic.matchesPlacement(beside, id: wechat, section: .mainBar, adjacentTo: "next", after: true), "reject reversed order")
        expect(MenuBarOrganizerLogic.otherSectionsUnchanged(mockBarItems,beside,moving:qq), "extra app allowed")
        expect(!MenuBarOrganizerLogic.otherSectionsUnchanged(beside,mockBarItems,moving:qq), "partially refreshed bar rejected")
        expect(MenuBarOrganizerLogic.otherSectionsUnchanged(beside,mockBarItems,moving:"next"), "ignore only the moved icon")
        var barCfg = MenuBarOrganizerConfig(
            enabled: true,
            hoverToExpand: true,
            autoHideDelaySeconds: 2.0,
            customOrderKeys: ["com.electron.dockerdesktop", "com.tencent.qq"],
            alwaysHiddenKeys: ["com.baidu.netdisk"]
        )
        let visibleCaps = MenuBarOrganizerLogic.visibleCapsuleItems(from: mockBarItems, config: barCfg)
        expect(visibleCaps.map(\.id) == ["com.electron.dockerdesktop", "com.tencent.qq"], "visibleCapsuleItems excludes mainBar + alwaysHidden and applies customOrder")
        let allSettingsCaps = MenuBarOrganizerLogic.allCapsuleItemsForSettings(from: mockBarItems, customOrderKeys: barCfg.customOrderKeys)
        expect(allSettingsCaps.count == 3, "settings list keeps alwaysHidden item visible for toggling back")
        let movedOK = MenuBarOrganizerLogic.moveItem(id: "com.tencent.qq", offset: -1, currentItems: allSettingsCaps, customOrderKeys: &barCfg.customOrderKeys)
        expect(movedOK && barCfg.customOrderKeys.first == "com.tencent.qq", "moveItem reorders capsule item earlier")

        // 刘海屏胶囊安全区定位测试（1512x982 主屏，safeTop=32，靠右触发时不溢出右边界且紧贴菜单栏下方）
        expect(MenuBarOrganizerLogic.tuckTargetX(dividerMinX: 916, visibleMinX: 852, sourceWidth: 26) == 908, "tuck near the divider on a crowded MacBook")
        expect(MenuBarOrganizerLogic.tuckTargetX(dividerMinX: 1099, visibleMinX: -223, sourceWidth: 26) == 1071, "retain wide display drop target")
        expect(MenuBarOrganizerLogic.tuckTargetX(dividerMinX: 864, visibleMinX: 852) == 855, "tuck beside notch")
        expect(MenuBarOrganizerLogic.tuckTargetX(dividerMinX: 864, visibleMinX: 861) == nil, "no safe drop beside notch")
        expect(MenuBarOrganizerLogic.tuckTargetX(dividerMinX: 940, visibleMinX: 852) == 912, "normal tuck distance")
        let capFrame = MenuBarOrganizerLogic.computeCapsuleFrame(
            capsuleSize: NSSize(width: 400, height: 68),
            anchorRectInCocoa: NSRect(x: 1380, y: 950, width: 22, height: 32),
            screenFrame: NSRect(x: 0, y: 0, width: 1512, height: 982),
            screenVisibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 949),
            safeTopInset: 32
        )
        expect(capFrame.maxX <= 1502 && capFrame.minX >= 10, "capsule stays inside horizontal screen margins")
        expect(capFrame.maxY <= 949 - 6 + 1, "capsule sits cleanly below notch/menu bar safe area")

        // 以逻辑点模拟不同缩放比例、竖屏、外接屏方位及侧边程序坞。
        let displays: [(String, CGRect, CGFloat, CGFloat)] = [
            ("compact", CGRect(x: 0, y: 0, width: 1024, height: 640), 0, 0),
            ("notch", CGRect(x: 0, y: 0, width: 1728, height: 1117), 38, 0),
            ("portrait-left", CGRect(x: -900, y: -120, width: 900, height: 1600), 0, 58),
            ("above", CGRect(x: -223, y: 982, width: 1920, height: 1080), 0, 0),
            ("right", CGRect(x: 1512, y: 0, width: 2560, height: 1440), 0, 72),
            ("narrow", CGRect(x: 0, y: -720, width: 600, height: 720), 0, 46)
        ]
        for (name, screen, inset, dock) in displays {
            let top = max(25, inset)
            let visible = CGRect(x: screen.minX + dock, y: screen.minY, width: screen.width - dock,
                                 height: screen.height - top)
            for mode in MenuBarRowMode.allCases {
                for count in [1, 14, 17, 38, 60] {
                    let columns = mode.columns(count: count, availableWidth: visible.width)
                    let rows = (count + columns - 1) / columns
                    let size = CGSize(width: max(128, columns * 40 + 60), height: rows * 40 + 12)
                    let fits = [visible.minX, visible.midX, visible.maxX - 24].allSatisfy { x in
                        let anchor = CGRect(x: x, y: visible.maxY, width: 24, height: top)
                        let panel = MenuBarOrganizerLogic.computeCapsuleFrame(capsuleSize: size,
                            anchorRectInCocoa: anchor, screenFrame: screen,
                            screenVisibleFrame: visible, safeTopInset: inset)
                        return visible.contains(panel) && panel.maxY <= visible.maxY - 5
                    }
                    expect(fits, "\(name) \(mode) keeps \(count) icons and settings on screen")
                }
            }
        }

        expect(MenuBarOrganizerLogic.detectConflictingSpacerWidth(windows: [("OtherHider", 25, 5005)]), "detects conflicting wide spacer")
        expect(!MenuBarOrganizerLogic.detectConflictingSpacerWidth(windows: [(AppConfig.appName, 25, 5000), ("WeChat", 25, 28)]), "ignores own spacer and normal icons")

        print("Unit tests finished: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
    static func testIndicatorAndDisplayChange(items: [MenuBarAppItem]) {
        func status(_ value: String, app: String = "QQ", id: String = "com.tencent.qq") -> StatusIndicator? {
            StatusIndicator.parse(bundleID: id, appName: app, values: [value])
        }
        expect(status("1") == .unread("1"), "QQ exposes count as plain text")
        expect(status(" QQ（2） ") == .unread("2"), "app-prefixed count")
        expect(status("0") == nil && status("QQ") == nil, "read clears status")
        expect(status("135") == .unread("99+") && status("99+") == .unread("99+"), "cap display width")
        expect(status("7", app: "微信", id: "com.tencent.xinWeChat") == .unread("7"), "wechat badge")
        expect(status("飞书 13", app: "飞书", id: "com.bytedance.macos.feishu") == .unread("13"), "feishu badge")
        expect(status("3 条未读消息", id: "example.test") == .unread("3"), "explicit count on a third-party app")
        expect(status("有新消息") == .unread(nil), "do not invent a number")
        expect(status("4 unread messages", id: "example.test") == .unread("4"), "English unread metadata")
        expect(status("85", id: "example.test") == nil && status("3.4 MB/s") == nil && status("85%") == nil, "no metrics as unread")
        expect(status("connected") == .connected && status("未连接") == .disconnected, "connection is a separate state")
        expect(status("同步中") == .syncing && status("paused") == .paused, "sync states")
        expect(!StatusIndicator.connected.isUnread && StatusIndicator.unread(nil).isUnread, "only chat badges light the arrow")
        expect(StatusIndicator.parse(bundleID: "com.tencent.qq", appName: "QQ", values: ["0 条未读", "已断开"]) == .disconnected, "zero unread count does not swallow subsequent disconnected state")
        expect(StatusIndicator.parse(bundleID: "com.tencent.qq", appName: "QQ", values: ["同步中", "0 条未读"]) == .syncing, "zero unread count preserves previously parsed syncing state")
        var sample = items
        sample[0].indicator = .unread("2")
        sample[1].indicator = .unread("1")
        var config = MenuBarOrganizerConfig.default
        config.alwaysHiddenKeys = [sample[1].id]
        let filtered = MenuBarOrganizerLogic.visibleCapsuleItems(from: sample, config: config)
        expect(!filtered.contains { $0.indicator?.isUnread == true }, "pinned and permanently hidden don't light the arrow")
        let main = CGRect(x: 850, y: 0, width: 660, height: 48)
        let upper = CGRect(x: -221, y: -1080, width: 1916, height: 48)
        let mainItem = CGRect(x: -4158, y: 4.5, width: 35, height: 24)
        let upperItem = mainItem.offsetBy(dx: 183.5, dy: -1081.5)
        for (live, stale, track) in [(mainItem,upperItem,main),(upperItem,mainItem,upper)] {
            expect(MenuBarOrganizerLogic.canReveal(live: live, spacerWidth: 5002, track: track), "current display can expose icon")
            expect(!MenuBarOrganizerLogic.canReveal(live: stale, spacerWidth: 5002, track: track), "stale display coordinates must be discarded")
        }
        let spacer = CGRect(x: -4096, y: 0, width: 5002, height: 24)
        expect(MenuBarOrganizerLogic.revealRange(items: items, spacer: spacer, dividerX: 1093, offsetX: 183.5) == 882.5...1093, "cover migrates even before the scan finishes")
    }

    static func testStatusMenu() {
        typealias Command = MenuBarScanner.MenuCommand
        let stub = AXUIElementCreateApplication(getpid())
        let separator = Command(node: stub, title: "", enabled: false, checked: false, children: nil)
        let selected = Command(node: stub, title: "选中", enabled: true, checked: true, children: nil)
        let disabled = Command(node: stub, title: "停用", enabled: false, checked: false, children: nil)
        let parent = Command(node: stub, title: "子菜单", enabled: true, checked: false, children: [selected, disabled])
        let empty = Command(node: stub, title: "空", enabled: true, checked: false, children: [separator])
        let menu = Command.makeMenu([separator, parent, separator, separator, empty, separator])
        expect(menu.items.count == 3 && menu.items[1].isSeparatorItem, "trim menu separators")
        let sub = menu.items.first?.submenu
        expect(sub?.items.count == 2 && sub?.items.first?.state == .on, "nested menus keep selection")
        expect(sub?.items.first?.target === selected, "action points to original command")
        expect(sub?.items.last?.isEnabled == false, "disabled menu commands stay disabled")
        expect(menu.items.last?.isEnabled == false, "empty submenus cannot run commands")
    }

    static func testHardeningAndProGate(tempDir: URL) {
        // 1. DocumentExtractor 中文 UTF-8 按字节腰斩截断绝不再误解为 UTF-16 乱码
        let zhDoc = tempDir.appendingPathComponent("zh_truncation.md")
        let zhContent = "A" + String(repeating: "中文测试内容", count: 900)
        try! zhContent.write(to: zhDoc, atomically: true, encoding: .utf8)
        let preview = DocumentExtractor.extractShortPreviewSync(for: zhDoc, maxChars: 1200)
        expect(preview.hasPrefix("A中文测试内容"), "UTF-8 truncated Chinese doc decodes cleanly without UTF-16 mojibake")
        // 含 NUL 字节的未知二进制文件跳过不乱码
        let binSlice = Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01, 0x02, 0x03])
        expect(DocumentExtractor.decodeTextSafely(binSlice) == nil, "binary data with NUL byte rejected")
        // UTF-16 BOM 文本正常解码
        let utf16Data = "Hello中文".data(using: .utf16)!
        expect(DocumentExtractor.decodeTextSafely(utf16Data) == "Hello中文", "UTF-16 with BOM decodes cleanly")

        // 2. FastTranslator MyMemory 源语言识别（中/英/日）
        expect(FastTranslator.detectMyMemorySourceCode(for: "今天天气真不错，适合写代码。", targetCode: "en") == "zh-CN", "MyMemory detects Chinese")
        expect(FastTranslator.detectMyMemorySourceCode(for: "The quick brown fox jumps over the lazy dog.", targetCode: "zh-CN") == "en", "MyMemory detects English")
        expect(FastTranslator.detectMyMemorySourceCode(for: "今日はとても良い天気です。", targetCode: "zh-CN") == "ja", "MyMemory detects Japanese")

        // 3. FileInspector 哈希计算安全支持取消且使用不抛异常的读取接口
        let hashFile = tempDir.appendingPathComponent("hash_sample.txt")
        try! Data("SparkDot".utf8).write(to: hashFile)
        expect(FileInspectorWindowController.computeSHA256(for: hashFile, isCancelled: { true }) == nil, "SHA256 respects cancellation")
        expect(FileInspectorWindowController.computeMD5(for: hashFile, isCancelled: { true }) == nil, "MD5 respects cancellation")
        expect(FileInspectorWindowController.computeSHA256(for: hashFile)?.count == 64, "SHA256 returns 64 hex chars")
        expect(FileInspectorWindowController.computeMD5(for: hashFile)?.count == 32, "MD5 returns 32 hex chars")

        // 4. ProGate 统一门禁：6 项 PRO 功能在预览阶段全部开放并统一带 PRO 标
        expect(ProFeature.allCases.count == 6, "ProFeature defines all 6 first-batch Pro tools")
        for feature in ProFeature.allCases {
            expect(ProGate.isAvailable(feature), "ProGate previewOpen unlocks \(feature.rawValue)")
            expect(ProGate.canUse(feature), "ProGate.canUse allows \(feature.rawValue)")
        }
        expect(ProGate.menuTitle("菜单栏收纳").hasSuffix("PRO"), "ProGate.menuTitle appends PRO badge")
        expect(ProGate.buttonTitle("长截图").hasSuffix("PRO"), "ProGate.buttonTitle appends PRO badge")
    }
}
