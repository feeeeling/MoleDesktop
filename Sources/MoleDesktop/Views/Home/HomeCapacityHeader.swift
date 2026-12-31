import SwiftUI
import MoleDesktopCore

/// Compact bilingual helper formatting hardware identity lines for Overview & About views.
enum HomeHardwareFormatter {
    static func shortModel(_ hardware: HardwareInfo) -> String {
        hardware.model.isEmpty ? "Mac" : hardware.model
    }

    static func shortOS(_ hardware: HardwareInfo) -> String {
        let base = hardware.osVersion.components(separatedBy: " (").first ?? hardware.osVersion
        if let refresh = hardware.refreshRate, !refresh.isEmpty {
            return "\(base) · \(refresh)"
        }
        return base.isEmpty ? "macOS 14+" : base
    }
}
