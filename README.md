<div align="center">

<img src="Resources/AppIcon.png" width="120" height="120" alt="SparkDot Icon" />

# 闪点 · SparkDot

**AI 时代的 macOS 访达右键 & 轻量桌面效率伴侣**  
*Finder Right-Click · Smart Freeze Capture & Offline OCR · Fast Overlay Translation · Multi-App Window Tiling · Optional BYOK / Local CLI AI*

**简体中文** | [English](README_EN.md)

[![Release](https://img.shields.io/badge/Release-v1.3.10-007AFF?style=flat-square&logo=github)](https://github.com/leeue14/SparkDot/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/leeue14/SparkDot/total?style=flat-square&color=F59E0B&label=Downloads)](https://github.com/leeue14/SparkDot/releases)
[![macOS](https://img.shields.io/badge/macOS-13.0%2B-111827?style=flat-square&logo=apple&logoColor=white)](https://github.com/leeue14/SparkDot/releases/latest)
[![Arch](https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-Universal-22C55E?style=flat-square)](https://github.com/leeue14/SparkDot/releases/latest)
[![Swift](https://img.shields.io/badge/Swift-100%25%20Native-F05138?style=flat-square&logo=swift&logoColor=white)](#)
[![Privacy](https://img.shields.io/badge/Local%20First-Zero%20Telemetry-8B5CF6?style=flat-square)](#隐私与安全承诺)
[![License](https://img.shields.io/badge/License-PolyForm%20Shield%201.0.0-3B82F6?style=flat-square)](LICENSE)

[🌐 官方主页](https://leeue14.github.io/SparkDot/) · [⬇️ 下载最新版 (v1.3.10)](https://github.com/leeue14/SparkDot/releases/latest) · [⚡️ 3 秒看懂功能](#3-秒看懂-sparkdot-能做什么) · [⌨️ 快捷键速查](#快捷键速查表) · [🛠 源码编译](#打包与发布指南)

</div>

<p align="center">
  <img src="docs/images/features-v120.png" alt="闪点 · SparkDot 全新视觉与四大核心能力" width="100%" />
</p>

<p align="center">
  <img src="docs/images/demo-v120.gif" alt="闪点 · SparkDot 动态功能演示（冻结截图标注 · 原图覆译 · AI 多轮追问 · 多窗智能平铺）" width="92%" />
</p>

---

## 为什么做 SparkDot？

每个 Mac 开发者几乎都要在顶部菜单栏挂三四个常驻工具：一个右键增强、一个截图提字、一个窗口分屏、再加上给 AI 贴代码的脚本。

**闪点 · SparkDot** 把这几套最高频的日常刚需融进一个 **仅 ~3 MB、纯 Swift 原生、零第三方依赖、本地优先、零广告订阅** 的极简工具里：

| 对比维度 | 传统右键软件 | 独立窗口分屏软件 | 独立截图 / OCR 软件 | **闪点 · SparkDot** |
| :--- | :---: | :---: | :---: | :---: |
| 访达右键复制路径 / 新建文件 / 终端快开 | ✅（多收费） | ❌ | ❌ | **✅ 免费使用 + 真实应用图标** |
| 合并多文件代码发给 AI（自动屏蔽 `.env` 密钥） | ❌ | ❌ | ❌ | **✅ 原生支持 + Token 估算** |
| `⌃⌘A` 冻结截图标注 / 贴图 / 离线 OCR / 原图覆译 | ❌ | ❌ | ✅（常需联网/付费） | **✅ 原位 1:1 冻结 + 免 Key 覆译** |
| 多应用一键左右 / 上下 / 3~4 窗防重叠整理 | ❌ | ✅ | ❌ | **✅ 约束感知防重叠 + 一键撤销** |
| 安装包体积 & 代码透明 | 30~100 MB | 15~30 MB | 20~60 MB | **仅 ~3 MB · 源码公开** |

---

## 3 秒看懂 SparkDot 能做什么

| 你想做什么 | 怎么触发 | 立刻发生什么 |
| :--- | :--- | :--- |
| **复制文件 / 文件夹路径** | 访达右键 → `复制路径` | 单选复制完整路径，多选按行复制，空白处复制当前目录 |
| **在任意目录新建文件** | 访达右键 → `新建文件 ▸` | 原生弹窗自定义文件名（支持 `sub/a.md` 自动建目录）、快捷新建、自定义模板 |
| **把刚复制的截图 / JSON 存下来** | `新建文件 ▸ 粘贴剪贴板为文件` | 自动识别内容存为 `.png` / `.json` / `.md` / `.txt` 并在访达高亮选中 |
| **原位冻结截图 · 标注 · 贴图 · 翻译** | 按 **`⌃⌘A`** / 空白处右键 `智能截图` | 双屏 1:1 冻结、自动选窗、矩形/圆形/箭头/粗粒马赛克标注、**原地钉住贴图**、离线提字、**免 Key 极速翻译 + 原图覆译** |
| **查看文件夹总大小 / Top 占用 / 哈希** | 右键任意文件或目录 → `查看大小与详情` | 补齐访达缺口：异步统计文件夹总大小 + **Top 12 空间占用进度条**、图片分辨率、一键计算 **SHA-256 / MD5** |
| **一键显示 / 隐藏系统点文件** | 桌面或访达空白处右键 → `显示隐藏文件` | 零权限即时切换 `.env` / `.git` 等隐藏文件显隐，菜单栏同步勾选态 |
| **右键图片直接提字** | 右键图片 → `识别图片文字` | 本地离线 Vision OCR（支持中/英/日/韩），弹出编辑窗审阅（默认不覆写剪贴板，按回车一键复制，支持极速翻译与导出 `.txt`/`.md`） |
| **把多个代码文件发给网页 AI** | `更多复制 ▸ 合并复制文件内容` | 生成带相对路径与语言高亮的 Markdown + Token 估算，**自动屏蔽 `.env`、`.key`、`id_rsa` 等密钥文件** |
| **可选自带 Key / 本机 CLI 驱动 AI** | `✦ → AI 引擎设置…` / 右键 `AI 助手 ▸` | 默认关闭零打扰；开启后解锁 **截图 AI 解释**、**PDF/文档 AI 速览**、**批量智能重命名预览**（支持 DeepSeek / OpenAI / 火山方舟 / 百炼 / Gemini / Ollama / 本机 `agy`、`claude`、`codex`） |
| **给 AI 看目录结构 / `@引用`** | `更多复制 ▸ 复制目录结构树 / @路径` | 一键复制干净 ASCII 目录树，或直接粘贴进 Cursor / Claude Code / Codex 的 `@路径` |
| **用自己的终端 / IDE / AI CLI 打开** | `在此处打开 ▸` | 自动按 Bundle ID + Shell 识别本机软件并展示**真实应用图标**，自由切换默认终端与添加自定义 `.app` |
| **多个应用一键左右 / 上下 / 四宫格** | 菜单栏 `✦` / 空白处右键 `整理窗口 ▸` | 支持同应用多窗口、二维残余空间协商防截断、3 窗自动避让重叠、一键撤销 (`⌃⌥Z`) |

---

## v1.3.0 核心体验升级

<p align="center">
  <img src="docs/images/preview.png" alt="闪点 · SparkDot 访达右键与本地 OCR 实景预览" width="100%" />
</p>

### 1. 原位 1:1 冻结截图 · 桌面贴图 · 免 Key 极速翻译
- **原位 1:1 冻结截图，顺手且更懂开发者**：按下 `⌃⌘A` 瞬间 1:1 冻结全屏（支持多显示器与悬停自动选窗），框选后选框稳稳停在原位，8 手柄微调、无倒计时压迫感。
- **紧凑顺手工具条**：上图标下 2 字微标签 + 0ms 瞬显悬停气泡，集齐 **矩形 / 圆形 / 箭头 / 流畅马赛克打码 / 撤销 (`⌘Z`)** + **离线提字 / 编辑全文 / 免 Key 极速翻译（全不透明自适应底色原图覆译）/ AI 解释 / 原地钉住贴图 / 保存 PNG**，双击、回车或 `⌘C` 立刻无损复制图片。
- **可交互桌面贴图**：点「钉住」直接在选框原位置生成置顶贴图，支持拖动、滚轮缩放、双击/Esc 关闭，**右键贴图仍可随时提字、翻译、解释或保存**。

### 2. 访达两大高频缺口补齐 + 可选双模式 AI 引擎
- **查看大小与详情**：弥补访达文件夹大小显示 `--` 的痛点，后台异步扫描并绘制 **Top 12 空间占用彩色进度条**（一键访达定位大文件），单文件自动显示图片像素分辨率与 **SHA-256 / MD5** 流式校验。
- **一键显示 / 隐藏隐藏文件**：桌面与访达空白处右键一秒切换 `.env` / `.git` 显隐。
- **克制的双模式 AI 引擎（默认关闭，按需开启）**：
  - **API 接口模式（推荐，~1s 极速流式）**：内置 DeepSeek（`deepseek-flash` / `deepseek-v4-pro`）、OpenAI（`gpt-6-luna` / `gpt-5-mini`）、火山方舟（`doubao-seed-2.0`）、阿里云百炼（`qwen-plus` / `qwen4-max`）、Google Gemini、本地免费 **Ollama** 及自定义中转站；API Key 独立存于 `0600` 私有目录，绝不写入共享配置。
  - **本机官方 CLI 模式（免 Key 复用订阅额度）**：支持直接调用本机已登录的 `agy`（Antigravity CLI，已内置 `stream-json` 常驻暖进程，后续每轮 ~2 秒流式出字）、`claude`（Claude Code）、`codex`、`gemini`，自动遵循 macOS 系统代理与直连白名单。
  - 开启后解锁：**截图 AI 解释（支持原生 Markdown 富文本排版与上下文多轮追问）**、**PDF（`PDFKit` + 扫描版 OCR 兜底）/ 文档 AI 速览**、**单选/多选批量 AI 智能重命名预览确认**（敏感密钥文件自动拦截绝不上传）。

### 3. 约束感知的多应用窗口快捷整理
- **不只是机械 50/50**：
  - **支持同应用多窗口**：精准按独立窗口对象去重，同时开 2 个访达 + 微信 + 浏览器也能稳稳排四宫格。
  - **二维残余空间协商**：当访达多栏视图或微信受限于最小宽/高度被系统撑大时，自动贴紧屏幕边界并动态压缩同行/同列另一侧窗口，告别窗口冲出屏幕被截断。
  - **3 窗智能防重叠**：自动把最难压矮的窗口（如微信）换到左侧全高主位，易压缩窗口放到右侧上下两格。
  - **单窗口不暴力放大**：仅 1 个窗口时，左右分屏自动置左半屏、智能平铺自动舒适居中。
- **极简低打扰**：全局窗口快捷键默认关闭（绝不抢占 Raycast / Rectangle），开启或点击整理时才懒申请一次辅助功能权限；偏好设置可调 **`0 ~ 16 px`** 窗口呼吸间距。

### 4. 原生 macOS 窗口规范 · 中英文实时热切换 · 安全通信鉴权
- 点击顶部菜单栏 **`✦ → 偏好设置…`** 或直接打开 App，全套窗口采用标准 macOS 标题栏与系统底色、首击即响应、`Esc`/`⌘W` 关闭、位置自动记忆，并内置 64 位随机令牌鉴权保护本地 `sparkdot://` 通信链路。
- 6 个标签页可视化管理全部能力：**通用**（中英文热切换、权限检测与一键直达系统设置、开机自启、GitHub Releases 更新检查）、**截图**（自己录制截图 / 提字 / 翻译快捷键，选择识别完文字后弹窗还是直接复制）、**右键菜单**、**终端与应用**、**窗口整理**、**AI 引擎**。

---

## 快捷键速查表

| 分类 | 快捷键 | 功能说明 | 默认状态 |
| :--- | :--- | :--- | :--- |
| **截图与取字** | `⌃⌘A`（可在设置里自己录） | 原位 1:1 冻结截图（标注 / 贴图 / 提字 / 按 `T` 原位覆译 / AI 解释） | ✅ 默认开启 |
| **原位划区翻译** | `⌃⌥T`（可在设置里自己录） | 拖选英文区域，松手即按原背景色把中文 1:1 无缝盖回网页原位置（`Space` 切原图） | ✅ 默认开启 |
| **截图与取字** | `⌃⌘S`（可在设置里自己录） | 区域截图松手直接离线提字并复制到剪贴板（不弹窗）；也可在设置里改成弹出编辑窗 | ✅ 默认开启 |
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

1. 前往 [**Releases 页面**](https://github.com/leeue14/SparkDot/releases/latest) 下载 `SparkDot-v1.3.10-universal.dmg`（Apple Silicon M1–M4 与 Intel Mac 通吃）。
2. 双击打开 `.dmg`，将 `SparkDot.app` 拖入 `Applications` 文件夹。
3. 由于个人免费软件未购买付费 Apple 开发者公证，首次启动前在终端执行一行命令清除浏览器下载隔离标记：
   ```bash
   xattr -cr /Applications/SparkDot.app
   ```
4. 打开 `SparkDot`，顶部菜单栏出现 **`✦`** 图标即可使用；若访达右键尚未开启，App 启动时会自动弹窗引导一键直达 **系统设置 → 通用 → 登录项与扩展 → 访达扩展** 勾选 **SparkDot**。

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

> **提示**：如果你自己重新本地编译覆盖安装了 `SparkDot`，因为 ad-hoc 签名指纹会变更，若「窗口整理」再次提示辅助功能权限，在系统设置里将 `SparkDot` 开关**关掉再重新打开**即可。

---

## 打包与发布指南

项目零第三方依赖，纯命令行即可构建 Universal Binary、制作安装包与运行全量测试：

```bash
# 1. 编译生成 Universal Binary 应用包 build/SparkDot.app
./build.sh

# 2. 一键打包可发布的 .dmg、.zip 与 SHA256SUMS.txt（输出到 dist/ 目录）
./package_release.sh

# 3. 运行全量自动化验收测试（130+ 项 Swift 单元测试 + 6 阶段端到端实测）
./tests/run_tests.sh
```

---

## 隐私与安全承诺

- **本地优先 · 零遥测埋点**：无任何统计上报、广告、账号登录；未主动开启 AI 引擎时绝不上传任何用户文件或截图内容。
- **核心能力 100% 离线**：访达右键、文件详情与哈希计算、原位冻结截图与本地 Vision OCR 均在设备端直接运行；开发工具探测仅检查常见软件是否存在，绝不扫描个人文档。
- **本地通信随机令牌鉴权**：宿主 App 与访达扩展之间的 `sparkdot://` 调用均通过 64 位本地随机令牌（`0600`）校验，防范任意外部网页或进程伪造触发。
- **透明的网络访问**：仅在你主动点击「免 Key 在线翻译」、开启「自动检查新版本（每日一次，可在偏好设置关闭）」或手动开启「AI 引擎」时，向对应官方端点发起请求；API Key 独立保存在本机 `0600` 私有目录。
- **敏感密钥保护**：合并复制代码或调用 AI 速览时默认自动屏蔽 `.env`、`.env.*`、`.pem`、`.key`、`id_rsa`、`credentials.json` 等密钥文件。

---

## 作者与支持

- **作者**：**程序员Lee**（10 年在职程序员，带普通人把 AI 用起来 · GitHub: [@leeue14](https://github.com/leeue14) · 抖音号：`65996391706` · 爱发电：[https://ifdian.net/a/leeue](https://ifdian.net/a/leeue)）
- **闪点 · SparkDot** 源码公开，个人和公司都可以免费使用。如果它每天都在帮你省时间，欢迎给项目点一个 **Star ⭐**、关注抖音 **「程序员Lee」** 获取更多效率工具与 AI 实战分享，或微信扫码请作者喝杯咖啡 ☕：

<table align="center">
  <tr>
    <td align="center" width="280">
      <img src="docs/images/douyin_qr.jpg" width="210" alt="抖音关注 程序员Lee" /><br/>
      <b>抖音扫码关注「程序员Lee」</b><br/>
      <sub>抖音号：65996391706 · 更多 AI 与效率分享</sub>
    </td>
    <td align="center" width="280">
      <img src="docs/images/sponsor_qr.jpg" width="210" alt="微信赞赏请作者喝杯咖啡" /><br/>
      <b>微信扫码请作者喝杯咖啡 ☕</b><br/>
      <sub>你的每一份鼓励都是持续迭代的动力</sub>
    </td>
  </tr>
</table>

---

## License

源码公开，采用 [PolyForm Shield License 1.0.0](LICENSE) © 2026 程序员Lee (leeue14) — 个人和公司均可免费使用、审计与本地编译，不得用于开发或分发竞品。详见 [LICENSE](LICENSE) 与 [CONTRIBUTING.md](CONTRIBUTING.md)。
