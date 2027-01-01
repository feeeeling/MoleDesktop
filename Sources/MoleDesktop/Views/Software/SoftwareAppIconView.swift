import SwiftUI
import AppKit
import MoleDesktopCore

/// Renders the real `.icns` icon directly bare (no unnecessary box or border, per FlClash `.agents/surfaces.md`),
/// backed by an in-memory cache so hover/selection micro-animations stay 60fps with zero disk I/O stalls,
/// falling back cleanly to a subtle SF Symbol when an app bundle icon is absent.
struct SoftwareAppIconView: View {
    @MainActor
    final class IconCache {
        static let shared = IconCache()
        private let images: NSCache<NSString, NSImage> = {
            let cache = NSCache<NSString, NSImage>()
            cache.countLimit = 120
            cache.totalCostLimit = 16 * 1024 * 1024
            return cache
        }()
        private var misses = Set<String>()

        func clearAll() {
            images.removeAllObjects()
            misses.removeAll()
        }

        func icon(for appPath: String) -> NSImage? {
            if let cached = images.object(forKey: appPath as NSString) {
                return cached
            }
            if misses.contains(appPath) {
                return nil
            }
            let plistPath = "\(appPath)/Contents/Info.plist"
            if let dict = NSDictionary(contentsOfFile: plistPath) {
                let rawName = (dict["CFBundleIconFile"] as? String) ?? (dict["CFBundleIconName"] as? String)
                if let rawName, !rawName.isEmpty {
                    let fileName = rawName.hasSuffix(".icns") ? rawName : "\(rawName).icns"
                    let icnsPath = "\(appPath)/Contents/Resources/\(fileName)"
                    if let img = NSImage(contentsOfFile: icnsPath), img.isValid {
                        images.setObject(img, forKey: appPath as NSString)
                        return img
                    }
                }
            }
            if misses.count >= 256 {
                misses.removeAll(keepingCapacity: false)
            }
            misses.insert(appPath)
            return nil
        }
    }

    @Environment(\.meridianTheme) private var theme
    let app: InstalledApp
    let size: CGFloat

    var body: some View {
        if let icon = IconCache.shared.icon(for: app.path) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .fill(theme.block)
                    .frame(width: size, height: size)
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(theme.primaryInk)
            }
        }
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
