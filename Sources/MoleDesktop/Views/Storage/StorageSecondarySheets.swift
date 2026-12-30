import SwiftUI
import MoleDesktopCore

private enum SecondaryConfirmFocus: Hashable { case cancel }

/// High-risk Coral confirmation sheet strictly isolated from normal Trash-First cleanup.
struct StorageDeepCleanSheet: View {
    let whitelistError: WhitelistLoadError?
    let isExecuting: Bool
    let onCancel: () -> Void
    let onConfirmDeepClean: () -> Void

    @FocusState private var focused: SecondaryConfirmFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(WorkbenchPalette.coral)
                    .frame(width: 32, height: 32)
                    .background(WorkbenchPalette.coralSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Run Full Deep Clean?").workbenchTitle()
                    Text("High-impact cleanup outside your current checkbox selection.")
                        .workbenchCaption(tint: WorkbenchPalette.coral)
                }
            }

            HairlineDivider()

            if let wlError = whitelistError {
                WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.coralSoft) {
                    VStack(alignment: .leading, spacing: 4) {
                        SemanticStatusPill("Protection Whitelist Unreadable · Blocked", systemImage: "xmark.octagon.fill", tone: .danger)
                        Text(wlError.errorDescription ?? "Deep Clean is blocked until your Clean Protection Whitelist can be safely read.")
                            .workbenchCaption(tint: WorkbenchPalette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Text("Deep Clean runs the full automated cleanup rules across user caches, logs, and developer tool caches while honoring your Clean Protection Whitelist. Unlike standard Move to Trash, matched files may be deleted directly and cannot be recovered from Trash.")
                .workbenchBody(tint: WorkbenchPalette.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HairlineDivider()

            HStack(spacing: 10) {
                Spacer()
                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .focused($focused, equals: .cancel)
                .keyboardShortcut(.defaultAction)

                let canRun = !isExecuting && whitelistError == nil
                Button(action: onConfirmDeepClean) {
                    Text("Run Deep Clean")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canRun ? WorkbenchPalette.onDestructive : WorkbenchPalette.muted)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(canRun ? WorkbenchPalette.destructiveFill : WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canRun)
            }
        }
        .padding(18)
        .frame(width: 460)
        .background(WorkbenchPalette.canvas)
        .onAppear { focused = .cancel }
        .onKeyPress(.escape) { onCancel(); return .handled }
    }
}
