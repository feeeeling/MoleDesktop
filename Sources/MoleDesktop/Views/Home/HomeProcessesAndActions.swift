import SwiftUI
import MoleDesktopCore

/// Top processes dense table for the Home workbench using shared column geometry (`R3-25`)
/// so `PID`, `CPU`, and `Memory` header and row right edges align to the exact physical pixel.
struct HomeProcessesAndActions: View {
    private enum Layout {
        static let columnSpacing: CGFloat = 10
        static let pidWidth: CGFloat = 66
        static let cpuWidth: CGFloat = 78
        static let memoryWidth: CGFloat = 82
    }

    let processes: [ProcessMetric]
    let onNavigate: (WorkbenchRoute) -> Void

    var body: some View {
        if !processes.isEmpty {
            topProcessesPanel
        }
    }

    private var topProcessesPanel: some View {
        let visible = Array(processes.prefix(5))
        return WorkbenchSurfaceCard(padding: 0, fill: WorkbenchPalette.surface) {
            VStack(spacing: 0) {
                HStack(spacing: Layout.columnSpacing) {
                    Label("Top Processes", systemImage: "list.bullet.rectangle")
                        .workbenchSection()
                    Spacer(minLength: 8)
                    Text("PID").workbenchCaption().frame(width: Layout.pidWidth, alignment: .trailing)
                    Text("CPU").workbenchCaption().frame(width: Layout.cpuWidth, alignment: .trailing)
                    Text("Memory").workbenchCaption().frame(width: Layout.memoryWidth, alignment: .trailing)
                }
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(WorkbenchPalette.inset)

                HairlineDivider()

                ForEach(Array(visible.enumerated()), id: \.element.id) { idx, proc in
                    HStack(spacing: Layout.columnSpacing) {
                        Text(proc.name)
                            .workbenchBody(weight: .medium)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text("\(proc.pid)")
                            .workbenchCaption()
                            .frame(width: Layout.pidWidth, alignment: .trailing)
                        Text(String(format: "%.1f%%", proc.cpu))
                            .workbenchMonoMetric(
                                .compact,
                                tint: proc.cpu >= 60 ? WorkbenchPalette.amber : WorkbenchPalette.ink
                            )
                            .frame(width: Layout.cpuWidth, alignment: .trailing)
                        Text(proc.memoryBytes.map(ByteFormatting.format) ?? String(format: "%.1f%%", proc.memory))
                            .workbenchMonoMetric(.compact, tint: WorkbenchPalette.secondary)
                            .frame(width: Layout.memoryWidth, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: WorkbenchMetrics.rowStandard)

                    if idx < visible.count - 1 {
                        HairlineDivider().padding(.leading, 14)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: WorkbenchMetrics.cardRadius, style: .continuous))
        }
    }
}
