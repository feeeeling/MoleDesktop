import Foundation

/// Pure UI display helpers for abbreviating user home paths (`~/`), keeping full absolute paths
/// intact for Finder reveal, clipboard copy, `.help` tooltips, and filesystem safety checks.
public enum PathFormatting {
    /// Replaces the current user's home directory prefix with `~` for clean visual display.
    /// Guarantees boundary safety so `/Users/feeling2` is never falsely collapsed when home is `/Users/feeling`.
    public static func abbreviatingHome(_ path: String, homeDirectory: String = NSHomeDirectory()) -> String {
        let trimmedHome = homeDirectory.hasSuffix("/") && homeDirectory.count > 1
            ? String(homeDirectory.dropLast())
            : homeDirectory
        guard !trimmedHome.isEmpty else { return path }

        if path == trimmedHome {
            return "~"
        }
        let prefixWithSlash = trimmedHome + "/"
        if path.hasPrefix(prefixWithSlash) {
            return "~/" + path.dropFirst(prefixWithSlash.count)
        }
        return path
    }

    /// Returns the abbreviated parent directory path (e.g. `~/Library/Developer/Xcode/DerivedData`)
    /// so single-file inspector headers do not repeat the file name already shown as the title.
    public static func abbreviatedParentDirectory(_ path: String, homeDirectory: String = NSHomeDirectory()) -> String {
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
        return abbreviatingHome(parent, homeDirectory: homeDirectory)
    }
}
