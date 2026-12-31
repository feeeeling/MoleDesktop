import SwiftUI
import AppKit
import MoleDesktopCore

/// Settings Section 6: `关于与引擎 / About & Engine` (Spec §4.3):
/// - High-res MeridianAppIconView + MoleDesktop v2.0 identity
/// - Explicit `MoleEngineSource` display (System CLI vs Bundled Engine vs Unavailable) + real binary path + Re-verify
/// - Trash-First & TOCTOU safety pledge + GPL-3.0 + https://mole.fit attribution
struct ProjectScanRootsSettingsTab: View {
    let state: AppState
    let store: SoftwareMaintenanceStore

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var reverifySpinDegrees: Double = 0

    private var effectiveReduceMotion: Bool {
        reduceMotion || isOffscreenCapture
    }

    var body: some View {
        let env = store.environmentInfo
        let source = env.engineSource

        VStack(alignment: .leading, spacing: 14) {
            // 1. Centered App Identity Hero Card
            PrismCard(padding: 18, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(spacing: 10) {
                    MeridianAppIconView(variant: state.theme.appIconVariant, size: 64, cornerRadius: 14.5)
                        .animation(
                            WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion),
                            value: state.theme.appIconVariant
                        )

                    VStack(spacing: 4) {
                        HStack(spacing: 8) {
                            Text("MoleDesktop")
                                .font(.system(size: 18, weight: .bold))
                                .tracking(-0.2)
                                .foregroundStyle(theme.inkPrimary)
                            SemanticStatusPill("v2.0 · Meridian × Prism", systemImage: "sparkles", tone: .primary)
                        }
                        Text(l10n.tr("原生 macOS 空间清理与系统养护工作台", "Native macOS Space Cleanup & System Care Studio"))
                            .workbenchBody(tint: theme.inkSecondary)
                        Text("SwiftUI & AppKit · macOS 14.0+ · Apple Silicon & Intel")
                            .workbenchCaption()
                    }
                }
                .frame(maxWidth: .infinity)
            }

            // 2. Engine Source & Environment Self-Check Card (`MoleEngineSource`)
            VStack(alignment: .leading, spacing: 7) {
                Text(l10n.tr("Mole 引擎来源与环境自检", "Mole Engine Source & Environment"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)

                PrismCard(padding: 10, cornerRadius: MeridianMetrics.cardRadius) {
                    VStack(spacing: 2) {
                        HStack {
                            Text(l10n.tr("引擎来源", "Engine Source")).workbenchBody(weight: .medium)
                            Spacer()
                            SemanticStatusPill(
                                L10n.engineSourceLabel(source, l10n.resolved),
                                systemImage: engineSourceIcon(source),
                                tone: engineSourceTone(source)
                            )
                        }
                        .frame(minHeight: 30)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .prismHoverRow(cornerRadius: 7)

                        HairlineDivider().padding(.horizontal, 8)

                        HStack {
                            Text(l10n.tr("引擎状态与版本", "Engine Status")).workbenchBody(weight: .medium)
                            Spacer()
                            HStack(spacing: 7) {
                                PrismPulseIndicator(
                                    color: env.isAvailable ? theme.successFill : theme.warningFill,
                                    size: 6.5,
                                    isActive: env.isAvailable && !isOffscreenCapture
                                )
                                Text(
                                    env.isAvailable
                                        ? l10n.tr("已就绪 · Mole v\(env.version)", "Ready · Mole v\(env.version)")
                                        : l10n.tr("未检测到可用引擎", "Engine Unavailable")
                                )
                                .workbenchCaption(weight: .semibold, tint: env.isAvailable ? theme.successInk : theme.warningInk)
                            }
                        }
                        .frame(minHeight: 30)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .prismHoverRow(cornerRadius: 7)

                        HairlineDivider().padding(.horizontal, 8)

                        HStack(spacing: 8) {
                            Text(l10n.tr("二进制路径", "Binary Path")).workbenchBody(weight: .medium)
                            Spacer()
                            Text(env.cliPath ?? source.binaryPath ?? l10n.tr("未在 PATH 或应用包内找到", "Not found in PATH or App Bundle"))
                                .workbenchPath(lineLimit: 1)
                            if let path = env.cliPath ?? source.binaryPath {
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                } label: {
                                    Label(l10n.tr("访达定位", "Reveal"), systemImage: "folder")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .buttonStyle(
                                    PrismSoftPillButtonStyle(
                                        tone: .primary,
                                        horizontalPadding: 9,
                                        verticalPadding: 4
                                    )
                                )
                            }
                        }
                        .frame(minHeight: 30)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .prismHoverRow(cornerRadius: 7)

                        HairlineDivider().padding(.horizontal, 8)

                        HStack(spacing: 8) {
                            Text(l10n.tr("系统平台与 SIP", "Platform & SIP")).workbenchBody(weight: .medium)
                            Spacer()
                            Text("\(env.macOSVersion.isEmpty ? "macOS 14+" : env.macOSVersion) · \(env.architecture.isEmpty ? "arm64" : env.architecture) · SIP \(L10n.sipStatus(env.sipStatus, l10n.resolved))")
                                .workbenchCaption(tint: theme.inkSecondary)
                                .lineLimit(1)
                            Button {
                                if !effectiveReduceMotion {
                                    withAnimation(WorkbenchMotion.dataMeter(reduceMotion: false)) {
                                        reverifySpinDegrees += 360
                                    }
                                }
                                store.refreshEnvironment()
                            } label: {
                                HStack(spacing: 4.5) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .rotationEffect(.degrees(reverifySpinDegrees))
                                    Text(l10n.tr("重新检测", "Re-verify"))
                                        .font(.system(size: 11, weight: .medium))
                                }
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
                        .frame(minHeight: 30)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .prismHoverRow(cornerRadius: 7)
                    }
                }
            }

            // 3. Safety Pledge & Open-Source Attribution Card
            VStack(alignment: .leading, spacing: 7) {
                Text(l10n.tr("安全承诺与开源致谢", "Safety Architecture & Open-Source Attribution"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)

                PrismCard(padding: 14, cornerRadius: MeridianMetrics.cardRadius) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(
                            l10n.tr(
                                "MoleDesktop 坚持「废纸篓优先（Trash-First）」与「提交前物理文件指纹复核（TOCTOU inode Protection）」原则：任何常规清理与卸载均先冻结不可变执行计划，并在移入废纸篓前重新核验白名单与文件身份，确保可随时在访达中还原。",
                                "MoleDesktop enforces Trash-First cleanup and pre-commit TOCTOU inode identity verification. Every routine clean and uninstall freezes an immutable plan and re-verifies protection whitelists before moving files to Finder Trash."
                            )
                        )
                        .workbenchCaption(tint: theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                        HairlineDivider()

                        HStack {
                            Text(l10n.tr("开源许可", "Open-Source License")).workbenchBody(weight: .medium)
                            Spacer()
                            Text("GPL-3.0-or-later").workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                        }

                        HStack {
                            Text(l10n.tr("上游引擎致谢", "Upstream Engine")).workbenchBody(weight: .medium)
                            Spacer()
                            Button {
                                if let url = URL(string: "https://mole.fit") {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("tw93/Mole · mole.fit")
                                        .font(.system(size: 11, weight: .semibold))
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9.5, weight: .semibold))
                                }
                            }
                            .buttonStyle(
                                PrismSoftPillButtonStyle(
                                    tone: .primary,
                                    horizontalPadding: 10,
                                    verticalPadding: 4
                                )
                            )
                        }
                    }
                }
            }
        }
    }

    private func engineSourceIcon(_ source: MoleEngineSource) -> String {
        switch source {
        case .system: return "terminal.fill"
        case .bundled: return "shippingbox.fill"
        case .unavailable: return "exclamationmark.triangle.fill"
        }
    }

    private func engineSourceTone(_ source: MoleEngineSource) -> WorkbenchStatusTone {
        switch source {
        case .system: return .healthy
        case .bundled: return .primary
        case .unavailable: return .caution
        }
    }
}
