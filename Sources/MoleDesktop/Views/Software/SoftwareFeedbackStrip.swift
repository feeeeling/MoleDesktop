import SwiftUI
import MoleDesktopCore

/// Non-silent feedback banner + capped-height scrollable `SafeTrashOutcome` & full failure-reason audit (`R3-08`, `R3-14`).
struct SoftwareFeedbackStrip: View {
    let banner: WorkbenchFeedbackBanner
    let outcomes: [SafeTrashOutcome]
    let onDismiss: () -> Void

    @State private var showOutcomesAudit = false

    private var hasExpandableItems: Bool {
        !outcomes.isEmpty || banner.details.count > 1
    }

    var body: some View {
        let isWarn = banner.tone == .warning || banner.tone == .error
        let fg = banner.tone == .error ? WorkbenchPalette.coral : (isWarn ? WorkbenchPalette.amber : WorkbenchPalette.accentText)
        let bg = banner.tone == .error ? WorkbenchPalette.coralSoft : (isWarn ? WorkbenchPalette.amberSoft : WorkbenchPalette.accentSoft)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: isWarn ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(fg)
                VStack(alignment: .leading, spacing: 1) {
                    Text(banner.message).workbenchCaption(weight: .medium, tint: WorkbenchPalette.ink)
                    if let detail = banner.detail, !detail.isEmpty, !showOutcomesAudit {
                        Text(detail).workbenchCaption(tint: WorkbenchPalette.secondary).lineLimit(2)
                    }
                }
                Spacer()
                if hasExpandableItems {
                    let count = max(outcomes.count, banner.details.count)
                    Button(showOutcomesAudit ? "Hide Details" : "Details (\(count))") {
                        showOutcomesAudit.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(fg)
                }
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.muted)
                }
                .buttonStyle(.plain)
                .help("Dismiss feedback")
                .accessibilityLabel("Dismiss feedback")
            }

            if showOutcomesAudit && hasExpandableItems {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        if !outcomes.isEmpty {
                            ForEach(Array(outcomes.enumerated()), id: \.offset) { _, outcome in
                                HStack(spacing: 6) {
                                    Image(systemName: outcome.didMoveToTrash ? "checkmark.circle" : "exclamationmark.circle")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(outcome.didMoveToTrash ? WorkbenchPalette.accentText : WorkbenchPalette.amber)
                                    Text(outcome.userFacingMessage).workbenchPath(lineLimit: 2)
                                }
                            }
                        } else {
                            ForEach(Array(banner.details.enumerated()), id: \.offset) { idx, reason in
                                Text("\(idx + 1). \(reason)")
                                    .workbenchCaption(tint: WorkbenchPalette.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 116)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(bg)
    }
}
