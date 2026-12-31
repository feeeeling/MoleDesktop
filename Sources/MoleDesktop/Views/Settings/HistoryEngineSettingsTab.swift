import SwiftUI
import MoleDesktopCore

/// Settings Section 5: `清理历史 / Cleanup History` strictly driven by `historyLoadState` (`R3-19`).
struct HistoryEngineSettingsTab: View {
    let store: SoftwareMaintenanceStore

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var refreshSpinDegrees: Double = 0

    private var effectiveReduceMotion: Bool {
        reduceMotion || isOffscreenCapture
    }

    private var sessions: [MoleHistorySnapshot.Session] {
        store.historySnapshot?.sessions ?? []
    }

    private var cleanupSessionCount: Int {
        sessions.filter { session in
            let cmd = (session.command ?? "").lowercased()
            return cmd.contains("clean") || cmd.contains("uninstall") || cmd.contains("purge") || cmd.contains("remove")
        }.count
    }

    private var careSessionCount: Int {
        max(0, sessions.count - cleanupSessionCount)
    }

    private var rowTransition: AnyTransition {
        effectiveReduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .offset(y: -4).combined(with: .opacity),
                removal: .scale(scale: 0.97).combined(with: .opacity)
            )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l10n.tr("近期清理、卸载与维护会话记录", "Recent Cleanup, Uninstall & Care Sessions"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)
                Spacer()
                Button {
                    if !effectiveReduceMotion {
                        withAnimation(WorkbenchMotion.dataMeter(reduceMotion: false)) {
                            refreshSpinDegrees += 360
                        }
                    }
                    store.refreshEnvironment()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                            .rotationEffect(.degrees(refreshSpinDegrees))
                        Text(L10n.refresh(l10n.resolved))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(
                    PrismSecondaryButtonStyle(
                        cornerRadius: 8,
                        horizontalPadding: 10,
                        height: 28,
                        surface: .card
                    )
                )
                .disabled(store.isCheckingEnvironment)
            }

            // Rolling Numeric Summary Strip
            PrismCard(padding: 10, cornerRadius: MeridianMetrics.cardRadius) {
                HStack(spacing: 8) {
                    historyStatTile(
                        title: l10n.tr("记录会话总数", "Recorded Sessions"),
                        value: sessions.count,
                        tint: theme.primaryInk
                    )
                    historyStatTile(
                        title: l10n.tr("清理与卸载", "Clean & Uninstall"),
                        value: cleanupSessionCount,
                        tint: theme.inkPrimary
                    )
                    historyStatTile(
                        title: l10n.tr("系统维护与其他", "Care & Other"),
                        value: careSessionCount,
                        tint: theme.inkSecondary
                    )
                }
            }

            PrismCard(padding: 14, cornerRadius: MeridianMetrics.cardRadius) {
                switch store.historyLoadState {
                case .loading:
                    HStack(spacing: 10) {
                        if isOffscreenCapture {
                            Circle()
                                .stroke(theme.primaryFill.opacity(0.65), lineWidth: 2)
                                .frame(width: 16, height: 16)
                        } else {
                            PrismScanningRing(size: 16, lineWidth: 2)
                        }
                        Text(l10n.tr("正在读取历史会话记录…", "Loading recent operation history…")).workbenchCaption()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)

                case .failed(let message):
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(theme.dangerInk)
                            Text(l10n.tr("读取历史记录失败", "Could not load operation history"))
                                .workbenchBody(weight: .semibold)
                            Spacer()
                            Button {
                                store.refreshEnvironment()
                            } label: {
                                Text(L10n.retry(l10n.resolved))
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .buttonStyle(
                                PrismSecondaryButtonStyle(
                                    cornerRadius: 8,
                                    horizontalPadding: 10,
                                    height: 26,
                                    surface: .block
                                )
                            )
                            .disabled(store.isCheckingEnvironment)
                        }
                        Text(message)
                            .workbenchCaption(tint: theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                case .loaded:
                    if !sessions.isEmpty {
                        VStack(spacing: 2) {
                            ForEach(Array(sessions.prefix(12).enumerated()), id: \.element.id) { idx, session in
                                HStack(spacing: 10) {
                                    PrismGlyphBadge("clock.arrow.circlepath", tone: .data, size: 24, iconSize: 11)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(session.command ?? l10n.tr("清理会话", "Session"))
                                            .workbenchBody(weight: .semibold)
                                        Text(session.summary ?? l10n.tr("已完成", "Completed"))
                                            .workbenchCaption()
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(session.timestamp ?? "—")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.inkTertiary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 7)
                                .prismHoverRow(cornerRadius: 8)
                                .transition(rowTransition)

                                if idx < min(sessions.count, 12) - 1 {
                                    HairlineDivider().padding(.leading, 42)
                                }
                            }
                        }
                        .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: sessions)
                    } else {
                        emptyHistoryView
                    }

                default:
                    emptyHistoryView
                }
            }
        }
    }

    private func historyStatTile(title: String, value: Int, tint: Color) -> some View {
        PrismBlock(padding: 9, cornerRadius: MeridianMetrics.blockRadius) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .workbenchCaption(weight: .medium, tint: theme.inkTertiary)
                    .lineLimit(1)
                Text("\(value)")
                    .workbenchMonoMetric(.section, tint: tint)
                    .contentTransition(.numericText(value: Double(value)))
                    .frame(height: 22, alignment: .leading)
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: value)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var emptyHistoryView: some View {
        VStack(spacing: 8) {
            PrismGlyphBadge("clock.arrow.circlepath", tone: .system, size: 36, iconSize: 16)
            Text(l10n.tr("尚未执行过清理或系统维护", "No cleanup or maintenance sessions recorded yet"))
                .workbenchBody(weight: .semibold)
            Text(l10n.tr("完成任意一次缓存清理、应用卸载或系统维护后，详细回执将自动记录于此。", "Completed cleanup, uninstall, and care receipts will appear here."))
                .workbenchCaption()
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
