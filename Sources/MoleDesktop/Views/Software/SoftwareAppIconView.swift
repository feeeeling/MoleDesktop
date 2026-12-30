import SwiftUI
import AppKit
import MoleDesktopCore

/// Renders the real `.icns` icon directly from the app bundle (reliable in both live and sandboxed contexts),
/// falling back cleanly to a crisp rounded SF Symbol badge when an app bundle is absent or has no readable icon.
struct SoftwareAppIconView: View {
    let app: InstalledApp
    let size: CGFloat

    var body: some View {
        if let icon = loadBundleIcon() {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(WorkbenchPalette.inset)
                    .frame(width: size, height: size)
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .foregroundStyle(WorkbenchPalette.secondary)
            }
        }
    }

    private func loadBundleIcon() -> NSImage? {
        let plistPath = "\(app.path)/Contents/Info.plist"
        guard let dict = NSDictionary(contentsOfFile: plistPath) else { return nil }
        let rawName = (dict["CFBundleIconFile"] as? String) ?? (dict["CFBundleIconName"] as? String)
        if let rawName, !rawName.isEmpty {
            let fileName = rawName.hasSuffix(".icns") ? rawName : "\(rawName).icns"
            let icnsPath = "\(app.path)/Contents/Resources/\(fileName)"
            if let img = NSImage(contentsOfFile: icnsPath), img.isValid {
                return img
            }
        }
        return nil
    }

    private var fallbackSymbol: String {
        let lower = app.name.lowercased()
        if lower.contains("xcode") { return "hammer.fill" }
        if lower.contains("docker") { return "shippingbox.fill" }
        if lower.contains("photoshop") || lower.contains("adobe") { return "paintbrush.pointed.fill" }
        if lower.contains("arc") || lower.contains("safari") { return "safari.fill" }
        if lower.contains("slack") { return "bubble.left.and.bubble.right.fill" }
        if lower.contains("zoom") { return "video.fill" }
        return "app.fill"
    }
}
