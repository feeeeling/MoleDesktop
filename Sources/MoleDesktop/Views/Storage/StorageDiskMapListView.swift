import SwiftUI
import MoleDesktopCore

/// High-density ranked directory & file list for Disk Map (Column 2 of Scheme B 3-column layout).
/// - Unified system + whitelist protection guidance (`R3-11`).
/// - Distinguishes `DiskNodeReadState` permission denied / partial read vs real empty directory (`R3-17`).
/// - Never silently truncates above 80 items: shows explicit count + "Show All" button (`R3-27`).
/// - Pixel-exact 74/46/16pt shared column slots and keyboard/accessibility support (`R3-22`).
struct StorageDiskMapListView: View {
    let storage: StorageWorkbenchStore
    let parent: DiskNode
    let focusedPath: String?
    @Binding var hoveredID: String?
    let onFocus: (DiskNode) -> Void
    let onDrillDown: (DiskNode) -> Void
    let onRequestTrash: (DiskNode) -> Void

    @State private var showAllChildren = false
    @FocusState private var keyboardFocusedPath: String?

    private static let defaultLimit = 80
    private static let sizeColumnWidth: CGFloat = 74
    private static let shareColumnWidth: CGFloat = 46
    private static let disclosureWidth: CGFloat = 16

    var body: some View {
        let totalCount = parent.children.count
        let visible = showAllChildren ? parent.children : Array(parent.children.prefix(Self.defaultLimit))

        GeometryReader { geo in
            let showShare = geo.size.width >= 280

            VStack(spacing: 0) {
                if case .partiallyReadable(let count, let sample) = parent.readState {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(WorkbenchPalette.amber)
                        Text("\(ByteFormatting.pluralized(count, singular: "subdirectory")) could not be read due to permissions.")
                            .workbenchCaption(weight: .medium, tint: WorkbenchPalette.ink)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(WorkbenchPalette.amberSoft)
                    .help(sample)
                    HairlineDivider()
                }

                HStack(spacing: 8) {
                    Text("Name").workbenchCaption(weight: .medium)
                    Spacer(minLength: 4)
                    Text("Size")
                        .workbenchCaption(weight: .medium)
                        .frame(width: Self.sizeColumnWidth, alignment: .trailing)
                    if showShare {
                        Text("Share")
                            .workbenchCaption(weight: .medium)
                            .frame(width: Self.shareColumnWidth, alignment: .trailing)
                    }
                    Color.clear.frame(width: Self.disclosureWidth, height: 1)
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(WorkbenchPalette.inset)

                HairlineDivider()

                if parent.isUnreadable {
                    WorkbenchEmptyState(
                        systemImage: "lock.slash",
                        title: "Permission Required",
                        message: parent.readState.errorSummary ?? "macOS prevented reading this directory.",
                        actionTitle: "Reveal in Finder",
                        action: { StoragePathActions.revealInFinder(parent.path) }
                    )
                } else if visible.isEmpty {
                    WorkbenchEmptyState(
                        systemImage: "folder",
                        title: "Empty Directory",
                        message: "This directory was read cleanly and contains 0 items."
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(visible.enumerated()), id: \.element.id) { idx, child in
                                rankedRow(index: idx, child: child, showShare: showShare)
                                if idx < visible.count - 1 {
                                    HairlineDivider().padding(.leading, 32)
                                }
                            }
                        }
                    }

                    if !showAllChildren && totalCount > Self.defaultLimit {
                        HairlineDivider()
                        HStack(spacing: 8) {
                            Text("Showing \(ByteFormatting.formatCount(visible.count)) of \(ByteFormatting.formatCount(totalCount)) items")
                                .workbenchCaption(tint: WorkbenchPalette.secondary)
                            Spacer()
                            Button("Show All \(ByteFormatting.formatCount(totalCount))") {
                                showAllChildren = true
                            }
                            .buttonStyle(.plain)
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.accentText)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(WorkbenchPalette.surface)
                    }
                }
            }
            .background(WorkbenchPalette.canvas)
            .onChange(of: parent.id) { _, _ in
                showAllChildren = false
            }
        }
    }

    private func rankedRow(index: Int, child: DiskNode, showShare: Bool) -> some View {
        let swatches = WorkbenchPalette.treemapSwatches
        let swatch = swatches[min(index, swatches.count - 1)]
        let frac = child.fraction(of: parent.sizeBytes)
        let isFocused = focusedPath == child.path
        let isHovered = hoveredID == child.id
        let guidance = storage.protectionGuidance(for: child.path)
        let isProtected = guidance.isProtected

        return HStack(spacing: 8) {
            Circle()
                .fill(child.isUnreadable ? WorkbenchPalette.amber : swatch.fill)
                .frame(width: 7, height: 7)

            Image(systemName: child.isUnreadable ? "lock.slash" : (child.isDirectory ? "folder.fill" : "doc"))
                .font(.system(size: 12))
                .foregroundStyle(child.isUnreadable ? WorkbenchPalette.amber : (child.isDirectory ? WorkbenchPalette.secondary : WorkbenchPalette.muted))
                .frame(width: 15)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(child.name)
                        .workbenchBody(weight: isFocused ? .semibold : .regular)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if isProtected {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(WorkbenchPalette.amber)
                            .help(guidance.reason)
                            .accessibilityLabel("Protected: \(guidance.title)")
                    } else if child.isPartiallyReadable {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(WorkbenchPalette.amber)
                            .help(child.readState.errorSummary ?? "Partially readable")
                            .accessibilityLabel("Partially readable")
                    }
                }
                SegmentedCapacityBar(
                    totalBytes: max(1, parent.sizeBytes),
                    segments: [CapacitySegment(id: child.id, label: child.name, bytes: child.sizeBytes, tint: swatch.fill)],
                    height: 4
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(child.isUnreadable ? "No Access" : ByteFormatting.format(child.sizeBytes))
                .workbenchMonoMetric(.compact, tint: child.isUnreadable ? WorkbenchPalette.amber : WorkbenchPalette.ink)
                .frame(width: Self.sizeColumnWidth, alignment: .trailing)

            if showShare {
                Text(child.isUnreadable ? "—" : String(format: "%.1f%%", frac * 100))
                    .workbenchCaption()
                    .frame(width: Self.shareColumnWidth, alignment: .trailing)
            }

            Group {
                if child.isDirectory && !child.isUnreadable {
                    Button { onDrillDown(child) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(WorkbenchPalette.secondary)
                            .frame(width: Self.disclosureWidth, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help("Drill into \(child.name)")
                    .accessibilityLabel("Drill into \(child.name)")
                } else {
                    Color.clear.frame(width: Self.disclosureWidth, height: 18)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isFocused ? WorkbenchPalette.selection : (isHovered ? WorkbenchPalette.inset.opacity(0.6) : .clear))
        .contentShape(Rectangle())
        .focusable()
        .focused($keyboardFocusedPath, equals: child.path)
        .onChange(of: keyboardFocusedPath) { _, newPath in
            if newPath == child.path {
                onFocus(child)
            }
        }
        .onKeyPress(.return) {
            if child.isDirectory && !child.isUnreadable { onDrillDown(child); return .handled }
            onFocus(child); return .handled
        }
        .onKeyPress(.rightArrow) {
            if child.isDirectory && !child.isUnreadable { onDrillDown(child); return .handled }
            return .ignored
        }
        .onHover { hovering in hoveredID = hovering ? child.id : nil }
        .onTapGesture(count: 2) { if child.isDirectory { onDrillDown(child) } }
        .onTapGesture(count: 1) { onFocus(child) }
        .contextMenu {
            if child.isDirectory && !child.isUnreadable {
                Button("Drill Into \(child.name)") { onDrillDown(child) }
            }
            Button("Reveal in Finder") { StoragePathActions.revealInFinder(child.path) }
            Button("Copy Path") { StoragePathActions.copyPath(child.path) }
            if !isProtected && !child.isUnreadable {
                Divider()
                Button("Add to Clean Protection Whitelist") { storage.addPathToCleanWhitelist(child.path) }
                Button("Move to Trash…", role: .destructive) { onRequestTrash(child) }
            }
        }
    }
}
