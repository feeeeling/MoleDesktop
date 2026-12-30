<div align="center">

<p>
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

<img src="docs/assets/app-icon.png" alt="MoleDesktop 图标" width="108" height="108" />

# MoleDesktop

*为免费开源的 Mole CLI 打造的 macOS 14+ 原生 SwiftUI 系统工作台 —— 第一眼安静，第二眼精确，执行前完全透明。*

<p>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-192127?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift_6-%26_SwiftUI-006649?style=flat-square&logo=swift&logoColor=white" alt="Swift 6 & SwiftUI" />
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-414E57?style=flat-square&logo=apple&logoColor=white" alt="Apple Silicon arm64" />
  <a href="https://github.com/tw93/Mole"><img src="https://img.shields.io/badge/Powered_by-tw93%2FMole-007452?style=flat-square&logo=github&logoColor=white" alt="Powered by tw93/Mole" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-536774?style=flat-square" alt="GPL-3.0-or-later" /></a>
</p>

<p>
  <a href="#设计初衷">设计初衷</a> &nbsp;·&nbsp;
  <a href="#核心工作区与界面画廊">界面画廊</a> &nbsp;·&nbsp;
  <a href="#安全优先架构">安全架构</a> &nbsp;·&nbsp;
  <a href="#键盘快捷键">快捷键</a> &nbsp;·&nbsp;
  <a href="#安装与构建指南">安装指南</a> &nbsp;·&nbsp;
  <a href="#模块架构与致谢">架构与致谢</a>
</p>

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/hero-home-light.jpg" alt="MoleDesktop 首页工作台 — 浅色外观" />
    </td>
    <td width="50%">
      <img src="docs/assets/hero-home-dark.jpg" alt="MoleDesktop 首页工作台 — 深色外观" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Home · 浅色模式</strong> — 三段闭合磁盘容量带、P/E 分核负载柱与像素对齐进程表</sub></td>
    <td align="center"><sub><strong>Home · 深色模式</strong> — 冷静深石墨层阶，全双模通过 WCAG AA 对比度核算</sub></td>
  </tr>
</table>

---

## 设计初衷

[**tw93/Mole**](https://github.com/tw93/Mole) 是 macOS 生态中极为干净、扎实的免费开源系统清理与维护命令行引擎。然而在日常使用中，许多用户既不习惯在终端核对长串待删路径，也不愿忍受商业清理软件常见的荧光仪表盘、红色焦虑警告、常驻后台特权进程与黑盒式的「一键加速」。

**MoleDesktop** 的目标很纯粹：让免费开源的 Mole CLI 拥有值得付费水准的原生 macOS 桌面体验，同时保持 100% 开源、零遥测与可核查性：

- **第一眼安静（Quiet at First Glance）** — 纯 SwiftUI + AppKit + IOKit 原生构建（无 Electron 与内嵌网页，安装包仅 `12 MB`），采用冷石墨中性色阶与 `1px` 发丝线结构，仅在健康锚点与主推进动作处克制使用翡翠绿。
- **第二眼精确（Precise on Inspection）** — 全域字节数、速率、PID、温度与百分比统一启用等宽表格数字（Tabular Monospaced Digits）；列表默认渐进披露，配合右侧可折叠原生检查器（`⌘⌥I`）逐路径核验。
- **执行前完全透明（Transparent Before Execution）** — 所有清理、卸载、磁盘整理与系统维护均以只读预览为起点，经不可变执行计划与底层文件身份重验后方才提交。

---

## 核心工作区与界面画廊

MoleDesktop 以左侧 `84pt` 紧凑导航轨承载 **四大核心任务域**，辅以独立的 macOS 原生 `Settings` 窗口、常驻 **菜单栏 HUD** 以及键盘优先的 **`⌘K` 命令面板**，完整覆盖 58 项系统能力。

### 1. Home（`⌘1`）— 系统总览与 Apple Silicon 实时遥测

在一屏之内冷静呈现整机运行态势，拒绝制造容量焦虑：
- **三段闭合存储容量带**：严格满足 `已用空间 + 可回收缓存 + 可用余量 = 磁盘总容量`，同屏展示 APFS / SMART 健康状态与废纸篓占用。
- **算力与内存面板**：滚动趋势微折线图、Apple Silicon 性能核（`P-Core`）与能效核（`E-Core`）逐核利用率柱图、GPU 负载、内存压力及缓存/交换区拆分。
- **网络、I/O、功耗与进程**：实时上下行速率、系统代理状态、磁盘读写吞吐、电池循环与温控指标，以及列缘严丝合缝的 Top 5 活跃进程表。

### 2. Storage（`⌘2` / `⌘5`）— 缓存清理、安装包、构建产物与磁盘空间图谱

顶部通过分段控件整合四类空间治理工作流：
- **Caches（`⌘2`）**：执行只读预览后默认仅展开当前聚焦的单个分类，避免上千条路径瞬间淹没视口；支持表内即时过滤（`⌘F`）、右侧 Path Inspector 详情核查、在访达中定位以及一键加入清理保护白名单。
- **Installers & Build Artifacts**：自动去重检索遗留的 `.dmg`、`.pkg`、`.iso`、`.xip`、`.zip` 安装包（基于物理 inode 消除缓存跨类重叠计数），并扫描指定工程根目录下的可再生构建目录（`node_modules`、`.build`、`target`、`DerivedData`、`.venv`、`dist`）。
- **Disk Map（`⌘5`）**：横向三栏空间分析器，左侧为恒定高对比墨色的六阶 **Treemap 矩形树图**（可切换 **Donut 环形图**），中栏为带比例条的目录排行，右栏为支持受保护目录引导下钻的 Folder Inspector。

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/storage-caches-light.jpg" alt="Storage Caches 缓存清理工作区" />
    </td>
    <td width="50%">
      <img src="docs/assets/storage-diskmap-light.jpg" alt="Storage Disk Map 磁盘图谱工作区" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Storage · Caches</strong> — 单分类渐进披露与右侧路径检查器</sub></td>
    <td align="center"><sub><strong>Storage · Disk Map</strong> — 六阶恒定墨色树图与受保护目录下钻引导</sub></td>
  </tr>
</table>

### 3. Software（`⌘3`）与 Maintenance（`⌘4`）

- **Software · Applications（`⌘3`）**：汇总 `/Applications` 与 `~/Applications` 应用清单，按最大体积比例绘制「应用本体 vs `~/Library` 残留」双色比例条，并异步深度扫描 10 类资源库路径。关联路径严格划分为 `Exact`（精确 Bundle ID 匹配）、`Shared`（厂商共享套件）与 `Heuristic`（同名推测）三档——**默认仅勾选 `Exact` 项**，杜绝误删共享目录或同名文件夹；支持「仅清理残留」与「连同应用本体卸载」双模式。
- **Software · Launch Items**：审计用户级与系统级 `LaunchAgents` 启动项配置，自动置顶高亮目标二进制缺失或无执行权限的孤儿启动项。
- **Maintenance（`⌘4`）**：以自然语言展示只读系统维护检查（QuickLook / 图标缓存刷新、DNS 刷新、SQLite 数据库压缩等），当检测到 Mail、Safari 或 Messages 正在运行时自动将数据库维护标记为延后项（Deferred）。

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/software-uninstall-light.jpg" alt="Software 智能卸载工作区" />
    </td>
    <td width="50%">
      <img src="docs/assets/maintenance-light.jpg" alt="Maintenance 系统维护工作区" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Software · Applications</strong> — 真实比例残留条与 Exact / Shared / Heuristic 分级勾选</sub></td>
    <td align="center"><sub><strong>Maintenance</strong> — 结构化只读维护预览与运行中应用锁自动延后</sub></td>
  </tr>
</table>

### 4. 原生设置窗口（`⌘,`）、菜单栏 HUD 与命令面板（`⌘K`）

- **原生 macOS Settings（`⌘,` / `⌘6`）**：采用系统原生五页签 `TabView` 与 `.formStyle(.grouped)` 分组表单，将 **清理保护白名单**、**系统维护保护白名单**、**软件卸载保护白名单** 与 **工程构建扫描根目录（Project Scan Roots）** 严格隔离，语义清晰不混淆。
- **菜单栏 HUD**：关闭主窗口（`⌘W`）后静默驻留菜单栏，提供精简 CPU / 内存 / 磁盘读数、快速清理预览入口、基于 IOKit 电源断言的定时 **防休眠（Keep Screen On：`30m` / `1h` / `2h` / `∞`）**，以及支持多显示器的 **屏幕清洁模式（Clean Screen）**。
- **命令面板（`⌘K`）**：全键盘快速跳转任一主工作区、二级子视图或常用扫描动作。

<table>
  <tr>
    <td width="52%">
      <img src="docs/assets/settings-native-light.jpg" alt="macOS 原生设置窗口" />
    </td>
    <td width="24%">
      <img src="docs/assets/menubar-hud.jpg" alt="菜单栏 HUD 浅色模式" />
    </td>
    <td width="24%">
      <img src="docs/assets/menubar-hud-dark.jpg" alt="菜单栏 HUD 深色模式" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>Native Settings</strong> — 三类保护白名单与工程扫描目录严格隔离</sub></td>
    <td colspan="2" align="center"><sub><strong>Menu Bar HUD（浅色 / 深色）</strong> — 实时读数、防休眠定时与屏幕清洁</sub></td>
  </tr>
</table>

<div align="center">
  <img src="docs/assets/command-palette-dark.jpg" alt="命令面板" width="82%" />
  <br />
  <sub><strong>Command Palette (⌘K)</strong> — 键盘优先的全局工作区导航与动作调度</sub>
</div>

---

## 安全优先架构

MoleDesktop 将每一次文件系统变更视为受严格校验的事务契约，而非简单的命令行字符串拼接：

| 安全防线 | 底层工程机制 |
| :--- | :--- |
| **Dry-Run 只读预览先行** | 缓存、安装包、构建产物、应用卸载与系统维护均以只读 `--dry-run` 扫描为唯一入口，核查过程绝不改动磁盘文件。 |
| **Trash-First 废纸篓可恢复策略** | 常规清理、磁盘图谱移除与应用卸载统一调用 `FileManager.trashItem` 移入系统废纸篓；不可逆的引擎全量清理（`Deep Clean…`）收纳于次级菜单并配独立高危确认弹窗。 |
| **不可变执行计划（Immutable Plan）** | 点击确认时即将勾选项冻结为绑定扫描代次的值类型计划（`CleanExecutionPlan`、`UninstallExecutionPlan`、`MaintenanceExecutionPlan`），后台重扫或搜索框过滤均无法篡改待提交集合。 |
| **TOCTOU 文件身份冻结校验** | 扫描阶段为每个目标记录 `FileIdentitySnapshot`（设备号、inode、修改时间与文件类型）；实际移入废纸篓前由 `PathSafetyGuard` 逐项重验，一旦发现文件被替换、父目录软链重定向或身份缺失立即中止。 |
| **Fail-Closed 白名单保护** | 完整兼容 `~` 与 `$HOME` 规则语法，覆盖 `~/.config/mole/whitelist`、`~/.config/mole/whitelist_optimize` 及独立卸载保护白名单；向后兼容保留上游 format-2 默认元数据哨兵（`FINDER_METADATA`、`DS_STORE`），配置文件损坏时默认拒绝高危执行。 |
| **D3 受保护目录下钻引导** | 在 Disk Map 或 Caches 聚焦受系统/白名单保护的父目录（如 `~/Library` 或 SIP 路径）时，通过 `ProtectedDirectoryBanner` 明确说明锁定原因，禁用整体删除并提供 **继续下钻查看子目录** 与 **在访达中显示** 主引导。 |
| **Clean Screen 三重逃生通道** | 多屏全黑清洁锁定输入期间，始终保留三条独立硬件/键盘退出路径：**长按 `Esc` 满 `1.5 秒`**、按 **`⌘Q`** 或按 **`⌃⌥Esc`**；应用退出时自动释放所有电源与输入断言。 |

---

## 键盘快捷键

| 快捷键 | 作用域 | 功能说明 |
| :--- | :--- | :--- |
| <kbd>⌘</kbd> <kbd>1</kbd> | 全局（应用内） | 切换至 **Home（系统总览）** |
| <kbd>⌘</kbd> <kbd>2</kbd> | 全局（应用内） | 切换至 **Storage · Caches（缓存清理）** |
| <kbd>⌘</kbd> <kbd>3</kbd> | 全局（应用内） | 切换至 **Software · Applications（应用卸载）** |
| <kbd>⌘</kbd> <kbd>4</kbd> | 全局（应用内） | 切换至 **Maintenance（系统维护）** |
| <kbd>⌘</kbd> <kbd>5</kbd> | 全局（应用内） | 切换至 **Storage · Disk Map（磁盘图谱）** |
| <kbd>⌘</kbd> <kbd>,</kbd> 或 <kbd>⌘</kbd> <kbd>6</kbd> | 全局（应用内） | 打开原生 **Settings（设置）** 窗口 |
| <kbd>⌘</kbd> <kbd>K</kbd> | 主工作台 | 呼出 / 收起 **Command Palette（命令面板）** |
| <kbd>⌘</kbd> <kbd>⌥</kbd> <kbd>I</kbd> | 主工作台 | 展开 / 折叠右侧 **Inspector（检查器）** |
| <kbd>⌘</kbd> <kbd>F</kbd> | 当前列表 / 表格 | 聚焦当前表格内置过滤搜索框 |
| <kbd>⌘</kbd> <kbd>R</kbd> | 当前工作区 | 刷新或重新扫描当前工作区 |
| <kbd>⌘</kbd> <kbd>W</kbd> | 主窗口 | 关闭主窗口并保持菜单栏 HUD 静默驻留 |
| 长按 <kbd>Esc</kbd>（`1.5s`）/ <kbd>⌘</kbd> <kbd>Q</kbd> / <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Esc</kbd> | 屏幕清洁模式 | 退出多屏黑屏锁定并恢复键鼠输入 |

---

## 安装与构建指南

### 运行环境要求

- **macOS 14.0 (Sonoma)** 及更高版本
- 预编译安装包支持 **Apple Silicon (`arm64`)**（Intel 机型可直接从源码构建）
- 已通过 Homebrew 安装开源引擎 **[Mole CLI](https://github.com/tw93/Mole)**：

```bash
brew install mole
```

### 方式一：下载预编译发行包（推荐）

1. 从 **GitHub Releases** 下载 **`MoleDesktop-1.0.0-arm64.zip`**。
2. *（可选）* 校验压缩包 SHA256 摘要：

   ```bash
   shasum -a 256 MoleDesktop-1.0.0-arm64.zip
   # 预期输出：30b282643e65c392a9f15784b7c999af3d6b3c5e771b4ad455a847cf48444a83
   ```

3. 解压后将 **`MoleDesktop.app`** 拖入 `/Applications`（应用程序）目录。
4. **未公证开源软件首次打开说明**：
   `MoleDesktop.app` 采用本地 Ad-hoc 代码签名，未接入商业付费 Apple Developer 公证，浏览器下载后首次启动可能触发 macOS Gatekeeper 隔离提示。可在访达中对应用执行 **右键 → 打开**，或在终端清除一次隔离扩展属性：

   ```bash
   xattr -cr /Applications/MoleDesktop.app
   open /Applications/MoleDesktop.app
   ```

### 方式二：从源码编译与运行测试

需安装 Swift 5.10 / Swift 6 工具链或 Xcode Command Line Tools（`xcode-select --install`）：

```bash
# 编译调试版二进制
swift build

# 运行全量 52 项安全护栏与解析器单元测试（全程基于临时隔离目录与只读流程，绝不触碰真实用户文件）
swift test

# 一键编译、生成图标并打包签名 Release 应用 -> dist/MoleDesktop.app
./scripts/build-app.sh
```

---

## 模块架构与致谢

MoleDesktop 将零 UI 依赖的核心业务与安全防护层（`MoleDesktopCore`）同原生 SwiftUI/AppKit 视图壳层（`MoleDesktop`）彻底解耦，确保解析器、路径护栏、TOCTOU 身份校验与不可变执行计划均可独立进行确定性单元测试。

```text
MoleDesktop/
├── Package.swift                  # SwiftPM 清单（macOS 14+，MoleDesktopCore + MoleDesktop + Tests）
├── Sources/
│   ├── MoleDesktopCore/           # 零 SwiftUI 依赖的领域模型、CLI 解析与文件系统安全核心库
│   │   ├── Models/                # SystemStatus、Clean、Software、Optimize、Disk 与各类 ExecutionPlan
│   │   └── Services/              # MoleCLI、MoleOutputParser、PathSafetyGuard (FileIdentitySnapshot)、
│   │                              # CleanService、SoftwareService、OptimizeService、DiskAnalyzerService、
│   │                              # WhitelistService、NativeSystemMetrics、PowerAssertionService
│   └── MoleDesktop/               # 原生 SwiftUI + AppKit 桌面主工作台与菜单栏应用
│       ├── DesignSystem/          # WorkbenchTheme、Typography、Chrome、Meters 与 SafetyBar 视觉令牌
│       ├── Shell/                 # 84pt CompactRailView、WorkbenchRootView 与 CommandPaletteOverlay
│       ├── State/                 # 按域隔离的 @Observable 状态仓（Telemetry、Storage、Software、KeepAwake）
│       └── Views/                 # Home、Storage、Software、Maintenance、Settings 与 MenuBarHUDView
├── Tests/
│   └── MoleDesktopTests/          # 52 项单元测试，覆盖输出解析、TOCTOU 防护、白名单迁移与执行计划
└── scripts/
    ├── build-app.sh               # Release 编译、图标封装与 Ad-hoc 代码签名脚本
    └── generate-icon.swift        # 程序化生成 macOS 圆角矩形 .icns 图标脚本
```

### 致谢与上游关系说明

MoleDesktop 以免费开源的 [**tw93/Mole**](https://github.com/tw93/Mole)（[mole.fit](https://mole.fit)）为核心驱动引擎，向原作者 [@tw93](https://github.com/tw93) 及社区贡献者致以诚挚谢意。本项目为社区独立维护的开源原生桌面工作台前端，与任何商业发行版无隶属关系。

关于 Mole Workbench（*Quiet Precision*）视觉与架构重构的新旧界面对比，请参阅 [`docs/assets/before-vs-after.jpg`](docs/assets/before-vs-after.jpg)。

### 开源协议

本项目遵循与上游 `tw93/Mole` 一致的 **[GNU General Public License v3.0 or later (`GPL-3.0-or-later`)](LICENSE)** 协议开源发布。
