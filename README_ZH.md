<div align="center">

<p>
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

<img src="docs/assets/app-icon.png" alt="MoleDesktop v1.2 曜石图标" width="112" height="112" />

# MoleDesktop v1.2

*「Meridian × Prism × Liquid Glass」—— 为免费开源的 Mole 引擎打造的 macOS 14+ 原生 SwiftUI 空间治理工作台与全能液态玻璃悬浮控制中心。内置引擎一行安装、iFan 级温控风扇调速、Tutti 风格无驱动多音频输出与分应用混音、OKLCH 动态多主题，以及废纸篓优先的文件系统安全护栏。*

<p>
  <img src="https://img.shields.io/badge/Version-v1.2.0-0D7A5F?style=flat-square" alt="Version v1.2.0" />
  <img src="https://img.shields.io/badge/macOS-14.0%2B-192127?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift_6-%26_C11_DSP-0D7A5F?style=flat-square&logo=swift&logoColor=white" alt="Swift 6 & C11 DSP" />
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-414E57?style=flat-square&logo=apple&logoColor=white" alt="Apple Silicon arm64" />
  <a href="https://github.com/tw93/Mole"><img src="https://img.shields.io/badge/内置引擎-tw93%2FMole-0E7490?style=flat-square&logo=github&logoColor=white" alt="内置引擎 tw93/Mole" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-536774?style=flat-square" alt="GPL-3.0-or-later" /></a>
</p>

<p>
  <a href="#零门槛快速安装">快速安装</a> &nbsp;·&nbsp;
  <a href="#v12-全新亮点">v1.2 亮点</a> &nbsp;·&nbsp;
  <a href="#全能液态玻璃悬浮控制中心">悬浮控制中心</a> &nbsp;·&nbsp;
  <a href="#核心工作区与界面画廊">工作区画廊</a> &nbsp;·&nbsp;
  <a href="#oklch-动态多主题矩阵">多主题矩阵</a> &nbsp;·&nbsp;
  <a href="#安全优先架构">安全架构</a> &nbsp;·&nbsp;
  <a href="#键盘快捷键">快捷键</a> &nbsp;·&nbsp;
  <a href="#模块架构与致谢">架构与致谢</a>
</p>

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/hero-home-light-zh.jpg" alt="MoleDesktop v1.2 总览工作台 — 浅色模式" />
    </td>
    <td width="50%">
      <img src="docs/assets/hero-home-dark-zh.jpg" alt="MoleDesktop v1.2 总览工作台 — 深色模式" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>总览 · 浅色模式（植物翡翠 × 微醺浸染）</strong> — 240° 子午健康弧、存储地平线与 8P+4E 分核负载</sub></td>
    <td align="center"><sub><strong>总览 · 深色模式（植物翡翠 × 微醺浸染）</strong> — 四阶明度阶梯深色画布，全套通过 WCAG AA/AAA 对比度校验</sub></td>
  </tr>
</table>

---

## 零门槛快速安装

**MoleDesktop v1.2.0 已在应用包内直接内置开源 [Mole CLI](https://github.com/tw93/Mole) 引擎（`GPL-3.0-or-later`）与预编译 Universal `mole-smc-helper` 风扇控制助手**，下载即用，**无需提前安装 Homebrew、Xcode Command Line Tools 或 `mole` 命令行**。若本机已通过 Homebrew 安装 `mole`，应用会自动优先调用系统版本。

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

1. 从 **[GitHub Releases](https://github.com/feeeeling/MoleDesktop/releases/tag/v1.2.0)** 下载 **`MoleDesktop-1.2.0-arm64.dmg`**（已内置开源 `mole` 引擎与 Universal SMC 风扇助手，开箱即用）。
2. *（可选）* 核验镜像 SHA-256 摘要：

   ```bash
   shasum -a 256 MoleDesktop-1.2.0-arm64.dmg
   # 预期输出：3bbf0f136dbc8744abc75ffc57f66b3a68742bb91618bfd365668e89c4ff042e
   ```

3. 双击挂载 `.dmg`，将 **`MoleDesktop.app`** 拖入右侧 **Applications** 文件夹即可。
4. **未公证开源软件首次启动提示**：在访达中对应用执行 **右键 → 打开**，或终端运行一次：

   ```bash
   xattr -dr com.apple.quarantine /Applications/MoleDesktop.app && open -a MoleDesktop
   ```

### 4. 从源码编译与测试

需安装 **macOS 14.0 (Sonoma)+** 与 Swift 5.10 / Swift 6 工具链（`xcode-select --install`）：

```bash
# 运行全部 100 项隔离单元测试（悬浮控制中心、温控曲线、CoreAudio DSP、48 套主题对比度、双语、TOCTOU 护栏与执行计划）
swift test -Xswiftc -warnings-as-errors

# 编译并打包签名 Release 应用（自动内置本地 Mole 引擎与 Universal mole-smc-helper）-> dist/MoleDesktop.app
APP_VERSION=1.2.0 BUILD_NUMBER=5 REQUIRE_BUNDLED_MOLE=1 ./scripts/build-app.sh

# 生成 Retina 拖拽式 DMG 与 SHA-256 -> dist/MoleDesktop-1.2.0-arm64.dmg
APP_VERSION=1.2.0 ./scripts/build-dmg.sh
```

---

## v1.2 全新亮点

1. **原生 macOS 26/27 Liquid Glass 默认悬浮控制中心**：默认采用原生液态玻璃承托 + 同心圆角轻透内卡（兼容经典毛玻璃与纯色外观回退），支持 **5 种菜单栏布局样式**（含紧凑三联模式）、悬停 `0.3s` 自动展开、左右空间自适应平滑展开以及设置页内实时仿真编排。
2. **硬件四环遥测、Top 进程安全强退与 iFan 级温控风扇调速**：CPU / 内存 / 磁盘 / 电池实时 90 点交互趋势曲线、系统核心进程加锁防误杀、Apple Silicon 多路温度传感器采集（CPU / GPU / SSD / 电池 / 机身）、**系统自动 / 全速最大 / 手动定速 / 自定义温控曲线** 四档控速（内置静音、均衡、激进预设），搭配严格白名单预编译 Universal（`arm64` + `x86_64`）SMC 助手，退出应用自动恢复系统原生温控。
3. **Tutti 风格无驱动多音频输出、按需分应用音量路由与防回声延迟对齐**：基于 CoreAudio 原生多设备聚合输出实现**零虚拟驱动**多音频同播（总控比例联动缩放 + 单设备独立滑杆/静音 + 设备热插拔容错 + 退出自动恢复原默认输出）；按需启用的 macOS 14.4+ **Process Tap** 搭配无锁零分配 **C11 实时 DSP 引擎（`CMoleAudioDSP`）**，支持 **0%–200% 软限幅分应用音量**、**分应用独立输出设备路由**与 **0–300 ms 防回声延迟对齐**（轻松消除有线音箱与蓝牙耳机同声回音）。
4. **系统三联控制与快捷操作网格**：整合音频、Wi-Fi、蓝牙（含外设电量与状态引导授权）与电池/电源管理，配合 **2–4 列自定义快捷操作网格**（屏幕常亮、系统唤醒、清洁屏幕、清洁键盘、夜览护眼、深色模式、立即锁屏、快速清理与两步确认清空废纸篓）。
5. **清理与总览细节打磨**：清理完成后呈现简洁单条中文回执、30+ 缓存分类完整汉化、父子分类体积口径严格守恒、系统权限拖拽式授权引导，并剔除不支持机型的无效图形占位。

---

## 全能液态玻璃悬浮控制中心

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/hud-liquid-glass-light.jpg" alt="MoleDesktop v1.2 液态玻璃悬浮控制中心 — 浅色壁纸" width="82%" />
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/hud-liquid-glass-dark.jpg" alt="MoleDesktop v1.2 液态玻璃悬浮控制中心 — 深色壁纸" width="82%" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>原生液态玻璃 · 浅色壁纸</strong> — 同心圆角轻透内卡、硬件四环遥测、快捷操作网格与系统三联控制</sub></td>
    <td align="center"><sub><strong>原生液态玻璃 · 深色壁纸</strong> — 自适应玻璃边缘高光与零眩光深色高可读对比</sub></td>
  </tr>
</table>

<table>
  <tr>
    <td width="34%" align="center" valign="top">
      <img src="docs/assets/hud-fan-thermal.jpg" alt="iFan 级温度传感器与自定义风扇曲线抽屉" />
    </td>
    <td width="66%" align="center" valign="top">
      <img src="docs/assets/hud-multi-audio.jpg" alt="Tutti 风格无驱动多音频输出与防回声延迟对齐" />
      <br /><br />
      <img src="docs/assets/hud-perapp-mixer.jpg" alt="按需分应用音量混音器（0–200% 软限幅）与独立输出路由" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>iFan 级温控风扇调速</strong> — 四档控速、分段自定义温控曲线、多路温度传感器与 Universal SMC 助手</sub></td>
    <td align="center"><sub><strong>无驱动多音频 &amp; 分应用混音</strong> — 多设备比例联动同播、0–300 ms 防回声延迟对齐与 0–200% 分应用路由</sub></td>
  </tr>
</table>

---

## 核心工作区与界面画廊

### 1. 总览（`⌘1`）与 清理（`⌘2`）

- **总览（`⌘1`）**：同屏呈现 **240° 子午健康弧**、严格守恒的 **存储地平线容量带**、Apple Silicon **8P+4E 分核负载柱**、统一内存井、4 联环境遥测条（磁盘读写 / 网络代理 / 电池电源 / 温度散热）、Top 5 活跃进程表与系统日常维护快照。
- **清理（`⌘2`）**：整合 **系统与应用缓存**、**安装包** 与 **项目构建产物** 三大透镜，覆盖 30+ 完整汉化分类、严格父子体积守恒、分类占比条、`~/` 智能路径折叠、清理后单条中文回执、右侧可折叠 **路径安全检查器（`⌘⌥I`）** 与底部毛玻璃 **安全收集托盘（SafeCollectorBar）**。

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

### 3. 内置主窗设置（`⌘,`）、菜单栏悬浮控制中心与命令面板（`⌘K`）

<table>
  <tr>
    <td width="64%">
      <img src="docs/assets/settings-native-light.jpg" alt="内置主窗设置 — 外观与主题首屏完整呈现" />
    </td>
    <td width="36%">
      <img src="docs/assets/menubar-hud-dark.jpg" alt="MoleDesktop v1.2 菜单栏悬浮控制中心深色模式" />
    </td>
  </tr>
  <tr>
    <td align="center"><sub><strong>内置主窗设置（⌘,）</strong> — 220pt 悬浮毛玻璃左侧岛、悬浮窗实时仿真编排与 6×4 多主题工作室</sub></td>
    <td align="center"><sub><strong>悬浮控制中心（深色）</strong> — 硬件四环遥测、温控风扇、快捷网格与系统三联控制</sub></td>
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
  <img src="docs/assets/themes-showcase.jpg" alt="MoleDesktop v1.2 四大动态主题实机矩阵" width="96%" />
  <br />
  <sub><strong>OKLCH 动态多主题矩阵</strong> — 北欧钴蓝·鲜明纯粹 · 暖金琥珀·柔雾护眼（含警告色相动态避让）· 暮色靛紫·微醺深色 · 纯粹水墨·单色深色</sub>
</div>

---

## 安全优先架构

MoleDesktop 将每一次文件系统、硬件温控与音频路由变更都视为受严格校验的可逆事务契约，而非脆弱的命令行拼接：

| 安全防线 | 底层工程机制 |
| :--- | :--- |
| **Dry-Run 只读预览先行** | 缓存、安装包、构建产物、应用卸载与系统维护均以只读扫描为唯一入口，核查阶段绝不修改磁盘文件。 |
| **Trash-First 废纸篓可恢复策略** | 常规清理、磁盘移除与应用卸载均调用 `FileManager.trashItem` 移入访达废纸篓；高危深度清理（`深度清理…`）隔离于次级菜单并配独立二次确认弹窗。 |
| **不可变执行计划（Immutable Plan）** | 点击提交时将当前勾选集合冻结为绑定扫描代次的值类型计划（`CleanExecutionPlan`、`UninstallExecutionPlan`、`MaintenanceExecutionPlan`），后台重扫或筛选词变化均不会污染待执行集合。 |
| **TOCTOU 文件身份冻结校验** | 扫描阶段为每个目标记录 `FileIdentitySnapshot`（设备号、inode、修改时间与文件类型）；移入废纸篓前由 `PathSafetyGuard` 逐项复核，拦截并发替换或软链重定向。 |
| **Fail-Closed 白名单保护** | 严格隔离「清理保护白名单 / 系统维护排除项 / 应用卸载保护白名单 / 项目构建扫描目录」，兼容 `~` 与 `$HOME` 规则，配置文件读取异常时默认熔断拦截。 |
| **D3 受保护目录下钻引导** | 选中 `~/Library`、`/System`、`~/.ssh` 等受保护父目录时呈现 `ProtectedDirectoryBanner`，禁用整夹移除并提供一键「进入子目录排查」与「在访达中显示」。 |
| **SMC 风扇键白名单 + 退出自动恢复温控** | 预编译 Universal `mole-smc-helper` 严格白名单限制仅允许操作风扇控制键（`F*Tg`、`F*Md`、`FS! `）并做转速边界校验；退出应用或重置时自动恢复 macOS 系统自动温控。 |
| **CoreAudio 零虚拟驱动 / 按需零打扰 / C11 零分配实时音频** | 多设备输出基于 CoreAudio 原生聚合设备、不装任何虚拟声卡驱动；分应用 Process Tap 默认休眠（启动零 TCC 弹窗），仅在手动开启后运行于无锁零分配 C11 DSP 引擎（`CMoleAudioDSP`），关闭或退出时全量卸载 Tap 并恢复原默认输出设备。 |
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
| <kbd>⌘</kbd> <kbd>W</kbd> | 主窗口 | 关闭主窗口并保持悬浮控制中心静默驻留 |
| 长按 <kbd>Esc</kbd>（`1.5s`）/ <kbd>⌘</kbd> <kbd>Q</kbd> / <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Esc</kbd> | 清洁屏幕模式 | 退出多屏黑屏锁定并恢复输入 |

---

## 模块架构与致谢

```text
MoleDesktop/
├── Package.swift                  # SwiftPM 清单（macOS 14+，CMoleAudioDSP + MoleDesktopCore + MoleDesktop + Tests）
├── Sources/
│   ├── CMoleAudioDSP/             # 无锁零分配 C11 实时音频 DSP 引擎（平滑增益、200% 软限幅、防回声延迟线）
│   ├── MoleDesktopCore/           # 纯 Swift 领域层：OKLCH 色彩引擎、双语辞典、CLI 解析、SMC/音频与 TOCTOU 安全核心
│   │   ├── Design/                # PrismColorEngine（6×4×3 OKLCH）、MonotoneSpline、PrismHoverRegistry 与 LocalizationStore
│   │   ├── Models/                # SystemStatus、HUDPreferences、AudioRouting、Clean、Software、Optimize、Disk 与不可变 ExecutionPlan
│   │   └── Services/              # MoleCLI、PathSafetyGuard、ThermalAndFanService（内置 mole-smc-helper 源码）、多音频/分应用路由、网络蓝牙与各核心服务
│   └── MoleDesktop/               # 原生 SwiftUI + AppKit 桌面工作台与液态玻璃悬浮控制中心
│       ├── DesignSystem/          # MeridianSurface、ThemeStore、WorkbenchChrome、PermissionDragGuide、Meters 与 SafeCollectorBar
│       ├── Shell/                 # MeridianTopBarView、WorkbenchRootView 与 CommandPaletteOverlay
│       ├── State/                 # 按域隔离的 @Observable 状态仓（Telemetry、HUDTelemetry、ThermalFan、AudioRouting、SystemControls、Storage、Software、KeepAwake）
│       └── Views/                 # 总览、清理、磁盘、应用、维护、内置主窗设置与 HUD/（液态玻璃悬浮控制中心及各功能抽屉）
├── Tests/
│   └── MoleDesktopTests/          # 100 项单元测试（悬浮控制中心、温控曲线、CoreAudio DSP、48 套配色对比度、双语、互斥悬停、卸载提权、TOCTOU 护栏与执行计划）
├── packaging/
│   └── homebrew/moledesktop.rb    # 官方 Homebrew Cask 配方
└── scripts/
    ├── install.sh                 # 零门槛一行安装脚本（自动 SHA-256 核验与清除隔离属性）
    ├── build-app.sh               # Release 编译、图标封装、内置 Mole CLI、Universal mole-smc-helper 与严格 Ad-hoc 签名
    ├── build-dmg.sh               # 拖拽式 Retina DMG 构建与 SHA-256 生成
    └── update-cask.sh             # Homebrew Cask 版本号与 SHA-256 自动同步脚本
```

### 致谢与上游关系说明

MoleDesktop 以免费开源的 [**tw93/Mole**](https://github.com/tw93/Mole)（[mole.fit](https://mole.fit)）为核心驱动引擎，向原作者 [@tw93](https://github.com/tw93) 及开源社区贡献者致以诚挚谢意。本项目为社区独立维护的开源原生桌面工作台，内置 GPL-3.0 协议的 Mole 引擎，与任何商业软件无隶属关系。

### 开源协议

本项目遵循与上游 `tw93/Mole` 一致的 **[GNU General Public License v3.0 or later (`GPL-3.0-or-later`)](LICENSE)** 开源发布。
