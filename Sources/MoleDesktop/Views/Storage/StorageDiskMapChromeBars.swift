import SwiftUI
import MoleDesktopCore

/// Preset locations, Treemap/Donut mode switch, and clickable path breadcrumbs for Disk Map.
struct StorageDiskMapChromeBars: View {
    let storage: StorageWorkbenchStore
    @Binding var chartMode: DiskMapChartMode

    private var presets: [(label: String, path: String)] {
        let home = NSHomeDirectory()
        return [
            ("Home", home),
            ("Library", "\(home)/Library"),
            ("Projects", "\(home)/Projects"),
            ("Applications", "/Applications"),
            ("Downloads", "\(home)/Downloads"),
            ("Desktop", "\(home)/Desktop")
        ].filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        let activeRoot = storage.pendingAnalyzeRootPath ?? storage.analyzeRootPath
                        ForEach(presets, id: \.path) { preset in
                            let active = activeRoot == preset.path
                            Button { storage.startDiskAnalysis(path: preset.path) } label: {
                                Text(preset.label)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? WorkbenchPalette.accentText : WorkbenchPalette.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(active ? WorkbenchPalette.selection : WorkbenchPalette.inset, in: Capsule(style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer(minLength: 6)

                Picker("", selection: $chartMode) {
                    ForEach(DiskMapChartMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 150)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(WorkbenchPalette.surface)

            if let current = storage.currentAnalyzeNode, !storage.isAnalyzing {
                HairlineDivider()
                breadcrumbBar(current: current)
            }
        }
    }

    private func breadcrumbBar(current: DiskNode) -> some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(storage.analyzeBreadcrumbs.enumerated()), id: \.element.id) { idx, crumb in
                        if idx > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(WorkbenchPalette.muted)
                        }
                        let isLast = idx == storage.analyzeBreadcrumbs.count - 1
                        Button { storage.navigateBreadcrumb(to: idx) } label: {
                            Text(crumb.name)
                                .font(.system(size: 12, weight: isLast ? .semibold : .regular))
                                .foregroundStyle(isLast ? WorkbenchPalette.ink : WorkbenchPalette.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer(minLength: 8)

            Text("\(ByteFormatting.format(current.sizeBytes)) · \(ByteFormatting.formatCount(current.itemCount)) items")
                .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                .fixedSize()

            Button { StoragePathActions.revealInFinder(current.path) } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11.5))
                    .foregroundStyle(WorkbenchPalette.secondary)
                    .padding(4)
                    .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Reveal current folder in Finder")
            .accessibilityLabel("Reveal \(current.name) in Finder")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(WorkbenchPalette.surface)
    }
}
