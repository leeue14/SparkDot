<div align="center">

<img src="Resources/AppIcon.png" width="120" height="120" alt="SparkDot Icon" />

# 闪点 · SparkDot

**AI 时代的 macOS 访达右键、菜单栏收纳 & 轻量桌面效率工具箱**  
*Finder Right-Click · Menu Bar Tray · AES-256 Clipboard · Capture, OCR & Redact · Window Tiling*

**简体中文** | [English](README_EN.md)

[![Release](https://img.shields.io/badge/Release-v1.5.0-007AFF?style=flat-square&logo=github)](https://github.com/leeue14/SparkDot/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/leeue14/SparkDot/total?style=flat-square&color=F59E0B&label=Downloads)](https://github.com/leeue14/SparkDot/releases)
[![macOS](https://img.shields.io/badge/macOS-13.0%2B-111827?style=flat-square&logo=apple&logoColor=white)](https://github.com/leeue14/SparkDot/releases/latest)
[![Arch](https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-Universal-22C55E?style=flat-square)](https://github.com/leeue14/SparkDot/releases/latest)
[![Swift](https://img.shields.io/badge/Swift-100%25%20Native-F05138?style=flat-square&logo=swift&logoColor=white)](#)
[![Privacy](https://img.shields.io/badge/Local%20First-Zero%20Telemetry-8B5CF6?style=flat-square)](#隐私与安全承诺)
[![License](https://img.shields.io/badge/License-PolyForm%20Shield%201.0.0-3B82F6?style=flat-square)](LICENSE)

[🌐 官方主页](https://leeue14.github.io/SparkDot/) · [⬇️ 下载最新版 (v1.5.0)](https://github.com/leeue14/SparkDot/releases/latest) · [💬 反馈与建议](#反馈与建议) · [☕ 支持作者](#作者与支持) · [⚡️ 3 秒看懂功能](#3-秒看懂-sparkdot-能做什么) · [⌨️ 快捷键速查](#快捷键速查表) · [🛠 源码编译](#打包与发布指南)

</div>

<p align="center">
  <img src="docs/images/features-v120.png" alt="闪点 · SparkDot 全新视觉与核心能力" width="100%" />
</p>

<p align="center">
  <img src="docs/images/demo-v120.gif" alt="闪点 · SparkDot 动态功能演示（冻结截图标注 · 原图覆译 · AI 多轮追问 · 多窗智能平铺）" width="92%" />
</p>

---

## 为什么做 SparkDot？

每个 Mac 开发者几乎都要在顶部状态栏挂五六个常驻工具：一个右键增强、一个刘海菜单栏收纳、一个剪贴板历史、一个截图提字打码、一个窗口分屏，再加上压图和给 AI 贴代码的脚本。

**闪点 · SparkDot** 把这几套最高频的日常刚需融进一个 **纯 Swift 原生、零第三方依赖、本地优先、全部功能免费且零广告无订阅** 的轻量常驻进程里：

| 对比维度 | 传统单点工具组合（5~6 个常驻进程） | **闪点 · SparkDot（单进程全集成）** |
| :--- | :---: | :---: |
| 访达右键复制路径 / 新建文件 / 常用目录 / 干净 ZIP / 终端快开 | 分散在多个收费工具 | **✅ 全免费 + 自动识别本机 IDE 与终端真实图标** |
| 刘海屏菜单栏第二排毛玻璃胶囊图标收纳（`⌃⌘B`） | 需单独购买状态栏管理软件 | **✅ 悬停或快捷键即开 + 点击直达原菜单 + 刘海避让** |
| 本机 `AES-256-GCM` 加密剪贴板 + `sk-` 密钥脱敏 + 录屏防窥 | 明文落盘居多，进阶能力多为订阅制 | **✅ 图文文件加密落盘 + 避开密码软件 + `↩︎` 跨应用直贴** |
| `⌃⌘A` 冻结截图 / 贴图 / 离线 OCR / 免 Key 覆译 / **敏感信息自动打码** | 常需联网账号或高级版买断 | **✅ 50ms 原位冻结 + 离线自动识别 API Key / IP / 身份证打码** |
| 文件夹批量图片压缩转格式 + 真实编解码画质对比帘 | 需打开网页压图或重型修图工具 | **✅ 拖拽文件夹递归提取 + 剥离 GPS + `1:1` 像素对比帘** |
| 多应用一键左右 / 上下 / 3~4 窗防重叠平铺 + 合并代码喂给 AI | 需额外装分屏工具与打包脚本 | **✅ 约束感知防重叠 + 自动拦截 `.env` / 私钥文件** |
| 运行开销 & 代码透明 | 多个 Electron 后台占数百 MB 内存 | **纯原生 AppKit / SwiftUI · 零外部依赖 · 源码公开可审计** |

---

## 3 秒看懂 SparkDot 能做什么

| 你想做什么 | 怎么触发 | 立刻发生什么 |
| :--- | :--- | :--- |
| **收纳顶栏放不下的状态栏图标** | `设置 → 菜单栏收纳` / 按 **`⌃⌘B`** | 多余图标收进第二排毛玻璃胶囊浮窗，鼠标悬停即开、移开自动收起，点击直达原菜单 |
| **找回复制过的文字、图片与文件** | 按 **`⌃⌘V`** 呼出超级剪贴板 | `AES-256-GCM` 加密保存，遇到 API Key / Token 自动脱敏显示，支持空格内联预览、`↩︎` 直贴与 `⇧↩︎` 贴纯文本或文件路径 |
| **原位冻结截图 · 标注 · 自动打码** | 按 **`⌃⌘A`** / 空白处右键 `智能截图` | 多屏 1:1 冻结、自动选窗、箭头/序号/马赛克标注、**离线识别密钥与身份证一键打码**、原地钉住贴图、**免 Key 原图覆译** |
| **批量压缩图片并原位对比清晰度** | 右键图片 / `更多工具 ▸ 批量处理图片` | 支持直接拖入整个文件夹，按目标体积（如 `200 KB`）压缩转格式并清除 GPS 定位，右侧推拉对比帘实时查看真实压缩画质 |
| **复制文件 / 文件夹路径** | 访达右键 → `复制路径` | 单选复制完整路径，多选按行复制，空白处复制当前目录 |
| **在任意目录新建文件** | 访达右键 → `新建文件 ▸` | 原生弹窗输入 `sub/a.md` 自动连带建好缺失父目录；内置 TXT / MD / JSON / Shell、Office / iWork 及自定义模板 |
| **把刚复制的截图 / JSON 存下来** | `新建文件 ▸ 粘贴剪贴板为文件` | 自动识别剪贴板内容存为 `.png` / `.json` / `.md` / `.txt` 并在访达高亮选中 |
| **收藏常用文件夹 & 打包干净 ZIP** | 右键文件或空白处 → `常用文件夹` / `更多` | 一键跳转或把文件复制/移动到常用目录；支持右键剪切移动与剔除 `.DS_Store` / `__MACOSX` 打包干净 ZIP |
| **查看文件夹总大小 / Top 占用 / 哈希** | 右键任意文件或目录 → `查看大小与详情` | 异步统计文件夹总大小 + **Top 12 空间占用进度条**、图片像素尺寸、流式计算 **SHA-256 / MD5** |
| **一键显示 / 隐藏系统点文件** | 桌面或访达空白处右键 → `显示隐藏文件` | 零权限即时切换 `.env` / `.git` 等隐藏文件显隐，菜单栏同步勾选态 |
| **右键图片或框选直接提字** | 按 **`⌃⌘S`** / 右键图片 `识别图片文字` | 本地离线 Vision OCR（中英双语 + 二维码解析），支持直接进剪贴板或弹出编辑窗校对、翻译并导出文件 |
| **把多份代码安全打包给 AI** | `更多复制 ▸ 合并复制 / 目录树 / @路径` | 生成带相对路径与语法高亮的 Markdown 或可直接贴入 Cursor / Claude Code / Codex 的 `@路径`，**自动拦截 `.env`、`*.pem`、`id_ed25519` 等私钥文件** |
| **用自己的终端 / IDE / AI CLI 打开** | `在此处打开 ▸` | 自动识别 Cursor、VS Code、Zed、JetBrains、Ghostty、Warp、iTerm2、Kitty 等本机工具并展示**真实应用图标** |
| **多个应用一键左右 / 上下 / 四宫格** | 菜单栏 `整理窗口 ▸` / 可选全局热键 | 支持同应用多窗口、二维残余空间协商防截断、3 窗自动避让重叠、一键撤销 (`⌃⌥Z`) |
| **可选自带 Key / 本机 CLI 驱动 AI** | `设置 → AI 助手` / 右键 `AI 助手 ▸` | 默认关闭零打扰；按需配置 DeepSeek / OpenAI / 方舟 / 百炼 / Gemini / Ollama 或本机 `agy`、`claude`、`codex` 解锁截图解释、文档速览与智能重命名 |

---

## 核心模块与极客细节

<p align="center">
  <img src="docs/images/preview.png" alt="闪点 · SparkDot 访达右键与本地 OCR 实景预览" width="100%" />
</p>

### 1. 刘海菜单栏胶囊收纳 + 本机 AES-256 加密超级剪贴板
- **告别刘海吞图标**：不常用的菜单栏图标一键收进顶栏下方的原生毛玻璃胶囊浮窗，支持悬停展开、移开自动收起、快捷键 `⌃⌘B` 呼出与可视化拖拽排序，自动避让 MacBook 硬件刘海与前台应用菜单。
- **双轨剪贴板与硬件级防泄密**：同时提供“仅存内存、退出即清的 20 条临时文字”与“最多 300 条图文文件持久化的超级剪贴板”。落盘索引与图片全部采用 Apple `CryptoKit` **`AES-256-GCM`** 认证加密（密钥独立保存在 `0700` 私有目录，`0600` 权限）；自动忽略 Apple 密码、钥匙串、1Password、Bitwarden、KeePassXC 等十余款密码管理器及 `ConcealedType` 标记；遇到 `sk-` 密钥、GitHub/Slack Token、AWS Key、JWT 与带密码连接串自动打码隐藏，支持录屏一键开启全表防窥遮罩。
- **精准跨应用直贴与联动**：完整适配微信、飞书、Chrome、Cursor 与终端焦点恢复，`↩︎` 直贴原内容，`⇧↩︎` 贴纯文本或直接输出文件绝对路径，历史图片一键送入提字、原位翻译或自动打码。

### 2. 50ms 冻结截图 · 离线敏感信息自动打码 · 批量图片对比帘
- **原位 1:1 冻结截图与桌面贴图**：按下 `⌃⌘A` 瞬间冻结全屏（支持悬停自动选窗与 120Hz 放大镜取色），标注、离线提字、免 Key 自适应底色原图覆译与置顶缩放贴图一应俱全。
- **专为程序员调校的离线自动打码**：基于本机 `Vision` 中英双语识别，精准检出手机号、邮箱、二维码、主流云厂商与大模型 API Key、各类 Token、内网 IP（覆盖 `10/8`、`172.16/12`、`192.168/16` 与 Tailscale `100.64/10`）、微信号及带 MOD 11-2 校验码核验的身份证号；支持**马赛克、高斯模糊、纯黑块**三种样式实时切换，均通过二次 OCR 反扫不可识别校验，框外像素零损。
- **批量处理图片与真实编解码对比帘**：支持混选图片或直接拖入多层文件夹（兼容 PNG / JPEG / WebP / HEIC / AVIF / TIFF 输入，自动跳过 `node_modules` 与 `.git`），右侧将压缩后的真实字节流重新解码上屏，推拉中间对比帘或点 `1:1` 即可直观核对清晰度与透明底填白效果，导出自动剥离 GPS 定位信息。

### 3. 访达高频缺口补齐 + 可选双模式 AI 引擎
- **访达全套效率增强**：连同父目录秒建文件、剪贴板直存文件、常用文件夹快速移动复制、干净 ZIP 打包、一键切换隐藏文件显隐、异步绘制 **Top 12 空间占用彩色进度条** 与流式计算 **SHA-256 / MD5**。
- **克制的双模式 AI 引擎（默认关闭，按需开启）**：支持自带 API Key（独立存于 `0600` 私有目录，兼容 OpenAI / DeepSeek / 火山方舟 / 百炼 / Gemini / 本地 Ollama）或免 Key 调用本机已登录的官方 CLI（`agy`、`claude`、`codex`、`gemini`），解锁截图多轮追问解释、PDF/文档速览与批量智能重命名预览。

### 4. 约束感知的多应用窗口整理 · 原生设置与安全通信鉴权
- **智能防重叠分屏**：支持同应用多窗口、最小宽高残余空间协商防冲出屏幕、3 窗智能主副排布与一键撤销；全局窗口热键默认关闭，不抢占 IDE 与现有启动器快捷键。
- **安全本地 IPC 与双语热切换**：宿主 App 与沙盒访达扩展之间通过 64 位随机令牌（`0600`）鉴权保护 `sparkdot://` 通信；设置页支持简体中文 / English 实时热切换与全量快捷键录制。

---

## 快捷键速查表

| 分类 | 快捷键 | 功能说明 | 默认状态 |
| :--- | :--- | :--- | :--- |
| **截图与打码** | `⌃⌘A`（可在设置自定义） | 原位 1:1 冻结截图（标注 / **离线自动打码** / 贴图 / 提字 / 按 `T` 原位覆译） | ✅ 默认开启 |
| **超级剪贴板** | `⌃⌘V`（可在设置自定义） | 呼出加密剪贴板 / 临时文字浮窗（`↩︎` 直贴 / `⇧↩︎` 纯文本或路径 / `⌘1~9` 快选 / `Space` 预览） | ✅ 默认开启 |
| **区域秒提字** | `⌃⌘S`（可在设置自定义） | 框选区域松手直接离线提字并复制（可在设置改为弹出校对编辑窗） | ✅ 默认开启 |
| **原位划区翻译** | `⌃⌥T`（可在设置自定义） | 框选外文区域，松手按原背景色把译文 1:1 盖回屏幕原位置（按住 `Space` 对照原图） | ✅ 默认开启 |
| **菜单栏收纳** | `⌃⌘B`（可在设置自定义） | 展开或收起顶部菜单栏第二排毛玻璃收纳胶囊 | 开启收纳后生效 |
| **偏好设置** | `⌃⌥,` | 随时呼出闪点设置窗口 | ✅ 常驻可用 |
| **多应用整理** | `⌃⌥H` / `⌃⌥V` | 双应用一键左右分屏 / 上下分屏 | 可选开启 |
| **多应用整理** | `⌃⌥A` / `⌃⌥Z` | 多应用智能平铺 (2~4 窗) / 撤销上次整理 | 可选开启 |
| **单窗口分屏** | `⌃⌥←` `→` `↑` `↓` | 左 / 右 / 上 / 下半屏 | 可选开启 |
| **单窗口分屏** | `⌃⌥↩︎` / `⌃⌥C` | 铺满当前屏（不切桌面空间） / 舒适居中 | 可选开启 |
| **单窗口分屏** | `⌃⌥[` / `⌃⌥]` | 左侧 2/3 主力 / 右侧 1/3 辅助 | 可选开启 |
| **单窗口分屏** | `⌃⌥1`~`4` / `⌃⌥N` | 四角四分屏 / 移至下一块显示器 | 可选开启 |

---

## 快速安装

> **老用户平滑升级提示（从旧版 MenuSpark 升级）**：直接安装 **SparkDot** 并首次打开，会自动迁移你的全部偏好设置、自定义文件模板、`0600` 私有 API Key 与开机自启，并提示一键停用旧扩展、将旧版移入废纸篓；通过 Homebrew 安装的老用户执行 `brew upgrade` 会自动平滑过渡至 `sparkdot`。

### 方式一：Homebrew 一行命令安装（推荐）

自动完成下载、SHA-256 校验与清除隔离标记（`xattr -cr`）：

```bash
# 安装
brew install --cask leeue14/tap/sparkdot

# 升级 / 卸载
brew upgrade --cask leeue14/tap/sparkdot
brew uninstall --cask leeue14/tap/sparkdot
```

安装完成后直接从「应用程序」启动，或在终端执行 `open -a SparkDot`。

### 方式二：无 Homebrew 一行脚本极速安装 / 升级

自动查询 GitHub 最新 Release、校验 `SHA256SUMS.txt`、安装到 `/Applications/SparkDot.app` 并启动：

```bash
curl -fsSL https://raw.githubusercontent.com/leeue14/SparkDot/main/scripts/install_release.sh | bash
```

### 方式三：直接下载通用安装包（`.dmg`）

1. 前往 [**Releases 页面**](https://github.com/leeue14/SparkDot/releases/latest) 下载通用 `.dmg` 安装包（Apple Silicon M1–M4 与 Intel Mac 通吃）。
2. 双击打开 `.dmg`，将 `SparkDot.app` 拖入 `Applications` 文件夹。
3. 这个版本尚未通过 Apple 公证。如果系统拦截，请先核对下载来源和校验值，再按 [Apple 的说明](https://support.apple.com/zh-cn/102445) 操作。
4. 打开 `SparkDot`，顶部菜单栏出现闪点图标即可使用；若访达右键尚未开启，App 启动时会自动弹窗引导一键直达 **系统设置 → 通用 → 登录项与扩展 → 访达扩展** 勾选 **SparkDot**。

### 方式四：从源码一键编译安装（无需完整 Xcode）

只需安装 macOS Command Line Tools（`xcode-select --install`）：

```bash
git clone https://github.com/leeue14/SparkDot.git
cd SparkDot

# 编译 Universal Binary (arm64 + x86_64)、安装到 /Applications/SparkDot.app 并启用扩展
./install.sh

# 本地开发快速编译（仅编译当前本机架构）
./install.sh --native
```

---

## 打包与发布指南

项目零第三方依赖，纯命令行即可构建 Universal Binary、制作安装包与运行全量自动化测试套件：

```bash
# 1. 编译生成 Universal Binary 应用包 build/SparkDot.app
./build.sh

# 2. 一键打包可发布的 .dmg、.zip 与 SHA256SUMS.txt（输出到 dist/ 目录）
./package_release.sh

# 3. 运行单元测试和专项检查。去掉 --unit-only 可一起验证本机已安装的应用和扩展。
./tests/run_tests.sh --unit-only
```

---

## 隐私与安全承诺

- **本地优先 · 零遥测埋点**：无任何统计上报、广告、账号登录；未主动开启 AI 引擎时绝不上传任何用户文件或截图内容。
- **核心能力 100% 离线与加密落盘**：访达右键、菜单栏收纳、文件详情与哈希计算、原位冻结截图、离线自动打码、批量图片压缩与本地 Vision OCR 均在设备端直接运行；超级剪贴板历史索引与图片均经 `AES-256-GCM` 本地认证加密落盘，并自动过滤十余款密码管理器。
- **本地通信随机令牌鉴权**：宿主 App 与访达扩展之间的 `sparkdot://` 调用均通过 64 位本地随机令牌（`0600`）校验，防范任意外部网页或进程伪造触发。
- **透明的网络访问**：仅在你主动点击「免 Key 在线翻译」、检查新版本或手动开启「AI 引擎」时，向对应目标端点发起请求；API Key 独立保存在本机 `0600` 私有目录。
- **敏感密钥保护**：合并复制代码或调用 AI 速览时默认自动屏蔽 `.env`、`.env.*`、`*.pem`、`*.key`、`id_rsa`、`id_ed25519`、`credentials.json` 等密钥文件。

---

## 反馈与建议

[遇到问题](https://github.com/leeue14/SparkDot/issues/new?title=%E3%80%90%E9%97%AE%E9%A2%98%E3%80%91&body=%E5%81%9A%E4%BA%86%E5%93%AA%E4%BA%9B%E6%93%8D%E4%BD%9C%EF%BC%9F%E9%81%87%E5%88%B0%E4%BA%86%E4%BB%80%E4%B9%88%E9%97%AE%E9%A2%98%EF%BC%9F) · [想要新功能](https://github.com/leeue14/SparkDot/issues/new?title=%E3%80%90%E5%BB%BA%E8%AE%AE%E3%80%91&body=%E5%A4%9A%E4%B9%85%E7%94%A8%E4%B8%80%E6%AC%A1%EF%BC%9F%E5%B8%8C%E6%9C%9B%E9%97%AA%E7%82%B9%E5%B8%AE%E4%BD%A0%E7%9C%81%E6%8E%89%E5%93%AA%E4%B8%80%E6%AD%A5%EF%BC%9F) · [查看大家的建议](https://github.com/leeue14/SparkDot/issues?q=is%3Aissue%20sort%3Aupdated-desc)

GitHub 上的反馈会公开显示，发截图前请先遮住个人信息。没有 GitHub 账号，或想私下联系我，可以写信给 [leeue@foxmail.com](mailto:leeue@foxmail.com)。

## 作者与支持

我是[程序员 Lee](https://github.com/leeue14)，平时上班，业余时间独立开发和维护闪点。所有功能都免费，没有广告。

如果闪点帮你省了时间，欢迎用微信请我喝杯咖啡。你的赞赏能帮我支付苹果开发者年费，也支持我继续改进闪点、开发新功能。

<p align="center">
  <a href="docs/images/sponsor_qr.jpg"><img src="docs/images/sponsor_qr.jpg" width="300" alt="微信赞赏码，点击查看大图" /></a><br/>
  <b>微信昵称　Zed 咚咚锵</b>
</p>

也欢迎去 [GitHub 点颗 Star](https://github.com/leeue14/SparkDot)，谢谢你的支持。

我也在[抖音「程序员Lee」](docs/images/douyin_qr.jpg)分享编程和 AI 工具的用法，抖音号 `65996391706`。

---

## License

源码公开，采用 [PolyForm Shield License 1.0.0](LICENSE) © 2026 程序员Lee (leeue14) · 个人和公司均可免费使用、审计与本地编译，不得用于开发或分发竞品。详见 [LICENSE](LICENSE) 与 [CONTRIBUTING.md](CONTRIBUTING.md)。
