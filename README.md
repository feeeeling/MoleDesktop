<div align="center">

<p>
  <strong>English</strong> | <a href="README_ZH.md">简体中文</a>
</p>

<img src="docs/assets/app-icon.png" alt="MoleDesktop v1.2 Obsidian Icon" width="112" height="112" />

# MoleDesktop v1.2

*Meridian × Prism × Liquid Glass — A native macOS 14+ SwiftUI studio and all-in-one Floating Control Center for the open-source Mole engine. Zero-dependency install, iFan-grade thermal & fan control, driverless Tutti-style multi-audio routing, OKLCH dynamic themes, and Trash-first filesystem safety.*

<p>
  <img src="https://img.shields.io/badge/Version-v1.2.0-0D7A5F?style=flat-square" alt="Version v1.2.0" />
  <img src="https://img.shields.io/badge/macOS-14.0%2B-192127?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift_6-%26_C11_DSP-0D7A5F?style=flat-square&logo=swift&logoColor=white" alt="Swift 6 & C11 DSP" />
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-414E57?style=flat-square&logo=apple&logoColor=white" alt="Apple Silicon arm64" />
  <a href="https://github.com/tw93/Mole"><img src="https://img.shields.io/badge/Built--in_Engine-tw93%2FMole-0E7490?style=flat-square&logo=github&logoColor=white" alt="Built-in Engine tw93/Mole" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-536774?style=flat-square" alt="GPL-3.0-or-later" /></a>
</p>

<p>
  <a href="#quick-install">Quick Install</a> &nbsp;·&nbsp;
  <a href="#whats-new-in-v12">What's New in v1.2</a> &nbsp;·&nbsp;
  <a href="#all-in-one-liquid-glass-floating-control-center">Control Center</a> &nbsp;·&nbsp;
  <a href="#core-workspaces--gallery">Workspaces</a> &nbsp;·&nbsp;
  <a href="#dynamic-themes-oklch-prism-engine">Themes</a> &nbsp;·&nbsp;
  <a href="#safety-first-architecture">Safety</a> &nbsp;·&nbsp;
  <a href="#keyboard-shortcuts">Shortcuts</a> &nbsp;·&nbsp;
  <a href="#architecture--credits">Architecture</a>
</p>

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/hero-home-light-en.jpg" alt="MoleDesktop v1.2 Overview — Light Appearance (English)" />
    </td>
    <td width="50%">
      <img src="docs/assets/hero-home-dark-en.jpg" alt="MoleDesktop v1.2 Overview — Dark Appearance (English)" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Overview · Light (Botanical Emerald × Tinted)</strong> — 240° Health Meridian Gauge, Storage Horizon &amp; 8P+4E core load</sub></td>
    <td align="center"><sub><strong>Overview · Dark (Botanical Emerald × Tinted)</strong> — Luminance-stepped OKLCH dark surfaces with WCAG AA/AAA contrast</sub></td>
  </tr>
</table>

---

## Quick Install

**MoleDesktop v1.2.0 bundles both the open-source [Mole CLI](https://github.com/tw93/Mole) engine (`GPL-3.0-or-later`) and the precompiled Universal `mole-smc-helper` directly inside the app bundle** — no pre-installed CLI, Xcode Command Line Tools, or Homebrew required. If you already have `mole` installed via Homebrew, MoleDesktop automatically prefers your system CLI when available.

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

1. Download **`MoleDesktop-1.2.0-arm64.dmg`** from **[GitHub Releases](https://github.com/feeeeling/MoleDesktop/releases/tag/v1.2.0)** (includes built-in Mole CLI engine & precompiled Universal SMC fan helper).
2. *(Optional)* Verify the SHA-256 checksum:

   ```bash
   shasum -a 256 MoleDesktop-1.2.0-arm64.dmg
   # Expected: 3bbf0f136dbc8744abc75ffc57f66b3a68742bb91618bfd365668e89c4ff042e
   ```

3. Open the `.dmg` and drag **`MoleDesktop.app`** into **Applications**.
4. **First-launch note for ad-hoc signed open-source builds**: Right-click → **Open** in Finder, or run once:

   ```bash
   xattr -dr com.apple.quarantine /Applications/MoleDesktop.app && open -a MoleDesktop
   ```

### 4. Build & Verify from Source

Requires **macOS 14.0+ (Sonoma)** and Swift 5.10 / Swift 6 toolchain (`xcode-select --install`):

```bash
# Run all 100 isolated unit tests (Liquid Glass HUD, fan curves, CoreAudio DSP, OKLCH contrast, L10n, TOCTOU guards & plans)
swift test -Xswiftc -warnings-as-errors

# Build & ad-hoc sign Release app bundle (bundles Mole CLI + Universal mole-smc-helper) -> dist/MoleDesktop.app
APP_VERSION=1.2.0 BUILD_NUMBER=5 REQUIRE_BUNDLED_MOLE=1 ./scripts/build-app.sh

# Build drag-to-install Retina DMG + SHA-256 -> dist/MoleDesktop-1.2.0-arm64.dmg
APP_VERSION=1.2.0 ./scripts/build-dmg.sh
```

---

## What's New in v1.2

1. **Native macOS 26/27 Liquid Glass Floating Control Center**: Upgrades the Menu Bar HUD into a full translucent **Liquid Glass** control center by default with concentric rounded light-tinted inner cards (plus graceful Classic Frosted & Solid fallbacks), **5 menu bar label styles** (including compact Trio mode), `0.3s` hover-to-expand, directional side-by-side expansion, and a live interactive layout simulator inside Settings.
2. **Four-Ring Hardware Telemetry, Safe Process Control & iFan-Grade Thermal / Fan Studio**: Live 90-point interactive sparklines for CPU, Memory, Disk, and Battery; top-process inspector with system-process lock protection; Apple Silicon multi-sensor temperature telemetry (CPU/GPU/SSD/Battery/Enclosure); **System Auto / Max / Manual / Custom Thermal Curve** fan modes (with Quiet, Balanced, and Aggressive presets); and a strictly-whitelisted, precompiled Universal (`arm64` + `x86_64`) `mole-smc-helper` that automatically restores macOS thermal control on quit.
3. **Tutti-Style Driverless Multi-Audio Output, On-Demand Per-App Volume/Routing & Anti-Echo Delay Alignment**: Native CoreAudio multi-device aggregate output with **zero virtual audio drivers** (proportional master volume scaling, per-device sliders & mute, hot-plug fault tolerance, and automatic restoration of your original default output on exit); opt-in macOS 14.4+ **CoreAudio Process Tap** backed by a lock-free, zero-allocation **C11 real-time DSP engine (`CMoleAudioDSP`)** supporting **0%–200% soft-limited per-app gain**, **per-app independent output routing**, and **0–300 ms anti-echo delay alignment** for syncing wired speakers with Bluetooth headphones.
4. **System Triad Controls & Customizable Quick Actions Grid**: Unified Audio, Wi-Fi, Bluetooth (with battery levels & guided permission flow), and Battery/Power management paired with a customizable **2–4 column Quick Actions grid** (Keep Screen On, Keep System Awake, Clean Screen, Clean Keyboard, Night Shift, Dark Mode, Lock Screen, Quick Clean, and two-step confirmed Empty Trash).
5. **Clean & Overview Polish**: Concise single-line Chinese cleanup receipts, full Chinese localization across 30+ cache categories, strict parent-child byte accounting consistency, permission drag-and-drop guidance, and removal of unsupported hardware placeholder graphs.

---

## All-in-One Liquid Glass Floating Control Center

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/hud-liquid-glass-light.jpg" alt="MoleDesktop v1.2 Liquid Glass Floating Control Center — Light Wallpaper" width="82%" />
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/hud-liquid-glass-dark.jpg" alt="MoleDesktop v1.2 Liquid Glass Floating Control Center — Dark Wallpaper" width="82%" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Native Liquid Glass · Light Wallpaper</strong> — Concentric translucent inner cards, 4-ring telemetry, Quick Actions grid &amp; system triad</sub></td>
    <td align="center"><sub><strong>Native Liquid Glass · Dark Wallpaper</strong> — Adaptive optical glass edges with zero-glare dark legibility</sub></td>
  </tr>
</table>

<table>
  <tr>
    <td width="34%" align="center" valign="top">
      <img src="docs/assets/hud-fan-thermal.jpg" alt="iFan-Grade Thermal & Fan Control Drawer with Custom Curve" />
    </td>
    <td width="66%" align="center" valign="top">
      <img src="docs/assets/hud-multi-audio.jpg" alt="Tutti-Style Driverless Multi-Audio Output & Anti-Echo Delay Alignment" />
      <br /><br />
      <img src="docs/assets/hud-perapp-mixer.jpg" alt="On-Demand Per-App Volume Mixer (0–200% Soft Limiter) & Output Routing" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>iFan-Grade Thermal &amp; Fan Studio</strong> — 4 fan modes, piecewise thermal curve, multi-sensor telemetry &amp; Universal SMC helper</sub></td>
    <td align="center"><sub><strong>Driverless Multi-Audio &amp; Per-App Mixer</strong> — Proportional multi-device output, 0–300 ms anti-echo delay alignment &amp; 0–200% per-app routing</sub></td>
  </tr>
</table>

---

## Core Workspaces & Gallery

### 1. Overview (`⌘1`) & Clean (`⌘2`)

- **Overview (`⌘1`)**: Pairs the **240° Health Meridian Gauge**, closed-sum **Storage Horizon Bar**, Apple Silicon **8P+4E Per-Core Equalizer**, Unified Memory well, 4-card Environment Telemetry Ribbon (Disk I/O, Network & Proxy, Battery, Thermal), Top 5 Processes, and System Care snapshot.
- **Clean (`⌘2`)**: Three lenses (**System & App Caches**, **Installers**, **Build Artifacts**) with proportional category bars, 30+ localized categories, strict parent-child byte consistency, home-abbreviated (`~/`) path rows, a collapsible right-hand **Path Safety Inspector** (`⌘⌥I`), and a floating frosted **SafeCollectorBar**.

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
      <img src="docs/assets/menubar-hud-dark.jpg" alt="MoleDesktop v1.2 Floating Control Center — Dark Appearance" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Embedded Settings (⌘,)</strong> — Floating frosted sidebar island, live HUD layout choreography &amp; 6×4 theme studio</sub></td>
    <td align="center"><sub><strong>Floating Control Center (Dark)</strong> — 4-ring metrics, fan control, Quick Actions &amp; system triad</sub></td>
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
  <img src="docs/assets/themes-showcase.jpg" alt="MoleDesktop v1.2 4-Theme Matrix Showcase" width="96%" />
  <br />
  <sub><strong>OKLCH Dynamic Theme Matrix</strong> — Nordic Cobalt Vivid · Warm Amber Soft (with warning-hue separation) · Twilight Indigo Tinted Dark · Pure Monochrome Dark</sub>
</div>

---

## Safety-First Architecture

MoleDesktop treats every filesystem, hardware, and audio operation as a verified, reversible contract rather than an unchecked shell pipe:

| Safeguard | Engineering Mechanism |
| :--- | :--- |
| **Dry-Run Preview First** | Caches, Installers, Build Artifacts, App Uninstall, and System Care always run read-only discovery first. Inspection never mutates user files. |
| **Trash-First Recoverability** | Routine cleanup, Disk removal, and app uninstallation move targets to Finder Trash via `FileManager.trashItem`. Irreversible CLI Deep Clean is isolated behind an explicit secondary confirmation sheet. |
| **Immutable Execution Plans** | Confirmed items freeze into value-type plans (`CleanExecutionPlan`, `UninstallExecutionPlan`, `MaintenanceExecutionPlan`) bound to scan generation tokens so rescans or active search filters cannot drift the commit set. |
| **TOCTOU File Identity Verification** | Every target captures a `FileIdentitySnapshot` (device ID, inode, mtime, type). Before moving to Trash, `PathSafetyGuard` re-verifies identity and aborts on late swaps or symlink redirections. |
| **Fail-Closed Whitelists** | Evaluates `~` and `$HOME` rules across Clean, Care, and App Uninstall whitelists (strictly separated from Project Scan Roots) and blocks execution if a whitelist file cannot be safely parsed. |
| **Protected Directory Guidance (D3)** | Protected parents (`~/Library`, `/System`, `~/.ssh`) render `ProtectedDirectoryBanner`, locking whole-folder deletion while offering one-click **Drill Down** and **Reveal in Finder**. |
| **Strict SMC Fan-Key Whitelist & Auto-Restore** | The precompiled Universal `mole-smc-helper` strictly limits SMC writes to fan control keys (`F*Tg`, `F*Md`, `FS! `) with RPM bounds validation, and MoleDesktop automatically restores macOS automatic thermal control on exit or reset. |
| **Driverless CoreAudio, Opt-In Zero-Nag & Zero-Allocation C11 DSP** | Multi-output runs on native CoreAudio aggregate devices with zero virtual drivers; per-app Process Tap stays completely dormant until explicitly toggled on (zero startup TCC prompts), processes audio through lock-free zero-allocation C11 DSP (`CMoleAudioDSP`), and tears down all taps while restoring the original default output on exit. |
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
| <kbd>⌘</kbd> <kbd>W</kbd> | Main Window | Close window and stay resident in Floating Control Center |
| Hold <kbd>Esc</kbd> (`1.5s`) / <kbd>⌘</kbd> <kbd>Q</kbd> / <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Esc</kbd> | Clean Screen | Exit display blackout & unlock input |

---

## Architecture & Credits

```text
MoleDesktop/
├── Package.swift                  # SwiftPM manifest (macOS 14+, CMoleAudioDSP + MoleDesktopCore + MoleDesktop + Tests)
├── Sources/
│   ├── CMoleAudioDSP/             # Lock-free, zero-allocation C11 real-time DSP engine (gain ramp, 200% soft limiter, delay line)
│   ├── MoleDesktopCore/           # Pure-Swift domain, OKLCH PrismColorEngine, L10n, CLI parser, SMC/Audio & TOCTOU safety
│   │   ├── Design/                # PrismColorEngine (6×4×3 OKLCH), MonotoneSpline, PrismHoverRegistry & LocalizationStore
│   │   ├── Models/                # SystemStatus, HUDPreferences, AudioRouting, Clean, Software, Optimize, Disk & ExecutionPlans
│   │   └── Services/              # MoleCLI, PathSafetyGuard, ThermalAndFanService (mole-smc-helper source), MultiOutput/ProcessAudio, Network/BT & Clean/Disk/Software/Optimize
│   └── MoleDesktop/               # Native SwiftUI + AppKit desktop studio & Liquid Glass Floating Control Center
│       ├── DesignSystem/          # MeridianSurface, ThemeStore, WorkbenchChrome, PermissionDragGuide, Meters & SafeCollectorBar
│       ├── Shell/                 # MeridianTopBarView, WorkbenchRootView & CommandPaletteOverlay
│       ├── State/                 # Isolated @Observable stores (Telemetry, HUDTelemetry, ThermalFan, AudioRouting, SystemControls, Storage, Software, KeepAwake)
│       └── Views/                 # Overview, Clean, Disk, Apps, Care, Embedded Settings & HUD/ (Liquid Glass Control Center drawers)
├── Tests/
│   └── MoleDesktopTests/          # 100 unit tests (Floating HUD, fan curves, CoreAudio DSP, 48-theme WCAG contrast, L10n, hover engine, uninstall escalation, TOCTOU safety & plans)
├── packaging/
│   └── homebrew/moledesktop.rb    # Official Homebrew Cask definition
└── scripts/
    ├── install.sh                 # Zero-friction one-line macOS installer (SHA-256 + quarantine removal)
    ├── build-app.sh               # Release builder, icon packager, bundled Mole CLI, Universal mole-smc-helper & strict ad-hoc codesign
    ├── build-dmg.sh               # Drag-to-install Retina DMG generator & SHA-256 output
    └── update-cask.sh             # Automated Homebrew Cask version & checksum updater
```

### Credits & Upstream Relationship

MoleDesktop is powered by and gratefully acknowledges [**tw93/Mole**](https://github.com/tw93/Mole) ([mole.fit](https://mole.fit)), created by [@tw93](https://github.com/tw93) and contributors. MoleDesktop is an independent, community-built open-source macOS desktop studio bundling the GPL-3.0 Mole CLI engine with no commercial affiliation.

### License

Released under the **[GNU General Public License v3.0 or later (`GPL-3.0-or-later`)](LICENSE)**, aligned with upstream `tw93/Mole`.
