const DOWNLOAD_DISPLAY_THRESHOLD = 500;

const ICON_SUN = `<svg class="ui-svg" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg>`;
const ICON_MOON = `<svg class="ui-svg" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8Z"/></svg>`;

const i18n = {
  zh: {
    "page.title": "闪点 · SparkDot — 免费纯原生 macOS 访达右键、50ms 冻结截图 OCR、原位翻译与窗口分屏工具",
    "brand.name": "闪点 · SparkDot",
    "nav.stage": "在线体验",
    "nav.promo": "宣传片",
    "nav.features": "核心能力",
    "nav.principles": "安全原则",
    "nav.shortcuts": "快捷键",
    "nav.changelog": "更新日志",
    "nav.faq": "常见问题",
    "nav.download": "免费下载",
    "hero.badge": "v1.3.10 · 快捷键可自录 · 兼容新版苹果三件套",
    "hero.title": "让 macOS 顺手到<br />像系统本来就这样",
    "hero.lead": "访达右键、截图、提字、翻译和分屏，装在一个 <strong>约 3 MB 的原生小工具</strong>里。",
    "hero.download": "免费下载 v1.3.10",
    "hero.watchPromo": "看 38 秒宣传片",
    "hero.copy": "复制",
    "hero.copied": "✓ 已复制",
    "hero.meta": "<span>macOS 13.0+</span><span>Apple Silicon &amp; Intel</span><span>零广告 · 零遥测</span><span>源码公开免费用</span>",
    "sim.tabTranslate": "原位覆译",
    "sim.tabPicker": "像素取色",
    "sim.tabFinder": "访达右键",
    "sim.tabWindow": "智能分屏",
    "sim.asideTitle": "像网页本来就是中文一样自然",
    "sim.asideKicker": "原位翻译 · ⌃⌥T",
    "sim.asideDesc": "自动采样原图底色与字号排版，直接在原位置替换文字；免 API Key 开箱即用，macOS 26+ 支持静默离线翻译。",
    "sim.asideB1": "自动背景取色融合，告别黑底贴纸",
    "sim.asideB2": "空格键随时对照原文 / 译文",
    "sim.asideB3": "支持直接拖选终端报错与图片文字",
    "sim.translateReady": "点击右侧按钮：实时预览英文原位无缝覆译成中文",
    "sim.translateDone": "✓ 已按原网页底色无缝覆盖中文，点击可切回对照",
    "sim.btnTranslate": "体验原位覆译 (⌃⌥T)",
    "sim.btnOrig": "看原图",
    "sim.btnOverlay": "看覆译",
    "sim.pickCoord": "坐标",
    "sim.pickVal": "色值",
    "sim.pickCopyHint": "点击或按 C 复制色值",
    "sim.pickerHint": "移动光标体验 2x Retina 6× 近邻放大取色，点击任意像素复制",
    "sim.btnCopyColor": "复制色值",
    "sim.toastCopiedPrefix": "已复制 ",
    "sim.blockedTag": "自动拦截",
    "sim.ctxPack": "合并代码发给 AI",
    "sim.ctxPath": "复制完整路径",
    "sim.ctxTerm": "在 Ghostty / Cursor 打开",
    "sim.ctxSize": "查看文件夹 Top 12 占用",
    "sim.ctxNew": "粘贴剪贴板为文件",
    "sim.winHint": "点击切换布局：二维协商窗口最小尺寸，杜绝重叠裁切",
    "sim.lay3": "3 窗防重叠",
    "sim.lay2": "左右分屏",
    "sim.layReset": "还原",
    "promo.eyebrow": "宣传片 · 38 秒",
    "promo.title": "38 秒看懂闪点能替你省多少事",
    "promo.sub": "访达右键、原位覆译、截图报错问 AI，一条短片看全真实使用节奏。",
    "promo.badge": "00:38 · 1080p HD · 有声演示",
    "feat.eyebrow": "功能",
    "feat.title": "每一项细节，都按系统级原生打磨",
    "feat.sub": "没有跨平台外壳，界面和手感都跟 macOS 一致。",
    "f1.title": "访达右键全套补强",
    "f1.desc": "常用文件夹一键直达与移动、打包干净 ZIP（剔除 .DS_Store）、新建嵌套文件与 Office 文档、离线识字扫二维码，真实图标快开终端与 IDE。",
    "f2.title": "~50ms 瞬时冻结截图 · 标注与离线提字",
    "f2.desc": "按下快捷键约 50 毫秒就冻结屏幕，几块屏一起截。可以打中文标注、加 ①②③ 序号、打马赛克、钉在桌面，也能离线认出图里的文字。",
    "f1.kicker": "访达右键",
    "f2.kicker": "截图 · ⌃⌘A",
    "f3.title": "文件夹 Top 12 占用 &amp; 哈希校验",
    "f3.desc": "访达里文件夹大小只显示“--”，闪点会算出真实大小，画出最占空间的 12 项。单个文件能直接看图片分辨率和 SHA-256 / MD5。",
    "f3.kicker": "大小与校验",
    "f6.kicker": "AI 与分屏",
    "f6.title": "可选双模式 AI 引擎 · 智能防重叠分屏",
    "f6.desc": "AI 默认关闭不打扰；开启后可复用本机已登录的 agy / claude / codex CLI（免配 Key）或自带任意兼容 API，解锁截图深度解释、文档速览与批量智能重命名。",
    "mock.capStep1": "自动吸附窗口边界，拖拽即选",
    "mock.capStep2": "支持原生中文输入法，原地落笔不跳动",
    "mock.capNote": "此处直接定位到根因 → 按 ⌘C 复制",
    "mock.capTools": "矩形 · 箭头 · 文字 · ① 序号 · 马赛克 · 钉图 · 提字 · 覆译",
    "mock.fm1": "复制完整路径",
    "mock.fm2": "常用文件夹 (直达 / 移动 / 复制)",
    "mock.fm3": "新建文件 (Markdown / Office / JSON)",
    "mock.fm4": "在此处打开 (Ghostty / Cursor)",
    "mock.fm5": "打包干净 ZIP / 离线识字扫二维码",
    "mock.ai1": "直接复用本机 agy / claude / codex 登录态，截图报错一键定位根因并支持多轮追问。",
    "mock.ai2": "自动探测应用最小宽高约束，2~4 窗平铺永不截断重叠，⌃⌥Z 一键瞬间还原。",
    "cmp.kicker": "一个就够",
    "cmp.title": "一个 ~3 MB 原生伴侣，替掉菜单栏四五个常驻工具",
    "cmp.desc": "待机近零 CPU、无后台广告与弹窗订阅，随时一条 <code>brew uninstall --zap</code> 干干净净退场。",
    "cmp.t1": "访达右键工具",
    "cmp.t2": "截图标注与贴图",
    "cmp.t3": "离线 OCR 与划屏翻译",
    "cmp.t4": "窗口分屏管理",
    "cmp.t5": "AI 代码打包脚本",
    "m.size": "~3 MB",
    "m.sizeLabel": "通用二进制体积",
    "m.speedLabel": "截图唤起耗时",
    "m.depLabel": "第三方依赖与遥测",
    "m.freeValue": "免费",
    "m.freeLabel": "不用订阅",
    "m.downloadsLabel": "累计下载",
    "prin.eyebrow": "隐私",
    "prin.title": "文字和密钥都留在你的 Mac 上",
    "prin.sub": "核心功能都在本机离线运行。给 AI 打包代码时，密钥和私钥文件会被自动挡在外面。",
    "code.comment": "// 合并选中目录并复制给 AI（自动过滤二进制与密钥）",
    "code.b1": "- .env.local                  [自动拦截敏感密钥]",
    "code.b2": "- secrets/service_key.pem     [自动拦截私钥文件]",
    "code.b3": "- ~/.ssh/id_rsa               [自动拦截 SSH 密钥]",
    "p1.title": "100% 本地优先",
    "p1.desc": "右键增强、空间统计、SHA-256 校验、冻结截图与 Vision OCR 全部纯本地运行，零数据埋点。",
    "p2.title": "敏感文件硬隔离",
    "p2.desc": "默认跳过 .env、.pem、.key、id_rsa 与 credentials.json，API Key 存于 0600 私有目录，本地通信配 64 位随机令牌。",
    "p3.title": "低侵入、不抢键",
    "p3.desc": "窗口整理快捷键默认关闭，不与 Raycast / Rectangle 冲突；AI 引擎默认关闭，需要时才开启。",
    "p4.title": "纯原生、随时可退",
    "p4.desc": "不改系统底层文件，不装内核扩展；一条 brew uninstall --zap 即可彻底干净卸载。",
    "key.eyebrow": "快捷键",
    "key.title": "三个快捷键，都能换成你顺手的",
    "key.sub": "截图、提字和翻译装好就能用，不需要辅助功能权限。在设置的“截图”页可以录成任意组合。",
    "key.col1": "场景",
    "key.col2": "快捷键",
    "key.col3": "说明",
    "key.col4": "默认状态",
    "key.on": "默认开启",
    "key.opt": "可选开启",
    "k1.cat": "智能冻结截图",
    "k1.desc": "~50ms 冻结双屏 · 文字/序号/马赛克标注 · 钉图 · 提字 · 按 T 原位覆译",
    "k2.cat": "原位划区翻译",
    "k2.desc": "拖选英文区域，松手瞬间按原底色把中文无缝盖回网页原位",
    "k3.cat": "截图直接提字",
    "k3.desc": "框选松手离线识别并直接复制，也可在设置里改成弹出编辑窗",
    "k4.cat": "多应用智能整理",
    "k4.desc": "双窗左右 / 双窗上下 / 2~4 窗防重叠智能平铺 / 一键撤销",
    "k5.cat": "单窗口经典分屏",
    "k5.desc": "半屏 / 铺满当前屏 / 舒适居中 / 2:1 分屏 / 移至下屏",
    "chg.eyebrow": "更新日志",
    "chg.title": "持续打磨，响应真实反馈",
    "chg.sub": "近期三个版本的重点更新，每一项都来自真实使用场景与社区建议。",
    "chg.latest": "最新",
    "chg.v1310Title": "兼容新版苹果三件套，未安装项自动隐藏",
    "chg.v1310L1": "修复新建 Pages / Numbers / Keynote 时无法识别新版 Creator Studio（com.apple.*）而误报未安装的问题，新老版本均兼容。",
    "chg.v1310L2": "开启苹果三件套选项后，右键「新建文件」里只显示本机已安装的项，未安装的自动隐藏不占位；触发未安装提示时新增直达 App Store 按钮。",
    "chg.v139Title": "截图快捷键可以自己录，提字可以直接复制",
    "chg.v139L1": "截图、识别图片文字、原位翻译三个快捷键都能在设置里自己录，被其他软件占用时会提示。",
    "chg.v139L2": "提字默认快捷键改为更顺手的 ⌃⌘S，识别后默认直接复制不弹窗，框选松手文字就进剪贴板（也可在设置里切回弹窗）。",
    "chg.v139L3": "设置窗口按用途分出“截图”页，“通用”页缩短一半，权限都正常时只占一行。",
    "chg.v138Title": "常用文件夹、干净 ZIP、离线扫二维码与防限流更新",
    "chg.v138L1": "访达右键与顶栏新增「常用文件夹」直达、收藏与快速移动/复制，失效目录三处同步置灰。",
    "chg.v138L2": "选中文件「更多」新增剪切粘贴移动与「打包干净 ZIP」（自动剔除 .DS_Store 与 __MACOSX），一级菜单保持 7 项清爽结构。",
    "chg.v138L3": "截图与右键识字新增离线二维码识别与链接直达；应用内更新新增三层免 GitHub API 限流兜底。",
    "chg.allReleases": "查看全部历史版本",
    "faq.eyebrow": "常见问题",
    "faq.title": "上手前你可能想确认的事",
    "q1.q": "SparkDot 是免费的吗？协议是什么？",
    "q1.a": "是的，采用 PolyForm Shield 1.0.0 源码公开协议：个人和公司都可以完全免费使用，零广告、零会员订阅、零联网激活，只是不得用来开发竞品。你既可以用 Homebrew / Releases 安装，也可以拉取源码自行审阅和本地编译。",
    "q2.q": "为什么手动下载 .dmg 时需要执行 xattr -cr？",
    "q2.a": "因为个人免费软件未购买每年 $99 的 Apple Developer 商业公证，macOS 会给浏览器下载的文件加上隔离标记。推荐使用 <code>brew install --cask leeue14/tap/sparkdot</code> 或一行 <code>curl</code> 脚本安装，会自动帮你清除隔离属性、启用扩展并直接启动。",
    "q3.q": "安装后访达右键没有出现 SparkDot 怎么办？",
    "q3.a": "首次启动时若检测到扩展未启用，SparkDot 会自动弹窗一键带你前往「系统设置 → 通用 → 登录项与扩展 → 访达扩展」，勾选 <strong>SparkDot</strong> 即可。极少数情况下重启访达（⌥ 右键 Dock 访达图标 → 重新开启）就会立刻显示。",
    "q4.q": "原位覆译需要配置 API Key 吗？",
    "q4.a": "不需要！原位覆译和快捷翻译都是免 Key、免模型开箱即用的（macOS 26+ 若已装系统离线翻译包还会静默走本地毫秒级离线翻译）。只有你想使用「AI 深度解释 / 文档速览 / 批量智能重命名」时才按需配置自己的 API Key 或本机 CLI。",
    "q5.q": "我已经装了 Raycast 或 Rectangle，快捷键会冲突吗？",
    "q5.a": "不会。窗口整理的全局快捷键默认是关闭的，你可以只用它的访达右键与 ⌃⌘A / ⌃⌘S / ⌃⌥T 截图提字覆译功能，或者在偏好设置中按需开启窗口快捷键。",
    "cta.title": "让你的 Mac 顺手一倍，现在只需 10 秒",
    "cta.sub": "仅 ~3 MB 的纯原生 Swift 效率伴侣，零广告零遥测，一行 Homebrew 安装即自动启动。",
    "cta.download": "立即下载 v1.3.10",
    "cta.copyBrew": "复制 Homebrew 命令",
    "cta.copiedBrew": "✓ 已复制 Homebrew 命令",
    "footer.desc": "作者：程序员Lee（10 年在职程序员，专注实用 AI 与 macOS 效率工具 · 抖音号 65996391706）。",
    "footer.prod": "产品",
    "footer.releases": "下载最新版",
    "footer.open": "项目与源码",
    "footer.repo": "GitHub 主仓库",
    "footer.issues": "问题反馈 &amp; 建议",
    "footer.follow": "关注与赞赏",
    "footer.douyin": "抖音 · 程序员Lee",
    "footer.coffee": "微信赞赏 ☕",
    "footer.made": "Built with 100% Native Swift · Zero Telemetry"
  },
  en: {
    "page.title": "SparkDot — Free Native macOS Finder Right-Click, 50ms Freeze Capture OCR, In-Place Translate & Window Tiling",
    "brand.name": "SparkDot",
    "nav.stage": "Live Demo",
    "nav.promo": "Film",
    "nav.features": "Capabilities",
    "nav.principles": "Privacy",
    "nav.shortcuts": "Shortcuts",
    "nav.changelog": "Changelog",
    "nav.faq": "FAQ",
    "nav.download": "Download",
    "hero.badge": "v1.3.10 · Custom shortcuts · iWork Creator Studio support",
    "hero.title": "macOS Utilities That Feel<br />Built Into the System",
    "hero.lead": "Finder right-click tools, screenshots, OCR, translation and window tiling in one <strong>3 MB native app</strong>.",
    "hero.download": "Download v1.3.10",
    "hero.watchPromo": "Watch 38s Film",
    "hero.copy": "Copy",
    "hero.copied": "✓ Copied",
    "hero.meta": "<span>macOS 13.0+</span><span>Apple Silicon &amp; Intel</span><span>Zero Ads · Zero Telemetry</span><span>Source-Available &amp; Free</span>",
    "sim.tabTranslate": "In-Place Translate",
    "sim.tabPicker": "Pixel Picker",
    "sim.tabFinder": "Finder Menu",
    "sim.tabWindow": "Window Tiling",
    "sim.asideTitle": "Seamless as native page text",
    "sim.asideKicker": "In-place translate · ⌃⌥T",
    "sim.asideDesc": "Samples the local background color and typography to replace text right in place. Zero API keys required, with silent offline translation on macOS 26+.",
    "sim.asideB1": "Background-matched overlay, no dark sticky bars",
    "sim.asideB2": "Press Space anytime to compare original vs translated",
    "sim.asideB3": "Works on terminal errors, PDFs, and screenshots",
    "sim.translateReady": "Click to preview seamless background-matched overlay translation",
    "sim.translateDone": "✓ Translated seamlessly in place matching original page background",
    "sim.btnTranslate": "Translate In-Place (⌃⌥T)",
    "sim.btnOrig": "Original",
    "sim.btnOverlay": "Overlay",
    "sim.pickCoord": "Coord",
    "sim.pickVal": "Color",
    "sim.pickCopyHint": "Click or press C to copy",
    "sim.pickerHint": "Move cursor for crisp 2x Retina 6× pixel loupe; click any pixel to copy",
    "sim.btnCopyColor": "Copy Color",
    "sim.toastCopiedPrefix": "Copied ",
    "sim.blockedTag": "Blocked",
    "sim.ctxPack": "Pack Code for AI",
    "sim.ctxPath": "Copy Full Path",
    "sim.ctxTerm": "Open in Ghostty / Cursor",
    "sim.ctxSize": "Folder Top 12 Space",
    "sim.ctxNew": "Paste Clipboard as File",
    "sim.winHint": "Switch layouts: negotiates minimum window sizes to prevent overlaps",
    "sim.lay3": "3-Win Anti-Overlap",
    "sim.lay2": "Left / Right",
    "sim.layReset": "Reset",
    "promo.eyebrow": "Film · 38 s",
    "promo.title": "See SparkDot in action in 38 seconds",
    "promo.sub": "Finder right-click, in-place overlay translation, and instant screenshot AI—watch the real workflow end to end.",
    "promo.badge": "00:38 · 1080p HD · With Audio",
    "feat.eyebrow": "Features",
    "feat.title": "Crafted down to every native macOS detail",
    "feat.sub": "No cross-platform wrapper. It looks and feels like part of macOS.",
    "f1.title": "Finder Right-Click Essentials",
    "f1.desc": "Favorite Folders for instant jump/move/copy, Clean ZIP (strips .DS_Store), nested & Office file creation, offline OCR & QR recognition, and real-icon dev app launchers.",
    "f2.title": "~50ms Freeze Capture · Annotations &amp; OCR",
    "f2.desc": "Freezes every display in about 50 ms. Type notes in any input method, add numbered steps or mosaic, pin shots to the desktop, or pull text out offline.",
    "f1.kicker": "Finder right-click",
    "f2.kicker": "Capture · ⌃⌘A",
    "f3.title": "Folder Top 12 Space &amp; Checksums",
    "f3.desc": "Finder shows “--” for folder sizes. SparkDot works out the real total and charts the 12 biggest items. Single files show image size and SHA-256 / MD5.",
    "f3.kicker": "Size & checksums",
    "f6.kicker": "AI & tiling",
    "f6.title": "Optional Dual-Mode AI · Smart Tiling",
    "f6.desc": "Off by default. Reuse local logged-in agy / claude / codex CLIs (zero API key) or BYOK for screenshot explanations, doc summaries, and batch smart rename.",
    "mock.capStep1": "Auto-snaps window bounds on drag",
    "mock.capStep2": "Native IME inline text without vertical jump",
    "mock.capNote": "Root cause pinned here → press ⌘C to copy",
    "mock.capTools": "Rect · Arrow · Text · ① Step · Mosaic · Pin · OCR · Translate",
    "mock.fm1": "Copy Full Path",
    "mock.fm2": "Favorite Folders (Jump / Move / Copy)",
    "mock.fm3": "New File (Markdown / Office / JSON)",
    "mock.fm4": "Open Here (Ghostty / Cursor)",
    "mock.fm5": "Clean ZIP / Offline OCR & QR",
    "mock.ai1": "Reuse local agy / claude / codex sessions directly to explain error screenshots with multi-turn chat.",
    "mock.ai2": "Detects minimum window dimensions to tile 2–4 apps cleanly without overlap; undo with ⌃⌥Z.",
    "cmp.kicker": "One app is enough",
    "cmp.title": "One ~3 MB native companion replaces 4–5 menu bar apps",
    "cmp.desc": "Near-zero idle CPU, no ads or subscriptions, cleanly removable anytime via <code>brew uninstall --zap</code>.",
    "cmp.t1": "Finder Right-Click Add-on",
    "cmp.t2": "Screenshot &amp; Pin Tool",
    "cmp.t3": "Offline OCR &amp; Translate",
    "cmp.t4": "Window Tiling Manager",
    "cmp.t5": "AI Code Packer Scripts",
    "m.size": "~3 MB",
    "m.sizeLabel": "Universal Binary",
    "m.speedLabel": "Capture Launch",
    "m.depLabel": "Deps &amp; Telemetry",
    "m.freeValue": "Free",
    "m.freeLabel": "No subscription",
    "m.downloadsLabel": "Total Downloads",
    "prin.eyebrow": "Privacy",
    "prin.title": "Your text and keys stay on your Mac",
    "prin.sub": "Core features run offline. When you pack code for AI, secrets and private key files are left out automatically.",
    "code.comment": "// Pack selected folder for AI (auto-filters binaries & secrets)",
    "code.b1": "- .env.local                  [Blocked secret file]",
    "code.b2": "- secrets/service_key.pem     [Blocked private key]",
    "code.b3": "- ~/.ssh/id_rsa               [Blocked SSH key]",
    "p1.title": "100% Local First",
    "p1.desc": "Finder actions, folder inspection, SHA-256 hashing, freeze capture, and Vision OCR run entirely on-device with zero analytics.",
    "p2.title": "Hard Secret Protection",
    "p2.desc": "Automatically excludes .env, .pem, .key, id_rsa, and credentials.json; BYOK keys stay in a chmod 0600 directory with 64-char IPC auth.",
    "p3.title": "Zero Shortcut Conflicts",
    "p3.desc": "Window hotkeys are opt-in by default so Raycast and Rectangle users never hit conflicts; AI stays off until enabled.",
    "p4.title": "Clean &amp; Reversible",
    "p4.desc": "No system file hacks, no kernel extensions. Uninstall cleanly anytime with a single brew uninstall --zap.",
    "key.eyebrow": "Shortcuts",
    "key.title": "Three shortcuts, all yours to change",
    "key.sub": "Capture, OCR and translate work right after install with no Accessibility permission. Record any combo you like in the Screenshot tab of Settings.",
    "key.col1": "Category",
    "key.col2": "Shortcut",
    "key.col3": "Description",
    "key.col4": "Default",
    "key.on": "Enabled",
    "key.opt": "Opt-in",
    "k1.cat": "Smart Freeze Capture",
    "k1.desc": "~50ms multi-display freeze · text/step/mosaic annotate · pin · OCR · press T to translate",
    "k2.cat": "In-Place Translate",
    "k2.desc": "Drag over foreign text and release—translated text blends right back on screen",
    "k3.cat": "Direct Capture OCR",
    "k3.desc": "Select an area to read and copy text offline on release, or switch to an editor popup in Settings",
    "k4.cat": "Multi-App Tiling",
    "k4.desc": "2-App Left/Right · Top/Bottom · Smart 2–4 Window Tile · Undo",
    "k5.cat": "Single Window Halves",
    "k5.desc": "Halves · Maximize · Center · 2/3 & 1/3 · Next Display",
    "chg.eyebrow": "What's New",
    "chg.title": "Shipped fast from real user feedback",
    "chg.sub": "Highlights from the latest three releases, shaped directly by everyday workflows and community issues.",
    "chg.latest": "Latest",
    "chg.v1310Title": "Compatible with iWork Creator Studio, hides uninstalled items",
    "chg.v1310L1": "Fixed false 'Not Installed' alerts when creating Pages / Numbers / Keynote files on iWork v16 Creator Studio (com.apple.*), supporting both new and legacy bundle IDs.",
    "chg.v1310L2": "When iWork templates are enabled, Finder New File only shows apps actually installed on this Mac, plus a direct App Store button if an app is missing.",
    "chg.v139Title": "Record your own capture shortcuts, copy OCR text without a popup",
    "chg.v139L1": "The capture, OCR and in-place translate shortcuts can now be recorded in Settings, with a warning if another app already uses them.",
    "chg.v139L2": "Default OCR shortcut is now ⌃⌘S with Copy Only enabled by default—release the mouse and the text is on your clipboard (switch back to the editor popup anytime in Settings).",
    "chg.v139L3": "Settings has a new Screenshot tab. General is half as tall, and permissions take one line when all are granted.",
    "chg.v138Title": "Favorite Folders, Clean ZIP, Offline QR & Rate-Limit-Proof Updater",
    "chg.v138L1": "Added Favorite Folders across Finder right-click, menu bar, and Settings for instant jump/move/copy with missing-folder indicators.",
    "chg.v138L2": "Added Cut & Move Here and Clean ZIP (strips .DS_Store & __MACOSX) under the selected-file More menu while keeping the top menu to 7 clean items.",
    "chg.v138L3": "Added offline Apple Vision QR recognition with one-click link opening, plus a 3-tier fallback updater immune to GitHub API 403 rate limits.",
    "chg.allReleases": "View All Releases",
    "faq.eyebrow": "FAQ",
    "faq.title": "Frequently asked questions",
    "q1.q": "Is SparkDot free? What license does it use?",
    "q1.a": "Yes! SparkDot is source-available under PolyForm Shield 1.0.0—free for personal and commercial use with zero ads, subscriptions, or telemetry (just no competing products). Install via Homebrew, grab a release DMG, or compile from source with ./install.sh.",
    "q2.q": "Why does manual DMG install need xattr -cr?",
    "q2.a": "As a free indie app without paid Apple notarization, macOS flags browser downloads with quarantine. Installing via <code>brew install --cask leeue14/tap/sparkdot</code> or the one-line <code>curl</code> script clears it, registers FinderSync, and launches SparkDot automatically.",
    "q3.q": "Finder right-click menu isn't showing up?",
    "q3.a": "On launch, SparkDot detects if the extension is off and offers a one-click button straight to System Settings → General → Login Items & Extensions → Finder Extensions to enable <strong>SparkDot</strong>.",
    "q4.q": "Does In-Place Translate require an API key?",
    "q4.a": "No! In-place overlay translation works out of the box with zero API keys (and silently uses Apple's offline Translation framework on macOS 26+ when language packs are installed).",
    "q5.q": "Will it conflict with Raycast or Rectangle?",
    "q5.a": "Not at all. Global window hotkeys are disabled by default so SparkDot coexists peacefully with your existing window manager.",
    "cta.title": "Make your Mac twice as effortless in 10 seconds",
    "cta.sub": "~3 MB native Swift productivity companion. Zero ads, zero telemetry, installs and launches in one Homebrew command.",
    "cta.download": "Download v1.3.10",
    "cta.copyBrew": "Copy Homebrew Command",
    "cta.copiedBrew": "✓ Homebrew Command Copied",
    "footer.desc": "Created by Coder Lee (10-year software engineer sharing practical AI & macOS tools · Douyin ID 65996391706).",
    "footer.prod": "Product",
    "footer.releases": "Latest Release",
    "footer.open": "Project & Source",
    "footer.repo": "GitHub Repository",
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

const systemDarkQuery = window.matchMedia ? window.matchMedia("(prefers-color-scheme: dark)") : null;

function readSavedTheme() {
  try {
    const t = localStorage.getItem("sparkdot_theme_v3");
    return t === "light" || t === "dark" ? t : null;
  } catch (e) {
    return null;
  }
}

function systemTheme() {
  return systemDarkQuery && systemDarkQuery.matches ? "dark" : "light";
}

// 没手动选过就跟随系统；手动切换后才记住选择
let currentTheme = readSavedTheme() || systemTheme();
let currentCli = "brew";
let simTranslated = false;
let simShowOrig = false;

const cliCommands = {
  brew: "brew install --cask leeue14/tap/sparkdot",
  curl: "curl -fsSL https://raw.githubusercontent.com/leeue14/SparkDot/main/scripts/install_release.sh | bash"
};

const ctxResults = {
  zh: {
    pack: "✓ 已打包 2 个 Swift 文件（约 1,420 Tokens）到剪贴板 · 自动跳过敏感文件：.env.production",
    path: "✓ 已复制 2 条完整路径：\n/Users/dev/SparkDot/App/AppDelegate.swift\n/Users/dev/SparkDot/App/WindowManager.swift",
    term: "✓ 已在 Ghostty 打开目录并自动 cd 到 /Users/dev/SparkDot（支持自定义默认终端）",
    size: "✓ 目录总大小 42.8 MB · Top 占用：build/ (64%) · Resources/ (18%) · docs/ (12%)",
    new: "✓ 已自动识别剪贴板为 PNG 图像，保存为 SparkDot_2026-12-09.png 并在访达高亮选中"
  },
  en: {
    pack: "✓ Packed 2 Swift files (~1,420 tokens) to clipboard · Blocked secret: .env.production",
    path: "✓ Copied 2 full paths:\n/Users/dev/SparkDot/App/AppDelegate.swift\n/Users/dev/SparkDot/App/WindowManager.swift",
    term: "✓ Opened /Users/dev/SparkDot in Ghostty with real native app icon",
    size: "✓ Folder Total 42.8 MB · Top items: build/ (64%) · Resources/ (18%) · docs/ (12%)",
    new: "✓ Detected PNG image in clipboard, saved as SparkDot_2026-12-09.png & revealed in Finder"
  }
};

let cachedDownloadStats = null;
let toastTimer = null;

function showSimToast(text) {
  const toast = document.getElementById("simToast");
  const label = document.getElementById("simToastText");
  if (!toast || !label) return;
  label.textContent = text;
  toast.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    toast.classList.remove("show");
  }, 1150);
}

function applyTheme(theme, remember = false) {
  currentTheme = theme;
  document.documentElement.setAttribute("data-theme", theme);
  if (remember) {
    try { localStorage.setItem("sparkdot_theme_v3", theme); } catch (e) {}
  }
  const iconEl = document.getElementById("themeIcon");
  if (iconEl) {
    iconEl.innerHTML = theme === "dark" ? ICON_SUN : ICON_MOON;
  }
}

function applyLang(lang) {
  currentLang = lang;
  document.documentElement.lang = lang === "zh" ? "zh-CN" : "en";
  localStorage.setItem("sparkdot_lang", lang);
  document.getElementById("langLabel").textContent = lang === "zh" ? "EN" : "中文";
  const dict = i18n[lang];
  if (dict["page.title"]) {
    document.title = dict["page.title"];
  }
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

async function copyText(text) {
  try {
    await navigator.clipboard.writeText(text);
  } catch {
    const ta = document.createElement("textarea");
    ta.value = text;
    document.body.appendChild(ta);
    ta.select();
    document.execCommand("copy");
    ta.remove();
  }
}

// Theme & Language toggles
document.getElementById("themeToggle").addEventListener("click", () => {
  applyTheme(currentTheme === "dark" ? "light" : "dark", true);
});

if (systemDarkQuery) {
  const onSystemThemeChange = () => {
    if (!readSavedTheme()) applyTheme(systemTheme());
  };
  if (systemDarkQuery.addEventListener) {
    systemDarkQuery.addEventListener("change", onSystemThemeChange);
  } else if (systemDarkQuery.addListener) {
    systemDarkQuery.addListener(onSystemThemeChange);
  }
}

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
  await copyText(cliCommands[currentCli]);
  btn.classList.add("copied");
  btn.textContent = i18n[currentLang]["hero.copied"];
  setTimeout(() => {
    btn.classList.remove("copied");
    btn.textContent = i18n[currentLang]["hero.copy"];
  }, 1800);
});

document.getElementById("ctaCopyBrew")?.addEventListener("click", async () => {
  const btn = document.getElementById("ctaCopyBrew");
  await copyText(cliCommands.brew);
  btn.textContent = i18n[currentLang]["cta.copiedBrew"];
  setTimeout(() => {
    btn.textContent = i18n[currentLang]["cta.copyBrew"];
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
    if (target === "picker") {
      requestAnimationFrame(() => initPickerScene(true));
    }
  });
});

// Scene 1: In-Place Translate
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

// Scene 2: Crisp 2x HiDPI Retina Pixel Magnifier & Color Picker
let pickerUseRGB = false;
let pickerReady = false;
let pickerDpr = 2;
let pickerCssW = 900;
let pickerCssH = 350;
let pickerState = { x: 240, y: 145, r: 245, g: 158, b: 11 };

function drawRoundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

function renderPickerArtwork(canvas, cssW, cssH, dpr) {
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, cssW, cssH);

  // Deep crisp obsidian gradient wallpaper
  const bgGrad = ctx.createLinearGradient(0, 0, cssW, cssH);
  bgGrad.addColorStop(0, "#090c14");
  bgGrad.addColorStop(0.55, "#101524");
  bgGrad.addColorStop(1, "#181322");
  ctx.fillStyle = bgGrad;
  ctx.fillRect(0, 0, cssW, cssH);

  const g1 = ctx.createRadialGradient(cssW * 0.22, cssH * 0.22, 10, cssW * 0.22, cssH * 0.22, cssW * 0.42);
  g1.addColorStop(0, "rgba(245, 158, 11, 0.28)");
  g1.addColorStop(1, "rgba(245, 158, 11, 0)");
  ctx.fillStyle = g1;
  ctx.fillRect(0, 0, cssW, cssH);

  const g2 = ctx.createRadialGradient(cssW * 0.8, cssH * 0.8, 10, cssW * 0.8, cssH * 0.8, cssW * 0.42);
  g2.addColorStop(0, "rgba(56, 189, 248, 0.24)");
  g2.addColorStop(1, "rgba(56, 189, 248, 0)");
  ctx.fillStyle = g2;
  ctx.fillRect(0, 0, cssW, cssH);

  // Centered crisp macOS Design Token Sheet
  const padX = Math.max(24, Math.min(54, cssW * 0.05));
  const padY = 22;
  const cardW = cssW - padX * 2;
  const cardH = cssH - padY * 2;

  drawRoundRect(ctx, padX, padY, cardW, cardH, 14);
  ctx.fillStyle = "#141824";
  ctx.fill();
  ctx.strokeStyle = "rgba(255,255,255,0.12)";
  ctx.lineWidth = 1;
  ctx.stroke();

  // Header
  ctx.fillStyle = "#f8fafc";
  ctx.font = "600 15px -apple-system, BlinkMacSystemFont, Inter, sans-serif";
  ctx.fillText("SparkDot Design Tokens · 2x Retina Surface", padX + 20, padY + 32);

  ctx.fillStyle = "#8b94a8";
  ctx.font = "400 11.5px 'SF Mono', 'JetBrains Mono', monospace";
  ctx.fillText("ScreenCaptureKit · Nearest-Neighbor 6x Loupe · Zero Antialias Blur", padX + 20, padY + 52);

  // Vivid color swatches
  const swatches = [
    { name: "Amber", hex: "#F59E0B" },
    { name: "Coral", hex: "#EA580C" },
    { name: "Sky", hex: "#38BDF8" },
    { name: "Emerald", hex: "#10B981" },
    { name: "Violet", hex: "#8B5CF6" },
    { name: "Rose", hex: "#F43F5E" }
  ];
  const swGap = 10;
  const swW = Math.floor((cardW - 40 - swGap * (swatches.length - 1)) / swatches.length);
  const swY = padY + 72;
  swatches.forEach((s, idx) => {
    const sx = padX + 20 + idx * (swW + swGap);
    drawRoundRect(ctx, sx, swY, swW, 74, 10);
    ctx.fillStyle = s.hex;
    ctx.fill();

    ctx.fillStyle = "rgba(0,0,0,0.34)";
    drawRoundRect(ctx, sx + 6, swY + 46, swW - 12, 21, 5);
    ctx.fill();

    ctx.fillStyle = "#ffffff";
    ctx.font = "600 10.5px 'SF Mono', 'JetBrains Mono', monospace";
    ctx.fillText(s.hex, sx + 12, swY + 60);
  });

  // Smooth continuous spectrum strip
  const barY = swY + 90;
  const gradBar = ctx.createLinearGradient(padX + 20, barY, padX + cardW - 20, barY);
  gradBar.addColorStop(0, "#F59E0B");
  gradBar.addColorStop(0.28, "#EC4899");
  gradBar.addColorStop(0.56, "#6366F1");
  gradBar.addColorStop(0.8, "#06B6D4");
  gradBar.addColorStop(1, "#10B981");
  drawRoundRect(ctx, padX + 20, barY, cardW - 40, 28, 8);
  ctx.fillStyle = gradBar;
  ctx.fill();

  // Crisp Swift code snippet
  const codeY = barY + 42;
  const codeH = Math.max(54, cardH - (codeY - padY) - 18);
  drawRoundRect(ctx, padX + 20, codeY, cardW - 40, codeH, 10);
  ctx.fillStyle = "#0b0e15";
  ctx.fill();
  ctx.strokeStyle = "rgba(255,255,255,0.08)";
  ctx.stroke();

  ctx.font = "500 12px 'SF Mono', 'JetBrains Mono', monospace";
  ctx.fillStyle = "#fbbf24";
  ctx.fillText("let", padX + 34, codeY + 24);
  ctx.fillStyle = "#e2e8f0";
  ctx.fillText(" accent = ", padX + 57, codeY + 24);
  ctx.fillStyle = "#38bdf8";
  ctx.fillText("NSColor", padX + 128, codeY + 24);
  ctx.fillStyle = "#a78bfa";
  ctx.fillText("(srgbHex: \"#F59E0B\")", padX + 182, codeY + 24);

  ctx.fillStyle = "#64748b";
  ctx.fillText("// Hover anywhere to sample true Retina pixels · Shift: HEX/RGB · Click: Copy", padX + 34, codeY + 44);
}

function formatColorValue(r, g, b) {
  if (pickerUseRGB) {
    return `${r}, ${g}, ${b}`;
  }
  const toHex = (n) => n.toString(16).toUpperCase().padStart(2, "0");
  return `#${toHex(r)}${toHex(g)}${toHex(b)}`;
}

function updatePickerSample(cssX, cssY) {
  const stage = document.getElementById("pickerStage");
  const canvas = document.getElementById("pickerCanvas");
  const zoomCanvas = document.getElementById("pickerZoomCanvas");
  const mag = document.getElementById("pickerMagnifier");
  if (!stage || !canvas || !zoomCanvas || !mag) return;

  const cx = Math.max(0, Math.min(pickerCssW - 1, Math.round(cssX)));
  const cy = Math.max(0, Math.min(pickerCssH - 1, Math.round(cssY)));
  const px = Math.max(0, Math.min(canvas.width - 1, Math.round(cx * pickerDpr)));
  const py = Math.max(0, Math.min(canvas.height - 1, Math.round(cy * pickerDpr)));

  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  const pixel = ctx.getImageData(px, py, 1, 1).data;
  pickerState = { x: cx, y: cy, r: pixel[0], g: pixel[1], b: pixel[2] };

  // Crisp 2x zoom buffer (264x188 physical for 132x94 CSS)
  const zCtx = zoomCanvas.getContext("2d");
  const zw = zoomCanvas.width;
  const zh = zoomCanvas.height;
  const cellPx = 12; // 6 CSS px per sampled pixel on 2x canvas
  const sampleCols = Math.ceil(zw / cellPx);
  const sampleRows = Math.ceil(zh / cellPx);
  const sx = Math.round(px - sampleCols / 2);
  const sy = Math.round(py - sampleRows / 2);

  zCtx.fillStyle = "#08090d";
  zCtx.fillRect(0, 0, zw, zh);
  zCtx.imageSmoothingEnabled = false;
  zCtx.drawImage(canvas, sx, sy, sampleCols, sampleRows, 0, 0, sampleCols * cellPx, sampleRows * cellPx);

  // Crisp 1-physical-px grid
  zCtx.strokeStyle = "rgba(255,255,255,0.09)";
  zCtx.lineWidth = 1;
  for (let gx = 0; gx <= zw; gx += cellPx) {
    zCtx.beginPath();
    zCtx.moveTo(gx + 0.5, 0);
    zCtx.lineTo(gx + 0.5, zh);
    zCtx.stroke();
  }
  for (let gy = 0; gy <= zh; gy += cellPx) {
    zCtx.beginPath();
    zCtx.moveTo(0, gy + 0.5);
    zCtx.lineTo(zw, gy + 0.5);
    zCtx.stroke();
  }

  // Sharp green crosshair + 1x1 center white pixel outline
  const midX = Math.floor(sampleCols / 2) * cellPx + cellPx / 2;
  const midY = Math.floor(sampleRows / 2) * cellPx + cellPx / 2;
  zCtx.strokeStyle = "#34d399";
  zCtx.lineWidth = 2;
  zCtx.beginPath();
  zCtx.moveTo(midX, 0);
  zCtx.lineTo(midX, midY - cellPx / 2 - 2);
  zCtx.moveTo(midX, midY + cellPx / 2 + 2);
  zCtx.lineTo(midX, zh);
  zCtx.moveTo(0, midY);
  zCtx.lineTo(midX - cellPx / 2 - 2, midY);
  zCtx.moveTo(midX + cellPx / 2 + 2, midY);
  zCtx.lineTo(zw, midY);
  zCtx.stroke();

  zCtx.strokeStyle = "#ffffff";
  zCtx.lineWidth = 2;
  zCtx.strokeRect(midX - cellPx / 2, midY - cellPx / 2, cellPx, cellPx);

  // Update metadata labels
  const colorText = formatColorValue(pixel[0], pixel[1], pixel[2]);
  document.getElementById("pickerCoord").textContent = `${cx}, ${cy}`;
  document.getElementById("pickerHex").textContent = colorText;
  document.getElementById("pickerSwatch").style.background = `rgb(${pixel[0]}, ${pixel[1]}, ${pixel[2]})`;

  const magW = 132;
  const magH = 166;
  const offset = 16;
  let tx = cx + offset;
  let ty = cy + offset;
  if (tx + magW > pickerCssW - 8) tx = cx - magW - offset;
  if (ty + magH > pickerCssH - 8) ty = cy - magH - offset;
  tx = Math.max(8, Math.min(pickerCssW - magW - 8, tx));
  ty = Math.max(8, Math.min(pickerCssH - magH - 8, ty));
  mag.style.transform = `translate3d(${Math.round(tx)}px, ${Math.round(ty)}px, 0)`;
}

function initPickerScene(forceResize = false) {
  const stage = document.getElementById("pickerStage");
  const canvas = document.getElementById("pickerCanvas");
  if (!stage || !canvas) return;
  const rect = stage.getBoundingClientRect();
  if (rect.width < 10 || rect.height < 10) return;

  const dpr = Math.max(Math.min(window.devicePixelRatio || 2, 3), 2);
  const cssW = Math.round(rect.width);
  const cssH = Math.round(rect.height);
  const physW = Math.round(cssW * dpr);
  const physH = Math.round(cssH * dpr);

  if (!forceResize && pickerReady && canvas.width === physW && canvas.height === physH) return;

  pickerDpr = dpr;
  pickerCssW = cssW;
  pickerCssH = cssH;
  canvas.width = physW;
  canvas.height = physH;
  renderPickerArtwork(canvas, cssW, cssH, dpr);
  pickerReady = true;
  updatePickerSample(Math.min(cssW - 80, Math.max(80, cssW * 0.25)), Math.min(cssH - 70, Math.max(70, cssH * 0.36)));
}

const pickerStageEl = document.getElementById("pickerStage");
if (pickerStageEl) {
  pickerStageEl.addEventListener("pointermove", (e) => {
    if (!pickerReady) initPickerScene(true);
    const rect = pickerStageEl.getBoundingClientRect();
    updatePickerSample(e.clientX - rect.left, e.clientY - rect.top);
  });

  pickerStageEl.addEventListener("click", async () => {
    const val = formatColorValue(pickerState.r, pickerState.g, pickerState.b);
    await copyText(val);
    showSimToast(i18n[currentLang]["sim.toastCopiedPrefix"] + val);
  });
}

document.getElementById("simPickerFormatBtn")?.addEventListener("click", () => {
  pickerUseRGB = !pickerUseRGB;
  updatePickerSample(pickerState.x, pickerState.y);
});

document.getElementById("simPickerCopyBtn")?.addEventListener("click", async () => {
  const val = formatColorValue(pickerState.r, pickerState.g, pickerState.b);
  await copyText(val);
  showSimToast(i18n[currentLang]["sim.toastCopiedPrefix"] + val);
});

window.addEventListener("keydown", async (e) => {
  const pickerScene = document.getElementById("sim-picker");
  if (!pickerScene || !pickerScene.classList.contains("active")) return;
  if (e.key === "Shift") {
    pickerUseRGB = !pickerUseRGB;
    updatePickerSample(pickerState.x, pickerState.y);
  } else if ((e.key === "c" || e.key === "C") && !e.metaKey && !e.ctrlKey && !e.altKey) {
    const val = formatColorValue(pickerState.r, pickerState.g, pickerState.b);
    await copyText(val);
    showSimToast(i18n[currentLang]["sim.toastCopiedPrefix"] + val);
  }
});

window.addEventListener("resize", () => {
  const pickerScene = document.getElementById("sim-picker");
  if (pickerScene && pickerScene.classList.contains("active")) {
    initPickerScene(true);
  }
});

// Scene 3: Context Menu
document.querySelectorAll(".ctx-item").forEach((item) => {
  item.addEventListener("click", () => {
    document.querySelectorAll(".ctx-item").forEach((i) => i.classList.remove("active"));
    item.classList.add("active");
    const key = item.dataset.ctx;
    document.getElementById("simCtxOutput").textContent = ctxResults[currentLang][key];
  });
});

// Scene 4: Window Tiling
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

// Promo Film Lazy-Load Player
(function initPromoPlayer() {
  const shell = document.getElementById("promoShell");
  const video = document.getElementById("promoVideo");
  const overlay = document.getElementById("promoPosterOverlay");
  const heroWatchBtn = document.getElementById("heroWatchPromoBtn");
  if (!shell || !video || !overlay) return;

  function startPlayback() {
    if (!video.getAttribute("src") && video.dataset.src) {
      video.setAttribute("src", video.dataset.src);
      video.load();
    }
    shell.classList.add("playing");
    const playPromise = video.play();
    if (playPromise && typeof playPromise.catch === "function") {
      playPromise.catch(() => {
        // 若浏览器拦截自动播放，保留原生控件供用户直接点击播放
      });
    }
  }

  overlay.addEventListener("click", startPlayback);

  video.addEventListener("ended", () => {
    shell.classList.remove("playing");
  });

  if (heroWatchBtn) {
    heroWatchBtn.addEventListener("click", () => {
      const section = document.getElementById("promo");
      if (section) {
        section.scrollIntoView({ behavior: "smooth", block: "center" });
      }
      setTimeout(startPlayback, 360);
    });
  }
})();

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
  { threshold: 0.1 }
);
document.querySelectorAll(".reveal").forEach((el) => observer.observe(el));

// Download Stats: keep counting silently; only display publicly once >= DOWNLOAD_DISPLAY_THRESHOLD
function renderDownloadStats(stats) {
  const pillEl = document.getElementById("downloadsMetricPill");
  const countEl = document.getElementById("totalDownloadsCount");
  if (!pillEl) return;

  if (!stats || typeof stats.total !== "number" || stats.total < DOWNLOAD_DISPLAY_THRESHOLD) {
    pillEl.classList.add("hidden");
    return;
  }

  pillEl.classList.remove("hidden");
  if (countEl) {
    countEl.textContent = `${stats.total.toLocaleString()}+`;
  }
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

async function loadDownloadStats() {
  try {
    const resp = await fetch("./stats/downloads.json", { cache: "no-cache" });
    if (!resp.ok) return;
    cachedDownloadStats = await resp.json();
    renderDownloadStats(cachedDownloadStats);
  } catch {
    // Keep hidden silently
  }
}

// Initialize
applyTheme(currentTheme);
applyLang(currentLang);
loadDownloadStats();
