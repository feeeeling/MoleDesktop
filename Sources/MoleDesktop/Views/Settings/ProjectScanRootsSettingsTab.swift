import SwiftUI
import MoleDesktopCore

/// Dedicated About Settings pane displaying MoleDesktop identity, native macOS 14+ posture,
/// engine version, and GPL-3.0-or-later open-source license attribution.
struct ProjectScanRootsSettingsTab: View {
    let store: SoftwareMaintenanceStore

    var body: some View {
        let env = store.environmentInfo

        Form {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(WorkbenchPalette.accentSoft)
                            .frame(width: 48, height: 48)
                        Image(systemName: "sparkle")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(WorkbenchPalette.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("MoleDesktop · Quiet Precision Workbench").workbenchTitle()
                        Text("Native macOS 14.0+ SwiftUI & AppKit · Powered by Mole CLI v\(env.version)")
                            .workbenchCaption(tint: WorkbenchPalette.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Safety & Open-Source Attribution") {
                Text("MoleDesktop follows Trash-First verification and explicit confirmation protocols so files remain recoverable unless you deliberately select an advanced operation.")
                    .workbenchCaption(tint: WorkbenchPalette.secondary)
                LabeledContent("License") {
                    Text("GNU General Public License v3.0 or later (GPL-3.0)")
                        .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                }
                LabeledContent("Upstream Project") {
                    Text("https://mole.fit")
                        .workbenchCaption(weight: .medium, tint: WorkbenchPalette.accentText)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(WorkbenchPalette.canvas)
    }
}
