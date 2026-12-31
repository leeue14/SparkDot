const DOWNLOAD_DISPLAY_THRESHOLD = 500;

const ICON_SUN = `<svg class="ui-svg" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg>`;
const ICON_MOON = `<svg class="ui-svg" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8Z"/></svg>`;

const i18n = {
  zh: {
    "hero.first": "首次安装指南",
    "support.link": "支持作者",
    "support.close": "关闭",
    "support.title": "请作者喝杯咖啡",
    "support.note": "我用业余时间独立开发和维护闪点。所有功能免费，没有广告。如果闪点帮你省了时间，欢迎用微信请我喝杯咖啡。",
    "support.name": "微信昵称　Zed 咚咚锵",
    "support.use": "你的赞赏能帮我支付苹果开发者年费，也支持我继续改进闪点、开发新功能。",
    "support.star": "也欢迎去 GitHub 点颗 Star，谢谢你的支持 ↗",
    "hero.file": "新建文件",
    "hero.text": "图片提字",
    "hero.fileHint": "输入文件夹和文件名，一次建好两样。",
    "hero.textHint": "右键图片识别文字，校对后再复制。",
    "hero.install": "把闪点装到 Mac 上",
    "hero.step1": "打开下载的 DMG，把 SparkDot 拖进「应用程序」，从那里启动。",
    "hero.step2": "如果系统拦截，先核对下载来源和校验值。此版本未经 Apple 公证。",
    "hero.step3": "在系统设置里搜索「访达扩展」，启用 SparkDot。截图和窗口整理需要的权限可在使用时再开。",
    "hero.check": "查看发布文件和校验值",
    "hero.help": "查看 Apple 的打开说明",
    "hero.close": "知道了",
    "stage.title": "在网页上试一试",
    "stage.note": "下方是交互演示，不会修改你的文件。",
    "page.title": "闪点 SparkDot · Mac 右键新建文件、菜单栏收纳、加密剪贴板与截图打码",
    "brand.name": "闪点 · SparkDot",
    "nav.stage": "在线体验",
    "nav.promo": "宣传片",
    "nav.features": "核心能力",
    "nav.principles": "安全原则",
    "nav.shortcuts": "快捷键",
    "nav.changelog": "更新日志",
    "nav.faq": "常见问题",
    "nav.download": "免费下载",
    "hero.badge": "闪点 v1.5.0 · 查看更新",
    "hero.title": "右键新建文件，<br>截图直接提字。",
    "hero.lead": "在访达里右键建文档、复制路径，收纳放不下的菜单栏图标。截完图能提字、原位翻译、给密钥自动打码，还能加密保存剪贴板历史。",
    "hero.download": "免费下载 DMG",
    "hero.watchPromo": "看 38 秒演示",
    "hero.copy": "复制",
    "hero.copied": "✓ 已复制",
    "hero.meta": "macOS 13 及以上 · Apple 芯片和 Intel · 8.1 MB",
    "sim.tabTranslate": "原位覆译",
    "sim.tabPicker": "像素取色",
    "sim.tabFinder": "访达右键",
    "sim.tabWindow": "智能分屏",
    "sim.asideTitle": "译文就在原来的位置",
    "sim.asideKicker": "原位翻译 · ⌃⌥T",
    "sim.asideDesc": "框选一段外文，松开鼠标就能在原处看译文。无需自己配置密钥。",
    "sim.asideB1": "根据原图调整译文底色",
    "sim.asideB2": "空格键随时对照原文 / 译文",
    "sim.asideB3": "支持直接拖选终端报错与图片文字",
    "sim.translateReady": "点按钮，把示例英文换成中文。",
    "sim.translateDone": "✓ 已按原网页底色无缝覆盖中文，点击可切回对照",
    "sim.btnTranslate": "体验原位覆译 (⌃⌥T)",
    "sim.btnOrig": "看原图",
    "sim.btnOverlay": "看覆译",
    "sim.pickCoord": "坐标",
    "sim.pickVal": "色值",
    "sim.pickCopyHint": "点击或按 C 复制色值",
    "sim.pickerHint": "点一下取色，切换格式可查看 RGB。",
    "sim.btnCopyColor": "复制色值",
    "sim.toastCopiedPrefix": "已复制 ",
    "sim.blockedTag": "自动拦截",
    "sim.ctxPack": "合并代码发给 AI",
    "sim.ctxPath": "复制完整路径",
    "sim.ctxTerm": "在 Ghostty / Cursor 打开",
    "sim.ctxSize": "查看文件夹 Top 12 占用",
    "sim.ctxNew": "粘贴剪贴板为文件",
    "sim.winHint": "试试平铺三个窗口，或只保留左右两个。",
    "sim.lay3": "三窗平铺",
    "sim.lay2": "左右分屏",
    "sim.layReset": "还原",
    "promo.eyebrow": "宣传片 · 38 秒",
    "promo.title": "38 秒看懂闪点能替你省多少事",
    "promo.sub": "从访达右键到翻译屏幕上的英文，再看怎么把报错截图交给 AI。",
    "promo.badge": "00:38 · 1080p HD · 有声演示",
    "feat.eyebrow": "功能",
    "feat.title": "用闪点处理日常小事",
    "feat.sub": "在访达里选中文件，或框选屏幕上的一块区域。",
    "f1.title": "在当前目录新建文件",
    "f1.desc": "从模板新建文档，把文件移到常用目录，或在这里打开终端。压缩时可以跳过 .DS_Store。",
    "f2.title": "截完图就能标注、提字和自动打码",
    "f2.desc": "按 ⌃⌘A 框选画面，离线识别密钥、内网 IP、微信号与身份证一键打码。按 ⌃⌘S 可直接复制选区文字。",
    "f1.kicker": "访达右键",
    "f2.kicker": "截图与打码 · ⌃⌘A",
    "f4.kicker": "菜单栏与剪贴板 · ⌃⌘B / ⌃⌘V",
    "f4.title": "收起多余图标，加密保存复制记录",
    "f4.desc": "顶栏放不下的图标收进第二排胶囊，悬停或按 ⌃⌘B 展开。按 ⌃⌘V 找回复制过的图文与文件，落盘采用 AES-256 加密并自动遮住密钥。",
    "f5.kicker": "批量压图",
    "f5.title": "拖入文件夹压图，推拉对比画质",
    "f5.desc": "按目标体积压缩或转换格式，导出自动清除 GPS 定位，右侧实时对比真实压缩效果。",
    "f3.title": "看看空间都用在哪儿了",
    "f3.desc": "右键文件夹，查看占空间最多的 12 项。单个文件还能看尺寸或计算校验值。",
    "f3.kicker": "大小与校验",
    "f6.kicker": "AI 与分屏",
    "f6.title": "把报错和解决办法放在一起",
    "f6.desc": "把编辑器和文档并排放。需要解释报错时，再给 AI 助手配置密钥或本机命令行工具。",
    "mock.capStep1": "自动吸附窗口边界，拖拽即选",
    "mock.capStep2": "离线检出 sk- 密钥与身份证号，一键打码",
    "mock.capNote": "此处直接定位到根因 → 按 ⌘C 复制",
    "mock.capTools": "矩形 · 箭头 · 文字 · ① 序号 · 自动打码 · 钉图 · 提字 · 覆译",
    "mock.fm1": "复制完整路径",
    "mock.fm2": "常用文件夹 (直达 / 移动 / 复制)",
    "mock.fm3": "新建文件 (Markdown / Office / JSON)",
    "mock.fm4": "在此处打开 (Ghostty / Cursor)",
    "mock.fm5": "打包干净 ZIP / 批量处理图片",
    "mock.mb1": "悬停展开、移开自动收起，点击直达原菜单并避开刘海。",
    "mock.mb2": "自动跳过密码管理器，空格预览，回车直接贴回原窗口。",
    "mock.bm1": "拖入图片或整个文件夹 (跳过 node_modules)",
    "mock.bm2": "2.4 MB → 186 KB (-92%) · 推拉对比帘",
    "mock.bm3": "导出 JPEG / PNG / WebP / HEIC · 剥离 GPS",
    "mock.ai1": "可使用本机已登录的 agy、claude 或 codex，继续追问截图里的问题。",
    "mock.ai2": "按窗口最小尺寸安排布局，按 ⌃⌥Z 撤销。",
    "cmp.kicker": "随手用的 Mac 工具",
    "cmp.title": "常用操作都在菜单栏和访达里",
    "cmp.desc": "需要哪项就开哪项，平时不用多开一个窗口。",
    "cmp.t1": "访达右键工具",
    "cmp.t6": "菜单栏图标收纳",
    "cmp.t7": "加密剪贴板与批量压图",
    "cmp.t2": "截图自动打码与贴图",
    "cmp.t3": "离线 OCR 与划屏翻译",
    "cmp.t4": "窗口分屏管理",
    "cmp.t5": "AI 代码打包脚本",
    "m.size": "8.1 MB",
    "m.sizeLabel": "DMG 安装包",
    "m.speedLabel": "截图快捷键",
    "m.depLabel": "第三方依赖与遥测",
    "m.freeValue": "免费",
    "m.freeLabel": "不用订阅",
    "m.downloadsLabel": "累计下载",
    "prin.eyebrow": "隐私",
    "prin.title": "哪些操作需要联网？",
    "prin.sub": "截图和识字在本机完成。在线翻译会发送待译文字，使用 AI 时，所选内容会交给你配置的服务。",
    "code.comment": "// 合并选中目录并复制给 AI（自动过滤二进制与密钥）",
    "code.b1": "- .env.local                  [自动拦截敏感密钥]",
    "code.b2": "- secrets/service_key.pem     [自动拦截私钥文件]",
    "code.b3": "- ~/.ssh/id_rsa               [自动拦截 SSH 密钥]",
    "p1.title": "离线识字",
    "p1.desc": "图片里的文字由 Mac 自己识别。文件大小统计、校验和截图也能离线使用。",
    "p2.title": "合并代码前先过滤",
    "p2.desc": "默认跳过 .env、.pem、.key 等文件。发送前请再检查正文里有没有密码或密钥。",
    "p3.title": "快捷键由你选",
    "p3.desc": "窗口快捷键默认关闭。截图、提字和翻译可以单独换键。",
    "p4.title": "不用注册",
    "p4.desc": "装好就能用访达右键。只有需要 AI 助手时，才要配置相应服务。",
    "key.eyebrow": "快捷键",
    "key.title": "常用快捷键，都能换成你顺手的",
    "key.sub": "截图、剪贴板、菜单栏收纳和翻译都能在设置里自己录成顺手的组合，遇到冲突会主动提醒。",
    "key.col1": "场景",
    "key.col2": "快捷键",
    "key.col3": "说明",
    "key.col4": "默认状态",
    "key.on": "默认开启",
    "key.opt": "可选开启",
    "key.tray": "开启后生效",
    "k1.cat": "智能冻结截图",
    "k1.desc": "标注、离线自动打码、贴图或提字，按 T 翻译选区",
    "k6.cat": "超级剪贴板",
    "k6.desc": "呼出 AES-256 加密剪贴板或临时文字，空格预览，回车直贴并自动遮住密钥",
    "k2.cat": "原位划区翻译",
    "k2.desc": "拖选英文区域，松手瞬间按原底色把中文无缝盖回网页原位",
    "k3.cat": "截图直接提字",
    "k3.desc": "框选松手离线识别并直接复制，也可在设置里改成弹出编辑窗",
    "k7.cat": "菜单栏收纳",
    "k7.desc": "展开或收起顶栏下方的第二排毛玻璃收纳胶囊，也支持鼠标悬停触发",
    "k4.cat": "多应用智能整理",
    "k4.desc": "双窗左右 / 双窗上下 / 2~4 窗防重叠智能平铺 / 一键撤销",
    "k5.cat": "单窗口经典分屏",
    "k5.desc": "半屏 / 铺满当前屏 / 舒适居中 / 2∶1 分屏 / 移至下屏",
    "chg.eyebrow": "更新日志",
    "chg.title": "最近改了什么",
    "chg.sub": "最近三个版本的更新记录。",
    "chg.latest": "最新",
    "chg.v150Title": "菜单栏收纳、加密超级剪贴板、离线自动打码与批量压图，全功能免费开放",
    "chg.v150L1": "新增刘海屏友好的菜单栏第二排胶囊收纳（⌃⌘B 或悬停展开），点击直达原应用菜单，移开自动收起。",
    "chg.v150L2": "新增 AES-256-GCM 本地加密超级剪贴板（⌃⌘V），自动跳过密码软件并脱敏显示 API Key 与 Token，支持空格预览与回车跨应用直贴。",
    "chg.v150L3": "截图新增离线敏感信息自动打码（识别密钥、内网 IP、微信号、身份证号），访达右键与菜单栏新增带推拉对比帘的批量图片压缩转换；所有功能免费开放。",
    "chg.v1310Title": "兼容新版苹果三件套，未安装项自动隐藏",
    "chg.v1310L1": "修复新建 Pages / Numbers / Keynote 时无法识别新版 Creator Studio（com.apple.*）而误报未安装的问题，新老版本均兼容。",
    "chg.v1310L2": "开启后，右键菜单只列出已安装的应用。缺少应用时可以从提示里打开 App Store。",
    "chg.v139Title": "截图快捷键可以自己录，提字可以直接复制",
    "chg.v139L1": "截图、识别图片文字、原位翻译三个快捷键都能在设置里自己录，被其他软件占用时会提示。",
    "chg.v139L2": "提字默认快捷键改为更顺手的 ⌃⌘S，识别后默认直接复制不弹窗，框选松手文字就进剪贴板（也可在设置里切回弹窗）。",
    "chg.v139L3": "设置窗口按用途分出“截图”页，“通用”页缩短一半，权限都正常时只占一行。",
    "chg.v138Title": "常用文件夹、干净 ZIP、离线扫二维码与防限流更新",
    "chg.v138L1": "访达右键与顶栏新增「常用文件夹」直达、收藏与快速移动/复制，失效目录三处同步置灰。",
    "chg.v138L2": "选中文件「更多」新增剪切粘贴移动与「打包干净 ZIP」（自动剔除 .DS_Store 与 __MACOSX），一级菜单保持 7 项清爽结构。",
    "chg.v138L3": "可以离线识别二维码、直接打开链接。检查更新时遇到请求限制会尝试其他下载途径。",
    "chg.allReleases": "查看全部历史版本",
    "faq.eyebrow": "常见问题",
    "faq.title": "上手前你可能想确认的事",
    "q1.q": "SparkDot 是免费的吗？协议是什么？",
    "q1.a": "闪点可以免费使用。源码按 PolyForm Shield 1.0.0 提供，具体条款见项目许可文件。",
    "q2.q": "下载后怎么安装？",
    "q2.a": "打开 DMG，把 SparkDot 拖入「应用程序」。当前版本未经 Apple 公证。如果系统拦截，请先核对来源和校验值，再查看页面顶部的安装指南。",
    "q3.q": "安装后访达右键没有出现 SparkDot 怎么办？",
    "q3.a": "首次启动时若检测到扩展未启用，SparkDot 会自动弹窗一键带你前往「系统设置 → 通用 → 登录项与扩展 → 访达扩展」，勾选 <strong>SparkDot</strong> 即可。极少数情况下重启访达（⌥ 右键 Dock 访达图标 → 重新开启）就会立刻显示。",
    "q4.q": "原位覆译需要配置 API Key 吗？",
    "q4.a": "翻译无需填写密钥。使用在线翻译时会发送待译文字。AI 解释、文档速览和批量重命名需要单独配置。",
    "q5.q": "我已经装了 Raycast 或 Rectangle，快捷键会冲突吗？",
    "q5.a": "窗口快捷键默认关闭。遇到冲突时，可在设置里更换截图、提字和翻译的快捷键。",
    "cta.title": "下载闪点",
    "cta.sub": "支持 macOS 13 及以上版本。Apple 芯片和 Intel Mac 用同一个安装包。",
    "cta.download": "下载 v1.5.0 安装包",
    "cta.copyBrew": "复制 Homebrew 命令",
    "cta.copiedBrew": "✓ 已复制 Homebrew 命令",
    "footer.desc": "程序员 Lee 开发，抖音号 65996391706。",
    "footer.prod": "产品",
    "footer.releases": "全部版本",
    "footer.open": "项目与源码",
    "footer.repo": "GitHub 主仓库",
    "footer.issues": "反馈与建议",
    "feedback.link": "反馈与建议",
    "feedback.note": "GitHub 反馈公开可见，截图请先打码。",
    "feedback.problem": "遇到问题",
    "feedback.idea": "想要新功能",
    "feedback.browse": "查看大家的建议",
    "feedback.private": "没有 GitHub 账号，或想私下联系我？",
    "feedback.subject": "闪点反馈与建议",
    "feedback.problem.title": "【问题】",
    "feedback.problem.body": "做了哪些操作后遇到了问题？\n\n你希望看到什么？实际发生了什么？\n\n闪点版本和 macOS 版本",
    "feedback.idea.title": "【建议】",
    "feedback.idea.body": "你在什么场景下需要这个功能？\n\n现在是怎么做的？多久会用一次？\n\n希望闪点帮你省掉哪一步？",
    "footer.follow": "关注与赞赏",
    "footer.douyin": "抖音 · 程序员Lee",
    "footer.coffee": "微信赞赏 ☕",
    "footer.made": "Built with 100% Native Swift · Zero Telemetry"
  },
  en: {
    "hero.first": "Installation guide",
    "support.link": "Support SparkDot",
    "support.close": "Close",
    "support.title": "Buy me a coffee",
    "support.note": "I build and maintain SparkDot in my spare time. All features are free, with no ads. If SparkDot saves you time, scan with WeChat to buy me a coffee.",
    "support.name": "WeChat name　Zed 咚咚锵",
    "support.use": "Your support helps me cover the Apple Developer Program fee, improve SparkDot and build new features.",
    "support.star": "A star on GitHub helps too. Thank you! ↗",
    "hero.file": "New file",
    "hero.text": "Image to text",
    "hero.fileHint": "Type a path to create the folder and file together.",
    "hero.textHint": "Right-click an image, review the text and copy it.",
    "hero.install": "Install SparkDot",
    "hero.step1": "Open the DMG, drag SparkDot to Applications and launch it there.",
    "hero.step2": "This release is not notarized by Apple. If blocked, verify the source and checksum first.",
    "hero.step3": "Search System Settings for Finder Extensions and enable SparkDot. Grant screen recording or accessibility access when you use those features.",
    "hero.check": "Release files and checksums",
    "hero.help": "Apple’s guide to opening apps",
    "hero.close": "Done",
    "stage.title": "Try it in your browser",
    "stage.note": "This interactive demo leaves your files untouched.",
    "page.title": "SparkDot for Mac · Finder tools, menu bar tray, encrypted clipboard & capture OCR",
    "brand.name": "SparkDot",
    "nav.stage": "Live Demo",
    "nav.promo": "Film",
    "nav.features": "Capabilities",
    "nav.principles": "Privacy",
    "nav.shortcuts": "Shortcuts",
    "nav.changelog": "Changelog",
    "nav.faq": "FAQ",
    "nav.download": "Download",
    "hero.badge": "SparkDot v1.5.0 · Release notes",
    "hero.title": "Create files in Finder.<br>Copy text from images.",
    "hero.lead": "Create files and copy paths from Finder, tuck away extra menu bar icons, and keep encrypted clipboard history. Capture the screen to extract text, translate in place, or redact secrets offline.",
    "hero.download": "Download DMG",
    "hero.watchPromo": "Watch 38s demo",
    "hero.copy": "Copy",
    "hero.copied": "✓ Copied",
    "hero.meta": "macOS 13+ · Apple Silicon and Intel · 8.1 MB",
    "sim.tabTranslate": "In-Place Translate",
    "sim.tabPicker": "Pixel Picker",
    "sim.tabFinder": "Finder Menu",
    "sim.tabWindow": "Window Tiling",
    "sim.asideTitle": "See the translation in place",
    "sim.asideKicker": "In-place translate · ⌃⌥T",
    "sim.asideDesc": "Select a passage and release the mouse to see its translation. No personal key required.",
    "sim.asideB1": "Matches the background of the selection",
    "sim.asideB2": "Press Space anytime to compare original vs translated",
    "sim.asideB3": "Works on terminal errors, PDFs, and screenshots",
    "sim.translateReady": "Try the translation and compare it with the original.",
    "sim.translateDone": "✓ Translated seamlessly in place matching original page background",
    "sim.btnTranslate": "Translate In-Place (⌃⌥T)",
    "sim.btnOrig": "Original",
    "sim.btnOverlay": "Overlay",
    "sim.pickCoord": "Coord",
    "sim.pickVal": "Color",
    "sim.pickCopyHint": "Click or press C to copy",
    "sim.pickerHint": "Tap a color to copy it. Switch formats to see RGB.",
    "sim.btnCopyColor": "Copy Color",
    "sim.toastCopiedPrefix": "Copied ",
    "sim.blockedTag": "Blocked",
    "sim.ctxPack": "Pack Code for AI",
    "sim.ctxPath": "Copy Full Path",
    "sim.ctxTerm": "Open in Ghostty / Cursor",
    "sim.ctxSize": "Folder Top 12 Space",
    "sim.ctxNew": "Paste Clipboard as File",
    "sim.winHint": "Pick a layout to arrange the windows.",
    "sim.lay3": "Tile three",
    "sim.lay2": "Left / Right",
    "sim.layReset": "Reset",
    "promo.eyebrow": "Film · 38 s",
    "promo.title": "See SparkDot in action in 38 seconds",
    "promo.sub": "Try Finder actions, in-place translation and AI explanations.",
    "promo.badge": "00:38 · 1080p HD · With Audio",
    "feat.eyebrow": "Features",
    "feat.title": "Everyday Mac tasks",
    "feat.sub": "Start with a file in Finder or a selection on screen.",
    "f1.title": "Create files in the current folder",
    "f1.desc": "Start from a template, move files to a favorite folder or open a terminal here. Skip .DS_Store when creating a ZIP.",
    "f2.title": "Annotate, extract text and redact secrets",
    "f2.desc": "Press ⌃⌘A to annotate or automatically redact API keys, private IPs, WeChat IDs and ID numbers offline. Use ⌃⌘S to copy text on release.",
    "f1.kicker": "Finder right-click",
    "f2.kicker": "Capture & redact · ⌃⌘A",
    "f4.kicker": "Menu bar & clipboard · ⌃⌘B / ⌃⌘V",
    "f4.title": "Tuck extra icons, encrypt copied items",
    "f4.desc": "Hide overflow status bar icons in a second-row capsule with hover or ⌃⌘B. Press ⌃⌘V for AES-256 encrypted text, image and file history with automatic secret masking.",
    "f5.kicker": "Batch images",
    "f5.title": "Compress folders of images and compare",
    "f5.desc": "Target a file size or convert formats, strip GPS metadata on export, and drag the split slider to inspect actual decoded quality.",
    "f3.title": "See what takes up space",
    "f3.desc": "Right-click a folder to see its 12 largest items. Check image dimensions or compute a file checksum.",
    "f3.kicker": "Size & checksums",
    "f6.kicker": "AI & tiling",
    "f6.title": "Keep the error and the answer side by side",
    "f6.desc": "Tile an editor beside the docs. To ask AI about an error, connect a service or a local command-line tool.",
    "mock.capStep1": "Auto-snaps window bounds on drag",
    "mock.capStep2": "Detects sk- keys and ID numbers offline for one-click redaction",
    "mock.capNote": "Root cause pinned here → press ⌘C to copy",
    "mock.capTools": "Rect · Arrow · Text · ① Step · Auto Redact · Pin · OCR · Translate",
    "mock.fm1": "Copy Full Path",
    "mock.fm2": "Favorite Folders (Jump / Move / Copy)",
    "mock.fm3": "New File (Markdown / Office / JSON)",
    "mock.fm4": "Open Here (Ghostty / Cursor)",
    "mock.fm5": "Clean ZIP / Batch Process Images",
    "mock.mb1": "Expand on hover, auto-collapse on leave, and dodge the MacBook notch.",
    "mock.mb2": "Skips password managers. Press Space to preview or Return to paste.",
    "mock.bm1": "Drop images or nested folders (skips node_modules)",
    "mock.bm2": "2.4 MB → 186 KB (-92%) · Split slider",
    "mock.bm3": "Export JPEG / PNG / WebP / HEIC · Strip GPS",
    "mock.ai1": "Use an existing agy, claude or codex session for follow-up questions.",
    "mock.ai2": "Tile windows using their minimum sizes. Undo with ⌃⌥Z.",
    "cmp.kicker": "Mac utilities",
    "cmp.title": "In your menu bar and Finder",
    "cmp.desc": "Choose which tools to show. No extra window to keep open.",
    "cmp.t1": "Finder Right-Click Add-on",
    "cmp.t6": "Menu Bar Organizer",
    "cmp.t7": "Encrypted Clipboard &amp; Batch Images",
    "cmp.t2": "Auto Redact &amp; Pin Tool",
    "cmp.t3": "Offline OCR &amp; Translate",
    "cmp.t4": "Window Tiling Manager",
    "cmp.t5": "AI Code Packer Scripts",
    "m.size": "8.1 MB",
    "m.sizeLabel": "DMG download",
    "m.speedLabel": "Capture shortcut",
    "m.depLabel": "Deps &amp; Telemetry",
    "m.freeValue": "Free",
    "m.freeLabel": "No subscription",
    "m.downloadsLabel": "Total Downloads",
    "prin.eyebrow": "Privacy",
    "prin.title": "What goes online?",
    "prin.sub": "Screenshots and OCR run on your Mac. Online translation sends the text for translation. AI tasks share selected content with your configured service.",
    "code.comment": "// Pack selected folder for AI (auto-filters binaries & secrets)",
    "code.b1": "- .env.local                  [Blocked secret file]",
    "code.b2": "- secrets/service_key.pem     [Blocked private key]",
    "code.b3": "- ~/.ssh/id_rsa               [Blocked SSH key]",
    "p1.title": "Offline recognition",
    "p1.desc": "Your Mac recognizes text locally. File sizes, checksums and capture also work offline.",
    "p2.title": "Filter files before copying",
    "p2.desc": "Common secret files such as .env, .pem and .key are skipped. Check the contents for embedded credentials before sharing.",
    "p3.title": "Choose your shortcuts",
    "p3.desc": "Window shortcuts start off. Change capture, text and translation shortcuts independently.",
    "p4.title": "No account required",
    "p4.desc": "Use Finder tools immediately. Connect a service only if you want the AI assistant.",
    "key.eyebrow": "Shortcuts",
    "key.title": "Everyday shortcuts, all yours to change",
    "key.sub": "Record any combo you like for capture, clipboard, menu bar tray and translation in Settings, with conflict warnings built in.",
    "key.col1": "Category",
    "key.col2": "Shortcut",
    "key.col3": "Description",
    "key.col4": "Default",
    "key.on": "Enabled",
    "key.opt": "Opt-in",
    "key.tray": "When enabled",
    "k1.cat": "Smart Freeze Capture",
    "k1.desc": "Annotate, auto-redact secrets offline, pin or extract text. Press T to translate.",
    "k6.cat": "Encrypted Clipboard Plus",
    "k6.desc": "Open AES-256 encrypted history or temporary text. Space to preview, Return to paste, secrets masked",
    "k2.cat": "In-Place Translate",
    "k2.desc": "Drag over foreign text and release. Translated text blends right back on screen",
    "k3.cat": "Direct Capture OCR",
    "k3.desc": "Select an area to read and copy text offline on release, or switch to an editor popup in Settings",
    "k7.cat": "Menu Bar Organizer",
    "k7.desc": "Toggle the second-row frosted-glass capsule below the status bar, or reveal on hover",
    "k4.cat": "Multi-App Tiling",
    "k4.desc": "2-App Left/Right · Top/Bottom · Smart 2–4 Window Tile · Undo",
    "k5.cat": "Single Window Halves",
    "k5.desc": "Halves · Maximize · Center · 2/3 & 1/3 · Next Display",
    "chg.eyebrow": "What's New",
    "chg.title": "What changed",
    "chg.sub": "Notes for the last three releases.",
    "chg.latest": "Latest",
    "chg.v150Title": "Menu bar organizer, encrypted Clipboard Plus, offline auto-redaction & batch image compression",
    "chg.v150L1": "Added a notch-friendly second-row menu bar capsule tray (⌃⌘B or hover) that triggers original app menus in place.",
    "chg.v150L2": "Added AES-256-GCM encrypted Clipboard Plus (⌃⌘V) with password-manager exclusion, secret masking, Space preview, and direct paste.",
    "chg.v150L3": "Added offline secret auto-redaction in capture and batch image compression with a before/after split slider. All features are free.",
    "chg.v1310Title": "Compatible with iWork Creator Studio, hides uninstalled items",
    "chg.v1310L1": "Fixed false 'Not Installed' alerts when creating Pages / Numbers / Keynote files on iWork v16 Creator Studio (com.apple.*), supporting both new and legacy bundle IDs.",
    "chg.v1310L2": "Only installed iWork apps are shown. A link to the App Store helps when an app is missing.",
    "chg.v139Title": "Record your own capture shortcuts, copy OCR text without a popup",
    "chg.v139L1": "The capture, OCR and in-place translate shortcuts can now be recorded in Settings, with a warning if another app already uses them.",
    "chg.v139L2": "Default OCR shortcut is now ⌃⌘S with Copy Only enabled by default. Release the mouse and the text is on your clipboard (switch back to the editor popup anytime in Settings).",
    "chg.v139L3": "Settings has a new Screenshot tab. General is half as tall, and permissions take one line when all are granted.",
    "chg.v138Title": "Favorite Folders, Clean ZIP, Offline QR & Rate-Limit-Proof Updater",
    "chg.v138L1": "Added Favorite Folders across Finder right-click, menu bar, and Settings for instant jump/move/copy with missing-folder indicators.",
    "chg.v138L2": "Added Cut & Move Here and Clean ZIP (strips .DS_Store & __MACOSX) under the selected-file More menu while keeping the top menu to 7 clean items.",
    "chg.v138L3": "Read QR codes offline and open their links. Update checks can use alternate sources if rate-limited.",
    "chg.allReleases": "View All Releases",
    "faq.eyebrow": "FAQ",
    "faq.title": "Frequently asked questions",
    "q1.q": "Is SparkDot free? What license does it use?",
    "q1.a": "SparkDot is free to use. See the project license for the terms of PolyForm Shield 1.0.0.",
    "q2.q": "How do I install the DMG?",
    "q2.a": "Open the DMG and drag SparkDot to Applications. This version is not notarized by Apple. If blocked, verify the source and checksum and see the installation guide above.",
    "q3.q": "Finder right-click menu isn't showing up?",
    "q3.a": "On launch, SparkDot detects if the extension is off and offers a one-click button straight to System Settings → General → Login Items & Extensions → Finder Extensions to enable <strong>SparkDot</strong>.",
    "q4.q": "Does In-Place Translate require an API key?",
    "q4.a": "Translation does not require your own key. Online translation sends the selected text. AI explanations, summaries and renaming need a separate setup.",
    "q5.q": "Will it conflict with Raycast or Rectangle?",
    "q5.a": "Window shortcuts are off by default. Reassign capture, OCR and translation shortcuts in Settings if needed.",
    "cta.title": "Get SparkDot for Mac",
    "cta.sub": "For macOS 13 and later. One download for Apple Silicon and Intel Macs.",
    "cta.download": "Download v1.5.0 DMG",
    "cta.copyBrew": "Copy Homebrew Command",
    "cta.copiedBrew": "✓ Homebrew Command Copied",
    "footer.desc": "Made by Lee. Douyin ID 65996391706.",
    "footer.prod": "Product",
    "footer.releases": "All releases",
    "footer.open": "Project & Source",
    "footer.repo": "GitHub Repository",
    "footer.issues": "Feedback & Ideas",
    "feedback.link": "Feedback",
    "feedback.note": "GitHub issues are public. Hide personal details in screenshots before posting.",
    "feedback.problem": "Report a Problem",
    "feedback.idea": "Suggest a Feature",
    "feedback.browse": "Browse Feedback",
    "feedback.private": "No GitHub account, or prefer to write privately?",
    "feedback.subject": "SparkDot feedback",
    "feedback.problem.title": "[Bug] ",
    "feedback.problem.body": "What steps led to the problem?\n\nWhat did you expect? What happened instead?\n\nSparkDot and macOS versions",
    "feedback.idea.title": "[Idea] ",
    "feedback.idea.body": "What are you trying to do?\n\nHow do you do it today? How often?\n\nHow could SparkDot help?",
    "footer.follow": "Connect & Support",
    "footer.douyin": "Douyin · Coder Lee",
    "footer.coffee": "Support via WeChat",
    "footer.made": "Built with 100% Native Swift · Zero Telemetry"
  }
};

let currentLang = (() => {
  const params = new URLSearchParams(window.location.search);
  const q = params.get("lang");
  if (q === "en" || q === "zh") return q;
  let saved;
  try { saved = localStorage.getItem("sparkdot_lang"); } catch {}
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
    pack: "✓ 已打包 2 个 Swift 文件（约 1,420 Tokens）到剪贴板 · 跳过 .env.production",
    path: "✓ 已复制 2 条路径\n/Users/dev/SparkDot/App/AppDelegate.swift\n/Users/dev/SparkDot/App/WindowManager.swift",
    term: "✓ 已在 Ghostty 打开目录并自动 cd 到 /Users/dev/SparkDot（支持自定义默认终端）",
    size: "✓ 目录总大小 42.8 MB · 占用最多的目录 build/ (64%) · Resources/ (18%) · docs/ (12%)",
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
  try { localStorage.setItem("sparkdot_lang", lang); } catch {}
  document.getElementById("langLabel").textContent = lang === "zh" ? "EN" : "中文";
  const dict = i18n[lang];
  document.getElementById("appleHelp").href = "https://support.apple.com/" + (lang === "zh" ? "zh-cn/" : "") + "guide/mac-help/mh40616/mac";
  if (dict["page.title"]) {
    document.title = dict["page.title"];
  }
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    const key = el.getAttribute("data-i18n");
    if (dict[key] !== undefined) {
      el.innerHTML = dict[key];
    }
  });
  updateFeedbackLinks(dict);
  for (const key of ["new", "text"]) {
    const img = document.querySelector(".sample-" + key);
    img.src = "./assets/" + key + "-" + lang + ".png";
    img.alt = dict[key === "new" ? "hero.file" : "hero.text"];
  }
  const selection = document.querySelector(".ctx-item.active");
  if (selection) document.getElementById("simCtxOutput").textContent = ctxResults[lang][selection.dataset.ctx];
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
    p2.textContent = "在闪点里按空格键，就能对照译文与原文。";
    status.textContent = i18n[currentLang]["sim.translateDone"];
    triggerBtn.style.display = "none";
    toggleBtn.style.display = "inline-flex";
    toggleBtn.textContent = i18n[currentLang]["sim.btnOrig"];
  } else {
    badge.textContent = "Swift · Native macOS";
    title.textContent = "Recognize text and translate seamlessly in place";
    p1.textContent = "Press ⌃⌥T to drag across any English webpage or terminal error. Release your mouse and SparkDot samples the local background color to replace text directly in place.";
    p2.textContent = "Press Space in SparkDot to compare the translation with the original.";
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

function updateFeedbackLinks(dict) {
  document.querySelectorAll("#feedbackDialog [data-issue]").forEach((link) => {
    const key = "feedback." + link.dataset.issue;
    const url = new URL(link.href);
    url.searchParams.set("title", dict[key + ".title"]);
    url.searchParams.set("body", dict["feedback.note"] + "\n\n" + dict[key + ".body"]);
    link.href = url.href;
  });
  const email = document.querySelector("#feedbackDialog .feedback-email");
  if (email) email.href = "mailto:" + email.textContent.trim() + "?subject=" + encodeURIComponent(dict["feedback.subject"]);
}

function bindDialog(id, selector) {
  const dialog = document.getElementById(id);
  if (!dialog || typeof dialog.showModal !== "function") return;
  document.querySelectorAll(selector).forEach((link) => {
    link.addEventListener("click", (event) => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      dialog.showModal();
    });
  });
  dialog.addEventListener("click", (event) => {
    if (event.target !== dialog) return;
    const rect = dialog.getBoundingClientRect();
    if (event.clientX < rect.left || event.clientX > rect.right ||
        event.clientY < rect.top || event.clientY > rect.bottom) dialog.close();
  });
}
bindDialog("supportDialog", "[data-support]");
bindDialog("feedbackDialog", "[data-feedback]");

document.getElementById("installHelp").addEventListener("click", () => {
  document.getElementById("installGuide").showModal();
});

const desk = document.querySelector(".desk");
const previewTabs = desk.querySelectorAll("[data-preview-id]");
previewTabs.forEach((tab) => tab.addEventListener("click", () => {
  const id = tab.dataset.previewId;
  desk.dataset.preview = id;
  previewTabs.forEach((button) => button.setAttribute("aria-pressed", String(button === tab)));
  const hint = desk.querySelector("p");
  hint.dataset.i18n = id === "new" ? "hero.fileHint" : "hero.textHint";
  hint.textContent = i18n[currentLang][hint.dataset.i18n];
}));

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
    document.querySelectorAll(".sim-pill").forEach((p) => {
      p.classList.toggle("active", p === pill);
      p.setAttribute("aria-pressed", String(p === pill));
    });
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
  const narrow = cssW < 640;
  const padX = narrow ? 10 : Math.max(24, Math.min(54, cssW * 0.05));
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
  ctx.fillText("SparkDot", padX + 20, padY + 32);

  ctx.fillStyle = "#8b94a8";
  ctx.font = "400 11.5px 'SF Mono', 'JetBrains Mono', monospace";
  ctx.fillText("HEX / RGB", padX + 20, padY + 52);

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

    if (swW < 74) return;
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
  if (narrow) {
    ctx.fillText("#F59E0B", padX + 34, codeY + 24);
    ctx.fillStyle = "#aebad0";
    ctx.fillText("rgb(245, 158, 11)", padX + 34, codeY + 47);
    return;
  }
  ctx.fillText("let", padX + 34, codeY + 24);
  ctx.fillStyle = "#e2e8f0";
  ctx.fillText(" accent = ", padX + 57, codeY + 24);
  ctx.fillStyle = "#38bdf8";
  ctx.fillText("NSColor", padX + 128, codeY + 24);
  ctx.fillStyle = "#a78bfa";
  ctx.fillText("(srgbHex: \"#F59E0B\")", padX + 182, codeY + 24);

  ctx.fillStyle = "#64748b";
  ctx.fillText("// Shift to change format, click to copy", padX + 34, codeY + 44);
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

  pickerStageEl.addEventListener("click", async (event) => {
    const rect = pickerStageEl.getBoundingClientRect();
    updatePickerSample(event.clientX - rect.left, event.clientY - rect.top);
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
    winC: null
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
      el.hidden = !style;
      if (style) Object.assign(el.style, style);
    });
    document.querySelectorAll("[data-layout]").forEach((b) => {
      b.classList.toggle("ghost", b !== btn);
      b.setAttribute("aria-pressed", String(b === btn));
    });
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

  video.addEventListener("error", () => shell.classList.remove("playing"));
  if (heroWatchBtn) {
    heroWatchBtn.addEventListener("click", () => {
      const section = document.getElementById("promo");
      if (section) {
        section.scrollIntoView({ behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth", block: "center" });
      }
      startPlayback();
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
  if (location.protocol === "file:") return;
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
