import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MoleDesktopCore

/// Resolves the active `MoleDesktop.app` bundle URL for drag-and-drop into macOS System Settings
/// privacy lists (Bluetooth, Screen & System Audio Recording, Full Disk Access, Accessibility, etc.).
@MainActor
enum MoleAppBundleLocator {
    static var resolvedAppBundleURL: URL {
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
            return bundleURL
        }
        let installedApp = URL(fileURLWithPath: "/Applications/MoleDesktop.app")
        if FileManager.default.fileExists(atPath: installedApp.path) {
            return installedApp
        }
        return bundleURL
    }

    static var displayAppName: String {
        let name = resolvedAppBundleURL.lastPathComponent
        return name.hasSuffix(".app") ? name : "MoleDesktop.app"
    }

    static var appIconImage: NSImage {
        let url = resolvedAppBundleURL
        if FileManager.default.fileExists(atPath: url.path) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSApplication.shared.applicationIconImage
    }

    static func revealAppInFinder() {
        let url = resolvedAppBundleURL
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Creates a file-URL `NSItemProvider` compatible with macOS System Settings privacy list drop targets.
    static func makeAppFileItemProvider() -> NSItemProvider {
        let url = resolvedAppBundleURL
        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider()
        if !provider.canLoadObject(ofClass: NSURL.self) {
            provider.registerObject(url as NSURL, visibility: .all)
        }
        if !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.registerFileRepresentation(
                forTypeIdentifier: UTType.fileURL.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                completion(url, false, nil)
                return nil
            }
        }
        provider.suggestedName = displayAppName
        return provider
    }
}

/// Reusable macOS permission guidance control providing:
/// 1. A draggable `MoleDesktop.app` icon chip (`onDrag` / `NSItemProvider` with `Bundle.main.bundleURL`)
///    so users can drag the app directly into System Settings Privacy & Security tables.
/// 2. A one-click "Reveal in Finder" button so users never lose track of the app location.
struct SystemPermissionAppDragGuideView: View {
    enum Style {
        case compactHUD
        case standardBanner
    }

    var style: Style = .compactHUD
    var showHelperLine: Bool = true

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @State private var isDragChipHovered = false
    @State private var isRevealHovered = false

    private var isCompact: Bool { style == .compactHUD }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 4.5 : 6) {
            HStack(spacing: isCompact ? 6 : 8) {
                draggableAppChip
                revealInFinderButton
                if !isCompact {
                    Spacer(minLength: 0)
                }
            }

            if showHelperLine {
                Text(
                    l10n.tr(
                        "若系统设置列表中未出现，可直接将左侧 MoleDesktop.app 图标拖入权限列表。",
                        "Not listed in System Settings? Drag the MoleDesktop.app badge straight into the privacy list."
                    )
                )
                .font(.system(size: isCompact ? 9.2 : 10.2, weight: .regular))
                .foregroundStyle(isCompact ? glass.bareGlassSecondaryInk : theme.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var draggableAppChip: some View {
        let chipShape = Capsule(style: .continuous)
        let strokeColor: Color = isDragChipHovered
            ? theme.primaryFill.opacity(0.65)
            : (isCompact ? glass.wellStroke : theme.controlBorder.opacity(0.75))
        let fillColor: Color = isDragChipHovered
            ? theme.primaryFill.opacity(theme.isDark ? 0.16 : 0.10)
            : (isCompact ? glass.cardFill : theme.card)

        return HStack(spacing: isCompact ? 5.5 : 6.5) {
            Image(nsImage: MoleAppBundleLocator.appIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: isCompact ? 17 : 19, height: isCompact ? 17 : 19)

            VStack(alignment: .leading, spacing: 0) {
                Text(MoleAppBundleLocator.displayAppName)
                    .font(.system(size: isCompact ? 9.8 : 10.8, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)
                Text(l10n.tr("拖入系统设置", "Drag to Settings"))
                    .font(.system(size: isCompact ? 8.4 : 9.2, weight: .medium))
                    .foregroundStyle(isDragChipHovered ? theme.primaryInk : theme.inkTertiary)
                    .lineLimit(1)
            }

            Image(systemName: "hand.draw")
                .font(.system(size: isCompact ? 9.5 : 10.5, weight: .medium))
                .foregroundStyle(isDragChipHovered ? theme.primaryInk : theme.inkTertiary)
        }
        .padding(.leading, isCompact ? 6 : 7)
        .padding(.trailing, isCompact ? 8 : 9.5)
        .padding(.vertical, isCompact ? 4 : 4.5)
        .background(fillColor, in: chipShape)
        .overlay(
            chipShape.strokeBorder(
                strokeColor,
                style: StrokeStyle(lineWidth: 0.85, dash: [3.2, 2.2])
            )
        )
        .contentShape(chipShape)
        .onHover { hovering in
            isDragChipHovered = hovering
        }
        .onDisappear { isDragChipHovered = false }
        .onDrag {
            MoleAppBundleLocator.makeAppFileItemProvider()
        } preview: {
            HStack(spacing: 6) {
                Image(nsImage: MoleAppBundleLocator.appIconImage)
                    .resizable()
                    .frame(width: 22, height: 22)
                Text(MoleAppBundleLocator.displayAppName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule(style: .continuous))
        }
        .help(
            l10n.tr(
                "按住并拖动 MoleDesktop.app 到系统设置的权限列表中",
                "Press and drag MoleDesktop.app directly into the System Settings privacy list"
            )
        )
        .accessibilityLabel(
            l10n.tr(
                "拖动 MoleDesktop.app 到系统设置权限列表",
                "Drag MoleDesktop.app into System Settings privacy list"
            )
        )
    }

    private var revealInFinderButton: some View {
        let shape = Capsule(style: .continuous)
        return Button {
            MoleAppBundleLocator.revealAppInFinder()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "folder")
                    .font(.system(size: isCompact ? 9.4 : 10, weight: .medium))
                Text(l10n.tr("在 Finder 中显示", "Reveal in Finder"))
                    .font(.system(size: isCompact ? 9.6 : 10.6, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isRevealHovered ? theme.inkPrimary : theme.inkSecondary)
            .padding(.horizontal, isCompact ? 8 : 9.5)
            .padding(.vertical, isCompact ? 5.5 : 6)
            .background(
                isRevealHovered
                    ? theme.hoverFill
                    : (isCompact ? glass.cardFill : theme.card),
                in: shape
            )
            .overlay(
                shape.strokeBorder(
                    isCompact ? glass.wellStroke : theme.controlBorder.opacity(0.65),
                    lineWidth: 0.65
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isRevealHovered = $0 }
        .onDisappear { isRevealHovered = false }
        .help(
            l10n.tr(
                "在访达中定位 \(MoleAppBundleLocator.resolvedAppBundleURL.path)",
                "Reveal \(MoleAppBundleLocator.resolvedAppBundleURL.path) in Finder"
            )
        )
    }
}
