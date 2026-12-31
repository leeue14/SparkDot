<div align="center">

<img src="Resources/AppIcon_small.png" width="86" alt="SparkDot" />

# SparkDot

Create files in Finder, copy paths and extract text from screenshots on your Mac.

**[Download DMG](https://github.com/leeue14/SparkDot/releases/download/v1.3.10/SparkDot-v1.3.10-universal.dmg)** · [First launch](#first-launch) · [Interactive demo](https://leeue14.github.io/SparkDot/) · [简体中文](README.md)

v1.3.10 · 4.18 MB · macOS 13+ · Apple Silicon and Intel

</div>

```sh
brew install --cask leeue14/tap/sparkdot
```

<p align="center">
  <img src="docs/images/new-en.gif" width="472" alt="Creating Notes/Plan.md in Finder" />
</p>

Right-click an empty spot in Finder and choose **New File**. Type `Notes/Plan.md` and press Return. SparkDot creates the folder if it doesn't exist.

## First launch

Choose Homebrew or the DMG. For the DMG, drag SparkDot to Applications and launch it there. The current release is not notarized by Apple. If blocked, verify the source and [checksum](https://github.com/leeue14/SparkDot/releases/tag/v1.3.10) before consulting [Apple’s guide](https://support.apple.com/guide/mac-help/mh40616/mac). Stop if you cannot verify the download.

Search System Settings for Finder Extensions and enable SparkDot. Screen capture needs Screen Recording permission. Window tiling needs Accessibility access.

## Copy text from images

Right-click an image and choose **Extract Text** to review and save the result. Press `⌃⌘S` to copy text directly from a selection. Recognition runs on your Mac.

<p align="center">
  <img src="website/assets/text-en.png" width="560" alt="Reviewing text from a meeting notice" />
</p>

The examples use the v1.3.10 interface with sample content. [Watch the 38-second demo](https://leeue14.github.io/SparkDot/#promo).

## Finder tools

- Create documents from templates, save clipboard contents as files or copy multiple paths, one per line.
- Open folders in a terminal or editor. Move files to favorites or create ZIP archives without Finder metadata.
- Inspect the 12 largest items in a folder, image dimensions and file checksums.
- Copy a directory tree, @paths or merged source files. Set up an optional AI service or local CLI for explanations, document summaries and batch renaming.

## Keyboard Shortcuts

| Action | Shortcut | Notes |
| --- | --- | --- |
| Smart Freeze Screenshot (Annotate · Pin · OCR · Press `T` to Translate) | `⌃⌘A` *(record your own in Settings)* | Enabled by default |
| Instant In-Place Overlay Translate (Drag & Release) | `⌃⌥T` | Enabled by default · blends translated text straight back onto the screen |
| Direct Capture OCR (copy-only by default, optional editor popup) | `⌃⌘S` (record your own in Settings) | Enabled by default |
| 2-App Left/Right · Top/Bottom | `⌃⌥H` / `⌃⌥V` | Opt-in in Preferences → Window |
| Smart Auto-Tile (2 to 4 Windows) · Undo | `⌃⌥A` / `⌃⌥Z` | Opt-in |
| Halves · Maximize · Center | `⌃⌥← → ↑ ↓` · `⌃⌥↩︎` · `⌃⌥C` | Opt-in |
| Left 2/3 · Right 1/3 · Quarters · Next Display | `⌃⌥[` `]` · `⌃⌥1~4` · `⌃⌥N` | Opt-in |

---

## Install and update

Check for updates from the menu bar or run `brew upgrade --cask leeue14/tap/sparkdot`. Settings and templates from MenuSpark migrate on first launch.

Alternatively, review the [release installer](scripts/install_release.sh) before running it.

```sh
curl -fsSL https://raw.githubusercontent.com/leeue14/SparkDot/main/scripts/install_release.sh | bash
```

## Build and test

With Xcode Command Line Tools installed, choose a command from the repository root.

```sh
./build.sh           # Build build/SparkDot.app for both architectures
./build.sh --native  # Build for this Mac only
./install.sh         # Install and register the Finder extension
./package_release.sh # Generate local packages and checksums
./tests/run_tests.sh # Full tests use the clipboard and an installed copy
```

## Privacy

Finder actions, screenshots and OCR run locally. Updates contact GitHub. Online translation sends selected text. Optional AI tasks send selected content to the configured service. Code packing skips common secret files such as `.env`, `.pem` and `.key`. Review the text for embedded secrets before sharing.

## Author and support

Built by [Lee](https://github.com/leeue14). [Report a problem](https://github.com/leeue14/SparkDot/issues). SparkDot is free with zero ads. If it saves you time, consider buying me a coffee via the WeChat code below, or leaving a **Star** on GitHub.

<table align="center">
  <tr>
    <td align="center" width="280">
      <img src="docs/images/douyin_qr.jpg" width="210" alt="Follow Coder Lee on Douyin" /><br/>
      <b>程序员Lee on Douyin</b><br/>
      <sub>ID 65996391706 · Practical AI & Dev Tools</sub>
    </td>
    <td align="center" width="280">
      <img src="docs/images/sponsor_qr.jpg" width="210" alt="Buy Coder Lee a Coffee" /><br/>
      <b>Buy Me a Coffee via WeChat ☕</b><br/>
      <sub>Thank you for supporting independent tools</sub>
    </td>
  </tr>
</table>

## License

[PolyForm Shield 1.0.0](LICENSE) · [CONTRIBUTING.md](CONTRIBUTING.md) · © 2026 Lee (leeue14)
