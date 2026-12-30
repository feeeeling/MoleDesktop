import SwiftUI
import AppKit
import MoleDesktopCore

/// Isolated 1-second countdown leaf view for Keep Screen On.
/// Only this tiny leaf subscribes to `keepAwake.remainingText` (`remainingSeconds`),
/// preventing 1Hz timer ticks from invalidating or redrawing the parent 316pt Menu Bar HUD.
struct KeepAwakeCountdownLeaf: View {
    let keepAwake: KeepAwakeStore

    var body: some View {
        let label = keepAwake.isActive ? (keepAwake.remainingText.isEmpty ? "On · ∞" : keepAwake.remainingText) : "Off"
        Text(label)
            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
            .foregroundStyle(keepAwake.isActive ? WorkbenchPalette.accentText : WorkbenchPalette.muted)
            .padding(.horizontal, 8).padding(.vertical, 2.5)
            .background(keepAwake.isActive ? WorkbenchPalette.accentSoft : WorkbenchPalette.inset, in: Capsule(style: .continuous))
            .accessibilityLabel("Keep Screen On \(label)")
    }
}

/// 316pt dual-mode WCAG >= 4.5:1 Menu Bar HUD popover built strictly on `WorkbenchPalette`.
struct MenuBarHUDView: View {
    let state: AppState
    @Environment(\.openWindow) private var openWindow

    private var snap: SystemStatusSnapshot { state.telemetry.snapshot }
    private var keepAwake: KeepAwakeStore { state.keepAwake }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar; HairlineDivider()
            triadMetricsSection; quickJumpCleanBar; HairlineDivider()
            keepScreenOnSection; cleanScreenRow
            HairlineDivider(.horizontal, emphasis: .strong); bottomActionBar
        }
        .padding(14).frame(width: 316).background(WorkbenchPalette.surface)
    }

    private var headerBar: some View {
        let tone: WorkbenchStatusTone = snap.healthScore >= 80 ? .healthy : (snap.healthScore >= 65 ? .caution : .danger)
        let shortLabel = snap.healthScore >= 80 ? "Healthy" : (snap.healthScore >= 65 ? "Attention" : "Low")
        let icon = snap.healthScore >= 80 ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
        return HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(WorkbenchPalette.accentSoft).frame(width: 22, height: 22)
                Image(systemName: "sparkle").font(.system(size: 11, weight: .semibold)).foregroundStyle(WorkbenchPalette.accent)
            }
            Text("Mole Workbench").workbenchSection().lineLimit(1)
            Spacer(minLength: 4)
            SemanticStatusPill("\(snap.healthScore) · \(shortLabel)", systemImage: icon, tone: tone)
                .layoutPriority(1)
        }
    }

    private var triadMetricsSection: some View {
        WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.canvas) {
            VStack(spacing: 8) {
                triadRuler(
                    title: "CPU", readout: String(format: "%.1f%%", snap.cpu.usage),
                    used: Int64(min(1000, max(0, snap.cpu.usage * 10))), total: 1000,
                    tint: snap.cpu.usage >= 85 ? WorkbenchPalette.amber : WorkbenchPalette.accent
                )
                triadRuler(
                    title: "Memory",
                    readout: "\(ByteFormatting.format(snap.memory.used)) / \(ByteFormatting.format(snap.memory.total))",
                    used: snap.memory.used, total: max(1, snap.memory.total),
                    tint: snap.memory.usedPercent >= 85 ? WorkbenchPalette.amber : WorkbenchPalette.slate
                )
                if let disk = snap.primaryDisk {
                    triadRuler(
                        title: "Disk Used · \(ByteFormatting.format(disk.free)) free",
                        readout: String(format: "%.0f%%", disk.usedPercent),
                        used: disk.used, total: max(1, disk.total),
                        tint: disk.usedPercent >= 88 ? WorkbenchPalette.amber : WorkbenchPalette.slate
                    )
                }
            }
        }
    }

    private func triadRuler(title: String, readout: String, used: Int64, total: Int64, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title).workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Text(readout).workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink).fixedSize(horizontal: true, vertical: false)
            }
            SegmentedCapacityBar(totalBytes: total, segments: [CapacitySegment(id: title, label: title, bytes: used, tint: tint)], height: 5)
        }
    }

    private var quickJumpCleanBar: some View {
        let reclaimable = state.storage.cleanResult?.potentialSpaceBytes ?? 0
        return Button {
            state.navigation.apply(route: .storage(.caches))
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
            if state.storage.cleanResult == nil { state.storage.scanCleanDryRun() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(WorkbenchPalette.accentText)
                Text(reclaimable > 0
                     ? "Quick Clean · \(ByteFormatting.format(reclaimable)) reclaimable"
                     : "Quick Clean · Scan Caches & Logs")
                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(WorkbenchPalette.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(WorkbenchPalette.selection, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var keepScreenOnSection: some View {
        WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.canvas) {
            VStack(alignment: .leading, spacing: 8) {
                Button { keepAwake.toggle() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: keepAwake.isActive ? "sun.max.fill" : "sun.max")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(keepAwake.isActive ? WorkbenchPalette.accent : WorkbenchPalette.secondary)
                        Text("Keep Screen On").workbenchBody(weight: .medium)
                        Spacer()
                        KeepAwakeCountdownLeaf(keepAwake: keepAwake)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 5) {
                    ForEach(KeepAwakePreset.allCases) { preset in
                        let selected = keepAwake.isActive && keepAwake.activePreset == preset
                        let pill = Capsule(style: .continuous)
                        Button {
                            if selected { keepAwake.disable() } else { keepAwake.enable(preset: preset) }
                        } label: {
                            Text(preset.rawValue)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium)).monospacedDigit()
                                .foregroundStyle(selected ? WorkbenchPalette.accentText : WorkbenchPalette.secondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                                .background(selected ? WorkbenchPalette.selection : WorkbenchPalette.inset, in: pill)
                                .overlay(pill.strokeBorder(selected ? WorkbenchPalette.accent.opacity(0.65) : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain).accessibilityLabel("Keep Screen On \(preset.displayTitle)")
                    }
                }

                if let error = keepAwake.lastError {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(WorkbenchPalette.coral)
                            .padding(.top, 1)
                        Text(error)
                            .workbenchCaption(tint: WorkbenchPalette.coral)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button(keepAwake.lastRequestedPreset.map { "Retry (\($0.rawValue))" } ?? "Retry") {
                            keepAwake.retryLastRequestedPreset()
                        }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(WorkbenchPalette.coral)
                    }
                    .padding(7)
                    .background(WorkbenchPalette.coralSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
        }
    }

    private var cleanScreenRow: some View {
        Button { state.startCleanScreen() } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack").font(.system(size: 12.5, weight: .medium)).foregroundStyle(WorkbenchPalette.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Clean Screen (Hold Esc 1.5s)").workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink).lineLimit(1)
                    Text("Blackout displays for safe wiping").workbenchCaption().lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(WorkbenchPalette.muted)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(WorkbenchPalette.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            Button {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            } label: {
                Text("Open Workbench")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(WorkbenchPalette.onAction)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(WorkbenchPalette.actionFill, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
            }
            .buttonStyle(.plain)

            HStack {
                Button { state.openSettings() } label: {
                    HStack(spacing: 5) { Text("Settings").workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary); KeycapHint("⌘,") }
                }.buttonStyle(.plain)
                Spacer()
                Button { NSApplication.shared.terminate(nil) } label: {
                    HStack(spacing: 5) { Text("Quit").workbenchCaption(weight: .medium, tint: WorkbenchPalette.coral); KeycapHint("⌘Q") }
                }.buttonStyle(.plain)
            }
        }
    }
}
