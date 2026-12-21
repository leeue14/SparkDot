<div align="center">

<img src="Resources/AppIcon.png" width="120" height="120" alt="SparkDot Icon" />

# SparkDot

**AI-Era Native macOS Finder Right-Click & Lightweight Productivity Utility**  
*Copy Path · New File · Smart Screenshot & Offline Vision OCR · AI Context Copy · Multi-App Window Tiling*

[简体中文](README.md) | **English**

[![Release](https://img.shields.io/badge/Release-v1.3.10-007AFF?style=flat-square&logo=github)](https://github.com/leeue14/SparkDot/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/leeue14/SparkDot/total?style=flat-square&color=F59E0B&label=Downloads)](https://github.com/leeue14/SparkDot/releases)
[![macOS](https://img.shields.io/badge/macOS-13.0%2B-111827?style=flat-square&logo=apple&logoColor=white)](https://github.com/leeue14/SparkDot/releases/latest)
[![Arch](https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-Universal-22C55E?style=flat-square)](https://github.com/leeue14/SparkDot/releases/latest)
[![Swift](https://img.shields.io/badge/Swift-100%25%20Native-F05138?style=flat-square&logo=swift&logoColor=white)](#)
[![Privacy](https://img.shields.io/badge/Local%20First-Zero%20Telemetry-8B5CF6?style=flat-square)](#privacy--security)
[![License](https://img.shields.io/badge/License-PolyForm%20Shield%201.0.0-3B82F6?style=flat-square)](LICENSE)

[🌐 Homepage](https://leeue14.github.io/SparkDot/) · [⬇️ Download v1.3.10](https://github.com/leeue14/SparkDot/releases/latest) · [⚡️ Highlights](#features-at-a-glance) · [⌨️ Shortcuts](#keyboard-shortcuts) · [🛠 Build from Source](#build--package)

</div>

<p align="center">
  <img src="docs/images/features-v120.png" alt="SparkDot Feature Showcase" width="100%" />
</p>

<p align="center">
  <img src="docs/images/demo-v120.gif" alt="SparkDot Animated Feature Walkthrough" width="92%" />
</p>

---

## Why SparkDot?

macOS developers often end up running 3–4 separate menu bar utilities just to fix everyday gaps: a Finder right-click helper, a screenshot OCR tool, a window manager, and a script to bundle code for web AI chats.

**SparkDot** unifies them into a single **~3 MB, 100% native Swift, zero-dependency, source-available** macOS app—no Electron, no Dock clutter, no telemetry, no subscriptions.

---

## Features at a Glance

1. **Finder Right-Click Essentials**
   - **Copy Path**: Single item, multi-selection (newline separated), or current folder on blank space.
   - **New File**: Native Spotlight-style modal (auto-creates nested folders like `sub/file.md`), quick presets (`.txt` / `.md` / `.json` / `.sh`), **Paste Clipboard as File** (auto-detects PNG/JSON/Markdown/TXT), and custom file templates.
   - **Open Here with Real App Icons**: Dynamically detects installed terminals (`cmux`, `Ghostty`, `iTerm2`, `Warp`, `WezTerm`, `Kitty`, `Alacritty`, `Wave`, `Tabby`, `Hyper`, `OrcaTerm`, `XTerminal`, `Terminal`), AI CLIs (`Claude Code`, `Codex`, `Gemini`, `Aider`), and IDEs (`Antigravity`, `Cursor`, `VS Code`, `Windsurf`, `Zed`, `Trae`, JetBrains suite, `Obsidian`, `Typora`) via Bundle ID & login shell—plus custom `.app` support and a selectable default terminal.
2. **AI Context & Offline OCR**
   - **Pack Code for AI**: Merges selected files or entire directories into syntax-highlighted Markdown with token estimates, automatically ignoring `.git` / `node_modules` / binaries and **protecting secrets** (`.env`, `.env.*`, `.pem`, `.key`, `id_rsa`, `credentials.json`).
   - **Copy Directory Tree** & **Copy `@path` References** for Cursor / Claude Code / Codex.
   - **Image OCR**: Right-click any image to extract Chinese & English text offline via Apple's native `Vision` framework with an editable preview (keeps your clipboard untouched by default; press Enter to copy, or export `.txt`/`.md`).
3. **In-Place Freeze Screenshot (`⌃⌘A`), Pin-to-Desktop & Instant Translation**
   - Freezes all displays 1:1 with auto window hover selection, 8 resize handles, quick annotations (rectangle, ellipse, arrow, smooth pixel mosaic, `⌘Z` undo), and an ultra-compact toolbar right beneath the selection.
   - One-click **Pin to Desktop** (floating, zoomable, right-click for OCR/translate/save), offline **Vision OCR** (copy or full editor), and **zero-key Fast Translation** (with opaque background-matched in-place image overlay & native Apple offline `Translation` support on macOS 26+).
4. **File Inspector, Hidden Files Toggle & Optional BYOK / Local CLI AI Engine**
   - **Inspect Size & Details**: Asynchronous folder size totals with a **Top 12 space breakdown bar chart**, image pixel dimensions, and streaming **SHA-256 / MD5** checksums.
   - **Toggle Hidden Files**: One-click Finder/Desktop toggle for dotfiles (`.env`, `.git`).
   - **Optional AI Engine (Off by Default)**: Bring your own API key (DeepSeek, OpenAI, Volcengine Ark, DashScope Qwen, Gemini, local Ollama) stored in a `0600` private directory—or reuse your local official CLI (`agy` with persistent warm session, `claude`, `codex`, `gemini`)—to unlock streaming **AI Explain with native Markdown formatting & multi-turn follow-up chat**, **PDF/Document Summary**, and **Batch AI Smart Rename** with preview confirmation.
   - **Bilingual EN / 中文 Hot-Switch**: Follows your macOS language automatically, or switches instantly in **Preferences → General** without restart.
5. **Constraint-Aware Multi-App Window Tiling**
   - One-click **2-App Left/Right (`⌃⌥H`)**, **2-App Top/Bottom (`⌃⌥V`)**, **Smart Auto-Tile for 2–4 Windows (`⌃⌥A`)**, **Undo (`⌃⌥Z`)**, plus classic halves, quarters, 2/3-1/3, maximize, center, and next-display move.
   - Supports multiple windows of the same app, negotiates leftover space when apps enforce minimum width/height so windows never clip off-screen, and keeps global window hotkeys **opt-in** by default so Accessibility permission is never requested until you want it.

<p align="center">
  <img src="docs/images/preview.png" alt="SparkDot Finder Context Menu & Local OCR Preview" width="100%" />
</p>

---

## Keyboard Shortcuts

| Action | Shortcut | Notes |
| :--- | :--- | :--- |
| Smart Freeze Screenshot (Annotate · Pin · OCR · Press `T` to Translate) | `⌃⌘A` *(record your own in Settings)* | Enabled by default |
| Instant In-Place Overlay Translate (Drag & Release) | `⌃⌥T` | Enabled by default · blends translated text straight back onto the screen |
| Direct Capture OCR (copy-only by default, optional editor popup) | `⌃⌘S` (record your own in Settings) | Enabled by default |
| 2-App Left/Right · Top/Bottom | `⌃⌥H` / `⌃⌥V` | Opt-in in Preferences → Window |
| Smart Auto-Tile (2–4 Windows) · Undo | `⌃⌥A` / `⌃⌥Z` | Opt-in |
| Halves · Maximize · Center | `⌃⌥← → ↑ ↓` · `⌃⌥↩︎` · `⌃⌥C` | Opt-in |
| Left 2/3 · Right 1/3 · Quarters · Next Display | `⌃⌥[` `]` · `⌃⌥1~4` · `⌃⌥N` | Opt-in |

---

## Quick Install

> **Upgrading from an older install**: Launching **SparkDot** for the first time automatically migrates your preferences, custom templates, `0600` private API key, and Login Item, and prompts to move the legacy app to Trash. Homebrew users upgrading automatically transition to `sparkdot`.

### Option 1: Homebrew Cask (Recommended)

Automatically verifies SHA-256 and clears the quarantine attribute (`xattr -cr`):

```bash
# Install
brew install --cask leeue14/tap/sparkdot

# Upgrade / Uninstall
brew upgrade --cask leeue14/tap/sparkdot
brew uninstall --cask leeue14/tap/sparkdot
```

Launch **SparkDot** from Applications or run `open -a SparkDot`.

### Option 2: One-Line `curl` Installer (No Homebrew Needed)

Downloads the latest GitHub Release, verifies `SHA256SUMS.txt`, installs to `/Applications/SparkDot.app`, registers the Finder extension, and launches:

```bash
curl -fsSL https://raw.githubusercontent.com/leeue14/SparkDot/main/scripts/install_release.sh | bash
```

### Option 3: Prebuilt Universal Binary (Apple Silicon & Intel)

1. Download `SparkDot-v1.3.10-universal.dmg` from [Releases](https://github.com/leeue14/SparkDot/releases/latest).
2. Drag `SparkDot.app` into `/Applications`.
3. Clear the browser quarantine flag before first launch (ad-hoc signed indie build):
   ```bash
   xattr -cr /Applications/SparkDot.app
   ```
4. Launch **SparkDot**—if the Finder extension is not yet enabled, SparkDot prompts you with a one-click button straight to **System Settings → General → Login Items & Extensions → Finder Extensions**.

### Option 4: Build from Source (No Full Xcode Needed)

Requires only macOS Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/leeue14/SparkDot.git
cd SparkDot
./install.sh
```

---

## Build & Package

```bash
./build.sh            # Build Universal Binary (arm64 + x86_64) into build/SparkDot.app
./package_release.sh  # Create dist/*.dmg, dist/*.zip, and SHA256SUMS.txt
./tests/run_tests.sh  # Run 130+ Swift unit tests + 6-stage E2E verification
```

---

## Privacy & Security

- **Local First & Zero Telemetry**: No analytics, no tracking, no ads, and no accounts. All core Finder utilities, file inspection/hashing, freeze capture, and Vision OCR run 100% locally.
- **Authenticated Local IPC**: All `sparkdot://` URL calls between the Finder extension and host app require a per-user 64-char random secret token (`0600`), blocking untrusted external triggers.
- **Optional & Transparent Network Calls**: Network calls happen only when you explicitly invoke fast online translation, update checks (can be disabled anytime), or enable the optional AI Engine (BYOK API keys stay inside a local `0600` private directory).
- **Secret Protection**: `.env`, `.env.*`, `.pem`, `.key`, `id_rsa`, and `credentials.json` are excluded by default when packing code or summarizing folders for AI.

---

## Author & Support

- **Author**: **Coder Lee** (10-year software engineer sharing practical AI & macOS tools · GitHub: [@leeue14](https://github.com/leeue14) · Douyin: **程序员Lee** / ID `65996391706`)
- **SparkDot** is source-available and free for personal and commercial use. If it saves you time every day, consider giving the repo a **Star ⭐**, following on Douyin, or buying the author a coffee via WeChat below ☕:

<table align="center">
  <tr>
    <td align="center" width="280">
      <img src="docs/images/douyin_qr.jpg" width="210" alt="Follow Coder Lee on Douyin" /><br/>
      <b>Follow on Douyin: 程序员Lee</b><br/>
      <sub>ID: 65996391706 · Practical AI & Dev Tools</sub>
    </td>
    <td align="center" width="280">
      <img src="docs/images/sponsor_qr.jpg" width="210" alt="Buy Coder Lee a Coffee" /><br/>
      <b>Buy Me a Coffee via WeChat ☕</b><br/>
      <sub>Thank you for supporting independent tools</sub>
    </td>
  </tr>
</table>

---

## License

Source-available under [PolyForm Shield License 1.0.0](LICENSE) © 2026 Coder Lee (leeue14) — free for personal and commercial use, no competing products. See [LICENSE](LICENSE) and [CONTRIBUTING.md](CONTRIBUTING.md).
