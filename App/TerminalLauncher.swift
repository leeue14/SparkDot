import Cocoa
import os

private let launcherLogger = Logger(subsystem: AppConfig.appBundleID, category: "TerminalLauncher")

/// 针对主流 macOS 终端提供原生「指定目录打开」和「指定目录直接运行 AI CLI」适配
enum TerminalLauncher {
    enum LaunchFeedback {
        case started(title: String, subtitle: String)
        case openedWithClipboardCommand(title: String, subtitle: String)
        case failed(title: String, detail: String)
    }

    static func openDirectory(
        _ dirURL: URL,
        in tool: ExternalTool,
        completion: @escaping (LaunchFeedback) -> Void
    ) {
        let dirPath = dirURL.path
        switch tool.id {
        case "cmux":
            DispatchQueue.global(qos: .userInitiated).async {
                let cli = "\(tool.targetPath)/Contents/Resources/bin/cmux"
                if FileManager.default.isExecutableFile(atPath: cli) {
                    let ok = runProcess(cli, arguments: ["new-workspace", "--cwd", dirPath, "--focus", "true"])
                        || runProcess(cli, arguments: [dirPath])
                    if ok {
                        activateApp(at: tool.targetPath)
                        completion(.started(title: L("已在 cmux 中打开", "Opened in cmux"), subtitle: dirURL.lastPathComponent))
                        return
                    }
                }
                openAppStandard(appPath: tool.targetPath, targetURL: dirURL, name: tool.name, completion: completion)
            }

        case "iterm":
            DispatchQueue.global(qos: .userInitiated).async {
                let cdCmd = "cd \(ExternalToolManager.shellEscape(dirPath))"
                let script = """
                tell application "iTerm"
                    activate
                    set newWin to (create window with default profile)
                    tell current session of newWin
                        write text "\(ExternalToolManager.appleScriptEscape(cdCmd))"
                    end tell
                end tell
                """
                if runProcess("/usr/bin/osascript", arguments: ["-e", script]) {
                    completion(.started(title: L("已在 iTerm2 中打开", "Opened in iTerm2"), subtitle: dirURL.lastPathComponent))
                } else {
                    openAppStandard(appPath: tool.targetPath, targetURL: dirURL, name: tool.name, completion: completion)
                }
            }

        case "ghostty":
            DispatchQueue.global(qos: .userInitiated).async {
                let ok = runProcess("/usr/bin/open", arguments: ["-na", tool.targetPath, "--args", "--working-directory=\(dirPath)"])
                if ok {
                    completion(.started(title: L("已在 Ghostty 中打开", "Opened in Ghostty"), subtitle: dirURL.lastPathComponent))
                } else {
                    openAppStandard(appPath: tool.targetPath, targetURL: dirURL, name: tool.name, completion: completion)
                }
            }

        case "wezterm":
            DispatchQueue.global(qos: .userInitiated).async {
                let bin = "\(tool.targetPath)/Contents/MacOS/wezterm"
                if FileManager.default.isExecutableFile(atPath: bin),
                   launchDetachedProcess(bin, arguments: ["start", "--cwd", dirPath]) {
                    activateApp(at: tool.targetPath)
                    completion(.started(title: L("已在 WezTerm 中打开", "Opened in WezTerm"), subtitle: dirURL.lastPathComponent))
                } else {
                    openAppStandard(appPath: tool.targetPath, targetURL: dirURL, name: tool.name, completion: completion)
                }
            }

        case "kitty":
            DispatchQueue.global(qos: .userInitiated).async {
                let bin = "\(tool.targetPath)/Contents/MacOS/kitty"
                if FileManager.default.isExecutableFile(atPath: bin),
                   launchDetachedProcess(bin, arguments: ["--single-instance", "--directory", dirPath]) {
                    activateApp(at: tool.targetPath)
                    completion(.started(title: L("已在 Kitty 中打开", "Opened in Kitty"), subtitle: dirURL.lastPathComponent))
                } else {
                    openAppStandard(appPath: tool.targetPath, targetURL: dirURL, name: tool.name, completion: completion)
                }
            }

        case "alacritty":
            DispatchQueue.global(qos: .userInitiated).async {
                let ok = runProcess("/usr/bin/open", arguments: ["-na", tool.targetPath, "--args", "--working-directory", dirPath])
                if ok {
                    completion(.started(title: L("已在 Alacritty 中打开", "Opened in Alacritty"), subtitle: dirURL.lastPathComponent))
                } else {
                    openAppStandard(appPath: tool.targetPath, targetURL: dirURL, name: tool.name, completion: completion)
                }
            }

        case "warp":
            var comps = URLComponents()
            comps.scheme = "warp"
            comps.host = "action"
            comps.path = "/new_tab"
            comps.queryItems = [URLQueryItem(name: "path", value: dirPath)]
            if let warpURL = comps.url, NSWorkspace.shared.open(warpURL) {
                completion(.started(title: L("已在 Warp 中打开", "Opened in Warp"), subtitle: dirURL.lastPathComponent))
            } else {
                openAppStandard(appPath: tool.targetPath, targetURL: dirURL, name: tool.name, completion: completion)
            }

        default:
            openAppStandard(appPath: tool.targetPath, targetURL: dirURL, name: tool.name, completion: completion)
        }
    }

    static func runCLI(
        _ cliPath: String,
        cliDisplayName: String,
        inDirectory dirURL: URL,
        using terminal: ExternalTool,
        completion: @escaping (LaunchFeedback) -> Void
    ) {
        let dirPath = dirURL.path
        let escapedDir = ExternalToolManager.shellEscape(dirPath)
        let escapedCLI = ExternalToolManager.shellEscape(cliPath)
        let shellCommand = "cd \(escapedDir) && \(escapedCLI)"

        DispatchQueue.global(qos: .userInitiated).async {
            switch terminal.id {
            case "cmux":
                let cmuxBin = "\(terminal.targetPath)/Contents/Resources/bin/cmux"
                if FileManager.default.isExecutableFile(atPath: cmuxBin) {
                    // 确保 cmux 已经启动，如未启动则先拉起并短暂等待控制 Socket 就绪
                    if NSRunningApplication.runningApplications(withBundleIdentifier: "com.cmuxterm.app").isEmpty {
                        _ = runProcess("/usr/bin/open", arguments: ["-a", terminal.targetPath])
                        Thread.sleep(forTimeInterval: 1.0)
                    }
                    let ok = runProcess(cmuxBin, arguments: [
                        "new-workspace",
                        "--cwd", dirPath,
                        "--command", cliPath,
                        "--focus", "true"
                    ])
                    if ok {
                        activateApp(at: terminal.targetPath)
                        completion(.started(title: L("已在 cmux 中启动 \(cliDisplayName)", "Started \(cliDisplayName) in cmux"), subtitle: dirURL.lastPathComponent))
                        return
                    }
                }
                fallbackTerminalAppleScript(shellCommand: shellCommand, cliDisplayName: cliDisplayName, dirName: dirURL.lastPathComponent, completion: completion)

            case "iterm":
                let loginCmd = "/bin/zsh -lc \(ExternalToolManager.shellEscape(shellCommand))"
                let script = """
                tell application "iTerm"
                    activate
                    create window with default profile command "\(ExternalToolManager.appleScriptEscape(loginCmd))"
                end tell
                """
                if runProcess("/usr/bin/osascript", arguments: ["-e", script]) {
                    completion(.started(title: L("已在 iTerm2 中启动 \(cliDisplayName)", "Started \(cliDisplayName) in iTerm2"), subtitle: dirURL.lastPathComponent))
                } else {
                    fallbackTerminalAppleScript(shellCommand: shellCommand, cliDisplayName: cliDisplayName, dirName: dirURL.lastPathComponent, completion: completion)
                }

            case "ghostty":
                let ok = runProcess("/usr/bin/open", arguments: [
                    "-na", terminal.targetPath,
                    "--args", "--working-directory=\(dirPath)",
                    "-e", "/bin/zsh", "-lc", shellCommand
                ])
                if ok {
                    completion(.started(title: L("已在 Ghostty 中启动 \(cliDisplayName)", "Started \(cliDisplayName) in Ghostty"), subtitle: dirURL.lastPathComponent))
                } else {
                    fallbackTerminalAppleScript(shellCommand: shellCommand, cliDisplayName: cliDisplayName, dirName: dirURL.lastPathComponent, completion: completion)
                }

            case "wezterm":
                let bin = "\(terminal.targetPath)/Contents/MacOS/wezterm"
                if FileManager.default.isExecutableFile(atPath: bin),
                   launchDetachedProcess(bin, arguments: ["start", "--cwd", dirPath, "--", "/bin/zsh", "-lc", shellCommand]) {
                    activateApp(at: terminal.targetPath)
                    completion(.started(title: L("已在 WezTerm 中启动 \(cliDisplayName)", "Started \(cliDisplayName) in WezTerm"), subtitle: dirURL.lastPathComponent))
                } else {
                    fallbackTerminalAppleScript(shellCommand: shellCommand, cliDisplayName: cliDisplayName, dirName: dirURL.lastPathComponent, completion: completion)
                }

            case "kitty":
                let bin = "\(terminal.targetPath)/Contents/MacOS/kitty"
                if FileManager.default.isExecutableFile(atPath: bin),
                   launchDetachedProcess(bin, arguments: ["--directory", dirPath, "/bin/zsh", "-lc", shellCommand]) {
                    activateApp(at: terminal.targetPath)
                    completion(.started(title: L("已在 Kitty 中启动 \(cliDisplayName)", "Started \(cliDisplayName) in Kitty"), subtitle: dirURL.lastPathComponent))
                } else {
                    fallbackTerminalAppleScript(shellCommand: shellCommand, cliDisplayName: cliDisplayName, dirName: dirURL.lastPathComponent, completion: completion)
                }

            case "alacritty":
                let ok = runProcess("/usr/bin/open", arguments: [
                    "-na", terminal.targetPath,
                    "--args", "--working-directory", dirPath,
                    "-e", "/bin/zsh", "-lc", shellCommand
                ])
                if ok {
                    completion(.started(title: L("已在 Alacritty 中启动 \(cliDisplayName)", "Started \(cliDisplayName) in Alacritty"), subtitle: dirURL.lastPathComponent))
                } else {
                    fallbackTerminalAppleScript(shellCommand: shellCommand, cliDisplayName: cliDisplayName, dirName: dirURL.lastPathComponent, completion: completion)
                }

            case "terminal":
                fallbackTerminalAppleScript(shellCommand: shellCommand, cliDisplayName: cliDisplayName, dirName: dirURL.lastPathComponent, completion: completion)

            default:
                // Warp / OrcaTerm / XTerminal / Tabby / 自定义终端等不支持直接传 CLI 启动命令的终端：
                // 先确认能成功打开该终端，再把启动命令复制到剪贴板，避免启动失败时误覆盖剪贴板
                openDirectory(dirURL, in: terminal) { feedback in
                    switch feedback {
                    case .failed(let title, let detail):
                        completion(.failed(title: title, detail: detail))
                    case .started, .openedWithClipboardCommand:
                        DispatchQueue.main.async {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(shellCommand, forType: .string)
                        }
                        completion(.openedWithClipboardCommand(
                            title: L("已打开 \(terminal.name)", "Opened \(terminal.name)"),
                            subtitle: L("启动命令已复制，按 ⌘V 再回车就能运行", "Command copied. Press ⌘V, then Return")
                        ))
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private static func fallbackTerminalAppleScript(
        shellCommand: String,
        cliDisplayName: String,
        dirName: String,
        completion: @escaping (LaunchFeedback) -> Void
    ) {
        let script = """
        tell application "Terminal"
            activate
            do script "\(ExternalToolManager.appleScriptEscape(shellCommand))"
        end tell
        """
        if runProcess("/usr/bin/osascript", arguments: ["-e", script]) {
            completion(.started(title: L("已在终端中启动 \(cliDisplayName)", "Started \(cliDisplayName) in Terminal"), subtitle: dirName))
        } else {
            completion(.failed(title: L("启动 \(cliDisplayName) 失败", "Failed to Launch \(cliDisplayName)"), detail: L("请确认已授予 \(L10n.brandEnglishName) 控制终端的自动化权限。", "Please grant \(L10n.brandEnglishName) Automation permission to control your terminal.")))
        }
    }

    private static func openAppStandard(
        appPath: String,
        targetURL: URL,
        name: String,
        completion: @escaping (LaunchFeedback) -> Void
    ) {
        let appURL = URL(fileURLWithPath: appPath)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([targetURL], withApplicationAt: appURL, configuration: config) { _, error in
            if let error = error {
                completion(.failed(title: L("打开 \(name) 失败", "Couldn’t Open \(name)"), detail: error.localizedDescription))
            } else {
                completion(.started(title: L("正在打开 \(name)", "Opening \(name)"), subtitle: targetURL.lastPathComponent))
            }
        }
    }

    private static func activateApp(at appPath: String) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: appPath), configuration: config) { _, _ in }
    }

    /// 非阻塞拉起前台 GUI 终端（如 Kitty / WezTerm），重定向输出避免 64KB 管道死锁且不等待用户关闭终端窗口
    private static func launchDetachedProcess(_ executable: String, arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            return true
        } catch {
            launcherLogger.error("Detached launch \(executable, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    @discardableResult
    private static func runProcess(_ executable: String, arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let errPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe
        do {
            try process.run()
            // 先读完 stderr 再 waitUntilExit，避免子进程日志超 64KB 时管道阻塞死锁
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let errText = String(data: errData, encoding: .utf8) ?? ""
                launcherLogger.error("Process \(executable, privacy: .public) exited \(process.terminationStatus): \(errText, privacy: .public)")
                return false
            }
            return true
        } catch {
            launcherLogger.error("Process \(executable, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
