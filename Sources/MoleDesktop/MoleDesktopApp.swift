import SwiftUI
import AppKit
import MoleDesktopCore

@main
struct MoleDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        let lang = appState.l10n.resolved

        Window("MoleDesktop", id: "main") {
            ContentView(state: appState)
                .frame(
                    minWidth: MeridianMetrics.minWindowSize.width,
                    minHeight: MeridianMetrics.minWindowSize.height
                )
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(
            width: MeridianMetrics.defaultWindowSize.width,
            height: MeridianMetrics.defaultWindowSize.height
        )
        .commands {
            // Single-instance workbench window (disable Cmd+N)
            CommandGroup(replacing: .newItem) {}

            // Route macOS App Settings (⌘,) directly into the embedded workbench Settings stage
            CommandGroup(replacing: .appSettings) {
                Button(L10n.settingsEllipsis(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)
            }

            CommandMenu(L10n.menuNavigate(lang)) {
                Button(L10n.navOverview(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .home)
                    appState.openMainWindow()
                }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Button(L10n.navClean(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .storage(.caches))
                    appState.openMainWindow()
                }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Button(L10n.navDisk(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .storage(.diskMap))
                    appState.openMainWindow()
                }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Button(L10n.navApps(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .software(.applications))
                    appState.openMainWindow()
                }
                .keyboardShortcut("4", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Button(L10n.navCare(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.navigation.apply(route: .maintenance)
                    appState.openMainWindow()
                }
                .keyboardShortcut("5", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Divider()

                Button(L10n.settingsEllipsis(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked else { return }
                    appState.openSettings()
                }
                .keyboardShortcut("6", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked)

                Divider()

                Button(L10n.commandPaletteEllipsis(lang)) {
                    guard !appState.navigation.isModalSheetPresented, NSApp.modalWindow == nil else { return }
                    appState.navigation.toggleCommandPalette()
                    if appState.navigation.isCommandPalettePresented {
                        appState.openMainWindow()
                    }
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(appState.navigation.isModalSheetPresented || NSApp.modalWindow != nil)

                Button(appState.navigation.effectiveInspectorPresented ? L10n.hideInspector(lang) : L10n.showInspector(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked, appState.navigation.isMainWorkbenchWindowKey else { return }
                    appState.navigation.toggleInspector()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!appState.navigation.hasCollapsibleInspector || appState.navigation.areWorkspaceShortcutsBlocked || !appState.navigation.isMainWindowKey)

                Button(L10n.filterCurrentList(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked, appState.navigation.isMainWorkbenchWindowKey else { return }
                    appState.navigation.triggerSearchFocus()
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!appState.navigation.canSearchCurrentWorkspace || appState.navigation.areWorkspaceShortcutsBlocked || !appState.navigation.isMainWindowKey)

                Button(L10n.refresh(lang)) {
                    guard !appState.navigation.areWorkspaceShortcutsBlocked, appState.navigation.isMainWorkbenchWindowKey else { return }
                    appState.refreshCurrentView()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(appState.navigation.areWorkspaceShortcutsBlocked || !appState.navigation.isMainWindowKey)
            }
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
        AppState.active?.theme.applySystemAppearance()
        AppState.active?.theme.applyRuntimeAppIcon()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.active?.stopCleanScreenIfNeeded()
        AppState.active?.disableKeepScreenOn()
    }
}
