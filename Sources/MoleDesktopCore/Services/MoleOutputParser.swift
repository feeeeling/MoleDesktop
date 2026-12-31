import Foundation

public enum MoleOutputParser {
    private static let ansiRegex = try? NSRegularExpression(
        pattern: #"\u{001B}\[[0-9;]*[a-zA-Z]|\r"#,
        options: []
    )

    public static func stripANSI(_ input: String) -> String {
        guard let regex = ansiRegex else { return input }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: "")
    }

    // MARK: - mo --version

    public static func parseVersionOutput(
        _ raw: String,
        cliPath: String?,
        engineSource: MoleEngineSource? = nil
    ) -> MoleEnvironmentInfo {
        let cleaned = stripANSI(raw)
        let resolvedSource: MoleEngineSource
        if let engineSource {
            resolvedSource = engineSource
        } else if let cliPath {
            resolvedSource = .system(path: cliPath)
        } else {
            resolvedSource = .unavailable
        }

        var info = MoleEnvironmentInfo(
            cliPath: cliPath,
            version: "Unknown",
            isAvailable: cliPath != nil,
            rawVersionOutput: cleaned.trimmingCharacters(in: .whitespacesAndNewlines),
            engineSource: resolvedSource
        )

        for line in cleaned.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Mole version ") {
                info.version = trimmed.replacingOccurrences(of: "Mole version ", with: "")
            } else if trimmed.hasPrefix("macOS:") {
                info.macOSVersion = trimmed.replacingOccurrences(of: "macOS:", with: "").trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("Architecture:") {
                info.architecture = trimmed.replacingOccurrences(of: "Architecture:", with: "").trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("SIP:") {
                info.sipStatus = trimmed.replacingOccurrences(of: "SIP:", with: "").trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("Install:") {
                info.installMethod = trimmed.replacingOccurrences(of: "Install:", with: "").trimmingCharacters(in: .whitespaces)
            }
        }
        if resolvedSource.isBundled {
            info.installMethod = "Bundled"
        }
        return info
    }

    // MARK: - mo clean --dry-run & clean-list.txt

    public static func parseCleanListFile(
        _ content: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> [String: [CleanFileEntry]] {
        var byCategory: [String: [CleanFileEntry]] = [:]
        var currentCategory = "General"

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            if line.hasPrefix("=== ") && line.hasSuffix(" ===") {
                let start = line.index(line.startIndex, offsetBy: 4)
                let end = line.index(line.endIndex, offsetBy: -4)
                currentCategory = String(line[start..<end]).trimmingCharacters(in: .whitespaces)
                continue
            }

            // Format: ~/Library/Caches/Foo  # 41KB[, 3 items][, counted under ~/Library/Caches]
            let parts = line.components(separatedBy: "  # ")
            let path = parts[0].trimmingCharacters(in: .whitespaces)
            guard path.hasPrefix("/") || path.hasPrefix("~") else { continue }
            let expandedPath = PathSafetyGuard.expandAndStandardize(path, homeDirectory: homeDirectory)
            let commentPart = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : "0B"
            let commentSegments = commentPart.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let sizeToken = commentSegments.first ?? commentPart
            let sizeBytes = ByteFormatting.parseHumanSize(sizeToken) ?? 0

            // R4-02: Preserve engine `counted under <ancestor>` relationship from bin/clean.sh:552-567
            var coveredByAncestor: String? = nil
            for segment in commentSegments.dropFirst() {
                if segment.lowercased().hasPrefix("counted under ") {
                    let rawAncestor = String(segment.dropFirst("counted under ".count)).trimmingCharacters(in: .whitespaces)
                    if !rawAncestor.isEmpty {
                        coveredByAncestor = PathSafetyGuard.expandAndStandardize(rawAncestor, homeDirectory: homeDirectory)
                    }
                }
            }

            let snapshot = FileIdentitySnapshot.capture(at: expandedPath, homeDirectory: homeDirectory)
            let isProtectedOrInTrash = PathSafetyGuard.isProtected(expandedPath, homeDirectory: homeDirectory)
                || PathSafetyGuard.isInTrash(expandedPath, homeDirectory: homeDirectory)

            // R3-02: Missing scan identity snapshot MUST NEVER default to selected
            let entry = CleanFileEntry(
                category: currentCategory,
                path: expandedPath,
                sizeBytes: sizeBytes,
                sizeDisplay: sizeToken,
                coveredByAncestorPath: coveredByAncestor,
                identitySnapshot: snapshot,
                isSelected: snapshot != nil && !isProtectedOrInTrash
            )
            byCategory[currentCategory, default: []].append(entry)
        }

        for key in byCategory.keys {
            byCategory[key]?.sort { $0.sizeBytes > $1.sizeBytes }
        }
        return byCategory
    }

    public static func parseCleanDryRun(
        stdout: String,
        cleanListContent: String? = nil,
        homeDirectory: String = NSHomeDirectory()
    ) -> CleanScanResult {
        let cleaned = stripANSI(stdout)
        var result = CleanScanResult(rawOutput: cleaned, scannedAt: Date())
        var categories: [CleanCategory] = []
        var currentIndex: Int?

        let lines = cleaned.components(separatedBy: .newlines)
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if trimmed.contains("System caches need sudo") {
                result.systemCachesNeedSudo = true
                continue
            }
            if trimmed.hasPrefix("⚙ Whitelist:") {
                result.whitelistSummary = trimmed.replacingOccurrences(of: "⚙ ", with: "")
                continue
            }
            if trimmed.hasPrefix("Potential space:") {
                let valuePart = trimmed.replacingOccurrences(of: "Potential space:", with: "").trimmingCharacters(in: .whitespaces)
                let segments = valuePart.components(separatedBy: "·").map { $0.trimmingCharacters(in: .whitespaces) }
                if let first = segments.first {
                    result.potentialSpaceText = first
                    result.potentialSpaceBytes = ByteFormatting.parseHumanSize(first) ?? 0
                }
                if segments.count > 1 {
                    let digits = segments[1].components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
                    result.totalItemCount = Int(digits) ?? 0
                }
                continue
            }
            if trimmed.hasPrefix("Detailed file list:") {
                result.detailListPath = trimmed.replacingOccurrences(of: "Detailed file list:", with: "").trimmingCharacters(in: .whitespaces)
                continue
            }
            if trimmed.hasPrefix("Skipped in this preview") {
                result.skippedNote = trimmed
                continue
            }

            if trimmed.hasPrefix("➤ ") {
                let catName = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                categories.append(CleanCategory(name: catName))
                currentIndex = categories.count - 1
                continue
            }

            guard let idx = currentIndex else { continue }

            if trimmed.hasPrefix("○ ") || trimmed.hasPrefix("⊙ ") || trimmed.hasPrefix("✓ ") {
                let kind: CleanItemKind
                if trimmed.hasPrefix("○ ") {
                    kind = .cleanable
                } else if trimmed.hasPrefix("⊙ ") {
                    kind = .informational
                } else {
                    kind = .nothingToClean
                }

                let body = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                let parts = body.components(separatedBy: " · ")
                let title = parts.first?.trimmingCharacters(in: .whitespaces) ?? body
                let detail = parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : ""
                let bytes = ByteFormatting.parseHumanSize(detail) ?? 0
                let count = extractItemCount(from: detail)

                let item = CleanSummaryItem(
                    title: title,
                    detail: detail,
                    estimatedBytes: bytes,
                    itemCount: count,
                    kind: kind
                )
                categories[idx].summaryItems.append(item)
            } else if trimmed.hasPrefix("~/") || trimmed.hasPrefix("/") {
                if var last = categories[idx].summaryItems.popLast() {
                    let sample = trimmed.components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespaces)
                    last = CleanSummaryItem(
                        id: last.id,
                        title: last.title,
                        detail: last.detail,
                        estimatedBytes: last.estimatedBytes,
                        itemCount: last.itemCount,
                        kind: last.kind,
                        samplePath: sample
                    )
                    categories[idx].summaryItems.append(last)
                }
            }
        }

        if let listText = cleanListContent {
            let filesByCat = parseCleanListFile(listText, homeDirectory: homeDirectory)
            for i in categories.indices {
                if let matched = filesByCat[categories[i].name] {
                    categories[i].files = matched
                }
            }
            // R3-06: When stdout already established the scan's categories, never append foreign
            // detail-file categories that were absent from stdout.
            if categories.isEmpty {
                for (catName, entries) in filesByCat {
                    categories.append(CleanCategory(name: catName, summaryItems: [], files: entries))
                }
            }
        }

        result.categories = categories
        if result.potentialSpaceBytes == 0 {
            let summed = categories.reduce(Int64(0)) { $0 + $1.displayEstimatedBytes }
            result.potentialSpaceBytes = summed
            if summed > 0 {
                result.potentialSpaceText = ByteFormatting.format(summed)
            }
        }
        return result
    }

    private static func extractItemCount(from detail: String) -> Int? {
        let pattern = #"(\d+)\s+(?:items?|dirs?|files?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(detail.startIndex..<detail.endIndex, in: detail)
        guard let match = regex.firstMatch(in: detail, range: range),
              let r = Range(match.range(at: 1), in: detail)
        else { return nil }
        return Int(detail[r])
    }

    // MARK: - mo installer --dry-run

    public static func parseInstallerDryRun(
        _ raw: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> [InstallerEntry] {
        let cleaned = stripANSI(raw)
        var entries: [InstallerEntry] = []

        let pattern = #"^\s*(.+?\.(?:dmg|pkg|iso|xip|zip))\s+(\d+(?:\.\d+)?\s*(?:TB|GB|MB|KB|B))\s*\|\s*(.+?)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        for line in cleaned.components(separatedBy: .newlines) {
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: nsRange),
                  let nameR = Range(match.range(at: 1), in: line),
                  let sizeR = Range(match.range(at: 2), in: line),
                  let srcR = Range(match.range(at: 3), in: line)
            else { continue }

            let name = String(line[nameR]).trimmingCharacters(in: .whitespaces)
            let sizeDisplay = String(line[sizeR]).trimmingCharacters(in: .whitespaces)
            let source = String(line[srcR]).trimmingCharacters(in: .whitespaces)
            let sizeBytes = ByteFormatting.parseHumanSize(sizeDisplay) ?? 0
            let resolved = resolveInstallerPath(fileName: name, sourceLabel: source, homeDirectory: homeDirectory)
            let identity = resolved.flatMap { FileIdentitySnapshot.capture(at: $0, homeDirectory: homeDirectory) }

            entries.append(
                InstallerEntry(
                    fileName: name,
                    sourceLabel: source,
                    resolvedPath: resolved,
                    sizeDisplay: sizeDisplay,
                    sizeBytes: sizeBytes,
                    identitySnapshot: identity,
                    isSelected: false
                )
            )
        }
        return entries.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    private static func resolveInstallerPath(fileName: String, sourceLabel: String, homeDirectory: String) -> String? {
        let fm = FileManager.default
        let candidates: [String]
        switch sourceLabel.lowercased() {
        case "downloads":
            candidates = ["\(homeDirectory)/Downloads/\(fileName)"]
        case "documents":
            candidates = ["\(homeDirectory)/Documents/\(fileName)"]
        case "desktop":
            candidates = ["\(homeDirectory)/Desktop/\(fileName)"]
        case "homebrew":
            candidates = [
                "\(homeDirectory)/Library/Caches/Homebrew/downloads/\(fileName)",
                "\(homeDirectory)/Library/Caches/Homebrew/\(fileName)"
            ]
        default:
            candidates = [
                "\(homeDirectory)/\(sourceLabel)/\(fileName)",
                "\(homeDirectory)/Downloads/\(fileName)"
            ]
        }
        for path in candidates where fm.fileExists(atPath: path) {
            return path
        }
        if sourceLabel.lowercased() == "homebrew" {
            let dir = "\(homeDirectory)/Library/Caches/Homebrew/downloads"
            if let items = try? fm.contentsOfDirectory(atPath: dir),
               let found = items.first(where: { $0.hasSuffix(fileName) }) {
                return "\(dir)/\(found)"
            }
        }
        return nil
    }

    // MARK: - mo optimize --dry-run / mo optimize

    public static let optimizeTaskDescriptions: [String: String] = [
        "Finder Cache Refresh": "Refresh QuickLook thumbnails and Icon Services cache.",
        "App State Cleanup": "Remove stale saved application states older than 30 days.",
        "Broken Config Repair": "Detect and repair corrupted preference (.plist) files.",
        "Network Cache Refresh": "Flush DNS resolver cache to clear stale lookups.",
        "Database Optimization": "Vacuum SQLite databases for Mail, Safari, and Messages when closed.",
        "Prevent Finder .DS_Store": "Prevent Finder from writing .DS_Store files on network & USB volumes.",
        "Legacy Overrides": "Audit hidden App Nap and disk-image verification overrides.",
        "Network Stack Refresh": "Refresh routing table and ARP cache for network stability.",
        "Permission Repair": "Verify and repair user home directory permissions.",
        "Spotlight Optimization": "Check Spotlight indexing health and rebuild only if degraded.",
        "Spotlight Orphan Rules": "Remove Spotlight rules pointing to uninstalled applications.",
        "Periodic Maintenance": "Run macOS maintenance scripts when available.",
        "Shared File Lists": "Repair Finder sidebar favorites and recent document lists.",
        "Disk Health": "Verify filesystem health status.",
        "Login Items": "Audit Login Items for broken or orphaned entries.",
        "Quarantine Database Cleanup": "Clean old Gatekeeper download quarantine tracking entries.",
        "Launch Agents Cleanup": "Identify LaunchAgents referencing missing executables.",
        "Notifications": "Clean old delivered Notification Center records.",
        "Usage Data": "Maintain CoreDuet usage database size."
    ]

    public static func parseOptimizeOutput(_ raw: String, isDryRun: Bool) -> OptimizeScanResult {
        let cleaned = stripANSI(raw)
        var result = OptimizeScanResult(isDryRun: isDryRun, rawOutput: cleaned, scannedAt: Date())
        var tasks: [(title: String, messages: [String])] = []

        for rawLine in cleaned.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("====") { continue }

            if trimmed.hasPrefix("⚙ System") {
                result.systemLine = trimmed.replacingOccurrences(of: "⚙ ", with: "")
                continue
            }
            if trimmed.hasPrefix("✓ ") && tasks.isEmpty {
                result.diagnosisLine = String(trimmed.dropFirst(2))
                continue
            }
            if trimmed.hasPrefix("➤ ") {
                let title = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                tasks.append((title: title, messages: []))
                continue
            }
            if trimmed.hasPrefix("Would apply ") || trimmed.hasPrefix("Applied ") {
                result.summaryHeadline = trimmed
                let digits = trimmed.components(separatedBy: CharacterSet.decimalDigits.inverted).first(where: { !$0.isEmpty }) ?? "0"
                result.wouldApplyCount = Int(digits) ?? 0
                continue
            }
            if trimmed.contains("unchanged") || trimmed.contains("skipped") || trimmed.contains("unavailable") || trimmed.contains("failed") {
                if !trimmed.hasPrefix("○ ") && !trimmed.hasPrefix("◎ ") && !trimmed.hasPrefix("- ") && !trimmed.hasPrefix("⚠ ") && !trimmed.hasPrefix("✓ ") {
                    result.summaryDetail = trimmed
                    continue
                }
            }
            if trimmed.hasPrefix("○ ") || trimmed.hasPrefix("◎ ") || trimmed.hasPrefix("✓ ") || trimmed.hasPrefix("- ") || trimmed.hasPrefix("⚠ ") {
                if !tasks.isEmpty {
                    tasks[tasks.count - 1].messages.append(trimmed)
                }
            }
        }

        result.tasks = tasks.map { entry in
            let outcome = classifyOptimizeOutcome(messages: entry.messages, isDryRun: isDryRun)
            let desc = optimizeTaskDescriptions[entry.title] ?? "Safe macOS maintenance check managed by Mole CLI."
            let spec = OptimizeTaskCatalog.specification(forTitle: entry.title)
            let cleanMessages = entry.messages.map { msg in
                for prefix in ["○ ", "◎ ", "✓ ", "- ", "⚠ "] where msg.hasPrefix(prefix) {
                    return String(msg.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                }
                return msg
            }
            // R2-02: Parse byte counts ONLY when CLI explicitly reports freed/reclaimed/saved space.
            // Never mistake original DB sizes like `cleaned (was 128MB)` or `100 MB safety limit` for reclaimable savings.
            let parsedMessageBytes: Int64? = cleanMessages.compactMap { msg in
                Self.parseExplicitReclaimedBytes(from: msg)
            }.first { $0 > 0 }

            return OptimizeTaskItem(
                title: entry.title,
                description: desc,
                messages: cleanMessages,
                outcome: outcome,
                actionID: spec?.actionID,
                estimatedBytes: parsedMessageBytes,
                requiresClosedDatabaseApps: spec?.requiresClosedDatabaseApps
            )
        }

        if result.summaryHeadline.isEmpty {
            let actionable = result.tasks.filter { $0.outcome == .wouldApply || $0.outcome == .applied }.count
            result.wouldApplyCount = actionable
            let phrase = ByteFormatting.pluralized(actionable, singular: "optimization")
            result.summaryHeadline = isDryRun
                ? "Would apply \(phrase)"
                : "Applied \(phrase)"
        }
        return result
    }

    /// Extracts byte totals ONLY from messages explicitly stating reclaimed/freed/saved space (`R2-02`).
    /// Rejects historical/original DB sizes (`(was …)`), health thresholds (`is healthy (…)`), and safety limits.
    private static func parseExplicitReclaimedBytes(from message: String) -> Int64? {
        let lower = message.lowercased()
        if lower.contains("safety limit")
            || lower.contains("(was ")
            || lower.contains(" was ")
            || lower.contains("is healthy")
            || lower.contains("database size")
            || lower.contains("over the ")
        {
            return nil
        }
        let reclaimSignals = ["freed", "reclaimed", "reclaimable", "saved ", "would free", "would reclaim", "would save"]
        guard reclaimSignals.contains(where: { lower.contains($0) }) else {
            return nil
        }
        return ByteFormatting.parseHumanSize(message)
    }

    private enum SingleOptimizeLineSignal {
        case explicitAttention
        case failed
        case actionable
        case unavailable
        case skipped
        case healthy
        case unrecognized
    }

    private static func classifySingleOptimizeMessage(_ message: String, isDryRun: Bool) -> SingleOptimizeLineSignal {
        let lower = message.lowercased()
        if message.hasPrefix("◎ ")
            || lower.contains("close these apps")
            || lower.contains("broken login item")
            || lower.contains("attention")
        {
            return .explicitAttention
        }
        if message.hasPrefix("⚠ ")
            || lower.contains("failed to ")
            || lower.contains("failed on ")
            || lower.contains("optimization incomplete")
            || lower.contains("audit incomplete")
        {
            return .failed
        }
        if message.hasPrefix("- ") || lower.contains("unavailable") || lower.contains("timed out") {
            return .unavailable
        }
        if lower.contains("skipped") {
            return .skipped
        }
        if lower.contains("already")
            || lower.contains("all healthy")
            || lower.contains("is healthy")
            || lower.contains("all preference files valid")
            || lower.contains("no legacy")
            || lower.contains("no login items found")
            || lower.contains("no databases found")
            || lower.contains("no broken")
            || lower.contains("no old")
            || lower.contains("nothing to ")
        {
            return .healthy
        }

        let hasActionablePrefix = message.hasPrefix("○ ") || message.hasPrefix("✓ ")
        let recognizedActionVerbs = [
            "would ", "refreshed", "cleaned", "optimized", "repaired", "flushed",
            "removed", "pruned", "cleared", "rebuilt", "enabled", "disabled",
            "updated", "reset", "completed", "applied", "freed", "vacuumed",
            "configured", "verified"
        ]
        let hasRecognizedActionVerb = recognizedActionVerbs.contains(where: { lower.contains($0) })

        if isDryRun {
            if message.hasPrefix("○ ") || hasRecognizedActionVerb {
                return .actionable
            }
            return .unrecognized
        } else {
            if hasActionablePrefix && hasRecognizedActionVerb {
                return .actionable
            }
            return .unrecognized
        }
    }

    private static func classifyOptimizeOutcome(messages: [String], isDryRun: Bool) -> OptimizeOutcome {
        // R3-06: Never default empty or unrecognized output messages to .applied success!
        guard !messages.isEmpty else {
            return .attention
        }
        // R3-01: Classify per-line so mixed outputs (e.g., `Optimized 1 databases` + `Already optimal for 1 databases`
        // or `Skipped 1 databases over safety limit`) NEVER short-circuit to .healthy/.skipped and escape plan scope!
        let signals = messages.map { classifySingleOptimizeMessage($0, isDryRun: isDryRun) }

        if signals.contains(.explicitAttention) {
            return .attention
        }
        if signals.contains(.failed) {
            return .failed
        }
        if signals.contains(.actionable) {
            return isDryRun ? .wouldApply : .applied
        }
        if signals.contains(.unavailable) {
            return .unavailable
        }
        if signals.contains(.skipped) {
            return .skipped
        }
        if signals.contains(.healthy) && !signals.contains(.unrecognized) {
            return .healthy
        }
        return .attention
    }

    // MARK: - mo uninstall --list & --dry-run

    public static func parseUninstallList(_ raw: String) -> [MoleUninstallListEntry] {
        let cleaned = stripANSI(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = cleaned.firstIndex(of: "["),
              let end = cleaned.lastIndex(of: "]"),
              start <= end
        else { return [] }
        let jsonSlice = String(cleaned[start...end])
        guard let data = jsonSlice.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([MoleUninstallListEntry].self, from: data)) ?? []
    }

    public static func parseUninstallDryRun(_ raw: String) -> [String] {
        let cleaned = stripANSI(raw)
        var paths: [String] = []
        for rawLine in cleaned.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            var candidate = trimmed
            for prefix in ["✓ ", "○ ", "• ", "- "] {
                if candidate.hasPrefix(prefix) {
                    candidate = String(candidate.dropFirst(prefix.count))
                }
            }
            let pathPart = candidate.components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespaces) ?? ""
            if pathPart.hasPrefix("/") || pathPart.hasPrefix("~/") {
                paths.append((pathPart as NSString).expandingTildeInPath)
            }
        }
        return Array(NSOrderedSet(array: paths)) as? [String] ?? paths
    }

    // MARK: - mo status --json & mo analyze --json

    public static func parseStatusJSON(_ raw: String) throws -> StatusSnapshot {
        let cleaned = stripANSI(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}"),
              start <= end,
              let data = String(cleaned[start...end]).data(using: .utf8)
        else {
            throw MoleCLIError.executionFailed(exitCode: -1, message: "Invalid JSON from mo status --json")
        }
        return try JSONDecoder().decode(StatusSnapshot.self, from: data)
    }

    public static func parseAnalyzeJSON(_ raw: String) throws -> MoleAnalyzeJSON {
        let cleaned = stripANSI(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}"),
              start <= end,
              let data = String(cleaned[start...end]).data(using: .utf8)
        else {
            throw MoleCLIError.executionFailed(exitCode: -1, message: "Invalid JSON from mo analyze --json")
        }
        return try JSONDecoder().decode(MoleAnalyzeJSON.self, from: data)
    }
}
