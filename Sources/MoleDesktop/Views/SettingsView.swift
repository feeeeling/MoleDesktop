import AppKit
import SwiftUI
import MoleDesktopCore

/// Genuine macOS native Settings Scene (`⌘,` / `⌘6`) built with native SwiftUI `TabView`
/// icon tabs (General / Menu Bar / Protection & Scan / History / About) and `.formStyle(.grouped)` panes (`R2-10`, `R3-26`).
struct SettingsView: View {
    let state: AppState

    enum SettingsTab: String, CaseIterable, Identifiable, Hashable {
        case general
        case menuBar
        case protectionAndScan
        case history
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: return "General"
            case .menuBar: return "Menu Bar"
            case .protectionAndScan: return "Protection & Scan"
            case .history: return "History"
            case .about: return "About"
            }
        }

        var systemImage: String {
            switch self {
            case .general: return "gearshape"
            case .menuBar: return "menubar.rectangle"
            case .protectionAndScan: return "shield.lefthalf.filled"
            case .history: return "clock.arrow.circlepath"
            case .about: return "info.circle"
            }
        }
        var idealContentHeight: CGFloat {
            switch self {
            case .general: return 490
            case .menuBar: return 220
            case .protectionAndScan: return 580
            case .history: return 450
            case .about: return 270
            }
        }

        var minContentHeight: CGFloat {
            switch self {
            case .general: return 420
            case .menuBar: return 190
            case .protectionAndScan: return 460
            case .history: return 360
            case .about: return 230
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: SettingsTab
    @State private var settingsWindow: NSWindow?

    init(state: AppState, initialTab: SettingsTab = .general) {
        self.state = state
        self._selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            GeneralMenuBarSettingsTab(state: state, section: .general)
                .frame(minHeight: SettingsTab.general.minContentHeight, idealHeight: SettingsTab.general.idealContentHeight)
                .tabItem {
                    Label(SettingsTab.general.title, systemImage: SettingsTab.general.systemImage)
                }
                .tag(SettingsTab.general)

            GeneralMenuBarSettingsTab(state: state, section: .menuBar)
                .frame(minHeight: SettingsTab.menuBar.minContentHeight, idealHeight: SettingsTab.menuBar.idealContentHeight)
                .tabItem {
                    Label(SettingsTab.menuBar.title, systemImage: SettingsTab.menuBar.systemImage)
                }
                .tag(SettingsTab.menuBar)

            ProtectionRulesSettingsTab(store: state.softwareMaintenance)
                .frame(minHeight: SettingsTab.protectionAndScan.minContentHeight, idealHeight: SettingsTab.protectionAndScan.idealContentHeight)
                .tabItem {
                    Label(SettingsTab.protectionAndScan.title, systemImage: SettingsTab.protectionAndScan.systemImage)
                }
                .tag(SettingsTab.protectionAndScan)

            HistoryEngineSettingsTab(store: state.softwareMaintenance)
                .frame(minHeight: SettingsTab.history.minContentHeight, idealHeight: SettingsTab.history.idealContentHeight)
                .tabItem {
                    Label(SettingsTab.history.title, systemImage: SettingsTab.history.systemImage)
                }
                .tag(SettingsTab.history)

            ProjectScanRootsSettingsTab(store: state.softwareMaintenance)
                .frame(minHeight: SettingsTab.about.minContentHeight, idealHeight: SettingsTab.about.idealContentHeight)
                .tabItem {
                    Label(SettingsTab.about.title, systemImage: SettingsTab.about.systemImage)
                }
                .tag(SettingsTab.about)
        }
        .frame(
            minWidth: 640,
            idealWidth: 680,
            minHeight: selectedTab.minContentHeight,
            idealHeight: selectedTab.idealContentHeight
        )
        .background(WorkbenchPalette.canvas)
        .background(
            SettingsWindowAccessor { window in
                if settingsWindow !== window {
                    settingsWindow = window
                    resizeSettingsWindow(for: selectedTab, animated: false)
                }
            }
        )
        .onChange(of: selectedTab) { _, newTab in
            resizeSettingsWindow(for: newTab, animated: true)
        }
        .onAppear {
            state.softwareMaintenance.reloadProtectionAndScanConfig()
            resizeSettingsWindow(for: selectedTab, animated: false)
        }
    }

    /// Smoothly resizes the hosting Settings `NSWindow` to match the active tab's ideal height
    /// while keeping the top edge pinned and respecting user horizontal width (`R2-10`).
    private func resizeSettingsWindow(for tab: SettingsTab, animated: Bool) {
        let candidateWindow: NSWindow? = {
            if let settingsWindow { return settingsWindow }
            if let keyWin = NSApp.keyWindow, !WorkbenchNavigationStore.isPrimaryWorkbenchWindow(keyWin) {
                return keyWin
            }
            return nil
        }()
        guard let window = candidateWindow else { return }
        let currentWidth = max(640, window.contentLayoutRect.width)
        let targetContentSize = NSSize(width: currentWidth, height: tab.idealContentHeight)
        let targetFrameSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: targetContentSize)).size
        var frame = window.frame
        let heightDelta = targetFrameSize.height - frame.size.height
        guard abs(heightDelta) > 1.0 else { return }
        frame.origin.y -= heightDelta
        frame.size.height = targetFrameSize.height
        window.setFrame(frame, display: true, animate: animated && !reduceMotion)
    }
}

private struct SettingsWindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                onResolve(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                onResolve(window)
            }
        }
    }
}
