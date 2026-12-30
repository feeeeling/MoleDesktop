<div align="center">

<p>
  <strong>English</strong> | <a href="README_ZH.md">简体中文</a>
</p>

<img src="docs/assets/app-icon.png" alt="MoleDesktop Icon" width="108" height="108" />

# MoleDesktop

*A native macOS 14+ SwiftUI workbench for the free, open-source Mole CLI — Quiet at first glance, precise on inspection, transparent before execution.*

<p>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-192127?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift_6-%26_SwiftUI-006649?style=flat-square&logo=swift&logoColor=white" alt="Swift 6 & SwiftUI" />
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-414E57?style=flat-square&logo=apple&logoColor=white" alt="Apple Silicon arm64" />
  <a href="https://github.com/tw93/Mole"><img src="https://img.shields.io/badge/Powered_by-tw93%2FMole-007452?style=flat-square&logo=github&logoColor=white" alt="Powered by tw93/Mole" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-536774?style=flat-square" alt="GPL-3.0-or-later" /></a>
</p>

<p>
  <a href="#why-moledesktop">Philosophy</a> &nbsp;·&nbsp;
  <a href="#core-workspaces--screenshots">Workspaces</a> &nbsp;·&nbsp;
  <a href="#safety-first-architecture">Safety</a> &nbsp;·&nbsp;
  <a href="#keyboard-shortcuts">Shortcuts</a> &nbsp;·&nbsp;
  <a href="#installation--requirements">Installation</a> &nbsp;·&nbsp;
  <a href="#architecture--credits">Architecture</a>
</p>

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/hero-home-light.jpg" alt="MoleDesktop Home Workspace — Light Appearance" />
    </td>
    <td width="50%">
      <img src="docs/assets/hero-home-dark.jpg" alt="MoleDesktop Home Workspace — Dark Appearance" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Home · Light Appearance</strong> — Closed-sum volume bar, P/E core load &amp; aligned process table</sub></td>
    <td align="center"><sub><strong>Home · Dark Appearance</strong> — Cool graphite surfaces with calibrated WCAG AA contrast</sub></td>
  </tr>
</table>

---

## Why MoleDesktop

[**tw93/Mole**](https://github.com/tw93/Mole) is one of the cleanest, most capable open-source maintenance CLIs on macOS. Yet many Mac users either hesitate to run cleanup commands in a terminal or end up paying for bloated commercial utilities filled with neon gauges, alarmist badges, background daemons, and opaque "one-click boost" buttons.

**MoleDesktop** brings a commercial-grade native macOS workbench experience to the free Mole CLI — completely open-source and free of telemetry:

- **Quiet at First Glance** — Cool graphite neutrals, hairline structure, zero web views or Electron runtime (`~12 MB` app bundle), and a single restrained emerald accent reserved strictly for actionable or healthy states.
- **Precise on Inspection** — Tabular monospaced numerals across every byte count, PID, rate, and percentage; progressive category disclosure paired with a collapsible macOS Inspector (`⌘⌥I`) for exact path verification.
- **Transparent Before Execution** — Every cleanup, uninstallation, disk action, and system maintenance run starts as a read-only preview and commits through an immutable, identity-verified execution plan.

---

## Core Workspaces & Screenshots

MoleDesktop organizes 58 system capabilities into **four task workspaces** along an `84pt` compact navigation rail, paired with a native macOS `Settings` scene, a lightweight **Menu Bar HUD**, and a keyboard-first **Command Palette** (`⌘K`).

### 1. Home (`⌘1`) — System Overview & Apple Silicon Telemetry

Surfaces real-time machine health without visual alarmism:
- **Closed-Sum Storage Band**: Reconciles `Used + Reclaimable + Available = Volume Capacity` with APFS / SMART status and current Trash footprint.
- **Compute & Memory**: Rolling sparklines, Apple Silicon Performance (`P`) and Efficiency (`E`) per-core utilization bars, GPU load, memory pressure, cached memory, and swap usage.
- **I/O, Power & Processes**: Network RX/TX throughput, active proxy indicator, Disk Read/Write rates, battery cycle/thermal telemetry, and a pixel-aligned Top 5 Processes table.

### 2. Storage (`⌘2` / `⌘5`) — Caches, Installers, Build Artifacts & Disk Map

Consolidates every storage reclamation workflow under a single segmented workspace:
- **Caches (`⌘2`)**: Runs read-only previews and expands one active category at a time by default so hundreds of paths never overwhelm the viewport. Inspect exact paths in the right Inspector, reveal items in Finder, or add paths directly to the Clean Protection Whitelist.
- **Installers & Build Artifacts**: Locates leftover `.dmg`, `.pkg`, `.iso`, `.xip`, and `.zip` archives with physical inode overlap deduplication, and scans project roots for regenerable build directories (`node_modules`, `.build`, `target`, `DerivedData`, `.venv`, `dist`).
- **Disk Map (`⌘5`)**: Horizontal three-column analyzer pairing an interactive six-tier **Treemap** (or **Donut** chart) with a proportional directory ranking table and a Folder Inspector equipped with protected-directory drill-down guidance.

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/storage-caches-light.jpg" alt="Storage Caches Workspace" />
    </td>
    <td width="50%">
      <img src="docs/assets/storage-diskmap-light.jpg" alt="Storage Disk Map Workspace" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Storage · Caches</strong> — Progressive category disclosure &amp; right-hand Path Inspector</sub></td>
    <td align="center"><sub><strong>Storage · Disk Map</strong> — Six-tier constant-ink Treemap &amp; Protected Directory guidance</sub></td>
  </tr>
</table>

### 3. Software (`⌘3`) & Maintenance (`⌘4`)

- **Software · Applications (`⌘3`)**: Audits `/Applications` and `~/Applications` with a scaled App-vs-Leftovers ratio bar and asynchronous 10-category `~/Library` discovery. Associated paths are classified into `Exact`, `Shared`, and `Heuristic` matches — **only `Exact` paths are preselected**, preventing accidental removal of shared vendor suites or similarly named folders. Supports both **Remove Leftovers Only** and **Uninstall App & Leftovers**.
- **Software · Launch Items**: Audits user and global `LaunchAgents` property lists, pinning orphan items with missing or non-executable target binaries to the top.
- **Maintenance (`⌘4`)**: Previews system optimizations (QuickLook/Icon Services cache resets, DNS flush, SQLite vacuuming) in plain language, automatically deferring database tasks while Mail, Safari, or Messages are running.

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/software-uninstall-light.jpg" alt="Software Uninstall Workspace" />
    </td>
    <td width="50%">
      <img src="docs/assets/maintenance-light.jpg" alt="Maintenance Workspace" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Software · Applications</strong> — Scaled residual bars &amp; Exact / Shared / Heuristic path scoping</sub></td>
    <td align="center"><sub><strong>Maintenance</strong> — Structured read-only check preview &amp; live app-lock deferral</sub></td>
  </tr>
</table>

### 4. Native Settings (`⌘,`), Menu Bar HUD & Command Palette (`⌘K`)

- **Native macOS Settings (`⌘,` / `⌘6`)**: Five standard tabs (`General`, `Menu Bar`, `Protection & Scan`, `History`, `About`) built with `.formStyle(.grouped)`. Strictly separates **Clean Protection Whitelist**, **Maintenance Protection Whitelist**, and **Software Uninstall Protection Whitelist** from **Project Scan Roots**.
- **Menu Bar HUD**: Closing the main window (`⌘W`) leaves a silent menu bar readout with CPU/Memory/Disk bars, Quick Clean preview launch, timed **Keep Screen On** (`30m` / `1h` / `2h` / `∞` via IOKit display sleep assertions), and multi-display **Clean Screen** mode for wiping physical displays and keyboards safely.
- **Command Palette (`⌘K`)**: Instant keyboard navigation across all primary workspaces, sub-scopes, and maintenance actions.

<table>
  <tr>
    <td width="52%">
      <img src="docs/assets/settings-native-light.jpg" alt="Native macOS Settings Window" />
    </td>
    <td width="24%">
      <img src="docs/assets/menubar-hud.jpg" alt="Menu Bar HUD Light" />
    </td>
    <td width="24%">
      <img src="docs/assets/menubar-hud-dark.jpg" alt="Menu Bar HUD Dark" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Native Settings</strong> — Isolated whitelists vs. project scan roots</sub></td>
    <td colspan="2" align="center"><sub><strong>Menu Bar HUD (Light &amp; Dark)</strong> — Telemetry, Keep Screen On &amp; Clean Screen</sub></td>
  </tr>
</table>

<div align="center">
  <img src="docs/assets/command-palette-dark.jpg" alt="Command Palette Overlay" width="82%" />
  <br />
  <sub><strong>Command Palette (⌘K)</strong> — Keyboard-first workspace switching &amp; action dispatch</sub>
</div>

---

## Safety-First Architecture

MoleDesktop treats filesystem mutation as a transactional contract rather than a shell string pipe:

| Safeguard | Engineering Mechanism |
| :--- | :--- |
| **Dry-Run Preview First** | Caches, Installers, Build Artifacts, Uninstall, and Maintenance always execute read-only `--dry-run` discovery first. Inspection never mutates user files. |
| **Trash-First Recoverability** | Standard cleanup, Disk Map removal, and app uninstallation move files to macOS Trash via `FileManager.trashItem`. Non-Trash engine execution (`Deep Clean…`) is isolated behind an explicit secondary destructive sheet. |
| **Immutable Execution Plans** | Confirmed selections are frozen into value-type plans (`CleanExecutionPlan`, `UninstallExecutionPlan`, `MaintenanceExecutionPlan`) bound to scan generation tokens so concurrent rescans or active search filters cannot alter the commit set. |
| **TOCTOU File Identity Verification** | Every scanned target records a `FileIdentitySnapshot` (device ID, inode, modification timestamp, file type). Immediately prior to Trash movement, `PathSafetyGuard` re-verifies identity and aborts on late file swaps, symlink redirections, or missing snapshots. |
| **Fail-Closed Whitelists** | Evaluates both `~` and `$HOME` path rules across `~/.config/mole/whitelist`, `~/.config/mole/whitelist_optimize`, and the isolated Software Uninstall Protection Whitelist. Preserves upstream format-2 metadata sentinels (`FINDER_METADATA`, `DS_STORE`) and fails closed if a whitelist file cannot be parsed. |
| **Protected Directory Guidance (D3)** | Selecting system or protected parent directories (such as `~/Library` or SIP paths) renders `ProtectedDirectoryBanner`, disabling whole-folder deletion while offering one-click **Drill Into Subdirectories** and **Reveal in Finder**. |
| **Multi-Path Clean Screen Escape** | Full-display blackout and input lock guarantees three independent hardware/keyboard exit paths: hold **`Esc` for `1.5s`**, press **`⌘Q`**, or press **`⌃⌥Esc`**. Power assertions release automatically on termination. |

---

## Keyboard Shortcuts

| Shortcut | Scope | Action |
| :--- | :--- | :--- |
| <kbd>⌘</kbd> <kbd>1</kbd> | Global (App) | Switch to **Home** |
| <kbd>⌘</kbd> <kbd>2</kbd> | Global (App) | Switch to **Storage · Caches** |
| <kbd>⌘</kbd> <kbd>3</kbd> | Global (App) | Switch to **Software · Applications** |
| <kbd>⌘</kbd> <kbd>4</kbd> | Global (App) | Switch to **Maintenance** |
| <kbd>⌘</kbd> <kbd>5</kbd> | Global (App) | Switch to **Storage · Disk Map** |
| <kbd>⌘</kbd> <kbd>,</kbd> or <kbd>⌘</kbd> <kbd>6</kbd> | Global (App) | Open native **Settings** window |
| <kbd>⌘</kbd> <kbd>K</kbd> | Workbench | Toggle **Command Palette** |
| <kbd>⌘</kbd> <kbd>⌥</kbd> <kbd>I</kbd> | Workbench | Show or hide right **Inspector** |
| <kbd>⌘</kbd> <kbd>F</kbd> | Active List / Table | Focus in-context table filter |
| <kbd>⌘</kbd> <kbd>R</kbd> | Active Workspace | Refresh or rescan current workspace |
| <kbd>⌘</kbd> <kbd>W</kbd> | Main Window | Close window and stay resident in Menu Bar HUD |
| Hold <kbd>Esc</kbd> (`1.5s`) / <kbd>⌘</kbd> <kbd>Q</kbd> / <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Esc</kbd> | Clean Screen | Exit multi-display blackout & unlock input |

---

## Installation & Requirements

### Requirements

- **macOS 14.0 (Sonoma)** or later
- **Apple Silicon (`arm64`)** for the prebuilt release archive (Intel Macs can build directly from source)
- **[Mole CLI](https://github.com/tw93/Mole)** installed locally via Homebrew:

```bash
brew install mole
```

### Option 1 — Download Prebuilt Release

1. Download **`MoleDesktop-1.0.0-arm64.zip`** from **GitHub Releases**.
2. *(Optional)* Verify the archive SHA256 checksum:

   ```bash
   shasum -a 256 MoleDesktop-1.0.0-arm64.zip
   # Expected: 30b282643e65c392a9f15784b7c999af3d6b3c5e771b4ad455a847cf48444a83
   ```

3. Extract and move **`MoleDesktop.app`** to `/Applications`.
4. **First-launch note for ad-hoc signed open-source software**:
   Because `MoleDesktop.app` is signed ad-hoc without commercial Apple Developer notarization, macOS Gatekeeper may block initial launch after browser download. Either **Right-Click → Open** `MoleDesktop.app` in Finder, or clear the quarantine extended attribute once:

   ```bash
   xattr -cr /Applications/MoleDesktop.app
   open /Applications/MoleDesktop.app
   ```

### Option 2 — Build & Verify from Source

Requires Swift 5.10 / Swift 6 toolchain or Xcode Command Line Tools (`xcode-select --install`):

```bash
# Compile debug binary
swift build

# Run the 52-test safety & parser suite (isolated temp directories & read-only flows)
swift test

# Package & ad-hoc sign Release bundle -> dist/MoleDesktop.app
./scripts/build-app.sh
```

---

## Architecture & Credits

MoleDesktop separates its pure-Swift domain and filesystem safety layer (`MoleDesktopCore`) from the SwiftUI/AppKit presentation target (`MoleDesktop`), enabling deterministic unit testing of parsers, path guards, TOCTOU identity checks, and execution plans without UI coupling.

```text
MoleDesktop/
├── Package.swift                  # SwiftPM manifest (macOS 14+, MoleDesktopCore + MoleDesktop + Tests)
├── Sources/
│   ├── MoleDesktopCore/           # Zero-SwiftUI domain, CLI parser & filesystem safety library
│   │   ├── Models/                # SystemStatus, Clean, Software, Optimize, Disk & ExecutionPlan models
│   │   └── Services/              # MoleCLI, MoleOutputParser, PathSafetyGuard (FileIdentitySnapshot),
│   │                              # CleanService, SoftwareService, OptimizeService, DiskAnalyzerService,
│   │                              # WhitelistService, NativeSystemMetrics, PowerAssertionService
│   └── MoleDesktop/               # Native SwiftUI + AppKit desktop & Menu Bar application
│       ├── DesignSystem/          # WorkbenchTheme, Typography, Chrome, Meters & SafetyBar tokens
│       ├── Shell/                 # 84pt CompactRailView, WorkbenchRootView & CommandPaletteOverlay
│       ├── State/                 # Scoped @Observable stores (Telemetry, Storage, Software, KeepAwake)
│       └── Views/                 # Home, Storage, Software, Maintenance, Settings & MenuBarHUDView
├── Tests/
│   └── MoleDesktopTests/          # 52 unit tests covering parsers, TOCTOU safety, whitelists & plans
└── scripts/
    ├── build-app.sh               # Clean Release bundler, icon builder & ad-hoc codesign script
    └── generate-icon.swift        # Programmatic macOS squircle .icns generator
```

### Credits & Relationship to Mole CLI

MoleDesktop is powered by and gratefully acknowledges [**tw93/Mole**](https://github.com/tw93/Mole) ([mole.fit](https://mole.fit)), created by [@tw93](https://github.com/tw93) and contributors. MoleDesktop is an independent, community-built open-source desktop frontend around the free `mo` CLI and has no commercial affiliation.

For a visual comparison of the Mole Workbench (*Quiet Precision*) redesign, see [`docs/assets/before-vs-after.jpg`](docs/assets/before-vs-after.jpg).

### License

Released under the **[GNU General Public License v3.0 or later (`GPL-3.0-or-later`)](LICENSE)**, aligned with upstream `tw93/Mole`.
