import SwiftUI
import MoleDesktopCore

/// Hero Overview card pairing the 240° `HealthMeridianGauge`, conclusion-first verdict,
/// host summary, and closed-accounting `StorageHorizonBar` with direct Clean CTA (Spec §2.3 Stage 1).
struct HomeCapacityOverviewBand: View {
    let snapshot: StatusSnapshot
    let reclaimableBytes: Int64
    let hasScannedClean: Bool
    let onOpenCaches: () -> Void
    let onOpenDiskMap: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var hoveredStorageSegmentID: String?
    @State private var isDiskHeaderHovered = false
    @State private var isCleanCTAHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    private var healthTone: WorkbenchStatusTone {
        if snapshot.healthScore >= 80 { return .healthy }
        if snapshot.healthScore >= 65 { return .caution }
        return .danger
    }

    private var healthIcon: String {
        if snapshot.healthScore >= 80 { return "checkmark.seal.fill" }
        if snapshot.healthScore >= 65 { return "exclamationmark.triangle.fill" }
        return "xmark.octagon.fill"
    }

    private var healthStatusBadge: String {
        if snapshot.healthScore >= 80 {
            return l10n.tr("运行良好", "Healthy")
        }
        if snapshot.healthScore >= 65 {
            return l10n.tr("建议清理", "Cleanup Suggested")
        }
        return l10n.tr("空间紧张", "Low Disk Space")
    }

    private var conclusionHeadline: String {
        if reclaimableBytes > 0 {
            let size = ByteFormatting.format(reclaimableBytes)
            return l10n.tr(
                "状态良好 — 发现 \(size) 可安全清理缓存",
                "Healthy — \(size) of safe reclaimable caches found"
            )
        }
        if snapshot.healthScore >= 80 {
            return l10n.tr(
                "系统清爽 — 各项核心指标运行平稳",
                "All Clear — System metrics are running smoothly"
            )
        }
        return l10n.tr(
            "建议排查大文件与缓存以释放更多可用空间",
            "Inspect large folders and caches to reclaim disk headroom"
        )
    }

    var body: some View {
        PrismCard(
            padding: 16,
            cornerRadius: MeridianMetrics.heroCardRadius,
            shadow: .elevatedCard,
            fillHeight: true
        ) {
            VStack(alignment: .leading, spacing: 11) {
                // Upper Half: 240° Health Meridian Gauge + Verdict & Host Identity
                HStack(alignment: .center, spacing: 14) {
                    HealthMeridianGauge(score: snapshot.healthScore, size: 108, strokeWidth: 9.5)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            SemanticStatusPill(healthStatusBadge, systemImage: healthIcon, tone: healthTone)
                            if snapshot.isBasicTelemetryMode {
                                SemanticStatusPill(
                                    l10n.tr("基础遥测", "Basic"),
                                    systemImage: "waveform.path.ecg",
                                    tone: .neutral
                                )
                            }
                        }
                        .frame(height: 22, alignment: .leading)

                        Text(conclusionHeadline)
                            .font(.system(size: 13.8, weight: .bold))
                            .foregroundStyle(theme.inkPrimary)
                            .contentTransition(.numericText())
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: reclaimableBytes)
                            .lineLimit(2)
                            .frame(height: 36, alignment: .topLeading)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(HomeHardwareFormatter.shortModel(snapshot.hardware)) · \(snapshot.platform)")
                            Text(HomeHardwareFormatter.shortOS(snapshot.hardware))
                            let uptimeLabel = l10n.tr("已运行 \(snapshot.uptime)", "Uptime \(snapshot.uptime)")
                            let procsLabel = snapshot.procs > 0
                                ? l10n.tr(" · \(ByteFormatting.formatCount(snapshot.procs)) 个进程", " · \(ByteFormatting.formatCount(snapshot.procs)) procs")
                                : ""
                            Text("\(snapshot.host) · \(uptimeLabel)\(procsLabel)")
                        }
                        .font(.system(size: 10.2, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 0)

                HairlineDivider()

                // Lower Half: Segmented Storage Horizon Bar (Closed Accounting)
                storageHorizonSection
            }
        }
    }

    @ViewBuilder
    private var storageHorizonSection: some View {
        if let disk = snapshot.primaryDisk {
            let trash = max(0, snapshot.trashSize ?? 0)
            let safeReclaimable = min(disk.used, max(0, reclaimableBytes))
            let safeTrash = min(max(0, disk.used - safeReclaimable), trash)
            let steadyUsed = max(0, disk.used - safeReclaimable - safeTrash)

            let segments: [CapacitySegment] = [
                CapacitySegment(
                    id: "used",
                    label: l10n.tr("已用 \(ByteFormatting.format(steadyUsed))", "Used \(ByteFormatting.format(steadyUsed))"),
                    bytes: steadyUsed,
                    tint: theme.inkSecondary.opacity(0.62)
                ),
                CapacitySegment(
                    id: "reclaim",
                    label: l10n.tr("可清理 \(ByteFormatting.format(safeReclaimable))", "Cleanable \(ByteFormatting.format(safeReclaimable))"),
                    bytes: safeReclaimable,
                    tint: theme.primaryFill
                ),
                CapacitySegment(
                    id: "trash",
                    label: l10n.tr("废纸篓 \(ByteFormatting.format(safeTrash))", "Trash \(ByteFormatting.format(safeTrash))"),
                    bytes: safeTrash,
                    tint: theme.warningFill
                )
            ]

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Button(action: onOpenDiskMap) {
                        HStack(spacing: 5) {
                            Image(systemName: "internaldrive.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(theme.primaryInk)
                            Text(l10n.tr("内置存储 · \(disk.displayName)", "Internal Storage · \(disk.displayName)"))
                                .font(.system(size: 11.2, weight: .semibold))
                                .foregroundStyle(isDiskHeaderHovered ? theme.primaryInk : theme.inkPrimary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(isDiskHeaderHovered ? theme.primaryInk : theme.inkTertiary)
                                .offset(x: isDiskHeaderHovered && !suppressMotion ? 2 : 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { entering in
                        withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: suppressMotion)) {
                            isDiskHeaderHovered = entering
                        }
                    }

                    Spacer(minLength: 4)

                    Text(
                        l10n.tr(
                            "\(ByteFormatting.formatCompactGB(disk.used)) / \(ByteFormatting.formatCompactGB(disk.total)) · 可用 \(ByteFormatting.formatCompactGB(disk.free))",
                            "\(ByteFormatting.formatCompactGB(disk.used)) / \(ByteFormatting.formatCompactGB(disk.total)) · \(ByteFormatting.formatCompactGB(disk.free)) free"
                        )
                    )
                    .font(.system(size: 10.2, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkSecondary)
                    .contentTransition(.numericText())
                    .animation(
                        WorkbenchMotion.dataMeter(reduceMotion: suppressMotion),
                        value: "\(disk.used)-\(disk.free)-\(disk.total)"
                    )
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }

                SegmentedCapacityBar(
                    totalBytes: disk.total,
                    segments: segments,
                    height: 10,
                    hoveredSegmentID: $hoveredStorageSegmentID
                )

                HStack(spacing: 4) {
                    if steadyUsed > 0 {
                        legendDot(
                            id: "used",
                            color: theme.inkSecondary.opacity(0.62),
                            text: l10n.tr("已用 \(ByteFormatting.formatCompactGB(steadyUsed))", "Used \(ByteFormatting.formatCompactGB(steadyUsed))"),
                            numericValue: steadyUsed
                        )
                    }

                    if safeReclaimable > 0 {
                        legendDot(
                            id: "reclaim",
                            color: theme.primaryFill,
                            text: l10n.tr("可清理 \(ByteFormatting.formatCompactGB(safeReclaimable))", "Cleanable \(ByteFormatting.formatCompactGB(safeReclaimable))"),
                            numericValue: safeReclaimable
                        )
                    }

                    if safeTrash > 0 {
                        legendDot(
                            id: "trash",
                            color: theme.warningFill,
                            text: l10n.tr("废纸篓 \(ByteFormatting.formatCompactGB(safeTrash))", "Trash \(ByteFormatting.formatCompactGB(safeTrash))"),
                            numericValue: safeTrash
                        )
                    }

                    Spacer(minLength: 2)

                    Button(action: onOpenCaches) {
                        let ctaLabel: String = {
                            if safeReclaimable > 0 {
                                let sz = ByteFormatting.formatCompactGB(safeReclaimable)
                                return l10n.tr("去清理 \(sz)", "Clean \(sz)")
                            }
                            return hasScannedClean
                                ? l10n.tr("查看清理", "Open Clean")
                                : l10n.tr("预览可清理空间", "Preview Clean")
                        }()
                        HStack(spacing: 4) {
                            Text(ctaLabel)
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .animation(
                                    WorkbenchMotion.dataMeter(reduceMotion: suppressMotion),
                                    value: safeReclaimable
                                )
                            Text("→")
                                .font(.system(size: 11, weight: .semibold))
                                .offset(x: isCleanCTAHovered && !suppressMotion ? 2 : 0)
                        }
                        .frame(minWidth: 98)
                    }
                    .buttonStyle(
                        PrismPrimaryButtonStyle(
                            tone: .safeTrash,
                            cornerRadius: 999,
                            horizontalPadding: 10,
                            height: 26
                        )
                    )
                    .onHover { entering in
                        withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: suppressMotion)) {
                            isCleanCTAHovered = entering
                        }
                    }
                    .fixedSize()
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(l10n.tr("内置存储", "Internal Storage")).workbenchSection()
                Text(l10n.tr("暂未获取到卷容量遥测数据。", "Volume capacity telemetry is currently unavailable.")).workbenchCaption()
            }
        }
    }

    private func legendDot(id: String, color: Color, text: String, numericValue: Int64) -> some View {
        let isHovered = (hoveredStorageSegmentID == id)
        let hasAnyHover = (hoveredStorageSegmentID != nil)
        let pillShape = Capsule(style: .continuous)

        return HStack(spacing: 3.5) {
            Circle()
                .fill(color)
                .overlay(
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.28 : 0))
                )
                .frame(width: 6.5, height: 6.5)
            Text(text)
                .font(.system(size: 10.0, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isHovered ? theme.inkPrimary : theme.inkSecondary)
                .contentTransition(.numericText())
                .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: numericValue)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
        }
        .padding(.horizontal, 2.5)
        .padding(.vertical, 2)
        .background(isHovered ? theme.hoverFill : .clear, in: pillShape)
        .opacity(hasAnyHover && !isHovered ? 0.44 : 1.0)
        .contentShape(pillShape)
        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: hoveredStorageSegmentID)
        .onHover { entering in
            withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: suppressMotion)) {
                if entering {
                    hoveredStorageSegmentID = id
                } else if hoveredStorageSegmentID == id {
                    hoveredStorageSegmentID = nil
                }
            }
        }
    }
}
