import SwiftUI
import AppKit
import MoleDesktopCore

/// History & Engine Settings pane built with native macOS `.formStyle(.grouped)`.
/// Uses explicit `historyLoadState` (`R3-19`) so history read failures display an actionable error + Retry
/// instead of falsely claiming "No cleanup or maintenance sessions have been recorded yet."
struct HistoryEngineSettingsTab: View {
    let store: SoftwareMaintenanceStore

    var body: some View {
        let env = store.environmentInfo

        Form {
            Section("Mole Engine & Environment") {
                LabeledContent("Status") {
                    Text(env.isAvailable ? "Verified · v\(env.version)" : "CLI Not Found")
                        .workbenchCaption(weight: .semibold, tint: env.isAvailable ? WorkbenchPalette.accentText : WorkbenchPalette.amber)
                }
                LabeledContent("Binary Path") {
                    HStack(spacing: 8) {
                        Text(env.cliPath ?? "Not found in /opt/homebrew/bin or /usr/local/bin")
                            .workbenchPath(lineLimit: 1)
                        if let path = env.cliPath {
                            Button("Reveal") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                            }
                            .controlSize(.small)
                        }
                    }
                }
                LabeledContent("Platform") {
                    Text("\(env.macOSVersion.isEmpty ? "macOS 14+" : env.macOSVersion) · \(env.architecture.isEmpty ? "Apple Silicon" : env.architecture)")
                        .workbenchCaption(tint: WorkbenchPalette.ink)
                }
                LabeledContent("Install & SIP") {
                    HStack(spacing: 8) {
                        Text("\(env.installMethod) · SIP \(env.sipStatus)")
                            .workbenchCaption(tint: WorkbenchPalette.ink)
                        Button("Re-verify") { store.refreshEnvironment() }
                            .controlSize(.small)
                            .disabled(store.isCheckingEnvironment)
                    }
                }
            }

            Section("Recent Operation History") {
                switch store.historyLoadState {
                case .loading:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Loading recent operation history…").workbenchCaption()
                    }
                case .failed(let message):
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(WorkbenchPalette.coral)
                            Text("Could not load operation history")
                                .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                            Spacer()
                            Button("Retry") { store.refreshEnvironment() }
                                .controlSize(.small)
                                .disabled(store.isCheckingEnvironment)
                        }
                        Text(message)
                            .workbenchCaption(tint: WorkbenchPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .loaded:
                    if let sessions = store.historySnapshot?.sessions, !sessions.isEmpty {
                        ForEach(sessions.prefix(10)) { session in
                            HStack(spacing: 10) {
                                Text(session.command ?? "operation")
                                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                                Text(session.summary ?? "Completed")
                                    .workbenchCaption(tint: WorkbenchPalette.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(session.timestamp ?? "—").workbenchCaption()
                            }
                        }
                    } else {
                        Text("No cleanup or maintenance sessions have been recorded yet.")
                            .workbenchCaption(tint: WorkbenchPalette.muted)
                    }
                case .empty:
                    Text("No cleanup or maintenance sessions have been recorded yet.")
                        .workbenchCaption(tint: WorkbenchPalette.muted)
                default:
                    HStack {
                        Text("History has not been loaded yet.")
                            .workbenchCaption(tint: WorkbenchPalette.muted)
                        Spacer()
                        Button("Load History") { store.refreshEnvironment() }
                            .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(WorkbenchPalette.canvas)
    }
}
