<div align="center">

<p>
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

<img src="docs/assets/app-icon.png" alt="MoleDesktop v1.1 曜石图标" width="112" height="112" />

# MoleDesktop v1.1

*「Meridian × Prism」—— 为免费开源的 Mole 引擎打造的 macOS 14+ 原生 SwiftUI 空间治理与系统养护工作台。内置引擎一行安装、OKLCH 6×4×3 动态多主题、零重启中英双语热切，以及废纸篓优先的文件系统安全护栏。*

<p>
  <img src="https://img.shields.io/badge/Version-v1.1.1-0D7A5F?style=flat-square" alt="Version v1.1.1" />
  <img src="https://img.shields.io/badge/macOS-14.0%2B-192127?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift_6-%26_SwiftUI-0D7A5F?style=flat-square&logo=swift&logoColor=white" alt="Swift 6 & SwiftUI" />
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-414E57?style=flat-square&logo=apple&logoColor=white" alt="Apple Silicon arm64" />
  <a href="https://github.com/tw93/Mole"><img src="https://img.shields.io/badge/内置引擎-tw93%2FMole-0E7490?style=flat-square&logo=github&logoColor=white" alt="内置引擎 tw93/Mole" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-536774?style=flat-square" alt="GPL-3.0-or-later" /></a>
</p>

<p>
  <a href="#零门槛快速安装">快速安装</a> &nbsp;·&nbsp;
  <a href="#v11-meridian--prism-全新亮点">v1.1 亮点</a> &nbsp;·&nbsp;
  <a href="#核心工作区与界面画廊">界面画廊</a> &nbsp;·&nbsp;
  <a href="#oklch-动态多主题矩阵">多主题矩阵</a> &nbsp;·&nbsp;
  <a href="#安全优先架构">安全架构</a> &nbsp;·&nbsp;
  <a href="#键盘快捷键">快捷键</a> &nbsp;·&nbsp;
  <a href="#模块架构与致谢">架构与致谢</a>
</p>

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/hero-home-light-zh.jpg" alt="MoleDesktop v1.1 总览工作台 — 浅色模式" />
    </td>
    <td width="50%">
      <img src="docs/assets/hero-home-dark-zh.jpg" alt="MoleDesktop v1.1 总览工作台 — 深色模式" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>总览 · 浅色模式（植物翡翠 × 微醺浸染）</strong> — 240° 子午健康弧、存储地平线与 8P+4E 分核负载</sub></td>
    <td align="center"><sub><strong>总览 · 深色模式（植物翡翠 × 微醺浸染）</strong> — 四阶明度阶梯深色画布，全套通过 WCAG AA/AAA 对比度校验</sub></td>
  </tr>
</table>

---

## 零门槛快速安装

**MoleDesktop v1.1.1 已在应用包内直接内置开源 [Mole CLI](https://github.com/tw93/Mole) 引擎**（`GPL-3.0-or-later`），下载即用，**无需提前安装 Homebrew 或 `mole` 命令行**。若本机已通过 Homebrew 安装 `mole`，应用会自动优先调用系统版本。

### 1. 一行一键安装（最推荐 · 免 Homebrew、免先装 `mole`、免手动 `xattr`）

```bash
curl -fsSL https://raw.githubusercontent.com/feeeeling/MoleDesktop/main/scripts/install.sh | bash
```

> 自动拉取最新 Apple Silicon 发行版、核验 SHA-256 摘要、静默挂载 `.dmg` 写入 `/Applications` 并自动清除 macOS 隔离属性。可追加 `--dry-run` 提前预览安装步骤。

### 2. Homebrew Cask（一行安装 & 自动更新）

```bash
brew install --cask feeeeling/tap/moledesktop
```

### 3. 标准拖拽式 `.dmg` 安装镜像

1. 从 **GitHub Releases** 下载 **`MoleDesktop-1.1.1-arm64.dmg`**（已内置开源 `mole` 引擎，开箱即用）。
2. *（可选）* 核验镜像 SHA-256 摘要：

   ```bash
   shasum -a 256 MoleDesktop-1.1.1-arm64.dmg
   # 预期输出：8776656e8b22916688ca2798b744660f70cb63398218b79bde45412ad5bb9d4f
   ```

3. 双击挂载 `.dmg`，将 **`MoleDesktop.app`** 拖入右侧 **Applications** 文件夹即可。
4. **未公证开源软件首次启动提示**：在访达中对应用执行 **右键 → 打开**，或终端运行一次：

   ```bash
   xattr -dr com.apple.quarantine /Applications/MoleDesktop.app && open -a MoleDesktop
   ```

### 4. 从源码编译与测试

需安装 **macOS 14.0 (Sonoma)+** 与 Swift 5.10 / Swift 6 工具链（`xcode-select --install`）：

```bash
# 运行全部 72 项隔离单元测试（48 套主题对比度、双语辞典、互斥悬停、卸载提权、TOCTOU 护栏与执行计划）
swift test

# 编译并打包签名 Release 应用（自动内置本地 Mole 引擎）-> dist/MoleDesktop.app
APP_VERSION=1.1.1 ./scripts/build-app.sh

# 生成 Retina 拖拽式 DMG 与 SHA-256 -> dist/MoleDesktop-1.1.1-arm64.dmg
APP_VERSION=1.1.1 ./scripts/build-dmg.sh
```

---

## v1.1「Meridian × Prism」全新亮点

- **去侧栏化无缝悬浮顶栏**：彻底取消笨重左侧栏与切穿窗口边缘的硬直线，采用融入画布的 `52pt` 悬浮毛玻璃五段胶囊轨（`总览 / 清理 / 磁盘 / 应用 / 维护`），将 `1120 × 740` 整幅宽阔画布 100% 释放给数据与操作。
- **全站零布局跳动与 macOS 27 原生对齐**：全面消除交互悬停与切换时的微位移抖动，内置基于 AppKit 的单活互斥悬停引擎（`PrismHoverRegistry`），并将 macOS 27 窗口左上角红绿灯精准对齐至 `52pt` 顶栏中轴线。
- **OKLCH 感知空间动态多主题（`6 × 4 × 3`）**：汲取 FlClash `prism_ui` 光学层次纪律，内置 **6 套博物志种子色**（植物翡翠、北欧钴蓝、暖金琥珀、深海青玉、暮色靛紫、玫瑰赤陶）、**4 种风格气质**（微醺浸染、鲜明纯粹、柔雾护眼、纯粹水墨）与 **跟随系统 / 浅色 / 深色** 模式；48 套配色 100% 通过单元测试 WCAG AA/AAA 对比度与琥珀警告色相避让校验。
- **零重启原生中英双语热切**：在设置或 `⌘K` 命令面板内随时切换「跟随系统 / 简体中文 / English」，主窗口、设置页、菜单栏 HUD 与命令面板瞬间同步生效，无需重启。
- **内置一体化主窗设置（`⌘,` / `⌘6`）**：告别局促的独立弹出小窗口！设置直接内嵌于宽敞的 `1120 × 740` 主工作台内（左侧 `220pt` 独立圆角毛玻璃导航浮岛 + 右侧舒展分组卡片），切换任意主题色或语言时头顶主顶栏与全窗所见即所得实时变色。
- **双层同心太阳环 + 矩形树图**：磁盘空间分析升级为双层同心交互式太阳环（内环一级目录 + 外环实时子项展开），并可一键切换六阶恒定墨色矩形树图。
- **极简曜石 & 白瓷光学图标**：呼应界面 240° 子午健康弧的精密光学旋钮语言，并支持在设置中一键实时切换「曜石翡翠环 / 温润白瓷盘」外观。

---

## 核心工作区与界面画廊

### 1. 总览（`⌘1`）与 清理（`⌘2`）

- **总览（`⌘1`）**：同屏呈现 **240° 子午健康弧**、严格守恒的 **存储地平线容量带**、Apple Silicon **8P+4E 分核负载柱**、统一内存井、4 联环境遥测条（磁盘读写 / 网络代理 / 电池电源 / 温度散热）、Top 5 活跃进程表与系统日常维护快照。
- **清理（`⌘2`）**：整合 **系统与应用缓存**、**安装包** 与 **项目构建产物** 三大透镜，配备分类占比条、`~/` 智能路径折叠、右侧可折叠 **路径安全检查器（`⌘⌥I`）** 与底部毛玻璃 **安全收集托盘（SafeCollectorBar）**。

### 2. 磁盘（`⌘3`）、应用（`⌘4`）与 维护（`⌘5`）

- **磁盘（`⌘3`）**：双层同心太阳环 / 矩形树图双视图，搭配目录面包屑、快捷预设入口、占比排行列表以及针对 `~/Library` / SIP 路径的 D3 受保护目录安全下钻引导。
- **应用（`⌘4`）**：标志性 `12pt` **应用本体 vs 资源库残留** 双色比例尺，关联路径严格划分为「精确匹配 / 共享容器 / 名称推测」三档（默认仅勾选精确匹配），上方清晰区分勾选预设（`全选本体与残留` / `仅勾选残留项`），下方由统一安全托盘执行；另附 **启动项雷达** 自动置顶排查孤儿 `LaunchAgents`。
- **维护（`⌘5`）**：纯中文自然语言呈现只读健康诊断（DNS 缓存、LaunchServices 注册表、访达缩略图、Spotlight 索引与系统数据库紧缩），检测到 **邮件 / Safari / 信息** 运行时自动延后数据库任务防止写入锁冲突。

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/storage-caches-light.jpg" alt="清理工作区 — 缓存预检与右侧路径安全详情" />
    </td>
    <td width="50%">
      <img src="docs/assets/storage-diskmap-light.jpg" alt="磁盘工作区 — 双层同心太阳环与 D3 受保护目录指引" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>清理（⌘2）</strong> — 分类占比条、~/ 路径折叠与悬浮安全收集托盘</sub></td>
    <td align="center"><sub><strong>磁盘（⌘3）</strong> — 双层同心太阳环与 D3 受保护目录安全下钻引导</sub></td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/assets/software-uninstall-light.jpg" alt="应用工作区 — 本体与资源库残留双色比例尺" />
    </td>
    <td width="50%">
      <img src="docs/assets/maintenance-light.jpg" alt="维护工作区 — 只读诊断与运行中数据库应用锁延后" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>应用（⌘4）</strong> — 本体/残留双色比例尺与三档置信度勾选清单</sub></td>
    <td align="center"><sub><strong>维护（⌘5）</strong> — 自然语言诊断清单与邮件/Safari/信息锁自动延后</sub></td>
  </tr>
</table>

### 3. 内置主窗设置（`⌘,`）、菜单栏 HUD 与命令面板（`⌘K`）

<table>
  <tr>
    <td width="64%">
      <img src="docs/assets/settings-native-light.jpg" alt="内置主窗设置 — 外观与主题首屏完整呈现" />
    </td>
    <td width="36%">
      <img src="docs/assets/menubar-hud-dark.jpg" alt="菜单栏 HUD 深色模式" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>内置主窗设置（⌘,）</strong> — 220pt 悬浮毛玻璃左侧岛、实时微缩预览与 6×4 多主题工作室</sub></td>
    <td align="center"><sub><strong>菜单栏 HUD</strong> — 实时三项遥测、定时屏幕常亮与多屏清洁模式</sub></td>
  </tr>
</table>

<div align="center">
  <img src="docs/assets/command-palette-dark.jpg" alt="⌘K 命令面板浮层" width="84%" />
  <br />
  <sub><strong>命令面板（⌘K）</strong> — 毛玻璃键盘优先导航、一键切换双语与快捷扫描调度</sub>
</div>

---

## OKLCH 动态多主题矩阵

<div align="center">
  <img src="docs/assets/themes-showcase.jpg" alt="MoleDesktop v1.1 四大动态主题实机矩阵" width="96%" />
  <br />
  <sub><strong>OKLCH 动态多主题矩阵</strong> — 北欧钴蓝·鲜明纯粹 · 暖金琥珀·柔雾护眼（含警告色相动态避让）· 暮色靛紫·微醺深色 · 纯粹水墨·单色深色</sub>
</div>

---

## 安全优先架构

MoleDesktop 将每一次文件系统变更视为受严格校验的事务契约，而非脆弱的命令行拼接：

| 安全防线 | 底层工程机制 |
| :--- | :--- |
| **Dry-Run 只读预览先行** | 缓存、安装包、构建产物、应用卸载与系统维护均以只读扫描为唯一入口，核查阶段绝不修改磁盘文件。 |
| **Trash-First 废纸篓可恢复策略** | 常规清理、磁盘移除与应用卸载均调用 `FileManager.trashItem` 移入访达废纸篓；高危深度清理（`深度清理…`）隔离于次级菜单并配独立二次确认弹窗。 |
| **不可变执行计划（Immutable Plan）** | 点击提交时将当前勾选集合冻结为绑定扫描代次的值类型计划（`CleanExecutionPlan`、`UninstallExecutionPlan`、`MaintenanceExecutionPlan`），后台重扫或筛选词变化均不会污染待执行集合。 |
| **TOCTOU 文件身份冻结校验** | 扫描阶段为每个目标记录 `FileIdentitySnapshot`（设备号、inode、修改时间与文件类型）；移入废纸篓前由 `PathSafetyGuard` 逐项复核，拦截并发替换或软链重定向。 |
| **Fail-Closed 白名单保护** | 严格隔离「清理保护白名单 / 系统维护排除项 / 应用卸载保护白名单 / 项目构建扫描目录」，兼容 `~` 与 `$HOME` 规则，配置文件读取异常时默认熔断拦截。 |
| **D3 受保护目录下钻引导** | 选中 `~/Library`、`/System`、`~/.ssh` 等受保护父目录时呈现 `ProtectedDirectoryBanner`，禁用整夹移除并提供一键「进入子目录排查」与「在访达中显示」。 |
| **Clean Screen 三重逃生通道** | 全屏黑屏与键鼠清洁锁定期间始终保障三条独立退出路径：**长按 `Esc` 1.5 秒**、**`⌘Q`** 或 **`⌃⌥Esc`**，应用退出时自动释放所有电源断言。 |

---

## 键盘快捷键

| 快捷键 | 作用域 | 功能说明 |
| :--- | :--- | :--- |
| <kbd>⌘</kbd> <kbd>1</kbd> | 全局 | 切换至 **总览（Overview）** |
| <kbd>⌘</kbd> <kbd>2</kbd> | 全局 | 切换至 **清理 · 系统与应用缓存（Clean）** |
| <kbd>⌘</kbd> <kbd>3</kbd> | 全局 | 切换至 **磁盘 · 太阳环与树图（Disk）** |
| <kbd>⌘</kbd> <kbd>4</kbd> | 全局 | 切换至 **应用 · 已装软件与残留（Apps）** |
| <kbd>⌘</kbd> <kbd>5</kbd> | 全局 | 切换至 **维护 · 系统健康诊断（Care）** |
| <kbd>⌘</kbd> <kbd>,</kbd> 或 <kbd>⌘</kbd> <kbd>6</kbd> | 全局 | 打开主窗内置 **设置**（按 <kbd>Esc</kbd> 或再点齿轮立即返回工作台） |
| <kbd>⌘</kbd> <kbd>K</kbd> | 主工作台 | 呼出 / 收起 **命令面板（Command Palette）** |
| <kbd>⌘</kbd> <kbd>⌥</kbd> <kbd>I</kbd> | 主工作台 | 展开 / 折叠右侧 **详情检查器（Inspector）** |
| <kbd>⌘</kbd> <kbd>F</kbd> | 当前列表 | 聚焦当前页面搜索筛选框 |
| <kbd>⌘</kbd> <kbd>R</kbd> | 当前工作区 | 刷新或重新扫描当前工作区 |
| <kbd>⌘</kbd> <kbd>W</kbd> | 主窗口 | 关闭主窗口并保持菜单栏 HUD 静默驻留 |
| 长按 <kbd>Esc</kbd>（`1.5s`）/ <kbd>⌘</kbd> <kbd>Q</kbd> / <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Esc</kbd> | 清洁屏幕模式 | 退出多屏黑屏锁定并恢复输入 |

---

## 模块架构与致谢

```text
MoleDesktop/
├── Package.swift                  # SwiftPM 清单（macOS 14+，MoleDesktopCore + MoleDesktop + Tests）
├── Sources/
│   ├── MoleDesktopCore/           # 纯 Swift 领域层：OKLCH 色彩引擎、双语辞典、CLI 解析与 TOCTOU 安全核心
│   │   ├── Design/                # PrismColorEngine（6×4×3 OKLCH）与 LocalizationStore（中英双语）
│   │   ├── Models/                # SystemStatus、Clean、Software、Optimize、Disk 与不可变 ExecutionPlan
│   │   └── Services/              # MoleCLI、PathSafetyGuard、PathFormatting 与各核心服务
│   └── MoleDesktop/               # 原生 SwiftUI + AppKit 桌面工作台与菜单栏 HUD
│       ├── DesignSystem/          # MeridianSurface、ThemeStore、WorkbenchChrome、Meters 与 SafeCollectorBar
│       ├── Shell/                 # MeridianTopBarView、WorkbenchRootView 与 CommandPaletteOverlay
│       ├── State/                 # 按域隔离的 @Observable 状态仓（Telemetry、Storage、Software、KeepAwake）
│       └── Views/                 # 总览、清理、磁盘、应用、维护、内置主窗设置与菜单栏 HUD
├── Tests/
│   └── MoleDesktopTests/          # 72 项单元测试（48 套配色对比度、双语、互斥悬停、卸载提权、TOCTOU 护栏与执行计划）
├── packaging/
│   └── homebrew/moledesktop.rb    # 官方 Homebrew Cask 配方
└── scripts/
    ├── install.sh                 # 零门槛一行安装脚本（自动 SHA-256 核验与清除隔离属性）
    ├── build-app.sh               # Release 编译、图标封装、内置 Mole CLI 引擎与严格 Ad-hoc 签名
    ├── build-dmg.sh               # 拖拽式 Retina DMG 构建与 SHA-256 生成
    └── update-cask.sh             # Homebrew Cask 版本号与 SHA-256 自动同步脚本
```

### 致谢与上游关系说明

MoleDesktop 以免费开源的 [**tw93/Mole**](https://github.com/tw93/Mole)（[mole.fit](https://mole.fit)）为核心驱动引擎，向原作者 [@tw93](https://github.com/tw93) 及开源社区贡献者致以诚挚谢意。本项目为社区独立维护的开源原生桌面工作台，内置 GPL-3.0 协议的 Mole 引擎，与任何商业软件无隶属关系。

### 开源协议

本项目遵循与上游 `tw93/Mole` 一致的 **[GNU General Public License v3.0 or later (`GPL-3.0-or-later`)](LICENSE)** 开源发布。
