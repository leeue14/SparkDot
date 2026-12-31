<div align="center">

<img src="Resources/AppIcon.png" width="120" height="120" alt="SparkDot Icon" />

# SparkDot

**AI-Era Native macOS Finder Right-Click, Menu Bar Organizer & Lightweight Productivity Belt**  
*Finder Right-Click · Menu Bar Tray · AES-256 Clipboard · Capture, OCR & Redact · Window Tiling*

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

macOS developers often end up running 5–6 separate menu bar daemons just to fix everyday gaps: a Finder right-click helper, a notch menu bar hider, a clipboard manager, a screenshot OCR/redaction tool, a batch image compressor, and a window manager.

**SparkDot** unifies them into a single **100% native Swift, zero-dependency, source-available** macOS app—no Electron bloat, no Dock clutter, no telemetry, no ads, and 100% free with zero subscriptions.

---

## Features at a Glance

1. **Notch-Friendly Menu Bar Organizer (`⌃⌘B`) & AES-256 Encrypted Clipboard (`⌃⌘V`)**
   - **Menu Bar Capsule Tray**: Tuck overflow status bar icons into a frosted-glass second-row capsule below the menu bar. Reveal on hover, click, or `⌃⌘B`; auto-collapse when your pointer leaves; trigger original app menus in place while dodging the MacBook notch.
   - **Encrypted Clipboard Plus**: Dual mode with a RAM-only 20-item temporary text ring and persistent **AES-256-GCM** encrypted history (`CryptoKit`, `0600` master key) for text, images, and files. Automatically skips Apple Passwords, Keychain, 1Password, Bitwarden, and KeePassXC; masks `sk-` API keys, GitHub/Slack tokens, JWTs, and DB URIs by default; includes a one-click screen-recording privacy shield, non-focus-stealing `Space` inline previews, `↩︎` direct paste (WeChat, Feishu/Lark, Chrome, Cursor, terminals), and `⇧↩︎` plain-text / POSIX path paste.
2. **50ms Freeze Screenshot (`⌃⌘A`), Offline Secret Redaction & Batch Image Compression**
   - **In-Place Freeze Capture**: Freezes all displays 1:1 with auto window snapping, 120Hz pixel loupe, vector annotations, floating **Pin to Desktop**, offline **Vision OCR**, and zero-key **In-Place Overlay Translation** (`⌃⌥T`).
   - **Offline Auto Redaction for Developers**: Detects phone numbers, emails, QR codes, API keys (`sk-`, AWS, Google, Aliyun), tokens, RFC1918 & Tailscale (`100.64/10`) private IPs, WeChat IDs, and checksum-verified ID numbers locally—offering mosaic, Gaussian blur, and solid masks verified against second-pass OCR.
   - **Batch Image Compression with Split-Curtain Preview**: Drop images or entire nested folders (PNG, JPEG, WebP, HEIC, AVIF, TIFF) to target a byte budget (e.g., `200 KB`), strip GPS/EXIF metadata, and inspect actual decoded compression artifacts via an interactive before/after split slider and `1:1` pixel loupe.
3. **Finder Right-Click Essentials & AI Context Packing**
   - **New File, Clean ZIP & Favorite Folders**: Create files with nested folders (`sub/file.md`), Office / iWork / custom templates, **Paste Clipboard as File**, cut-and-paste move, metadata-free clean ZIP archives, and quick move/copy to favorite folders.
   - **Open Here with Real App Icons**: Auto-detects installed terminals (`Ghostty`, `iTerm2`, `Warp`, `WezTerm`, `Kitty`, `Alacritty`, `cmux`, `Terminal`), AI CLIs (`Claude Code`, `Codex`, `Gemini`, `Aider`), and IDEs (`Antigravity`, `Cursor`, `VS Code`, `Windsurf`, `Zed`, JetBrains suite).
   - **Pack Code for AI**: Copy `@path` references, ASCII directory trees, or merged syntax-highlighted Markdown bundles with token estimates while automatically blocking `.env`, `*.pem`, `*.key`, `id_rsa`, `id_ed25519`, and `node_modules`.
4. **File Inspector, Hidden Files Toggle & Optional BYOK / Local CLI AI Engine**
   - **Inspect Size & Details**: Asynchronous folder size totals with a **Top 12 space breakdown bar chart**, image pixel dimensions, and streaming **SHA-256 / MD5** checksums, plus one-click dotfile visibility toggle.
   - **Optional AI Engine (Off by Default)**: Bring your own API key (`0600` private storage) or reuse your local CLI (`agy`, `claude`, `codex`, `gemini`) for multi-turn screenshot explanations, PDF/document summaries, and batch smart rename previews.
5. **Constraint-Aware Multi-App Window Tiling**
   - One-click **2-App Left/Right (`⌃⌥H`)**, **2-App Top/Bottom (`⌃⌥V`)**, **Smart Auto-Tile for 2–4 Windows (`⌃⌥A`)**, **Undo (`⌃⌥Z`)**, halves, quarters, `2/3`–`1/3`, maximize, center, and next-display move—negotiating minimum window constraints without clipping off-screen, with global window hotkeys **opt-in** by default.

<p align="center">
  <img src="docs/images/preview.png" alt="SparkDot Finder Context Menu & Local OCR Preview" width="100%" />
</p>

---

## Keyboard Shortcuts

| Action | Shortcut | Notes |
| :--- | :--- | :--- |
| Smart Freeze Screenshot (Annotate · **Auto Redact** · Pin · OCR · Press `T` to Translate) | `⌃⌘A` *(customizable in Settings)* | Enabled by default |
| Encrypted Clipboard Plus / Temporary Text (`↩︎` paste · `⇧↩︎` plain/path · `Space` preview) | `⌃⌘V` *(customizable in Settings)* | Enabled by default |
| Direct Capture OCR (copy-only by default, optional editor popup) | `⌃⌘S` *(customizable in Settings)* | Enabled by default |
| Instant In-Place Overlay Translate (Drag & Release, `Space` to compare) | `⌃⌥T` *(customizable in Settings)* | Enabled by default |
| Menu Bar Organizer Floating Capsule | `⌃⌘B` *(customizable in Settings)* | Active when organizer is enabled |
| Open SparkDot Settings | `⌃⌥,` | Always available |
| 2-App Left/Right · Top/Bottom | `⌃⌥H` / `⌃⌥V` | Opt-in in Settings → Windows |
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

1. Download the universal `.dmg` from [Releases](https://github.com/leeue14/SparkDot/releases/latest).
2. Drag `SparkDot.app` into `/Applications`.
3. Clear the browser quarantine flag before first launch (ad-hoc signed free indie build):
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
./tests/run_tests.sh  # Run 1,072 unit tests + 335 feature checks + 6-stage E2E verification
```

---

## Privacy & Security

- **Local First & Zero Telemetry**: No analytics, no tracking, no ads, and no accounts. All Finder utilities, menu bar organizer, file inspection/hashing, freeze capture, auto secret redaction, batch image compression, and Vision OCR run 100% locally.
- **At-Rest Clipboard Encryption**: Persistent clipboard entries and images are encrypted locally with `CryptoKit` **AES-256-GCM** using a `0600` master key, automatically ignoring major password managers.
- **Authenticated Local IPC**: All `sparkdot://` URL calls between the Finder extension and host app require a per-user 64-char random secret token (`0600`), blocking untrusted external triggers.
- **Optional & Transparent Network Calls**: Network calls happen only when you explicitly invoke fast online translation, update checks, or enable the optional AI Engine (BYOK API keys stay inside a local `0600` private directory).
- **Secret Protection**: `.env`, `.env.*`, `*.pem`, `*.key`, `id_rsa`, `id_ed25519`, and `credentials.json` are excluded by default when packing code or summarizing folders for AI.

---

## Author & Support

- **Author**: **Coder Lee** (10-year software engineer building native macOS & AI developer tools · GitHub: [@leeue14](https://github.com/leeue14) · Douyin: **程序员Lee** / ID `65996391706`)
- **SparkDot** is source-available, 100% free with zero ads for personal and commercial use. If it saves you time every day, consider **buying the author a coffee via WeChat below ☕** (helping cover the annual Apple Developer notarization fee so future installs open without warnings), leaving a **Star ⭐** at the top right, or following on Douyin:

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
