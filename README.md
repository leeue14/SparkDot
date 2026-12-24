<div align="center">

<img src="Resources/AppIcon_small.png" width="86" alt="SparkDot" />

# 闪点 · SparkDot

在 Mac 上右键新建文件、复制路径，截图就能提取文字。

**[下载 Mac 安装包](https://github.com/leeue14/SparkDot/releases/download/v1.3.10/SparkDot-v1.3.10-universal.dmg)**　·　[首次安装](#首次安装)　·　[在线体验](https://leeue14.github.io/SparkDot/)　·　[English](README_EN.md)

v1.3.10　·　4.18 MB　·　macOS 13 及以上　·　Apple 芯片和 Intel

</div>

```sh
brew install --cask leeue14/tap/sparkdot
```

<p align="center">
  <img src="docs/images/new-zh.gif" width="472" alt="输入周报/本周计划.md，同时新建文件夹和文档" />
</p>

在访达空白处右键，选「新建文件」。输入 `周报/本周计划.md`，按回车。没有「周报」文件夹时，闪点会一起建好。

## 首次安装

下载 DMG 和 Homebrew 任选一种。用 DMG 时，打开安装包，把 SparkDot 拖进「应用程序」，从那里启动。

当前发布版未经 Apple 公证。如果 macOS 拦截，请先核对[发布页的校验值](https://github.com/leeue14/SparkDot/releases/tag/v1.3.10)，再看 [Apple 的打开说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。无法确认来源时请停止安装。

打开闪点后，在系统设置中搜索「访达扩展」，勾选 SparkDot。回到访达，在文件夹空白处右键试一次。截图需要录屏权限，整理窗口需要辅助功能权限，用到时再开即可。

## 图片里的字也能复制

右键图片，选「识别图片文字」，在结果窗口里校对后复制或存成文件。只想复制屏幕上的一小段文字，按 `⌃⌘S` 框选即可。识字在本机完成。

<p align="center">
  <img src="website/assets/text-zh.png" width="560" alt="把会议通知里的时间和地点提取成可编辑文字" />
</p>

上面的动图和图片用 v1.3.10 的窗口和示例内容制作。[看 38 秒功能演示](https://leeue14.github.io/SparkDot/#promo)

## 常用操作

| 想做什么 | 从哪里开始 |
| --- | --- |
| 把截图或一段 JSON 存成文件 | 在文件夹空白处右键，选「新建文件」里的「粘贴剪贴板为文件」 |
| 新建 Office 文档或常用模板 | 右键选「新建文件」，可在设置里添加自己的模板 |
| 把几个文件的路径发给同事 | 多选后右键「复制路径」，每行一个路径 |
| 在当前目录打开终端或编辑器 | 右键选「在此处打开」，在设置中选择常用应用 |
| 找到占空间的大文件 | 右键选「查看大小与详情」，看占用最多的 12 项。单个文件还可以计算校验值 |
| 压缩文件、移到常用目录 | 在右键菜单中选「打包干净 ZIP」或「常用文件夹」 |
| 把几份代码交给 AI | 在「更多复制」中合并文件内容、复制目录树或带 @ 的路径 |
| 翻译、解释截图或批量改名 | 翻译可直接使用。AI 助手默认关闭，按需配置自己的服务或本机命令行工具 |

## 快捷键速查表

截图、提字和翻译可以在设置里换键。窗口快捷键默认关闭，也可以直接从菜单栏整理窗口。

| 快捷键 | 用途 |
| --- | --- |
| `⌃⌘A` | 截图、标注、打码或钉在桌面。选好范围后按 T 翻译 |
| `⌃⌘S` | 框选后复制图片文字，也可改成弹出编辑窗 |
| `⌃⌥T` | 在原位置显示译文，按空格对照原图 |
| `⌃⌥H` / `⌃⌥V` | 左右或上下分屏 |
| `⌃⌥A` / `⌃⌥Z` | 整理多个窗口或撤销 |
| `⌃⌥` 加方向键 | 把窗口移到对应的半屏 |
| `⌃⌥↩︎` / `⌃⌥C` | 铺满或居中 |
| `⌃⌥[` / `⌃⌥]` | 左侧三分之二或右侧三分之一 |
| `⌃⌥1` 到 `⌃⌥4` / `⌃⌥N` | 四角分屏或移到下一块显示器 |

## 更新和其他安装方式

从菜单栏检查更新，或用 `brew upgrade --cask leeue14/tap/sparkdot` 更新。旧版 MenuSpark 用户首次启动闪点时会迁移设置和自定义模板。

也可查看[安装脚本](scripts/install_release.sh)，确认脚本内容后执行。

```sh
curl -fsSL https://raw.githubusercontent.com/leeue14/SparkDot/main/scripts/install_release.sh | bash
```

## 打包与发布指南

安装 Xcode 命令行工具后，进入源码目录。按需选择命令，单独编译用第一条即可。

```sh
./build.sh           # 编译通用版，输出到 build/SparkDot.app
./build.sh --native  # 只编译当前架构
./install.sh         # 在本机安装并注册访达扩展
./package_release.sh # 在 dist 目录生成安装包与校验文件
./tests/run_tests.sh # 本机完整测试会用到剪贴板和已安装的闪点
```

## 隐私与联网

右键文件操作、截图和文字识别在本机运行。检查更新会访问 GitHub。在线翻译会发出待译文字，AI 请求会把所选内容交给你配置的服务。合并代码时会跳过 `.env`、`.pem`、`.key` 等文件，发送前仍请检查正文中有没有密钥。

## 作者与支持

[程序员 Lee](https://github.com/leeue14) 开发。遇到问题可以[反馈](https://github.com/leeue14/SparkDot/issues)。闪点免费使用，赞赏自愿，也可以在爱发电支持更新 [https://ifdian.net/a/leeue](https://ifdian.net/a/leeue)。

<table align="center">
  <tr>
    <td align="center" width="280">
      <img src="docs/images/douyin_qr.jpg" width="210" alt="抖音关注 程序员Lee" /><br/>
      <b>抖音扫码关注「程序员Lee」</b><br/>
      <sub>抖音号 65996391706 · 更多 AI 与效率分享</sub>
    </td>
    <td align="center" width="280">
      <img src="docs/images/sponsor_qr.jpg" width="210" alt="微信赞赏请作者喝杯咖啡" /><br/>
      <b>微信扫码请作者喝杯咖啡 ☕</b><br/>
      <sub>谢谢你支持闪点</sub>
    </td>
  </tr>
</table>

## License

[PolyForm Shield 1.0.0](LICENSE) · [CONTRIBUTING.md](CONTRIBUTING.md) · © 2026 Lee (leeue14)
