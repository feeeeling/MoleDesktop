import Foundation
import Observation
import SwiftUI

// MARK: - Language Preference & Resolution

public enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }
}

public enum ResolvedLanguage: String, Sendable, Equatable {
    case zhHans
    case en

    public var locale: Locale {
        switch self {
        case .zhHans: return Locale(identifier: "zh-Hans")
        case .en: return Locale(identifier: "en_US")
        }
    }

    public static func resolve(
        from preference: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> ResolvedLanguage {
        switch preference {
        case .zhHans:
            return .zhHans
        case .en:
            return .en
        case .system:
            guard let primary = preferredLanguages.first?.lowercased() else { return .en }
            return primary.hasPrefix("zh") ? .zhHans : .en
        }
    }
}

// MARK: - Reactive Zero-Dependency LocalizationStore

@Observable
@MainActor
public final class LocalizationStore {
    public static let storageKey = "mole.v2.appLanguage"

    @ObservationIgnored private let defaults: UserDefaults

    public var preference: AppLanguage {
        didSet {
            defaults.set(preference.rawValue, forKey: Self.storageKey)
            resolved = ResolvedLanguage.resolve(from: preference)
        }
    }

    public private(set) var resolved: ResolvedLanguage

    public var isChinese: Bool { resolved == .zhHans }

    public init(defaults: UserDefaults = .standard, preferredLanguages: [String]? = nil) {
        self.defaults = defaults
        let raw = defaults.string(forKey: Self.storageKey) ?? AppLanguage.system.rawValue
        let pref = AppLanguage(rawValue: raw) ?? .system
        self.preference = pref
        self.resolved = ResolvedLanguage.resolve(
            from: pref,
            preferredLanguages: preferredLanguages ?? Locale.preferredLanguages
        )
    }

    public func refreshSystemLocaleIfNeeded(preferredLanguages: [String] = Locale.preferredLanguages) {
        if preference == .system {
            resolved = ResolvedLanguage.resolve(from: .system, preferredLanguages: preferredLanguages)
        }
    }

    @inline(__always)
    public func tr(_ zh: String, _ en: String) -> String {
        resolved == .zhHans ? zh : en
    }

    /// Formats count-aware English plural vs natural Chinese phrase.
    public func count(_ n: Int, zhUnit: String, enSingular: String, enPlural: String? = nil) -> String {
        let formatted = ByteFormatting.formatCount(n)
        if isChinese {
            return "\(formatted) \(zhUnit)"
        }
        let plural = enPlural ?? (enSingular + "s")
        return "\(formatted) \(n == 1 ? enSingular : plural)"
    }
}

// MARK: - Authoritative Bilingual Dictionary (Spec §5.2)

public enum L10n {
    // MARK: (1) Top Navigation & Global Chrome

    public static func navOverview(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "总览" : "Overview" }
    public static func navClean(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "清理" : "Clean" }
    public static func navDisk(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "磁盘" : "Disk" }
    public static func navApps(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "应用" : "Apps" }
    public static func navCare(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "维护" : "Care" }
    public static func menuNavigate(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "导航" : "Navigate" }
    public static func settingsEllipsis(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "设置…" : "Settings…" }
    public static func commandPaletteEllipsis(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "命令面板…" : "Command Palette…" }
    public static func showInspector(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "显示详情栏" : "Show Inspector" }
    public static func hideInspector(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "隐藏详情栏" : "Hide Inspector" }
    public static func filterCurrentList(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "筛选当前列表" : "Filter Current List" }
    public static func refresh(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "刷新" : "Refresh" }
    public static func rescan(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "重新扫描" : "Rescan" }
    public static func cancel(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "取消" : "Cancel" }
    public static func done(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "完成" : "Done" }
    public static func retry(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "重试" : "Retry" }
    public static func close(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "关闭" : "Close" }
    public static func revealInFinder(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "在访达中显示" : "Reveal in Finder" }
    public static func copyPath(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "复制路径" : "Copy Path" }
    public static func copied(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "已复制" : "Copied" }

    // MARK: (2) Theme Seeds, Styles, Appearance & Languages

    public static func seedName(_ seed: MeridianThemeSeed, _ lang: ResolvedLanguage) -> String {
        switch seed {
        case .emerald: return lang == .zhHans ? "植物翡翠" : "Botanical Emerald"
        case .cobalt: return lang == .zhHans ? "北欧钴蓝" : "Nordic Cobalt"
        case .amber: return lang == .zhHans ? "暖金琥珀" : "Warm Amber"
        case .teal: return lang == .zhHans ? "深海青玉" : "Deep Sea Teal"
        case .indigo: return lang == .zhHans ? "暮色靛紫" : "Twilight Indigo"
        case .terracotta: return lang == .zhHans ? "玫瑰赤陶" : "Rose Terracotta"
        }
    }

    public static func styleName(_ style: PrismColorStyle, _ lang: ResolvedLanguage) -> String {
        switch style {
        case .tinted: return lang == .zhHans ? "微醺浸染" : "Tinted"
        case .vivid: return lang == .zhHans ? "鲜明纯粹" : "Vivid"
        case .soft: return lang == .zhHans ? "柔雾护眼" : "Soft"
        case .monochrome: return lang == .zhHans ? "纯粹水墨" : "Monochrome"
        }
    }

    public static func styleSubtitle(_ style: PrismColorStyle, _ lang: ResolvedLanguage) -> String {
        switch style {
        case .tinted: return lang == .zhHans ? "画布柔和主题氛围色" : "Soft ambient hue on surfaces"
        case .vivid: return lang == .zhHans ? "温润暖纸高反差" : "Crisp accent on warm paper"
        case .soft: return lang == .zhHans ? "低饱和舒缓护眼色调" : "Muted eye-care tones"
        case .monochrome: return lang == .zhHans ? "极简黑白水墨灰阶" : "Pure ink & paper grayscale"
        }
    }

    public static func appearanceName(_ mode: AppAppearanceMode, _ lang: ResolvedLanguage) -> String {
        switch mode {
        case .system: return lang == .zhHans ? "跟随系统" : "Auto"
        case .light: return lang == .zhHans ? "浅色" : "Light"
        case .dark: return lang == .zhHans ? "深色" : "Dark"
        }
    }

    public static func languageName(_ pref: AppLanguage, _ lang: ResolvedLanguage) -> String {
        switch pref {
        case .system: return lang == .zhHans ? "跟随系统" : "Follow System"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    public static func iconVariantName(_ variant: AppIconVariant, _ lang: ResolvedLanguage) -> String {
        switch variant {
        case .obsidian: return lang == .zhHans ? "曜石翡翠环" : "Obsidian Emerald"
        case .porcelain: return lang == .zhHans ? "温润白瓷盘" : "Warm Porcelain"
        }
    }

    // MARK: (3) Engine Source & Menu Bar Style

    public static func engineSourceLabel(_ source: MoleEngineSource, _ lang: ResolvedLanguage) -> String {
        switch source {
        case .system: return lang == .zhHans ? "系统引擎（Homebrew / PATH）" : "System CLI (Homebrew / PATH)"
        case .bundled: return lang == .zhHans ? "应用内置引擎" : "Bundled Engine"
        case .unavailable: return lang == .zhHans ? "未检测到可用引擎" : "Engine Unavailable"
        }
    }

    public static func menuBarStyleLabel(_ style: MenuBarMetricStyle, _ lang: ResolvedLanguage) -> String {
        switch style {
        case .compactAll: return lang == .zhHans ? "紧凑全量（CPU · 内存 · 磁盘）" : "Compact All (CPU · RAM · Disk)"
        case .diskFree: return lang == .zhHans ? "仅剩余磁盘" : "Disk Free Only"
        case .cpuAndMemory: return lang == .zhHans ? "处理器与内存" : "CPU & Memory"
        case .iconOnly: return lang == .zhHans ? "仅显示图标" : "Icon Only"
        }
    }

    public static func smartStatus(_ raw: String, _ lang: ResolvedLanguage) -> String {
        guard lang == .zhHans else { return raw }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "verified", "ok", "passed": return "校验正常"
        case "failing", "failed": return "异常告警"
        case "not supported", "unsupported": return "不支持"
        default: return raw
        }
    }

    public static func sipStatus(_ raw: String, _ lang: ResolvedLanguage) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard lang == .zhHans else { return trimmed.isEmpty ? "Unknown" : trimmed }
        switch trimmed.lowercased() {
        case "enabled": return "已启用"
        case "disabled": return "未启用"
        case "unknown", "": return "未知"
        default: return trimmed
        }
    }

    public static func cpuModel(_ raw: String, _ lang: ResolvedLanguage) -> String {
        guard lang == .zhHans else { return raw }
        var out = raw
        out = out.replacingOccurrences(of: #"(?i)(\d+)\s*-?\s*core\s+CPU"#, with: "$1 核 CPU", options: .regularExpression)
        out = out.replacingOccurrences(of: #"(?i)(\d+)\s*-?\s*core\s+GPU"#, with: "$1 核 GPU", options: .regularExpression)
        return out
    }

    public static func databaseAppName(_ app: RunningAppDescriptor, _ lang: ResolvedLanguage) -> String {
        let lowerID = app.bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerName = app.displayName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowerID == "com.apple.mail" || lowerName == "mail" {
            return lang == .zhHans ? "邮件" : "Mail"
        }
        if lowerID == "com.apple.safari" || lowerName == "safari" {
            return "Safari"
        }
        if lowerID == "com.apple.mobilesms" || lowerName == "messages" {
            return lang == .zhHans ? "信息" : "Messages"
        }
        return app.displayName
    }

    // MARK: (4) Protected Path Guidance Localization

    public static func protectionTitle(_ guidance: ProtectedPathGuidance, _ lang: ResolvedLanguage) -> String {
        guard let kind = guidance.kind else {
            return lang == .zhHans ? "可移至废纸篓" : "Eligible for Trash"
        }
        switch kind {
        case .macOSSystem: return lang == .zhHans ? "受保护的 macOS 系统目录" : "Protected macOS System Folder"
        case .libraryRoot: return lang == .zhHans ? "受保护的资源库根目录" : "Protected Library Root"
        case .personalFolderRoot: return lang == .zhHans ? "受保护的个人主文件夹" : "Protected Personal Folder"
        case .applicationsRoot: return lang == .zhHans ? "受保护的应用程序目录" : "Protected Applications Folder"
        case .securityCredentials: return lang == .zhHans ? "受保护的安全密钥目录" : "Protected Security Credentials"
        case .filesystemRoot: return lang == .zhHans ? "受保护的根目录" : "Protected Root Directory"
        case .containerRoot: return lang == .zhHans ? "受保护的应用容器根目录" : "Protected App Containers Root"
        case .alreadyInTrash: return lang == .zhHans ? "已位于废纸篓中" : "Already in Trash"
        case .whitelistedRule: return lang == .zhHans ? "受自定义白名单保护" : "Protected by Whitelist Rule"
        case .invalidPath: return lang == .zhHans ? "无效路径" : "Invalid Path"
        }
    }

    public static func protectionReason(_ guidance: ProtectedPathGuidance, _ lang: ResolvedLanguage) -> String {
        guard let kind = guidance.kind else {
            return lang == .zhHans
                ? "位于系统与个人根目录保护边界之外，可安全移至废纸篓。"
                : "Outside protected system and personal root folders."
        }
        switch kind {
        case .macOSSystem:
            return lang == .zhHans ? "操作系统核心文件，禁止移除。" : "Required by macOS and cannot be removed."
        case .libraryRoot:
            return lang == .zhHans
                ? "请双击进入 Caches、Logs 或 Developer 排查具体子项，不可整包删除。"
                : "Drill down into Caches, Logs, or Developer to inspect individual items."
        case .personalFolderRoot:
            return lang == .zhHans
                ? "桌面、文稿与下载不可整夹删除，请进入内部选择具体大文件。"
                : "Desktop, Documents, and Downloads cannot be trashed as a whole. Drill down to select individual files."
        case .applicationsRoot:
            return lang == .zhHans
                ? "请进入子项或前往「应用」页安全卸载软件及残留。"
                : "Open the Apps tab to cleanly uninstall applications and their leftovers."
        case .securityCredentials:
            return lang == .zhHans
                ? "SSH 与 GPG 密钥已锁定，防止认证凭据意外丢失。"
                : "SSH and GPG key directories are locked to protect credentials."
        case .filesystemRoot:
            return lang == .zhHans
                ? "系统或用户主目录根目录不可移除，请进入子目录检查具体占用。"
                : "System or Home root directory cannot be removed. Drill into subdirectories."
        case .containerRoot:
            return lang == .zhHans
                ? "沙盒容器根目录不可整夹删除，请前往「应用」页按单个软件安全清理。"
                : "App sandbox containers root cannot be removed as a whole. Use Apps to clean per app."
        case .alreadyInTrash:
            return lang == .zhHans
                ? "该项目已经位于 macOS 废纸篓中。"
                : "This item is already inside macOS Trash."
        case .whitelistedRule:
            return lang == .zhHans
                ? "已命中自定义清理保护白名单规则，可在「设置 ▸ 安全与扫描」中调整。"
                : "Matched your custom protection whitelist rule; adjustable in Settings ▸ Safety & Scan."
        case .invalidPath:
            return lang == .zhHans ? "路径格式无效，无法执行清理操作。" : "Path could not be validated."
        }
    }

    // MARK: (5) Applications: 11 Leftover Kinds & Match Confidence

    public static func leftoverKindLabel(_ kind: LeftoverKind, _ lang: ResolvedLanguage) -> String {
        switch kind {
        case .appBundle: return lang == .zhHans ? "应用本体" : "Application Bundle"
        case .caches: return lang == .zhHans ? "缓存" : "Caches"
        case .preferences: return lang == .zhHans ? "偏好设置" : "Preferences"
        case .applicationSupport: return lang == .zhHans ? "应用支持文件" : "Application Support"
        case .containers: return lang == .zhHans ? "沙盒容器" : "Containers"
        case .groupContainers: return lang == .zhHans ? "群组共享容器" : "Group Containers"
        case .savedState: return lang == .zhHans ? "窗口保存状态" : "Saved State"
        case .logs: return lang == .zhHans ? "日志" : "Logs"
        case .webKit: return lang == .zhHans ? "网页与网络存储" : "WebKit & HTTP Storage"
        case .launchAgents: return lang == .zhHans ? "后台启动项" : "Launch Agents"
        case .other: return lang == .zhHans ? "其他关联数据" : "Other Data"
        }
    }

    public static func confidenceLabel(_ confidence: LeftoverMatchConfidence, _ lang: ResolvedLanguage) -> String {
        switch confidence {
        case .exact: return lang == .zhHans ? "精确匹配" : "Exact Match"
        case .sharedOrGroup: return lang == .zhHans ? "共享容器" : "Shared Container"
        case .heuristic: return lang == .zhHans ? "名称推测" : "Heuristic Match"
        }
    }

    public static func launchAgentStatusLabel(_ status: LaunchAgentBinaryStatus, _ lang: ResolvedLanguage) -> String {
        switch status {
        case .verified: return lang == .zhHans ? "正常有效" : "Verified"
        case .missing: return lang == .zhHans ? "残留孤儿项" : "Orphaned (Missing)"
        case .notExecutable: return lang == .zhHans ? "不可执行" : "Not Executable"
        case .unknown: return lang == .zhHans ? "指向不明" : "Unknown Target"
        case .unreadable: return lang == .zhHans ? "配置无法读取" : "Unreadable Plist"
        }
    }

    // MARK: (6) Care / Maintenance: 19 Canonical Action IDs & Outcomes

    public static func optimizeOutcomeLabel(_ outcome: OptimizeOutcome, _ lang: ResolvedLanguage) -> String {
        switch outcome {
        case .wouldApply: return lang == .zhHans ? "可执行" : "Ready"
        case .applied: return lang == .zhHans ? "已完成" : "Applied"
        case .healthy: return lang == .zhHans ? "状态健康" : "Healthy"
        case .skipped: return lang == .zhHans ? "已跳过" : "Skipped"
        case .attention: return lang == .zhHans ? "需留意" : "Needs Attention"
        case .unavailable: return lang == .zhHans ? "当前不可用" : "Unavailable"
        case .failed: return lang == .zhHans ? "执行失败" : "Failed"
        }
    }

    public static func optimizeTaskTitle(actionID: String, fallback: String, _ lang: ResolvedLanguage) -> String {
        let key = actionID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "cache_refresh":
            return lang == .zhHans ? "访达与快速预览缓存刷新" : "Finder & QuickLook Cache Refresh"
        case "saved_state_cleanup":
            return lang == .zhHans ? "应用过期窗口状态清理" : "Expired App Saved State Cleanup"
        case "fix_broken_configs":
            return lang == .zhHans ? "损坏偏好设置与启动服务修复" : "Broken Config & LaunchServices Repair"
        case "network_optimization":
            return lang == .zhHans ? "DNS 与网络缓存刷新" : "DNS & Network Cache Refresh"
        case "sqlite_vacuum":
            return lang == .zhHans ? "系统应用数据库紧缩加速（邮件 / Safari / 信息）" : "App Database Compaction (Mail / Safari / Messages)"
        case "prevent_network_dsstore":
            return lang == .zhHans ? "禁止在网络共享盘生成 .DS_Store" : "Prevent .DS_Store on Network Volumes"
        case "legacy_overrides_audit":
            return lang == .zhHans ? "旧版系统覆盖规则检查" : "Legacy System Overrides Audit"
        case "network_stack_optimize":
            return lang == .zhHans ? "网络协议栈状态刷新" : "Network Stack Refresh"
        case "disk_permissions_repair":
            return lang == .zhHans ? "用户目录权限修复" : "User Directory Permissions Repair"
        case "spotlight_index_optimize":
            return lang == .zhHans ? "聚焦（Spotlight）索引状态检查" : "Spotlight Index Health Check"
        case "spotlight_orphan_rules_cleanup":
            return lang == .zhHans ? "聚焦残留排除规则清理" : "Spotlight Orphan Rules Cleanup"
        case "periodic_maintenance":
            return lang == .zhHans ? "macOS 定期维护脚本检查" : "Periodic Maintenance Audit"
        case "shared_file_list_repair":
            return lang == .zhHans ? "最近使用项目列表修复" : "Shared Recent File Lists Repair"
        case "disk_verify":
            return lang == .zhHans ? "磁盘卷与字体缓存健康校验" : "Disk Volume & Font Health Verification"
        case "login_items_audit":
            return lang == .zhHans ? "登录启动项健康检查" : "Login Items Audit"
        case "quarantine_cleanup":
            return lang == .zhHans ? "下载隔离历史记录数据库瘦身" : "Download Quarantine Database Cleanup"
        case "launch_agents_cleanup":
            return lang == .zhHans ? "后台启动代理一致性检查" : "Launch Agents Consistency Check"
        case "notification_cleanup":
            return lang == .zhHans ? "过期通知中心缓存清理" : "Notification Center Cache Cleanup"
        case "coreduet_cleanup":
            return lang == .zhHans ? "系统使用习惯冗余记录清理" : "CoreDuet Usage Log Cleanup"
        default:
            return fallback
        }
    }

    public static func optimizeTaskDescription(actionID: String, fallback: String, _ lang: ResolvedLanguage) -> String {
        guard lang == .zhHans else { return fallback }
        switch actionID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "cache_refresh": return "重置损坏的缩略图与快速预览缓存，释放碎片空间且无副作用。"
        case "saved_state_cleanup": return "清理长期未打开应用的过期窗口恢复状态。"
        case "fix_broken_configs": return "重建 LaunchServices 注册表，清除访达「打开方式」中的重复幽灵项。"
        case "network_optimization": return "刷新系统 DNS 与 mDNSResponder 缓存，改善切换代理后的解析延迟。"
        case "sqlite_vacuum": return "整理邮件、Safari 与信息数据库 WAL 碎片，请先关闭相关应用。"
        case "disk_verify": return "只读核验字体缓存完整性与 APFS 本地时间机器快照状态。"
        default: return fallback
        }
    }

    // MARK: (7) Settings 6 Sections

    public static func settingsGeneral(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "通用与语言" : "General & Language" }
    public static func settingsAppearance(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "外观与主题" : "Appearance & Theme" }
    public static func settingsMenuBar(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "菜单栏" : "Menu Bar" }
    public static func settingsSafety(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "安全与扫描" : "Safety & Scan" }
    public static func settingsHistory(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "清理历史" : "Cleanup History" }
    public static func settingsAbout(_ lang: ResolvedLanguage) -> String { lang == .zhHans ? "关于与引擎" : "About & Engine" }

    // MARK: (8) Clean Screen & HUD

    public static func cleanScreenTitle(_ lang: ResolvedLanguage) -> String {
        lang == .zhHans ? "屏幕与键盘已临时锁定，请放心擦拭" : "Displays & Keyboard Locked for Cleaning"
    }

    public static func cleanScreenHolding(_ lang: ResolvedLanguage) -> String {
        lang == .zhHans ? "请继续按住 Esc 解锁…" : "Keep Holding Esc to Unlock…"
    }

    public static func cleanScreenHint(seconds: Double, _ lang: ResolvedLanguage) -> String {
        if lang == .zhHans {
            return String(format: "长按 Esc %.1f 秒解锁（或按 ⌃⌥Esc / ⌘Q 立即退出）", seconds)
        }
        return String(format: "Hold Esc for %.1fs to unlock · Instant exit: ⌃⌥Esc or ⌘Q", seconds)
    }

    public static func cleanScreenExitButton(_ lang: ResolvedLanguage) -> String {
        lang == .zhHans ? "退出清洁屏幕" : "Exit Clean Screen"
    }

    // MARK: (9) Mole CLI Clean Category Names & Trash Receipt Summarization

    /// Authoritative bilingual mapping for Mole CLI cleanup category titles (case/whitespace-tolerant).
    public static func cleanCategoryName(_ raw: String, _ lang: ResolvedLanguage) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return raw }
        guard lang == .zhHans else { return trimmed }

        switch trimmed.lowercased() {
        case "cloud & office", "cloud and office":
            return "云盘与办公"
        case "developer tools", "dev tools", "development":
            return "开发工具缓存"
        case "apps & utilities", "apps and utilities", "applications & utilities":
            return "应用与实用工具"
        case "virtualization", "virtualization & containers":
            return "虚拟化与容器"
        case "application support":
            return "应用支持数据"
        case "app leftovers", "application leftovers", "leftovers":
            return "应用卸载残留"
        case "system caches", "system cache":
            return "系统缓存"
        case "user caches", "user cache":
            return "用户缓存"
        case "user essentials":
            return "用户基础缓存"
        case "user application caches":
            return "用户应用缓存"
        case "browser caches", "browsers":
            return "浏览器缓存"
        case "browser & webkit caches":
            return "浏览器与 WebKit 缓存"
        case "logs", "user logs", "system logs":
            return "系统与运行日志"
        case "system logs & crash reports":
            return "系统日志与崩溃报告"
        case "crash reports", "diagnostic reports", "diagnostics":
            return "崩溃与诊断报告"
        case "trash":
            return "废纸篓"
        case "trash & old installers (.dmg/.pkg)":
            return "旧安装包与磁盘映像 (.dmg/.pkg)"
        case "downloads":
            return "下载目录"
        case "mail", "mail attachments":
            return "邮件附件与缓存"
        case "package caches", "package managers":
            return "包管理器缓存"
        case "homebrew & dev tool caches":
            return "Homebrew 与开发工具缓存"
        case "xcode deriveddata & simulators", "xcode":
            return "Xcode 构建缓存与模拟器"
        case "containers", "containers & sandboxes":
            return "应用沙盒容器"
        case "caches":
            return "缓存"
        case "general":
            return "常规缓存"
        case "media & creative", "creative apps":
            return "影音与创意应用"
        case "communication", "chat & social", "messaging":
            return "通讯与社交应用"
        case "ai & ml", "ai tools":
            return "AI 与模型缓存"
        case "gaming", "games":
            return "游戏缓存"
        case "system", "system components":
            return "系统组件缓存"
        case "time machine", "time machine snapshots":
            return "时间机器本地快照"
        case "orphaned data", "orphan data":
            return "孤立残留数据"
        case "old installers", "installers":
            return "旧安装包"
        default:
            return trimmed
        }
    }

    /// Formats localized summary & audit lines for a `TrashBatchExecutionReport`.
    public static func trashReceiptSummary(
        trashedCount: Int,
        freedBytes: Int64,
        failureReasons: [String],
        trashedPaths: [String],
        noun: String,
        wasCancelled: Bool = false,
        plannedCount: Int? = nil,
        unprocessedPaths: [String] = [],
        language: ResolvedLanguage = .en
    ) -> (message: String, details: [String], isSuccess: Bool) {
        let formattedSize = ByteFormatting.format(freedBytes)

        var auditLines: [String] = []
        for path in trashedPaths {
            auditLines.append(language == .zhHans ? "已移除 · \(path)" : "Trashed · \(path)")
        }
        for reason in failureReasons {
            auditLines.append(language == .zhHans ? "已拦截/失败 · \(reason)" : "Blocked/Failed · \(reason)")
        }
        for pending in unprocessedPaths {
            auditLines.append(language == .zhHans ? "未处理（已取消）· \(pending)" : "Not Processed (Cancelled) · \(pending)")
        }

        let zhNoun: String = {
            switch noun.lowercased() {
            case "installer": return "个安装包"
            case "build artifact": return "个构建产物"
            default: return "项"
            }
        }()
        let enPlural = trashedCount == 1 ? noun : "\(noun)s"

        if wasCancelled {
            let total = plannedCount ?? (trashedPaths.count + failureReasons.count + unprocessedPaths.count)
            let remaining = unprocessedPaths.isEmpty ? max(0, total - trashedPaths.count) : unprocessedPaths.count
            let msg: String
            if language == .zhHans {
                msg = trashedCount > 0
                    ? "已取消清理：已将 \(trashedCount) \(zhNoun)移至废纸篓（释放 \(formattedSize)），其余 \(remaining) 项未处理。"
                    : "已取消清理操作（\(remaining) 项未处理）。"
            } else {
                msg = trashedCount > 0
                    ? "Cancelled after moving \(trashedCount) \(enPlural) to Trash (\(formattedSize)); \(remaining) not processed."
                    : "Operation cancelled before moving items to Trash (\(remaining) not processed)."
            }
            return (msg, auditLines, false)
        }

        if failureReasons.isEmpty && trashedCount > 0 {
            let msg = language == .zhHans
                ? "已将 \(trashedCount) \(zhNoun)移至废纸篓（释放 \(formattedSize)）。"
                : "Moved \(trashedCount) \(enPlural) to Trash (\(formattedSize))."
            return (msg, auditLines, true)
        }

        if trashedCount == 0 {
            let fallback = language == .zhHans
                ? "没有\(zhNoun)被移至废纸篓。"
                : "No \(noun)s moved to Trash."
            return (failureReasons.first ?? fallback, auditLines.isEmpty ? failureReasons : auditLines, false)
        }

        let msg = language == .zhHans
            ? "已将 \(trashedCount) \(zhNoun)移至废纸篓（释放 \(formattedSize)），\(failureReasons.count) 项被拦截或失败。"
            : "Moved \(trashedCount) \(enPlural) to Trash (\(formattedSize)); \(failureReasons.count) blocked or failed."
        return (msg, auditLines, false)
    }
}
