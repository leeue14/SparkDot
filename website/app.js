const i18n = {
  zh: {
    "brand.name": "闪点 · SparkDot",
    "nav.features": "核心功能",
    "nav.showcase": "场景演练",
    "nav.principles": "安全原则",
    "nav.shortcuts": "快捷键",
    "nav.faq": "常见问题",
    "hero.badge": "✦ v1.3.5 正式发布 · 支持 Homebrew 一行安装",
    "hero.title": "闪点 · SparkDot",
    "hero.lead": "把访达右键、原位冻结截图与无缝覆译、多应用智能平铺和 AI 代码打包融进一个 <strong>仅 ~3 MB 的纯原生 Swift</strong> 菜单栏伴侣。",
    "hero.p1": "纯原生 Swift",
    "hero.p2": "零第三方依赖",
    "hero.p3": "本地优先零遥测",
    "hero.p4": "源码公开免费用",
    "hero.download": "免费下载安装包",
    "hero.explore": "查看交互演练 →",
    "hero.cliHint": "自动校验 SHA-256 并清除隔离标记",
    "hero.copy": "复制命令",
    "hero.copied": "✓ 已复制",
    "hero.meta": "支持 macOS 13.0+ · Apple Silicon (M1–M4) & Intel 通用二进制 · 无需完整 Xcode",
    "sim.tabTranslate": "原位覆译",
    "sim.tabFinder": "访达右键",
    "sim.tabWindow": "智能分屏",
    "sim.translateReady": "点击右侧体验：英文原地无缝融合成中文",
    "sim.translateDone": "✓ 已按原网页底色无缝覆盖中文，点击可切回对照",
    "sim.btnTranslate": "✦ 体验原位覆译 (⌃⌥T)",
    "sim.btnOrig": "看原图",
    "sim.btnOverlay": "看覆译",
    "sim.ctxPack": "✦ 合并代码发给 AI",
    "sim.ctxPath": "📋 复制完整路径",
    "sim.ctxTerm": "⌘ 在 Ghostty / Cursor 打开",
    "sim.ctxSize": "📊 查看文件夹 Top 12 占用",
    "sim.ctxNew": "✨ 粘贴剪贴板为文件",
    "sim.winHint": "点击切换布局：自动避让最小尺寸限制",
    "sim.lay3": "3 窗防重叠",
    "sim.lay2": "左右分屏",
    "sim.layReset": "还原",
    "feat.eyebrow": "为什么选择闪点 · SparkDot",
    "feat.title": "一个原生小工具，顶替菜单栏里三四个常驻软件",
    "feat.sub": "不用 Electron、不占后台内存、没有广告订阅。每一项功能都围绕 Mac 开发者最高频的真实痛点打磨。",
    "m.size": "~3 MB",
    "m.sizeLabel": "安装包体积",
    "m.swiftLabel": "纯原生 Swift",
    "m.depLabel": "第三方依赖",
    "m.testLabel": "全量单测护航",
    "m.downloadsLabel": "累计下载",
    "f1.title": "访达右键全套补强",
    "f1.desc": "复制路径、原生弹窗新建嵌套文件、剪贴板一键存为 .png/.json/.md、切换系统隐藏点文件、真实图标快开 Ghostty / iTerm2 / Cursor / Antigravity。",
    "f2.title": "⌥S 冻结截图 · ⌃⌥T 原位覆译",
    "f2.desc": "双屏 1:1 冻结自动选窗、矩形/箭头/粗粒马赛克标注、原地钉住贴图、Apple Vision 离线提字；⌃⌥T 框选松手瞬间按原图底色把中文无缝盖回网页原位置。",
    "f3.title": "文件夹 Top 12 占用 & 哈希",
    "f3.desc": "彻底补齐访达显示“--”的缺口：右键异步统计文件夹总大小并绘制 Top 12 彩色占比条，单文件自动展示图片分辨率与流式 SHA-256 / MD5 校验。",
    "f4.title": "约束感知多应用分屏",
    "f4.desc": "支持同应用多窗口、二维残余空间协商防窗口被截断、3 窗自动把高最小尺寸应用移至主位防重叠，并支持 ⌃⌥Z 一键撤销。",
    "f5.title": "AI 代码打包 + 密钥自动拦截",
    "f5.desc": "多选代码文件或目录一键合并为带高亮与 Token 估算的 Markdown，复制 ASCII 目录树与 @路径引用，自动拦截 .env / .key / id_rsa。",
    "f6.title": "可选双模式 AI 引擎（默认关闭）",
    "f6.desc": "支持自带 Key（DeepSeek / OpenAI / 火山方舟 / 百炼 / Gemini / 本地 Ollama）或复用本机已登录的 agy / claude / codex CLI，解锁截图解释、文档速览与批量重命名。",
    "show.eyebrow": "实景与交互演练",
    "show.title": "开箱即用的顺滑手感",
    "show.sub": "从菜单栏到访达右键，再到全屏冻结截图与偏好设置，全套原生 Cocoa 体验，中英文一键实时热切换。",
    "show.t1": "全流程动态演示",
    "show.t2": "四大核心能力",
    "show.t3": "访达右键 & 离线 OCR",
    "show.p1Title": "截图、原位覆译、AI 追问与分屏一气呵成",
    "show.p1Desc": "无需在四五个菜单栏工具之间来回切换，所有动作都在原生系统层以毫秒级响应完成。",
    "show.p1b1": "按 ⌃⌥T 框选外文段落，松手即按原背景色原地盖回中文",
    "show.p1b2": "按 ⌥S 冻结屏幕标注、原地钉住贴图（支持滚轮缩放与右键再提字）",
    "show.p1b3": "AI 浮窗支持原生 Markdown 富文本排版、Tab 缓存秒切与多轮追问",
    "show.p2Title": "黑曜石炽金视觉 · 原生 macOS 手感",
    "show.p2Desc": "原生 Swift + AppKit 打造，标准系统窗口与标题栏，冷启动瞬间就绪，待机几乎零 CPU 占用，双架构同时原生支持 Apple Silicon 与 Intel Mac。",
    "show.p2b1": "5 页偏好设置：通用、右键菜单、终端应用、窗口整理、AI 引擎",
    "show.p2b2": "中英文界面无需重启实时切换，自动跟随 macOS 系统语言",
    "show.p2b3": "内置 GitHub Releases 更新检查与 Homebrew 丝滑升级",
    "show.p3Title": "把高频终端与开发操作放进访达右键",
    "show.p3Desc": "自动扫描本机已安装的终端、IDE 与 AI CLI 并展示真实图标，9 项右键菜单自由开关。",
    "show.p3b1": "自动识别 cmux / Ghostty / iTerm2 / Warp / Cursor / Antigravity / JetBrains",
    "show.p3b2": "支持右键直接离线识别图片文字（Apple Vision，支持中英日韩）",
    "show.p3b3": "空白处一键切换 .env / .git 隐藏文件显隐与智能整理桌面窗口",
    "prin.eyebrow": "设计原则与隐私承诺",
    "prin.title": "本地优先、零遥测，把密钥留在你自己的硬盘里",
    "prin.sub": "所有核心能力完全离线运行；即便给 AI 打包代码或启用可选 AI 引擎，也有硬性安全边界护航。",
    "p1.title": "100% 本地优先",
    "p1.desc": "右键增强、文件体积统计、SHA-256 校验、冻结截图与 Vision OCR 全部纯本地运行，零数据统计与埋点。",
    "p2.title": "敏感文件硬隔离",
    "p2.desc": "打包代码与 AI 文档分析默认跳过 .env、.pem、.key、id_rsa 与 credentials.json，API Key 存于 0600 私有目录，本地通信配 64 位随机令牌鉴权。",
    "p3.title": "低侵入、不抢键",
    "p3.desc": "窗口整理快捷键默认关闭，绝不与 Raycast / Rectangle 冲突；AI 引擎默认关闭，需要时才开启。",
    "p4.title": "纯原生、随时可退",
    "p4.desc": "不改系统底层文件，不装内核扩展；一条 brew uninstall --zap 即可干干净净彻底卸载。",
    "key.eyebrow": "效率快捷键",
    "key.title": "记住三个键，日常提效翻倍",
    "key.sub": "截图与原位翻译默认即开即用（无需辅助功能权限）；窗口整理快捷键按需开启。",
    "key.col1": "场景",
    "key.col2": "快捷键",
    "key.col3": "说明",
    "key.col4": "默认状态",
    "key.on": "默认开启",
    "key.opt": "可选开启",
    "k1.cat": "智能冻结截图",
    "k1.desc": "1:1 冻结屏幕 · 标注 · 钉图 · 提字 · 按 T 原位覆译",
    "k2.cat": "原位划区翻译",
    "k2.desc": "拖选英文区域，松手瞬间按原底色把中文无缝盖回网页原位",
    "k3.cat": "截图直接提字",
    "k3.desc": "框选直接 Apple Vision 离线识别文字并弹出编辑窗",
    "k4.cat": "多应用智能整理",
    "k4.desc": "双窗左右 / 双窗上下 / 2~4 窗防重叠智能平铺 / 一键撤销",
    "k5.cat": "单窗口经典分屏",
    "k5.desc": "半屏 / 铺满当前屏 / 舒适居中 / 2:1 分屏 / 移至下屏",
    "faq.eyebrow": "常见问题",
    "faq.title": "上手前你可能想确认的事",
    "q1.q": "SparkDot 是免费的吗？协议是什么？",
    "q1.a": "是的，采用 PolyForm Shield 1.0.0 源码公开协议：个人和公司都可以完全免费使用，零广告、零会员订阅、零联网激活，只是不得用来开发竞品。你既可以用 Homebrew / Releases 安装，也可以拉取源码自行审阅和本地编译。",
    "q2.q": "为什么手动下载 .dmg 时需要执行 xattr -cr？",
    "q2.a": "因为个人免费软件未购买每年 $99 的 Apple Developer 商业公证，macOS 会给浏览器下载的文件加上隔离标记。推荐使用 <code>brew install --cask leeue14/tap/sparkdot</code> 或一行 <code>curl</code> 脚本安装，会自动帮你清除隔离属性，一步到位。",
    "q3.q": "安装后访达右键没有出现 SparkDot 怎么办？",
    "q3.a": "首次启动时若检测到扩展未启用，SparkDot 会自动弹窗一键带你前往「系统设置 → 通用 → 登录项与扩展 → 访达扩展」，勾选 <strong>SparkDot</strong> 即可。极少数情况下重启访达（⌥ 右键 Dock 访达图标 → 重新开启）就会立刻显示。",
    "q4.q": "原位覆译需要配置 API Key 吗？",
    "q4.a": "不需要！原位覆译和快捷翻译都是免 Key、免模型开箱即用的（macOS 26+ 若已装系统离线翻译包还会静默走本地毫秒级离线翻译）。只有你想使用「AI 深度解释 / 文档速览 / 批量智能重命名」时才按需配置自己的 API Key 或本机 CLI。",
    "q5.q": "我已经装了 Raycast 或 Rectangle，快捷键会冲突吗？",
    "q5.a": "不会。窗口整理的全局快捷键默认是关闭的，你可以只用它的访达右键与 ⌥S / ⌃⌥T 截图覆译功能，或者在偏好设置中按需开启窗口快捷键。",
    "cta.title": "准备好让你的 Mac 顺手一倍了吗？",
    "cta.sub": "仅 ~3 MB 的纯原生 Swift 效率伴侣，一行 Homebrew 命令 10 秒完成安装。",
    "cta.download": "立即下载 v1.3.5",
    "cta.github": "查看 GitHub 仓库 →",
    "footer.desc": "作者：程序员Lee（10 年在职程序员，专注实用 AI 与 macOS 效率工具 · 抖音号 65996391706）。",
    "footer.prod": "产品",
    "footer.releases": "下载最新版",
    "footer.open": "项目与源码",
    "footer.issues": "问题反馈 & 建议",
    "footer.follow": "关注与赞赏",
    "footer.douyin": "抖音 · 程序员Lee",
    "footer.coffee": "微信赞赏 ☕",
    "footer.made": "Built with 100% Native Swift · Zero Telemetry"
  },
  en: {
    "brand.name": "SparkDot",
    "nav.features": "Features",
    "nav.showcase": "Showcase",
    "nav.principles": "Privacy",
    "nav.shortcuts": "Shortcuts",
    "nav.faq": "FAQ",
    "hero.badge": "✦ v1.3.5 Released · Now on Homebrew Cask",
    "hero.title": "SparkDot",
    "hero.lead": "Unify Finder right-click utilities, in-place freeze capture & seamless overlay translation, smart window tiling, and AI code packing in a <strong>~3 MB 100% native Swift</strong> menu bar app.",
    "hero.p1": "100% Native Swift",
    "hero.p2": "Zero Dependencies",
    "hero.p3": "Local First · Zero Telemetry",
    "hero.p4": "Source-Available & Free",
    "hero.download": "Download Free",
    "hero.explore": "Interactive Demo →",
    "hero.cliHint": "Verifies SHA-256 & clears quarantine automatically",
    "hero.copy": "Copy",
    "hero.copied": "✓ Copied",
    "hero.meta": "macOS 13.0+ · Universal Binary (Apple Silicon M1–M4 & Intel) · No Full Xcode Required",
    "sim.tabTranslate": "In-Place Translate",
    "sim.tabFinder": "Finder Menu",
    "sim.tabWindow": "Window Tiling",
    "sim.translateReady": "Click to preview seamless background-matched overlay translation",
    "sim.translateDone": "✓ Translated seamlessly in place matching original page background",
    "sim.btnTranslate": "✦ Translate In-Place (⌃⌥T)",
    "sim.btnOrig": "Original",
    "sim.btnOverlay": "Overlay",
    "sim.ctxPack": "✦ Pack Code for AI",
    "sim.ctxPath": "📋 Copy Full Path",
    "sim.ctxTerm": "⌘ Open in Ghostty / Cursor",
    "sim.ctxSize": "📊 Folder Top 12 Space",
    "sim.ctxNew": "✨ Paste Clipboard as File",
    "sim.winHint": "Switch layouts: negotiates minimum window sizes automatically",
    "sim.lay3": "3-Win Anti-Overlap",
    "sim.lay2": "Left / Right",
    "sim.layReset": "Reset",
    "feat.eyebrow": "Why SparkDot?",
    "feat.title": "Replace 3–4 menu bar utilities with one tiny native Swift app",
    "feat.sub": "No Electron bloat, no background drain, no subscriptions—crafted for everyday macOS developer workflows.",
    "m.size": "~3 MB",
    "m.sizeLabel": "App Bundle Size",
    "m.swiftLabel": "Native Swift",
    "m.depLabel": "3rd-Party Deps",
    "m.testLabel": "Unit Tests Passing",
    "m.downloadsLabel": "Total Downloads",
    "f1.title": "Finder Right-Click Essentials",
    "f1.desc": "Copy paths, create nested files, save clipboard as .png/.json/.md, toggle dotfiles, and open folders in Ghostty / iTerm2 / Cursor / Antigravity with real app icons.",
    "f2.title": "⌥S Freeze Capture · ⌃⌥T In-Place Translate",
    "f2.desc": "1:1 multi-display freeze capture, annotations, smooth mosaic redaction, desktop pin, offline Vision OCR, plus ⌃⌥T drag-and-release translation that blends translated text straight back onto the webpage.",
    "f3.title": "Folder Top 12 Breakdown & Checksums",
    "f3.desc": "Async folder size totals with Top 12 space bars, image dimensions, and streaming SHA-256 / MD5 hashes right from Finder.",
    "f4.title": "Constraint-Aware Multi-App Tiling",
    "f4.desc": "Handles multiple windows per app, negotiates leftover space when apps enforce min widths/heights, prevents 3-window overlaps, and supports ⌃⌥Z undo.",
    "f5.title": "Secret-Safe AI Code Packer",
    "f5.desc": "Bundle files or directories into syntax-highlighted Markdown with token counts, ASCII trees, and @path refs while blocking .env / .key / id_rsa automatically.",
    "f6.title": "Optional Dual-Mode AI Engine (Off by Default)",
    "f6.desc": "Bring your own API key (DeepSeek, OpenAI, Ark, Qwen, Gemini, Ollama) or reuse local CLIs (agy, claude, codex) for AI explain, doc summaries, and batch smart rename.",
    "show.eyebrow": "Live Previews",
    "show.title": "Feels right at home on macOS",
    "show.sub": "Native Cocoa polish from menu bar to Finder right-click, with instant EN / 中文 switching.",
    "show.t1": "Animated Walkthrough",
    "show.t2": "Core Highlights",
    "show.t3": "Finder & Offline OCR",
    "show.p1Title": "Capture, translate in-place, ask AI, and tile windows seamlessly",
    "show.p1Desc": "Millisecond native response without juggling four separate background apps.",
    "show.p1b1": "Press ⌃⌥T, drag over text, release—seamless background-matched translation appears right in place",
    "show.p1b2": "Press ⌥S to annotate, pin to desktop with smooth zoom, or run offline Vision OCR",
    "show.p1b3": "AI panel renders rich native Markdown with cached tabs and multi-turn follow-up chat",
    "show.p2Title": "Obsidian Gold Visuals · Native macOS Craft",
    "show.p2Desc": "Built with pure Swift & AppKit for standard macOS windows, instant cold launch, and near-zero idle CPU on both Apple Silicon and Intel.",
    "show.p2b1": "5-tab Preferences: General, Finder Menu, Terminals & Apps, Window, AI Engine",
    "show.p2b2": "Live bilingual EN / 中文 hot-switch without restarting",
    "show.p2b3": "Built-in GitHub Releases updater and effortless Homebrew upgrades",
    "show.p3Title": "Developer power right inside Finder's context menu",
    "show.p3Desc": "Detects installed terminals, IDEs, and AI CLIs automatically with crisp native icons.",
    "show.p3b1": "Auto-detects cmux, Ghostty, iTerm2, Warp, Cursor, Antigravity, VS Code, JetBrains & more",
    "show.p3b2": "Right-click any image for offline Apple Vision OCR (CN / EN / JP / KR)",
    "show.p3b3": "Toggle hidden dotfiles and arrange desktop windows right from blank space",
    "prin.eyebrow": "Design Principles & Privacy",
    "prin.title": "Local-first, zero telemetry, secrets stay on your disk",
    "prin.sub": "Core utilities work 100% offline. Even when packing code for AI, strict guardrails keep credentials safe.",
    "p1.title": "100% Local First",
    "p1.desc": "Finder actions, folder inspection, SHA-256 hashing, freeze capture, and Vision OCR run entirely on-device with zero analytics.",
    "p2.title": "Hard Secret Protection",
    "p2.desc": "Automatically excludes .env, .pem, .key, id_rsa, and credentials.json; BYOK keys stay in a chmod 0600 private directory, and local IPC uses a 64-char random auth token.",
    "p3.title": "Zero Shortcut Conflicts",
    "p3.desc": "Window hotkeys are opt-in by default so Raycast and Rectangle users never hit conflicts; AI engine stays off until enabled.",
    "p4.title": "Clean & Reversible",
    "p4.desc": "No system file hacks, no kernel extensions. Uninstall cleanly anytime with a single brew uninstall --zap.",
    "key.eyebrow": "Keyboard Shortcuts",
    "key.title": "Three shortcuts to supercharge your day",
    "key.sub": "Capture and in-place translation work out of the box without Accessibility permission.",
    "key.col1": "Category",
    "key.col2": "Shortcut",
    "key.col3": "Description",
    "key.col4": "Default",
    "key.on": "Enabled",
    "key.opt": "Opt-in",
    "k1.cat": "Smart Freeze Capture",
    "k1.desc": "1:1 screen freeze · annotate · pin · OCR · press T for in-place translation",
    "k2.cat": "In-Place Translate",
    "k2.desc": "Drag over foreign text and release—translated text blends right back on screen",
    "k3.cat": "Direct Capture OCR",
    "k3.desc": "Select area for instant offline Apple Vision OCR & editor panel",
    "k4.cat": "Multi-App Tiling",
    "k4.desc": "2-App Left/Right · Top/Bottom · Smart 2–4 Window Tile · Undo",
    "k5.cat": "Single Window Halves",
    "k5.desc": "Halves · Maximize · Center · 2/3 & 1/3 · Next Display",
    "faq.eyebrow": "FAQ",
    "faq.title": "Frequently asked questions",
    "q1.q": "Is SparkDot free? What license does it use?",
    "q1.a": "Yes! SparkDot is source-available under PolyForm Shield 1.0.0—free for personal and commercial use with zero ads, subscriptions, or telemetry (just no competing products). Install via Homebrew, grab a release DMG, or compile from source with ./install.sh.",
    "q2.q": "Why does manual DMG install need xattr -cr?",
    "q2.a": "As a free indie app without paid Apple notarization, macOS flags browser downloads with quarantine. Installing via <code>brew install --cask leeue14/tap/sparkdot</code> or the one-line <code>curl</code> script clears it automatically.",
    "q3.q": "Finder right-click menu isn't showing up?",
    "q3.a": "On launch, SparkDot detects if the extension is off and offers a one-click button straight to System Settings → General → Login Items & Extensions → Finder Extensions to enable <strong>SparkDot</strong>.",
    "q4.q": "Does In-Place Translate require an API key?",
    "q4.a": "No! In-place overlay translation works out of the box with zero API keys (and silently uses Apple's offline Translation framework on macOS 26+ when language packs are installed).",
    "q5.q": "Will it conflict with Raycast or Rectangle?",
    "q5.a": "Not at all. Global window hotkeys are disabled by default so SparkDot coexists peacefully with your existing window manager.",
    "cta.title": "Ready to make your Mac twice as effortless?",
    "cta.sub": "~3 MB native Swift productivity companion. Install in 10 seconds with Homebrew.",
    "cta.download": "Download v1.3.5",
    "cta.github": "View on GitHub →",
    "footer.desc": "Created by Coder Lee (10-year software engineer sharing practical AI & macOS tools · Douyin ID 65996391706).",
    "footer.prod": "Product",
    "footer.releases": "Latest Release",
    "footer.open": "Project & Source",
    "footer.issues": "Issues & Feedback",
    "footer.follow": "Connect & Support",
    "footer.douyin": "Douyin · Coder Lee",
    "footer.coffee": "WeChat Coffee ☕",
    "footer.made": "Built with 100% Native Swift · Zero Telemetry"
  }
};

let currentLang = (() => {
  const params = new URLSearchParams(window.location.search);
  const q = params.get("lang");
  if (q === "en" || q === "zh") return q;
  const saved = localStorage.getItem("sparkdot_lang");
  if (saved === "en" || saved === "zh") return saved;
  return navigator.language.toLowerCase().startsWith("zh") ? "zh" : "en";
})();

let currentTheme = localStorage.getItem("sparkdot_theme") || "dark";
let currentCli = "brew";
let simTranslated = false;
let simShowOrig = false;

const cliCommands = {
  brew: "brew install --cask leeue14/tap/sparkdot",
  curl: "curl -fsSL https://raw.githubusercontent.com/leeue14/SparkDot/main/scripts/install_release.sh | bash"
};

const ctxResults = {
  zh: {
    pack: "✓ 已打包 2 个 Swift 文件（约 1,420 Tokens）到剪贴板 · 🛡 自动跳过敏感文件：.env.production",
    path: "✓ 已复制 2 条完整路径：\n/Users/dev/SparkDot/App/AppDelegate.swift\n/Users/dev/SparkDot/App/WindowManager.swift",
    term: "✓ 已在 Ghostty 打开目录并自动 cd 到 /Users/dev/SparkDot（支持自定义默认终端）",
    size: "📊 目录总大小 42.8 MB · Top 占用：build/ (64%) · Resources/ (18%) · docs/ (12%)",
    new: "✨ 已自动识别剪贴板为 PNG 图像，保存为 SparkDot_2026-12-04.png 并在访达高亮选中"
  },
  en: {
    pack: "✓ Packed 2 Swift files (~1,420 tokens) to clipboard · 🛡 Blocked secret: .env.production",
    path: "✓ Copied 2 full paths:\n/Users/dev/SparkDot/App/AppDelegate.swift\n/Users/dev/SparkDot/App/WindowManager.swift",
    term: "✓ Opened /Users/dev/SparkDot in Ghostty with real native app icon",
    size: "📊 Folder Total 42.8 MB · Top items: build/ (64%) · Resources/ (18%) · docs/ (12%)",
    new: "✨ Detected PNG image in clipboard, saved as SparkDot_2026-12-04.png & revealed in Finder"
  }
};

let cachedDownloadStats = null;

function applyTheme(theme) {
  currentTheme = theme;
  document.documentElement.setAttribute("data-theme", theme);
  localStorage.setItem("sparkdot_theme", theme);
  document.getElementById("themeIcon").textContent = theme === "dark" ? "☀️" : "🌙";
}

function applyLang(lang) {
  currentLang = lang;
  document.documentElement.lang = lang === "zh" ? "zh-CN" : "en";
  localStorage.setItem("sparkdot_lang", lang);
  document.getElementById("langLabel").textContent = lang === "zh" ? "EN" : "中文";
  const dict = i18n[lang];
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    const key = el.getAttribute("data-i18n");
    if (dict[key] !== undefined) {
      el.innerHTML = dict[key];
    }
  });
  updateTranslateDemoUI();
  renderDownloadStats(cachedDownloadStats);
}

function updateTranslateDemoUI() {
  const card = document.getElementById("simWebCard");
  const badge = document.getElementById("simWebBadge");
  const title = document.getElementById("simWebTitle");
  const p1 = document.getElementById("simWebP1");
  const p2 = document.getElementById("simWebP2");
  const status = document.getElementById("simTranslateStatus");
  const triggerBtn = document.getElementById("simTriggerTranslate");
  const toggleBtn = document.getElementById("simToggleOrig");

  const showZH = simTranslated && !simShowOrig;
  card.classList.toggle("translated", showZH);

  if (showZH) {
    badge.textContent = "Swift · 原生 macOS";
    title.textContent = "识别文字并在网页原位置无缝覆译";
    p1.textContent = "按下 ⌃⌥T 拖选任意英文网页或终端报错，松手瞬间 SparkDot 自动采样原图局部背景色，把中文直接盖回原来位置。";
    p2.textContent = "告别丑陋的黑底白字贴纸，无需 API Key。按空格键随时切回原图对比。";
    status.textContent = i18n[currentLang]["sim.translateDone"];
    triggerBtn.style.display = "none";
    toggleBtn.style.display = "inline-flex";
    toggleBtn.textContent = i18n[currentLang]["sim.btnOrig"];
  } else {
    badge.textContent = "Swift · Native macOS";
    title.textContent = "Recognize text and translate seamlessly in place";
    p1.textContent = "Press ⌃⌥T to drag across any English webpage or terminal error. Release your mouse and SparkDot samples the local background color to replace text directly in place.";
    p2.textContent = "No ugly black sticky bars, no API key required. Press Space anytime to compare with the original text.";
    status.textContent = i18n[currentLang]["sim.translateReady"];
    if (simTranslated) {
      triggerBtn.style.display = "none";
      toggleBtn.style.display = "inline-flex";
      toggleBtn.textContent = i18n[currentLang]["sim.btnOverlay"];
    } else {
      triggerBtn.style.display = "inline-flex";
      toggleBtn.style.display = "none";
    }
  }
}

// Theme & Language toggles
document.getElementById("themeToggle").addEventListener("click", () => {
  applyTheme(currentTheme === "dark" ? "light" : "dark");
});

document.getElementById("langToggle").addEventListener("click", () => {
  applyLang(currentLang === "zh" ? "en" : "zh");
});

// CLI Tabs & Copy
document.querySelectorAll(".cli-tab").forEach((btn) => {
  btn.addEventListener("click", () => {
    document.querySelectorAll(".cli-tab").forEach((b) => {
      b.classList.remove("active");
      b.setAttribute("aria-selected", "false");
    });
    btn.classList.add("active");
    btn.setAttribute("aria-selected", "true");
    currentCli = btn.dataset.cli;
    document.getElementById("cliCommandRaw").textContent = cliCommands[currentCli];
  });
});

document.getElementById("copyCliBtn").addEventListener("click", async () => {
  const btn = document.getElementById("copyCliBtn");
  try {
    await navigator.clipboard.writeText(cliCommands[currentCli]);
  } catch {
    const ta = document.createElement("textarea");
    ta.value = cliCommands[currentCli];
    document.body.appendChild(ta);
    ta.select();
    document.execCommand("copy");
    ta.remove();
  }
  btn.classList.add("copied");
  btn.textContent = i18n[currentLang]["hero.copied"];
  setTimeout(() => {
    btn.classList.remove("copied");
    btn.textContent = i18n[currentLang]["hero.copy"];
  }, 1800);
});

// Simulator Mode Tabs
document.querySelectorAll(".sim-pill").forEach((pill) => {
  pill.addEventListener("click", () => {
    document.querySelectorAll(".sim-pill").forEach((p) => p.classList.remove("active"));
    pill.classList.add("active");
    const target = pill.dataset.sim;
    document.querySelectorAll(".sim-scene").forEach((s) => s.classList.remove("active"));
    document.getElementById(`sim-${target}`).classList.add("active");
  });
});

// Simulator Scene 1: In-Place Translate Trigger
document.getElementById("simTriggerTranslate").addEventListener("click", () => {
  const card = document.getElementById("simWebCard");
  card.classList.remove("scanning");
  void card.offsetWidth;
  card.classList.add("scanning");
  setTimeout(() => {
    simTranslated = true;
    simShowOrig = false;
    updateTranslateDemoUI();
  }, 380);
});

document.getElementById("simToggleOrig").addEventListener("click", () => {
  simShowOrig = !simShowOrig;
  updateTranslateDemoUI();
});

// Simulator Scene 2: Context Menu
document.querySelectorAll(".ctx-item").forEach((item) => {
  item.addEventListener("click", () => {
    document.querySelectorAll(".ctx-item").forEach((i) => i.classList.remove("active"));
    item.classList.add("active");
    const key = item.dataset.ctx;
    document.getElementById("simCtxOutput").textContent = ctxResults[currentLang][key];
  });
});

// Simulator Scene 3: Window Tiling
const layouts = {
  three: {
    winA: { left: "51%", top: "4%", width: "45%", height: "44%" },
    winB: { left: "51%", top: "52%", width: "45%", height: "44%" },
    winC: { left: "4%", top: "4%", width: "44%", height: "92%" }
  },
  two: {
    winA: { left: "4%", top: "4%", width: "45%", height: "92%" },
    winB: { left: "51%", top: "4%", width: "45%", height: "92%" },
    winC: { left: "66%", top: "64%", width: "28%", height: "28%" }
  },
  reset: {
    winA: { left: "6%", top: "10%", width: "52%", height: "70%" },
    winB: { left: "42%", top: "22%", width: "48%", height: "64%" },
    winC: { left: "24%", top: "36%", width: "44%", height: "52%" }
  }
};

document.querySelectorAll("[data-layout]").forEach((btn) => {
  btn.addEventListener("click", () => {
    const mode = btn.dataset.layout;
    const cfg = layouts[mode];
    Object.entries(cfg).forEach(([id, style]) => {
      const el = document.getElementById(id);
      Object.assign(el.style, style);
    });
    document.querySelectorAll("[data-layout]").forEach((b) => b.classList.add("ghost"));
    btn.classList.remove("ghost");
  });
});

// Showcase Tabs
document.querySelectorAll(".showcase-tab").forEach((tab) => {
  tab.addEventListener("click", () => {
    document.querySelectorAll(".showcase-tab").forEach((t) => t.classList.remove("active"));
    tab.classList.add("active");
    const key = tab.dataset.show;
    document.querySelectorAll(".showcase-panel").forEach((p) => p.classList.remove("active"));
    document.getElementById(`show-${key}`).classList.add("active");
  });
});

// FAQ Accordion
document.querySelectorAll(".faq-q").forEach((btn) => {
  btn.addEventListener("click", () => {
    const item = btn.closest(".faq-item");
    const wasOpen = item.classList.contains("open");
    document.querySelectorAll(".faq-item").forEach((i) => i.classList.remove("open"));
    if (!wasOpen) item.classList.add("open");
  });
});

// Scroll Reveal
const observer = new IntersectionObserver(
  (entries) => {
    entries.forEach((entry) => {
      if (entry.isIntersecting) {
        entry.target.classList.add("visible");
        observer.unobserve(entry.target);
      }
    });
  },
  { threshold: 0.12 }
);
document.querySelectorAll(".reveal").forEach((el) => observer.observe(el));

// Download Stats (served from static daily snapshot to avoid API rate limits)
function renderDownloadStats(stats) {
  if (!stats || typeof stats.total !== "number") return;
  const countEl = document.getElementById("totalDownloadsCount");
  const pillEl = document.getElementById("downloadsMetricPill");
  if (countEl) {
    countEl.textContent = stats.total.toLocaleString();
  }
  if (pillEl) {
    const dateStr = (stats.updated_at || "").slice(0, 10);
    const dmg = typeof stats.dmg_total === "number" ? stats.dmg_total : 0;
    const zip = typeof stats.zip_total === "number" ? stats.zip_total : 0;
    const latestTag = stats.latest_version || "";
    const latestCnt = typeof stats.latest_downloads === "number" ? stats.latest_downloads : 0;
    pillEl.title =
      currentLang === "zh"
        ? `DMG（含 Homebrew）: ${dmg} · ZIP（含应用内更新）: ${zip} · ${latestTag}: ${latestCnt} · 更新于 ${dateStr}`
        : `DMG (incl. Homebrew): ${dmg} · ZIP (incl. in-app updates): ${zip} · ${latestTag}: ${latestCnt} · Updated ${dateStr}`;
  }
}

async function loadDownloadStats() {
  try {
    const resp = await fetch("./stats/downloads.json", { cache: "no-cache" });
    if (!resp.ok) return;
    cachedDownloadStats = await resp.json();
    renderDownloadStats(cachedDownloadStats);
  } catch {
    // Keep static fallback count silently
  }
}

// Initialize
applyTheme(currentTheme);
applyLang(currentLang);
loadDownloadStats();
