import Foundation

public enum ByteFormatting {
    private static let integerFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        return f
    }()

    /// Formats byte counts with consistent decimal precision for aligned tabular columns:
    /// `>= 1 TB` -> 2 decimals, `>= 1 GB` -> 2 decimals (e.g. `5.60 GB`, `111.44 GB`),
    /// `>= 1 MB` -> whole MB (or 1 decimal `< 10 MB`), `< 1 MB` -> KB / B.
    public static func format(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let d = Double(clamped)
        if d >= 1_000_000_000_000.0 {
            return String(format: "%.2f TB", d / 1_000_000_000_000.0)
        } else if d >= 1_000_000_000.0 {
            return String(format: "%.2f GB", d / 1_000_000_000.0)
        } else if d >= 10_000_000.0 {
            return String(format: "%.0f MB", d / 1_000_000.0)
        } else if d >= 1_000_000.0 {
            return String(format: "%.1f MB", d / 1_000_000.0)
        } else if d >= 1_000.0 {
            return String(format: "%.0f KB", d / 1_000.0)
        } else {
            return "\(clamped) B"
        }
    }

    public static func formatCount(_ count: Int) -> String {
        integerFormatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    /// Natural English singular/plural formatting with thousands separators (zero mechanical `(s)`).
    public static func pluralized(_ count: Int, singular: String, plural: String? = nil) -> String {
        let word = count == 1 ? singular : (plural ?? "\(singular)s")
        return "\(formatCount(count)) \(word)"
    }

    public static func formatCompactGB(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        if clamped == 0 {
            return "0 B"
        }
        // Avoid misleading "0.00 GB" badges for small positive volumes (< 10 MB)
        if clamped < 10_000_000 {
            return format(clamped)
        }
        if clamped < 1_000_000_000 {
            return format(clamped)
        }
        let gb = Double(clamped) / 1_000_000_000.0
        if gb >= 100 {
            return String(format: "%.0f GB", gb)
        } else if gb >= 10 {
            return String(format: "%.1f GB", gb)
        } else {
            return String(format: "%.2f GB", gb)
        }
    }

    public static func formatRateMBs(_ mbs: Double) -> String {
        let v = max(0, mbs)
        if v < 0.001 {
            return "0 KB/s"
        } else if v < 1.0 {
            return String(format: "%.0f KB/s", v * 1024.0)
        } else if v < 100.0 {
            return String(format: "%.1f MB/s", v)
        } else {
            return String(format: "%.0f MB/s", v)
        }
    }

    /// Parses human-readable byte strings such as "15.61GB", "416.7MB", "86KB", "0B", "1.2 GiB".
    public static func parseHumanSize(_ text: String) -> Int64? {
        let pattern = #"(\d+(?:\.\d+)?)\s*(TB|TiB|GB|GiB|MB|MiB|KB|KiB|B)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              let valueRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let number = Double(text[valueRange])
        else {
            return nil
        }

        let unit = text[unitRange].uppercased()
        let multiplier: Double
        switch unit {
        case "B": multiplier = 1
        case "KB": multiplier = 1_000
        case "KIB": multiplier = 1_024
        case "MB": multiplier = 1_000_000
        case "MIB": multiplier = 1_048_576
        case "GB": multiplier = 1_000_000_000
        case "GIB": multiplier = 1_073_741_824
        case "TB": multiplier = 1_000_000_000_000
        case "TIB": multiplier = 1_099_511_627_776
        default: return nil
        }
        return Int64(number * multiplier)
    }
}
