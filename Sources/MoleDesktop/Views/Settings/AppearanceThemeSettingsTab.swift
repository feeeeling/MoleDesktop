import SwiftUI
import MoleDesktopCore

/// Settings Section 2: `外观与主题 / Appearance & Theme`:
/// - Real-time miniature workbench `ThemeLivePreviewCard`
/// - 3 Appearance Mode visual screen cards (Auto diagonal split with full dual mini-UI skeleton / Light / Dark)
/// - 6 Seed Color circular swatches with ring + checkmark
/// - 4 Color Style 2×2 visual cards (Tinted / Vivid / Soft / Monochrome)
/// - Material & Icon toggles + Obsidian / Porcelain App Icon switcher
/// Engineered to fit 100% cleanly on the first screen inside the embedded `1120 × 740` studio workbench.
struct AppearanceThemeSettingsTab: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Namespace private var seedNamespace

    private var effectiveReduceMotion: Bool {
        reduceMotion || isOffscreenCapture
    }

    var body: some View {
        let themeStore = state.theme
        let frostedGlassBinding = Binding<Bool>(
            get: { themeStore.useFrostedGlass },
            set: { newValue in
                withAnimation(WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion)) {
                    themeStore.useFrostedGlass = newValue
                }
            }
        )
        let filledGlyphBadgesBinding = Binding<Bool>(
            get: { themeStore.useFilledGlyphBadges },
            set: { newValue in
                withAnimation(WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion)) {
                    themeStore.useFilledGlyphBadges = newValue
                }
            }
        )

        VStack(alignment: .leading, spacing: 10) {
            // 1. Live Miniature Workbench Preview Card
            ThemeLivePreviewCard(
                tokens: theme,
                seed: themeStore.seed,
                style: themeStore.style,
                useFrostedGlass: themeStore.useFrostedGlass
            )

            // 2. Appearance Mode (Auto / Light / Dark)
            settingsSection(title: l10n.tr("外观模式", "Appearance Mode")) {
                HStack(spacing: 10) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        appearanceModeCard(mode, selected: themeStore.appearanceMode == mode) {
                            withAnimation(WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion)) {
                                themeStore.appearanceMode = mode
                            }
                        }
                    }
                }
            }

            // 3. 6 Seed Color Swatches
            settingsSection(title: l10n.tr("主题色彩（6 套博物志种子色）", "Theme Color (6 Botanical Seeds)")) {
                HStack(spacing: 0) {
                    ForEach(MeridianThemeSeed.allCases) { seed in
                        seedSwatchButton(seed, selected: themeStore.seed == seed) {
                            withAnimation(WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion)) {
                                themeStore.seed = seed
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }

            // 4. 4 Color Style Cards (2×2 Grid)
            settingsSection(title: l10n.tr("风格气质", "Color Style")) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
                    ForEach(PrismColorStyle.allCases) { style in
                        stylePreviewCard(style, selected: themeStore.style == style) {
                            withAnimation(WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion)) {
                                themeStore.style = style
                            }
                        }
                    }
                }
            }

            // 5. Material, Icon Badges & App Icon Variant
            settingsSection(title: l10n.tr("材质与图标偏好", "Material & App Icon")) {
                VStack(spacing: 8) {
                    HStack(spacing: 14) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(l10n.tr("侧栏与浮舱毛玻璃效果", "Frosted Glass Surfaces"))
                                    .workbenchBody(weight: .medium)
                                Text(l10n.tr("减少透明度时自动回退为高对比实色。", "Falls back to solid surfaces when Reduce Transparency is on."))
                                    .workbenchCaption()
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Toggle("", isOn: frostedGlassBinding)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(theme.primaryFill)
                                .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity)

                        HairlineDivider(.vertical)
                            .frame(height: 30)

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(l10n.tr("彩色功能图标底板", "Filled Icon Badges"))
                                    .workbenchBody(weight: .medium)
                                Text(l10n.tr("为侧栏与系统维护项呈现功能色圆角底板。", "Color-coded rounded icon plates across Settings & Care."))
                                    .workbenchCaption()
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Toggle("", isOn: filledGlyphBadgesBinding)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(theme.primaryFill)
                                .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.vertical, 2)

                    HairlineDivider()

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(l10n.tr("应用图标外观", "App Icon Style"))
                                .workbenchBody(weight: .medium)
                            Text(l10n.tr("即时切换程序坞与界面内展示的 Mole 图标（曜石 / 白瓷）。", "Switch runtime Dock & in-app icon artwork (Obsidian / Porcelain)."))
                                .workbenchCaption()
                                .lineLimit(1)
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            ForEach(AppIconVariant.allCases) { variant in
                                appIconOption(variant, selected: themeStore.appIconVariant == variant) {
                                    withAnimation(WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion)) {
                                        themeStore.appIconVariant = variant
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func settingsSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11.2, weight: .semibold))
                .foregroundStyle(theme.inkSecondary)
            PrismCard(padding: 10, cornerRadius: MeridianMetrics.cardRadius) {
                content()
            }
        }
    }

    private func miniAppearanceSkeleton(isDark: Bool) -> some View {
        let canvas = isDark ? Color(red: 0.11, green: 0.13, blue: 0.12) : Color(red: 0.94, green: 0.96, blue: 0.95)
        let card = isDark ? Color(red: 0.20, green: 0.23, blue: 0.22) : Color.white
        let accent = theme.primaryFill.opacity(isDark ? 0.90 : 0.85)

        return ZStack {
            canvas
            VStack(spacing: 4) {
                HStack(spacing: 3) {
                    Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 3.5, height: 3.5)
                    Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: 3.5, height: 3.5)
                    Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 3.5, height: 3.5)
                    Spacer(minLength: 2)
                    RoundedRectangle(cornerRadius: 2).fill(card).frame(width: 36, height: 5)
                    Spacer(minLength: 2)
                }
                .padding(.horizontal, 5)
                .frame(height: 10)
                .background(card.opacity(isDark ? 0.65 : 0.85), in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))

                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(card)
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(accent).frame(width: 28)
                }
            }
            .padding(5)
        }
    }

    private func appearanceModeCard(_ mode: AppAppearanceMode, selected: Bool, action: @escaping () -> Void) -> some View {
        let previewShape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    switch mode {
                    case .light:
                        miniAppearanceSkeleton(isDark: false)
                    case .dark:
                        miniAppearanceSkeleton(isDark: true)
                    case .system:
                        // Diagonal Light/Dark dual-layer mini-UI skeleton (P2-3)
                        ZStack {
                            miniAppearanceSkeleton(isDark: false)
                            miniAppearanceSkeleton(isDark: true)
                                .mask {
                                    GeometryReader { geo in
                                        Path { p in
                                            p.move(to: CGPoint(x: geo.size.width, y: 0))
                                            p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                                            p.addLine(to: CGPoint(x: 0, y: geo.size.height))
                                            p.closeSubpath()
                                        }
                                        .fill(Color.black)
                                    }
                                }
                        }
                    }
                }
                .clipShape(previewShape)
                .frame(height: 36)
                .overlay(
                    previewShape
                        .strokeBorder(selected ? theme.primaryFill : theme.cardOpticalStroke, lineWidth: selected ? 2 : 0.75)
                )
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(theme.onPrimaryFill)
                        .frame(width: 14, height: 14)
                        .background(theme.primaryFill, in: Circle())
                        .overlay(Circle().strokeBorder(theme.card.opacity(0.9), lineWidth: 1))
                        .padding(4)
                        .scaleEffect(selected || effectiveReduceMotion ? 1.0 : 0.6)
                        .opacity(selected ? 1.0 : 0.0)
                        .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: selected)
                        .allowsHitTesting(false)
                }

                ZStack {
                    Text(L10n.appearanceName(mode, l10n.resolved))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .hidden()
                    Text(L10n.appearanceName(mode, l10n.resolved))
                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? theme.inkPrimary : theme.inkSecondary)
                        .lineLimit(1)
                }
            }
            .padding(7)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PrismSelectableCardStyle(isSelected: selected, cornerRadius: 10))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func seedSwatchButton(_ seed: MeridianThemeSeed, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            EmptyView()
        }
        .buttonStyle(
            SeedSwatchButtonStyle(
                seed: seed,
                isSelected: selected,
                namespace: seedNamespace,
                label: L10n.seedName(seed, l10n.resolved)
            )
        )
        .accessibilityLabel(L10n.seedName(seed, l10n.resolved))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func stylePreviewCard(_ style: PrismColorStyle, selected: Bool, action: @escaping () -> Void) -> some View {
        let previewTokens = PrismColorEngine.shared.tokens(seed: state.theme.seed, style: style, isDark: theme.isDark)

        return Button(action: action) {
            HStack(spacing: 10) {
                // Miniature 3-layer swatch (page + card + primary)
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(previewTokens.page)
                        .frame(width: 36, height: 32)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(previewTokens.card)
                                .padding(4.5)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(previewTokens.controlBorder.opacity(0.45), lineWidth: 0.75)
                        )
                    Circle()
                        .fill(previewTokens.primaryFill)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(previewTokens.card, lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.styleName(style, l10n.resolved))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                        .lineLimit(1)

                    Text(L10n.styleSubtitle(style, l10n.resolved))
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundStyle(theme.inkTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.primaryInk)
                    .frame(width: 14, height: 14)
                    .scaleEffect(selected || effectiveReduceMotion ? 1.0 : 0.65)
                    .opacity(selected ? 1 : 0)
                    .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: selected)
            }
            .padding(9)
        }
        .buttonStyle(PrismSelectableCardStyle(isSelected: selected, cornerRadius: 11))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func appIconOption(_ variant: AppIconVariant, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                MeridianAppIconView(variant: variant, size: 24, cornerRadius: 5.5)
                ZStack(alignment: .leading) {
                    Text(L10n.iconVariantName(variant, l10n.resolved))
                        .font(.system(size: 11.2, weight: .semibold))
                        .lineLimit(1)
                        .hidden()
                    Text(L10n.iconVariantName(variant, l10n.resolved))
                        .font(.system(size: 11.2, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? theme.inkPrimary : theme.inkSecondary)
                        .lineLimit(1)
                }
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.primaryInk)
                    .frame(width: 12, height: 12)
                    .scaleEffect(selected || effectiveReduceMotion ? 1.0 : 0.65)
                    .opacity(selected ? 1 : 0)
                    .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: selected)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .frame(minWidth: 88)
        }
        .buttonStyle(PrismSelectableCardStyle(isSelected: selected, cornerRadius: 9))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Interactive botanical seed swatch orb with independent hover bloom (`1.08`),
/// tactile press rebound (`0.94`), liquid `matchedGeometryEffect` selection ring,
/// and elastic checkmark reveal.
private struct SeedSwatchButtonStyle: ButtonStyle {
    let seed: MeridianThemeSeed
    let isSelected: Bool
    let namespace: Namespace.ID
    let label: String

    func makeBody(configuration: Configuration) -> some View {
        BodyView(
            isPressed: configuration.isPressed,
            seed: seed,
            isSelected: isSelected,
            namespace: namespace,
            label: label
        )
    }

    private struct BodyView: View {
        let isPressed: Bool
        let seed: MeridianThemeSeed
        let isSelected: Bool
        let namespace: Namespace.ID
        let label: String

        @Environment(\.meridianTheme) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
        @State private var isHovered = false

        private var effectiveReduceMotion: Bool {
            reduceMotion || isOffscreenCapture
        }

        private var orbScale: CGFloat {
            guard !effectiveReduceMotion else { return 1.0 }
            if isPressed { return 0.94 }
            if isHovered { return 1.08 }
            return 1.0
        }

        var body: some View {
            VStack(spacing: 5) {
                ZStack {
                    // Soft optical hover halo
                    Circle()
                        .fill(seed.swatchColor.opacity(isHovered ? (theme.isDark ? 0.34 : 0.24) : 0))
                        .frame(width: 30, height: 30)
                        .blur(radius: isHovered ? 4 : 0)
                        .scaleEffect(effectiveReduceMotion ? 1.0 : (isPressed ? 0.94 : (isHovered ? 1.12 : 0.92)))
                        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion), value: isHovered)

                    // Liquid outer selection ring flying smoothly across all 6 seed orbs
                    if isSelected {
                        Circle()
                            .strokeBorder(seed.swatchColor, lineWidth: 2.2)
                            .frame(width: 32, height: 32)
                            .matchedGeometryEffect(id: "activeSeedRing", in: namespace)
                            .transaction { tx in
                                if tx.animation != nil && !effectiveReduceMotion {
                                    tx.animation = WorkbenchMotion.tabSlide(reduceMotion: false)
                                }
                            }
                    }

                    // Primary botanical color orb
                    Circle()
                        .fill(seed.swatchColor)
                        .frame(width: 24, height: 24)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    Color.white.opacity(isHovered ? 0.45 : (theme.isDark ? 0.16 : 0.22)),
                                    lineWidth: 0.75
                                )
                        )
                        .shadow(
                            color: seed.swatchColor.opacity(isHovered ? 0.52 : 0.28),
                            radius: isHovered ? 6 : 3,
                            y: isHovered ? 2 : 1.5
                        )
                        .scaleEffect(orbScale)
                        .animation(WorkbenchMotion.press(reduceMotion: effectiveReduceMotion), value: isPressed)
                        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion), value: isHovered)

                    // Center checkmark with elastic scale + opacity reveal
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(Color.white)
                            .scaleEffect(orbScale)
                            .transition(
                                effectiveReduceMotion
                                    ? .opacity
                                    : .scale(scale: 0.6).combined(with: .opacity)
                            )
                            .transaction { tx in
                                if tx.animation != nil && !effectiveReduceMotion {
                                    tx.animation = WorkbenchMotion.tabSlide(reduceMotion: false)
                                }
                            }
                    }
                }
                .frame(width: 34, height: 34)

                ZStack {
                    Text(label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                        .hidden()
                    Text(label)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected || isHovered ? theme.inkPrimary : theme.inkSecondary)
                        .lineLimit(1)
                        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion), value: isHovered)
                }
            }
            .contentShape(Rectangle())
            .onHover { entering in
                isHovered = entering
            }
        }
    }
}

/// Real-time miniature workbench preview rendered directly using live `MeridianPaletteTokens`.
private struct ThemeLivePreviewCard: View {
    let tokens: MeridianPaletteTokens
    let seed: MeridianThemeSeed
    let style: PrismColorStyle
    let useFrostedGlass: Bool

    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var effectiveReduceMotion: Bool {
        reduceMotion || isOffscreenCapture
    }

    var body: some View {
        let crossfade = WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion)

        PrismCard(padding: 10, cornerRadius: MeridianMetrics.cardRadius) {
            HStack(spacing: 16) {
                // Miniature Workbench Screen (172 × 84 pt) matching main window's clean icon-free top bar
                VStack(spacing: 5) {
                    // Mini Top Bar: traffic lights + clean typographic wordmark + 5-pill capsule rail (zero redundant app icon)
                    HStack(spacing: 4) {
                        HStack(spacing: 2.5) {
                            Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 5, height: 5)
                            Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: 5, height: 5)
                            Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 5, height: 5)
                        }
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(tokens.inkPrimary.opacity(0.62))
                            .frame(width: 12, height: 3.5)
                        Spacer(minLength: 2)
                        HStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(tokens.card)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3)
                                        .strokeBorder(tokens.primaryFill.opacity(0.32), lineWidth: 0.5)
                                )
                                .frame(width: 22, height: 7.5)
                            ForEach(0..<4, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 2).fill(tokens.inkTertiary.opacity(0.28)).frame(width: 11, height: 5.5)
                            }
                        }
                        .padding(2)
                        .background(
                            useFrostedGlass ? tokens.block.opacity(0.86) : tokens.block,
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                        Spacer(minLength: 2)
                    }

                    // Mini Dashboard Row: Gauge Card + Compute Card
                    HStack(spacing: 6) {
                        HStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .trim(from: 0, to: 0.67)
                                    .stroke(tokens.inset, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                    .rotationEffect(.degrees(150))
                                Circle()
                                    .trim(from: 0, to: 0.56)
                                    .stroke(tokens.primaryFill, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                    .rotationEffect(.degrees(150))
                                Text("84")
                                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(tokens.inkPrimary)
                            }
                            .frame(width: 25, height: 25)

                            VStack(alignment: .leading, spacing: 3) {
                                RoundedRectangle(cornerRadius: 2).fill(tokens.inkPrimary.opacity(0.75)).frame(width: 44, height: 3.8)
                                RoundedRectangle(cornerRadius: 2).fill(tokens.inkTertiary.opacity(0.45)).frame(width: 34, height: 3)
                                HStack(spacing: 1.5) {
                                    RoundedRectangle(cornerRadius: 1.5).fill(tokens.inkSecondary.opacity(0.55)).frame(width: 26, height: 3.8)
                                    RoundedRectangle(cornerRadius: 1.5).fill(tokens.primaryFill).frame(width: 12, height: 3.8)
                                }
                            }
                        }
                        .padding(5.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .background(tokens.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                        VStack(alignment: .leading, spacing: 3.5) {
                            RoundedRectangle(cornerRadius: 2).fill(tokens.inkSecondary.opacity(0.5)).frame(width: 26, height: 3.2)
                            HStack(alignment: .bottom, spacing: 2.5) {
                                ForEach([0.75, 0.55, 0.85, 0.45, 0.35], id: \.self) { h in
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(h > 0.5 ? tokens.primaryFill : tokens.series2)
                                        .frame(width: 5, height: 20 * h)
                                }
                            }
                        }
                        .padding(5.5)
                        .frame(width: 52)
                        .frame(maxHeight: .infinity, alignment: .leading)
                        .background(tokens.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .frame(height: 39)

                    // Mini Floating Collector Bar
                    HStack {
                        RoundedRectangle(cornerRadius: 2).fill(tokens.inkPrimary.opacity(0.55)).frame(width: 48, height: 3.5)
                        Spacer()
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(tokens.primaryFill)
                            .frame(width: 42, height: 11)
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(
                        useFrostedGlass ? tokens.floating.opacity(0.88) : tokens.floating,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(tokens.cardOpticalStroke, lineWidth: 0.5)
                    )
                }
                .padding(6.5)
                .frame(width: 172, height: 84)
                .background(tokens.page, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(tokens.controlBorder.opacity(0.55), lineWidth: 1)
                )
                .animation(crossfade, value: seed)
                .animation(crossfade, value: style)
                .animation(crossfade, value: tokens.isDark)
                .animation(crossfade, value: useFrostedGlass)

                // Right Summary Metadata
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(L10n.seedName(seed, l10n.resolved)) · \(L10n.styleName(style, l10n.resolved))")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(tokens.inkPrimary)

                    Text(
                        l10n.tr(
                            "OKLCH 感知空间实时生成四阶表面层次，切换任意色板与风格时主顶栏与全窗即时同步变色。",
                            "Perceptual OKLCH 4-tier luminance surfaces — changes apply live across the top bar and entire workbench."
                        )
                    )
                    .workbenchCaption(tint: tokens.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        SemanticStatusPill(L10n.styleName(style, l10n.resolved), systemImage: "paintpalette.fill", tone: .primary)
                        SemanticStatusPill(
                            useFrostedGlass ? l10n.tr("毛玻璃已开启", "Glass On") : l10n.tr("纯实色模式", "Solid Surface"),
                            systemImage: useFrostedGlass ? "sparkles" : "square.fill",
                            tone: .neutral
                        )
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
                .animation(crossfade, value: seed)
                .animation(crossfade, value: style)
                .animation(crossfade, value: useFrostedGlass)
            }
        }
    }
}
