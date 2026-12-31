import SwiftUI
import MoleDesktopCore

private enum SecondaryConfirmFocus: Hashable { case cancel }

/// High-risk Coral confirmation sheet strictly isolated from normal Trash-First cleanup.
struct StorageDeepCleanSheet: View {
    let whitelistError: WhitelistLoadError?
    let isExecuting: Bool
    let onCancel: () -> Void
    let onConfirmDeepClean: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @FocusState private var focused: SecondaryConfirmFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.dangerInk)
                    .frame(width: 36, height: 36)
                    .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(l10n.tr("执行引擎深度清理？", "Run Full Deep Clean?")).workbenchTitle()
                    Text(l10n.tr("超出当前勾选列表的高权限清理模式，部分文件可能直接删除。", "High-impact cleanup outside your current checkbox selection."))
                        .workbenchCaption(tint: theme.dangerInk)
                }
            }

            HairlineDivider()

            if let wlError = whitelistError {
                VStack(alignment: .leading, spacing: 4) {
                    SemanticStatusPill(
                        l10n.tr("保护白名单读取失败 · 已拦截", "Protection Whitelist Unreadable · Blocked"),
                        systemImage: "xmark.octagon.fill",
                        tone: .danger
                    )
                    Text(wlError.errorDescription ?? l10n.tr("保护白名单无法读取，深度清理已熔断拦截。", "Deep Clean is blocked until your Clean Protection Whitelist can be safely read."))
                        .workbenchCaption(tint: theme.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(11)
                .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Text(
                l10n.tr(
                    "深度清理将调用 Mole 引擎自动清理系统缓存、应用日志与开发工具缓存，并严格遵守清理保护白名单。与标准「移至废纸篓」不同，匹配文件可能会被直接删除且无法从废纸篓还原。",
                    "Deep Clean runs automated cleanup rules across user caches, logs, and developer caches while honoring your Clean Protection Whitelist. Matched files may be deleted directly and cannot be recovered from Trash."
                )
            )
            .workbenchBody(tint: theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)

            HairlineDivider()

            HStack(spacing: 10) {
                Spacer()
                Button(action: onCancel) {
                    Text(L10n.cancel(l10n.resolved))
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 14, height: 32, surface: .block))
                .focused($focused, equals: .cancel)
                .keyboardShortcut(.defaultAction)

                let canRun = !isExecuting && whitelistError == nil
                Button(action: onConfirmDeepClean) {
                    Text(l10n.tr("执行深度清理", "Run Deep Clean"))
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(PrismPrimaryButtonStyle(tone: .destructiveUninstall, cornerRadius: 8, horizontalPadding: 14, height: 32))
                .disabled(!canRun)
            }
        }
        .padding(20)
        .frame(width: 470)
        .background(theme.page)
        .onAppear { focused = .cancel }
        .onKeyPress(.escape) { onCancel(); return .handled }
    }
}
