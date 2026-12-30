import SwiftUI
import MoleDesktopCore

/// General & Menu Bar Settings panes built with native macOS `.formStyle(.grouped)`.
struct GeneralMenuBarSettingsTab: View {
    enum SectionMode { case general, menuBar }

    let state: AppState
    let section: SectionMode

    private static let shortcutRows: [(title: String, keys: String)] = [
        ("Home Overview", "⌘1"),
        ("Storage · Caches", "⌘2"),
        ("Software · Applications", "⌘3"),
        ("System Maintenance", "⌘4"),
        ("Storage · Disk Map", "⌘5"),
        ("Settings", "⌘, / ⌘6"),
        ("Command Palette", "⌘K"),
        ("Toggle Right Inspector", "⌘⌥I"),
        ("Filter Active Table", "⌘F"),
        ("Refresh Current Workspace", "⌘R")
    ]

    var body: some View {
        @Bindable var telemetry = state.telemetry

        Form {
            if section == .general {
                Section("Live Telemetry") {
                    Toggle("Automatic 5-second telemetry polling", isOn: Binding(
                        get: { telemetry.isAutoRefreshEnabled },
                        set: { telemetry.setAutoRefresh($0) }
                    ))
                    HStack {
                        Text("Updates Home and Menu Bar metrics without redrawing Storage or Software tables.")
                            .workbenchCaption()
                        Spacer()
                        Button("Refresh Now") { Task { await telemetry.refreshNow() } }
                            .controlSize(.small)
                            .disabled(telemetry.isRefreshing)
                    }
                }

                Section("Keyboard Shortcuts") {
                    ForEach(Self.shortcutRows, id: \.title) { row in
                        HStack {
                            Text(row.title).workbenchBody()
                            Spacer()
                            KeycapHint(row.keys)
                        }
                    }
                }
            } else {
                Section("Menu Bar Indicator") {
                    Picker("Metric Style", selection: $telemetry.menuBarMetricStyle) {
                        ForEach(MenuBarMetricStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    HStack {
                        Text("Current Preview").workbenchBody()
                        Spacer()
                        Text(telemetry.menuBarLabelText.isEmpty ? "Icon Only" : telemetry.menuBarLabelText)
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.accentText)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(WorkbenchPalette.canvas)
    }
}
