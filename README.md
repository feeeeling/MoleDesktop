<div align="center">

<p>
  <strong>English</strong> | <a href="README_ZH.md">简体中文</a>
</p>

<img src="docs/assets/app-icon.png" alt="MoleDesktop v1.1 Obsidian Icon" width="112" height="112" />

# MoleDesktop v1.1

*Meridian × Prism — A native macOS 14+ SwiftUI studio for the open-source Mole engine. Zero-dependency install, OKLCH dynamic themes, instant bilingual switching, and Trash-first filesystem safety.*

<p>
  <img src="https://img.shields.io/badge/Version-v1.1.1-0D7A5F?style=flat-square" alt="Version v1.1.1" />
  <img src="https://img.shields.io/badge/macOS-14.0%2B-192127?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift_6-%26_SwiftUI-0D7A5F?style=flat-square&logo=swift&logoColor=white" alt="Swift 6 & SwiftUI" />
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-414E57?style=flat-square&logo=apple&logoColor=white" alt="Apple Silicon arm64" />
  <a href="https://github.com/tw93/Mole"><img src="https://img.shields.io/badge/Built--in_Engine-tw93%2FMole-0E7490?style=flat-square&logo=github&logoColor=white" alt="Built-in Engine tw93/Mole" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-536774?style=flat-square" alt="GPL-3.0-or-later" /></a>
</p>

<p>
  <a href="#quick-install">Quick Install</a> &nbsp;·&nbsp;
  <a href="#whats-new-in-v11-meridian--prism">What's New in v1.1</a> &nbsp;·&nbsp;
  <a href="#core-workspaces--gallery">Workspaces</a> &nbsp;·&nbsp;
  <a href="#dynamic-themes-oklch-prism-engine">Dynamic Themes</a> &nbsp;·&nbsp;
  <a href="#safety-first-architecture">Safety</a> &nbsp;·&nbsp;
  <a href="#keyboard-shortcuts">Shortcuts</a> &nbsp;·&nbsp;
  <a href="#architecture--credits">Architecture</a>
</p>

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/hero-home-light-en.jpg" alt="MoleDesktop v1.1 Overview — Light Appearance (English)" />
    </td>
    <td width="50%">
      <img src="docs/assets/hero-home-dark-en.jpg" alt="MoleDesktop v1.1 Overview — Dark Appearance (English)" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Overview · Light (Botanical Emerald × Tinted)</strong> — 240° Health Meridian Gauge, Storage Horizon &amp; 8P+4E core load</sub></td>
    <td align="center"><sub><strong>Overview · Dark (Botanical Emerald × Tinted)</strong> — Luminance-stepped OKLCH dark surfaces with WCAG AA/AAA contrast</sub></td>
  </tr>
</table>

---

## Quick Install

**MoleDesktop v1.1.1 bundles the open-source [Mole CLI](https://github.com/tw93/Mole) engine directly inside the app bundle** (`GPL-3.0-or-later`) — no pre-installed CLI or Homebrew required. If you already have `mole` installed via Homebrew, MoleDesktop automatically prefers your system CLI when available.

### 1. One-Line Installer (Recommended — Zero Prerequisites)

No Homebrew, no pre-installing `mole`, and no manual `xattr` quarantine command:

```bash
curl -fsSL https://raw.githubusercontent.com/feeeeling/MoleDesktop/main/scripts/install.sh | bash
```

> Verifies SHA-256 automatically, mounts the signed `.dmg`, installs `MoleDesktop.app` into `/Applications`, and clears `com.apple.quarantine` in one step. Preview first with `--dry-run`.

### 2. Homebrew Cask (One-Line Install & Auto Updates)

```bash
brew install --cask feeeeling/tap/moledesktop
```

### 3. Standard Drag-to-Install `.dmg` Disk Image

1. Download **`MoleDesktop-1.1.1-arm64.dmg`** from **GitHub Releases** (includes built-in Mole CLI engine).
2. *(Optional)* Verify the SHA-256 checksum:

   ```bash
   shasum -a 256 MoleDesktop-1.1.1-arm64.dmg
   # Expected: 8776656e8b22916688ca2798b744660f70cb63398218b79bde45412ad5bb9d4f
   ```

3. Open the `.dmg` and drag **`MoleDesktop.app`** into **Applications**.
4. **First-launch note for ad-hoc signed open-source builds**: Right-click → **Open** in Finder, or run once:

   ```bash
   xattr -dr com.apple.quarantine /Applications/MoleDesktop.app && open -a MoleDesktop
   ```

### 4. Build & Verify from Source

Requires **macOS 14.0+ (Sonoma)** and Swift 5.10 / Swift 6 toolchain (`xcode-select --install`):

```bash
# Run all 72 isolated unit tests (OKLCH contrast, L10n, hover engine, uninstall escalation, TOCTOU guards & plans)
swift test

# Build & ad-hoc sign Release app bundle -> dist/MoleDesktop.app
APP_VERSION=1.1.1 ./scripts/build-app.sh

# Build drag-to-install Retina DMG + SHA-256 -> dist/MoleDesktop-1.1.1-arm64.dmg
APP_VERSION=1.1.1 ./scripts/build-dmg.sh
```

---

## What's New in v1.1 (Meridian × Prism)

- **Seamless De-Sidebarred Studio Canvas**: A borderless `52pt` floating-capsule top bar (`Overview / Clean / Disk / Apps / Care`) merges directly into the tinted page canvas with zero hard edge-to-edge rules, freeing 100% of the `1120 × 740` horizontal stage.
- **Zero-Layout-Shift Interaction & macOS 27 Native Alignment**: Eliminates micro layout jitter across all interactive rows and controls, introduces an AppKit single-active mutually-exclusive hover engine (`PrismHoverRegistry`) with clean window/menu teardown, and aligns macOS 27 window traffic lights precisely to the `52pt` top-bar vertical axis.
- **OKLCH Dynamic Theme Engine (`6 × 4 × 3`)**: Inspired by `prism_ui`, every surface uses a calibrated 4-tier OKLCH luminance ladder (`Page → Card → Block → Inset`) across **6 botanical seed colors** (`Botanical Emerald`, `Nordic Cobalt`, `Warm Amber`, `Deep Sea Teal`, `Twilight Indigo`, `Rose Terracotta`), **4 color styles** (`Tinted`, `Vivid`, `Soft`, `Monochrome`), and **Auto / Light / Dark** modes — with all 48 palettes verified by unit tests against WCAG AA/AAA contrast rules and automatic warning-hue collision avoidance.
- **Zero-Restart Bilingual UI (`简体中文 / English`)**: Switch between System, Simplified Chinese, and English live inside Settings or `⌘K` without restarting.
- **Embedded Main-Window Settings (`⌘,` / `⌘6`)**: No tiny secondary pop-up window — Settings opens natively inside the spacious `1120 × 740` workbench with a floating `220pt` frosted navigation island, so every theme, color style, and language toggle updates the top bar and canvas live in place.
- **Dual-Ring Concentric Sunburst + Treemap**: Visual disk analysis upgraded with an interactive dual-ring Sunburst chart alongside six-tier Treemap and D3 Protected Directory guidance.
- **Sculpted Obsidian & Porcelain App Icons**: Minimalist optical-dial icon design echoing the 240° Health Meridian Gauge, switchable live in Settings between Obsidian Emerald and Warm Porcelain.

---

## Core Workspaces & Gallery

### 1. Overview (`⌘1`) & Clean (`⌘2`)

- **Overview (`⌘1`)**: Pairs the **240° Health Meridian Gauge**, closed-sum **Storage Horizon Bar**, Apple Silicon **8P+4E Per-Core Equalizer**, Unified Memory well, 4-card Environment Telemetry Ribbon (Disk I/O, Network & Proxy, Battery, Thermal), Top 5 Processes, and System Care snapshot.
- **Clean (`⌘2`)**: Three lenses (**System & App Caches**, **Installers**, **Build Artifacts**) with proportional category bars, home-abbreviated (`~/`) path rows, a collapsible right-hand **Path Safety Inspector** (`⌘⌥I`), and a floating frosted **SafeCollectorBar**.

### 2. Disk (`⌘3`), Apps (`⌘4`) & Care (`⌘5`)

- **Disk (`⌘3`)**: Interactive **Concentric Sunburst** & **Treemap** explorer with directory breadcrumbs, preset folders, ranked folder breakdown, and non-destructive drill-down guidance for protected roots (`~/Library`, SIP paths).
- **Apps (`⌘4`)**: Dual-color **App Bundle vs. Library Data** split gauge, confidence-tiered associated files (`Exact` / `Shared` / `Heuristic` — only `Exact` items are preselected), clear selection presets (`Select App + Leftovers` vs. `Select Leftovers Only`), and **Startup Items Radar** pinning orphaned `LaunchAgents` to the top.
- **Care (`⌘5`)**: Plain-language read-only health diagnosis across standard maintenance checks (DNS, LaunchServices, QuickLook, Spotlight, SQLite compaction) with automatic lock deferral while Mail, Safari, or Messages are open.

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/storage-caches-light.jpg" alt="Clean Workspace — Caches & Path Safety Inspector" />
    </td>
    <td width="50%">
      <img src="docs/assets/storage-diskmap-light.jpg" alt="Disk Workspace — Concentric Sunburst & Protected Inspector" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Clean (⌘2)</strong> — Category proportion bar, ~/ path folding &amp; floating SafeCollectorBar</sub></td>
    <td align="center"><sub><strong>Disk (⌘3)</strong> — Dual-ring Concentric Sunburst &amp; D3 Protected Directory guidance</sub></td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/assets/software-uninstall-light.jpg" alt="Apps Workspace — Bundle vs Library Split Gauge" />
    </td>
    <td width="50%">
      <img src="docs/assets/maintenance-light.jpg" alt="Care Workspace — Read-Only Diagnosis & Database Lock Deferral" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Apps (⌘4)</strong> — Bundle/Leftover split gauge &amp; confidence-tiered path checklist</sub></td>
    <td align="center"><sub><strong>Care (⌘5)</strong> — Plain-language diagnosis &amp; live SQLite app-lock deferral</sub></td>
  </tr>
</table>

### 3. Embedded Settings (`⌘,`), Menu Bar HUD & Command Palette (`⌘K`)

<table>
  <tr>
    <td width="64%">
      <img src="docs/assets/settings-native-light.jpg" alt="Embedded Studio Settings — Appearance & Theme" />
    </td>
    <td width="36%">
      <img src="docs/assets/menubar-hud-dark.jpg" alt="Menu Bar HUD Dark" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Embedded Settings (⌘,)</strong> — Floating frosted sidebar island, live miniature preview &amp; 6×4 theme studio</sub></td>
    <td align="center"><sub><strong>Menu Bar HUD</strong> — Live triad metrics, timed Keep Screen On &amp; Clean Screen</sub></td>
  </tr>
</table>

<div align="center">
  <img src="docs/assets/command-palette-dark.jpg" alt="Command Palette Overlay (⌘K)" width="84%" />
  <br />
  <sub><strong>Command Palette (⌘K)</strong> — Frosted keyboard-first navigation, instant language toggle &amp; action dispatch</sub>
</div>

---

## Dynamic Themes (OKLCH Prism Engine)

<div align="center">
  <img src="docs/assets/themes-showcase.jpg" alt="MoleDesktop v1.1 4-Theme Matrix Showcase" width="96%" />
  <br />
  <sub><strong>OKLCH Dynamic Theme Matrix</strong> — Nordic Cobalt Vivid · Warm Amber Soft (with warning-hue separation) · Twilight Indigo Tinted Dark · Pure Monochrome Dark</sub>
</div>

---

## Safety-First Architecture

MoleDesktop treats every filesystem mutation as a verified transaction rather than a raw shell pipe:

| Safeguard | Engineering Mechanism |
| :--- | :--- |
| **Dry-Run Preview First** | Caches, Installers, Build Artifacts, App Uninstall, and System Care always run read-only discovery first. Inspection never mutates user files. |
| **Trash-First Recoverability** | Routine cleanup, Disk removal, and app uninstallation move targets to Finder Trash via `FileManager.trashItem`. Irreversible CLI Deep Clean is isolated behind an explicit secondary confirmation sheet. |
| **Immutable Execution Plans** | Confirmed items freeze into value-type plans (`CleanExecutionPlan`, `UninstallExecutionPlan`, `MaintenanceExecutionPlan`) bound to scan generation tokens so rescans or active search filters cannot drift the commit set. |
| **TOCTOU File Identity Verification** | Every target captures a `FileIdentitySnapshot` (device ID, inode, mtime, type). Before moving to Trash, `PathSafetyGuard` re-verifies identity and aborts on late swaps or symlink redirections. |
| **Fail-Closed Whitelists** | Evaluates `~` and `$HOME` rules across Clean, Care, and App Uninstall whitelists (strictly separated from Project Scan Roots) and blocks execution if a whitelist file cannot be safely parsed. |
| **Protected Directory Guidance (D3)** | Protected parents (`~/Library`, `/System`, `~/.ssh`) render `ProtectedDirectoryBanner`, locking whole-folder deletion while offering one-click **Drill Down** and **Reveal in Finder**. |
| **Multi-Path Clean Screen Escape** | Multi-display blackout & input lock guarantees three independent exits: hold **`Esc` for `1.5s`**, press **`⌘Q`**, or press **`⌃⌥Esc`**. |

---

## Keyboard Shortcuts

| Shortcut | Scope | Action |
| :--- | :--- | :--- |
| <kbd>⌘</kbd> <kbd>1</kbd> | Global | Switch to **Overview** |
| <kbd>⌘</kbd> <kbd>2</kbd> | Global | Switch to **Clean · Caches** |
| <kbd>⌘</kbd> <kbd>3</kbd> | Global | Switch to **Disk · Sunburst & Treemap** |
| <kbd>⌘</kbd> <kbd>4</kbd> | Global | Switch to **Apps · Installed & Leftovers** |
| <kbd>⌘</kbd> <kbd>5</kbd> | Global | Switch to **Care · System Diagnosis** |
| <kbd>⌘</kbd> <kbd>,</kbd> or <kbd>⌘</kbd> <kbd>6</kbd> | Global | Open embedded **Settings** (<kbd>Esc</kbd> returns to workbench) |
| <kbd>⌘</kbd> <kbd>K</kbd> | Workbench | Toggle **Command Palette** |
| <kbd>⌘</kbd> <kbd>⌥</kbd> <kbd>I</kbd> | Workbench | Show or hide right **Inspector** |
| <kbd>⌘</kbd> <kbd>F</kbd> | Active List | Focus in-context list filter |
| <kbd>⌘</kbd> <kbd>R</kbd> | Active Workspace | Refresh or rescan current workspace |
| <kbd>⌘</kbd> <kbd>W</kbd> | Main Window | Close window and stay resident in Menu Bar HUD |
| Hold <kbd>Esc</kbd> (`1.5s`) / <kbd>⌘</kbd> <kbd>Q</kbd> / <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Esc</kbd> | Clean Screen | Exit display blackout & unlock input |

---

## Architecture & Credits

```text
MoleDesktop/
├── Package.swift                  # SwiftPM manifest (macOS 14+, MoleDesktopCore + MoleDesktop + Tests)
├── Sources/
│   ├── MoleDesktopCore/           # Pure-Swift domain, OKLCH PrismColorEngine, L10n, CLI parser & TOCTOU safety
│   │   ├── Design/                # PrismColorEngine (6×4×3 OKLCH) & LocalizationStore (zh-Hans / en)
│   │   ├── Models/                # SystemStatus, Clean, Software, Optimize, Disk & immutable ExecutionPlans
│   │   └── Services/              # MoleCLI, PathSafetyGuard, PathFormatting, Clean/Disk/Software/Optimize services
│   └── MoleDesktop/               # Native SwiftUI + AppKit desktop studio & Menu Bar HUD
│       ├── DesignSystem/          # MeridianSurface, ThemeStore, WorkbenchChrome, Meters & SafeCollectorBar
│       ├── Shell/                 # MeridianTopBarView, WorkbenchRootView & CommandPaletteOverlay
│       ├── State/                 # Isolated @Observable stores (Telemetry, Storage, Software, KeepAwake)
│       └── Views/                 # Overview, Clean, Disk, Apps, Care, Embedded Settings & MenuBarHUDView
├── Tests/
│   └── MoleDesktopTests/          # 72 unit tests (48-theme WCAG contrast, L10n, hover engine, uninstall escalation, TOCTOU safety & plans)
├── packaging/
│   └── homebrew/moledesktop.rb    # Official Homebrew Cask definition
└── scripts/
    ├── install.sh                 # Zero-friction one-line macOS installer (SHA-256 + quarantine removal)
    ├── build-app.sh               # Release builder, icon packager, bundled Mole CLI & strict ad-hoc codesign
    ├── build-dmg.sh               # Drag-to-install Retina DMG generator & SHA-256 output
    └── update-cask.sh             # Automated Homebrew Cask version & checksum updater
```

### Credits & Upstream Relationship

MoleDesktop is powered by and gratefully acknowledges [**tw93/Mole**](https://github.com/tw93/Mole) ([mole.fit](https://mole.fit)), created by [@tw93](https://github.com/tw93) and contributors. MoleDesktop is an independent, community-built open-source macOS desktop studio bundling the GPL-3.0 Mole CLI engine with no commercial affiliation.

### License

Released under the **[GNU General Public License v3.0 or later (`GPL-3.0-or-later`)](LICENSE)**, aligned with upstream `tw93/Mole`.
