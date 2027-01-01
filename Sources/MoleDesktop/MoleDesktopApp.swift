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
                .onAppear {
                    appState.telemetry.setMainWindowVisible(true)
                    appDelegate.installMenuBarHUDIfNeeded(state: appState)
                }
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
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hudController: HUDPopoverPanelController?
    private var windowCloseObserver: NSObjectProtocol?

    func installMenuBarHUDIfNeeded(state: AppState) {
        guard hudController == nil else { return }
        hudController = HUDPopoverPanelController(state: state)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if windowCloseObserver == nil {
            windowCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: nil,
                queue: .main
            ) { notification in
                guard let closedWindow = notification.object as? NSWindow,
                      !(closedWindow is NSPanel),
                      closedWindow.level == .normal
                else { return }
                Task { @MainActor in
                    let hasOtherMainWindow = NSApp.windows.contains { win in
                        win !== closedWindow && win.isVisible && win.canBecomeMain && win.level == .normal && !(win is NSPanel)
                    }
                    if !hasOtherMainWindow {
                        AppState.active?.handleMainWindowDidClose()
                    }
                }
            }
        }
        if let active = AppState.active {
            active.theme.applySystemAppearance()
            active.theme.applyRuntimeAppIcon()
            installMenuBarHUDIfNeeded(state: active)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let observer = windowCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            windowCloseObserver = nil
        }
        hudController?.teardown()
        hudController = nil
        AppState.active?.stopCleanScreenIfNeeded()
        AppState.active?.keepAwake.disableAll()
        AppState.active?.audioRouting.teardownOnTerminate()
        AppState.active?.thermalFan.restoreSystemAutoOnTerminate()
    }
}
