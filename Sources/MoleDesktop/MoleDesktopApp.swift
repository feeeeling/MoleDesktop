import SwiftUI
import AppKit
import MoleDesktopCore

@main
struct MoleDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        // Single-instance native Window(id: "main") so Menu Bar HUD and keyboard shortcuts
        // reliably summon or recreate the unique workbench window without ever focusing Settings (R3-16).
        Window("Mole Workbench", id: "main") {
            ContentView(state: appState)
                .frame(
                    minWidth: WorkbenchMetrics.minWindowSize.width,
                    minHeight: WorkbenchMetrics.minWindowSize.height
                )
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .defaultSize(
            width: WorkbenchMetrics.defaultWindowSize.width,
            height: WorkbenchMetrics.defaultWindowSize.height
        )
        .commands {
            // Remove Cmd+N (single workbench window model)
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Navigate") {
                Button("Home") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .home)
                    appState.openMainWindow()
                }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Button("Storage · Caches") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .storage(.caches))
                    appState.openMainWindow()
                }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Button("Software · Applications") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .software(.applications))
                    appState.openMainWindow()
                }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Button("Maintenance") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .maintenance)
                    appState.openMainWindow()
                }
                .keyboardShortcut("4", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Button("Storage · Disk Map") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .storage(.diskMap))
                    appState.openMainWindow()
                }
                .keyboardShortcut("5", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Divider()

                Button("Settings…") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.openSettings()
                }
                .keyboardShortcut("6", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Divider()

                Button("Command Palette…") {
                    guard !appState.navigation.isModalSheetPresented, NSApp.modalWindow == nil else { return }
                    appState.navigation.toggleCommandPalette()
                    if appState.navigation.isCommandPalettePresented {
                        appState.openMainWindow()
                    }
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(appState.navigation.isModalSheetPresented || NSApp.modalWindow != nil)

                Button(appState.navigation.effectiveInspectorPresented ? "Hide Inspector" : "Show Inspector") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked, appState.navigation.isMainWorkbenchWindowKey else { return }
                    appState.navigation.toggleInspector()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!appState.navigation.hasCollapsibleInspector || appState.navigation.areWorkspaceShortcutsBlocked || !appState.navigation.isMainWindowKey)

                Button("Filter Current List") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked, appState.navigation.isMainWorkbenchWindowKey else { return }
                    appState.navigation.triggerSearchFocus()
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!appState.navigation.canSearchCurrentWorkspace || appState.navigation.areWorkspaceShortcutsBlocked || !appState.navigation.isMainWindowKey)

                Button("Refresh Current View") {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked, appState.navigation.isMainWorkbenchWindowKey else { return }
                    appState.refreshCurrentView()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked || !appState.navigation.isMainWindowKey)
            }
        }

        // Native macOS Settings Scene (automatically handles ⌘, and shares target with ⌘6)
        Settings {
            SettingsView(state: appState)
        }

        MenuBarExtra {
            MenuBarHUDView(state: appState)
        } label: {
            MenuBarStatusLabel(
                telemetry: appState.telemetry,
                keepAwake: appState.keepAwake
            )
        }
        .menuBarExtraStyle(.window)
    }
}

/// Isolated menu bar label so 5s telemetry ticks only invalidate the menu bar item itself.
private struct MenuBarStatusLabel: View {
    let telemetry: TelemetryStore
    let keepAwake: KeepAwakeStore

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: keepAwake.isActive ? "sun.max" : "sparkle")
                .font(.system(size: 11, weight: .regular))
            if !telemetry.menuBarLabelText.isEmpty {
                Text(telemetry.menuBarLabelText)
                    .font(.system(size: 11.5, weight: .regular))
                    .monospacedDigit()
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running quietly in the Menu Bar HUD when main window is closed
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.active?.stopCleanScreenIfNeeded()
        AppState.active?.disableKeepScreenOn()
    }
}
