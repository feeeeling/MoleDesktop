import SwiftUI
import AppKit
import MoleDesktopCore

/// Settings Section 4: `安全与扫描 / Safety & Scan` (Spec §4.3):
/// Preserves strict 4-group semantic separation (`P0-07` / `R3-01` / `R3-03` / `R3-26`):
/// 1. Clean Protection Whitelist  2. Care Exclusions (19 tasks)  3. App Uninstall Whitelist  4. Project Scan Roots
struct ProtectionRulesSettingsTab: View {
    private enum RuleCategory: String, CaseIterable, Identifiable {
        case all
        case clean
        case care
        case uninstall
        case scanRoots

        var id: String { rawValue }

        @MainActor
        func title(_ l10n: LocalizationStore) -> String {
            switch self {
            case .all: return l10n.tr("全部", "All")
            case .clean: return l10n.tr("清理白名单", "Clean")
            case .care: return l10n.tr("维护排除", "Care")
            case .uninstall: return l10n.tr("卸载白名单", "Uninstall")
            case .scanRoots: return l10n.tr("扫描目录", "Scan Roots")
            }
        }
    }

    let store: SoftwareMaintenanceStore

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Namespace private var categoryNamespace
    @State private var selectedCategory: RuleCategory = .all
    @State private var hoveredCategory: RuleCategory?
    @State private var isOptimizeAddHovered = false
    @State private var selectedCleanRule: String?
    @State private var selectedOptimizeRule: String?
    @State private var selectedUninstallRule: String?
    @State private var selectedScanRoot: String?
    @State private var errorMessage: String?

    private var effectiveReduceMotion: Bool {
        reduceMotion || isOffscreenCapture
    }

    private var rowTransition: AnyTransition {
        effectiveReduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .offset(y: -4).combined(with: .opacity),
                removal: .scale(scale: 0.97).combined(with: .opacity)
            )
    }

    private var bannerTransition: AnyTransition {
        effectiveReduceMotion
            ? .opacity
            : .offset(y: -6).combined(with: .opacity)
    }

    private func count(for category: RuleCategory) -> Int {
        switch category {
        case .all:
            return store.cleanProtectionPaths.count
                + store.optimizeProtectionPaths.count
                + store.uninstallProtectionPaths.count
                + store.projectScanRoots.count
        case .clean:
            return store.cleanProtectionPaths.count
        case .care:
            return store.optimizeProtectionPaths.count
        case .uninstall:
            return store.uninstallProtectionPaths.count
        case .scanRoots:
            return store.projectScanRoots.count
        }
    }

    private enum RuleSelectionGroup {
        case clean
        case optimize
        case uninstall
        case scanRoot
    }

    private func toggleRuleSelection(_ entry: String, in group: RuleSelectionGroup) {
        withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
            let currentlySelected: String?
            switch group {
            case .clean: currentlySelected = selectedCleanRule
            case .optimize: currentlySelected = selectedOptimizeRule
            case .uninstall: currentlySelected = selectedUninstallRule
            case .scanRoot: currentlySelected = selectedScanRoot
            }

            let nextValue: String? = (currentlySelected == entry) ? nil : entry
            selectedCleanRule = (group == .clean) ? nextValue : nil
            selectedOptimizeRule = (group == .optimize) ? nextValue : nil
            selectedUninstallRule = (group == .uninstall) ? nextValue : nil
            selectedScanRoot = (group == .scanRoot) ? nextValue : nil
        }
    }

    private func shows(_ category: RuleCategory) -> Bool {
        selectedCategory == .all || selectedCategory == category
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(theme.dangerInk)
                    Text(errorMessage).workbenchCaption(weight: .medium, tint: theme.inkPrimary)
                    Spacer()
                    Button(L10n.close(l10n.resolved)) {
                        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                            self.errorMessage = nil
                        }
                    }
                    .buttonStyle(PrismSoftPillButtonStyle(tone: .danger, horizontalPadding: 9, verticalPadding: 3.5))
                    .font(.system(size: 11, weight: .semibold))
                }
                .padding(11)
                .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .transition(bannerTransition)
            }

            if !store.whitelistLoadErrors.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        SemanticStatusPill(
                            l10n.tr("保护配置文件读取失败 · 已启用安全熔断", "Protection Config Unreadable · Fail-Closed Active"),
                            systemImage: "xmark.octagon.fill",
                            tone: .danger
                        )
                        Spacer()
                        Button(l10n.tr("重新加载", "Retry Load")) {
                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                                store.reloadProtectionAndScanConfig()
                            }
                        }
                        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 10, height: 26, surface: .card))
                        .font(.system(size: 11, weight: .medium))
                    }
                    ForEach(Array(store.whitelistLoadErrors.enumerated()), id: \.offset) { _, err in
                        HStack(spacing: 8) {
                            Text(err.errorDescription ?? err.filePath)
                                .workbenchCaption(tint: theme.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button(L10n.revealInFinder(l10n.resolved)) { revealConfigInFinder(err.filePath) }
                                .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 10, height: 26, surface: .card))
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                }
                .padding(12)
                .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .transition(bannerTransition)
            }

            // Whitelist & Scan Root Subcategory Sliding Segmented Filter
            categorySegmentedControl

            // Group A: Clean Protection Whitelist
            if shows(.clean) {
                ruleSectionCard(
                    title: l10n.tr("清理保护白名单", "Clean Protection Whitelist"),
                    count: store.cleanProtectionPaths.count,
                    countUnit: l10n.tr("条规则", "rules"),
                    detail: l10n.tr("保护缓存与安装包不被清理", "shielded from cleanup")
                ) {
                    groupedPathList(
                        entries: store.cleanProtectionPaths,
                        selected: $selectedCleanRule,
                        selectionGroup: .clean,
                        icon: "checkmark.shield",
                        iconTint: theme.primaryInk,
                        emptyText: l10n.tr("尚未添加自定义保护路径，内置 macOS 与 SIP 保护始终生效。", "No custom rules added. Built-in macOS & SIP protections remain active."),
                        onAdd: { pickPath(allowFiles: true) { addCleanRule($0) } },
                        onRemoveSelected: { if let t = selectedCleanRule { removeCleanRule(t) } },
                        onRevealConfig: { revealConfigInFinder(store.whitelistService.cleanProtectionFilePath) }
                    )
                }
                .transition(rowTransition)
            }

            // Group B: Care Exclusions (19 Canonical Tasks)
            if shows(.care) {
                ruleSectionCard(
                    title: l10n.tr("系统维护排除项", "Care Exclusions"),
                    count: store.optimizeProtectionPaths.count,
                    countUnit: l10n.tr("条规则", "rules"),
                    detail: l10n.tr("跳过指定的维护任务或路径", "skipped during Care")
                ) {
                    optimizeProtectionList
                }
                .transition(rowTransition)
            }

            // Group C: App Uninstall Whitelist
            if shows(.uninstall) {
                ruleSectionCard(
                    title: l10n.tr("应用卸载保护白名单", "App Uninstall Whitelist"),
                    count: store.uninstallProtectionPaths.count,
                    countUnit: l10n.tr("条规则", "rules"),
                    detail: l10n.tr("独立保护应用不被卸载", "shielded from uninstall")
                ) {
                    groupedPathList(
                        entries: store.uninstallProtectionPaths,
                        selected: $selectedUninstallRule,
                        selectionGroup: .uninstall,
                        icon: "app.badge.checkmark",
                        iconTint: theme.primaryInk,
                        emptyText: l10n.tr("尚未配置应用卸载保护规则（与缓存清理白名单严格隔离）。", "No custom app uninstall rules configured (isolated from cache whitelist)."),
                        onAdd: { pickPath(allowFiles: true) { addUninstallRule($0) } },
                        onRemoveSelected: { if let t = selectedUninstallRule { removeUninstallRule(t) } },
                        onRevealConfig: { revealConfigInFinder(store.whitelistService.uninstallProtectionFilePath) }
                    )
                }
                .transition(rowTransition)
            }

            // Group D: Project Scan Roots (Explicitly NOT a Protection Whitelist)
            if shows(.scanRoots) {
                ruleSectionCard(
                    title: l10n.tr("项目构建产物扫描目录", "Project Scan Roots"),
                    count: store.projectScanRoots.count,
                    countUnit: l10n.tr("个目录", "roots"),
                    detail: l10n.tr("构建产物扫描范围（非白名单）", "build-artifact scan scope (not a whitelist)")
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.warningInk)
                                .padding(.top, 1)
                            Text(
                                l10n.tr(
                                    "此处目录用于查找闲置构建产物（如 node_modules、DerivedData、.build、target），不属于保护白名单。",
                                    "Folders listed here expand build-artifact scan scope (node_modules, DerivedData) and are never treated as a protection whitelist."
                                )
                            )
                            .workbenchCaption(tint: theme.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        groupedPathList(
                            entries: store.projectScanRoots.map(\.rawPath),
                            selected: $selectedScanRoot,
                            selectionGroup: .scanRoot,
                            icon: "folder.fill",
                            iconTint: theme.inkSecondary,
                            emptyText: l10n.tr("尚未配置项目扫描目录，点击 + 添加工作区文件夹。", "No project scan directories configured yet."),
                            onAdd: { pickPath(allowFiles: false) { addScanRoot($0) } },
                            onRemoveSelected: { if let t = selectedScanRoot { removeScanRoot(t) } },
                            onRevealConfig: { revealConfigInFinder(store.whitelistService.projectScanRootsFilePath) }
                        )
                    }
                }
                .transition(rowTransition)
            }
        }
        .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: errorMessage)
        .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: selectedCategory)
        .onDisappear {
            hoveredCategory = nil
            isOptimizeAddHovered = false
        }
    }

    private var categorySegmentedControl: some View {
        HStack(spacing: 3) {
            ForEach(RuleCategory.allCases) { category in
                let isSelected = selectedCategory == category
                let isHovered = hoveredCategory == category
                let itemCount = count(for: category)
                let thumbShape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)

                Button {
                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                        selectedCategory = category
                    }
                } label: {
                    HStack(spacing: 5) {
                        ZStack {
                            Text(category.title(l10n))
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .hidden()
                            Text(category.title(l10n))
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected || isHovered ? theme.inkPrimary : theme.inkSecondary)
                                .lineLimit(1)
                        }

                        Text("\(itemCount)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(itemCount)))
                            .foregroundStyle(isSelected ? theme.primaryInk : theme.inkTertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .frame(minWidth: 22)
                            .background(
                                isSelected ? theme.primarySoft : theme.inset,
                                in: Capsule(style: .continuous)
                            )
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6.5)
                    .padding(.horizontal, 4)
                    .background {
                        if isSelected {
                            thumbShape
                                .fill(theme.card)
                                .overlay(
                                    thumbShape.strokeBorder(theme.primaryFill.opacity(0.36), lineWidth: 0.9)
                                )
                                .shadow(
                                    color: .black.opacity(theme.isDark ? 0.24 : 0.05),
                                    radius: 3,
                                    y: 1
                                )
                                .matchedGeometryEffect(id: "whitelistCategorySlider", in: categoryNamespace)
                        } else if isHovered {
                            thumbShape.fill(theme.hoverFill)
                        }
                    }
                    .contentShape(thumbShape)
                    .animation(
                        WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion),
                        value: isHovered
                    )
                }
                .buttonStyle(RuleSegmentPressStyle(reduceMotion: effectiveReduceMotion))
                .onHover { hovering in
                    withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: effectiveReduceMotion)) {
                        hoveredCategory = hovering ? category : (hoveredCategory == category ? nil : hoveredCategory)
                    }
                }
                .onDisappear {
                    if hoveredCategory == category { hoveredCategory = nil }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(theme.block, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75)
        )
        .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: selectedCategory)
    }

    private func ruleSectionCard<Content: View>(
        title: String,
        count: Int,
        countUnit: String,
        detail: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 11.8, weight: .semibold)).foregroundStyle(theme.inkPrimary)
                Text("·").workbenchCaption()
                HStack(spacing: 3) {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkSecondary)
                        .contentTransition(.numericText(value: Double(count)))
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: count)
                    Text("\(countUnit) · \(detail)")
                        .workbenchCaption()
                        .lineLimit(1)
                }
            }
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                content()
            }
        }
    }

    private var optimizeProtectionList: some View {
        let entries = store.optimizeProtectionPaths
        return VStack(alignment: .leading, spacing: 0) {
            if entries.isEmpty {
                Text(l10n.tr("暂无维护排除项，点击下方 + 可从 19 项标准维护任务中选择跳过。", "No custom Care exclusions. Click + to pick from 19 standard tasks."))
                    .workbenchCaption()
                    .padding(.vertical, 4)
                    .transition(.opacity)
            } else {
                ForEach(Array(entries.enumerated()), id: \.element) { idx, entry in
                    let isSelected = selectedOptimizeRule == entry
                    let spec = OptimizeTaskCatalog.specifications.first(where: { $0.actionID == entry })
                    HStack(spacing: 8) {
                        Image(systemName: spec != nil ? "wrench.and.screwdriver" : "lock.shield")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.primaryInk)
                            .frame(width: 15)
                        Text(spec.map { L10n.optimizeTaskTitle(actionID: $0.actionID, fallback: $0.title, l10n.resolved) } ?? entry)
                            .workbenchBody(weight: .medium)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(spec != nil ? entry : l10n.tr("路径", "Path"))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.inkTertiary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .prismHoverRow(isSelected: isSelected, cornerRadius: 7)
                    .onTapGesture {
                        toggleRuleSelection(entry, in: .optimize)
                    }
                    .transition(rowTransition)

                    if idx < entries.count - 1 {
                        let nextEntry = entries[idx + 1]
                        let hideDivider = selectedOptimizeRule == entry || selectedOptimizeRule == nextEntry
                        HairlineDivider()
                            .padding(.leading, 28)
                            .opacity(hideDivider ? 0 : 1)
                    }
                }
            }

            HairlineDivider().padding(.top, 8)

            HStack(spacing: 6) {
                Menu {
                    Section(l10n.tr("19 项标准维护任务", "19 Standard Care Tasks")) {
                        ForEach(OptimizeTaskCatalog.specifications, id: \.actionID) { spec in
                            Button(L10n.optimizeTaskTitle(actionID: spec.actionID, fallback: spec.title, l10n.resolved)) {
                                addOptimizeRule(spec.actionID)
                            }
                            .disabled(entries.contains(spec.actionID))
                        }
                    }
                    Divider()
                    Button(l10n.tr("添加自定义路径…", "Add Custom Path…")) {
                        pickPath(allowFiles: true) { addOptimizeRule($0) }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isOptimizeAddHovered ? theme.inkPrimary : theme.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(
                            isOptimizeAddHovered ? theme.hoverFill : theme.block,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    isOptimizeAddHovered ? theme.controlBorder.opacity(0.68) : theme.cardOpticalStroke,
                                    lineWidth: 0.75
                                )
                        )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .animation(WorkbenchMotion.hover(entering: isOptimizeAddHovered, reduceMotion: effectiveReduceMotion), value: isOptimizeAddHovered)
                .onHover { entering in
                    isOptimizeAddHovered = entering
                }
                .onDisappear {
                    isOptimizeAddHovered = false
                }

                let canRemove = selectedOptimizeRule != nil
                Button {
                    if let target = selectedOptimizeRule { removeOptimizeRule(target) }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
                .disabled(!canRemove)

                Spacer()

                Button { revealConfigInFinder(store.whitelistService.optimizeProtectionFilePath) } label: {
                    Label(l10n.tr("在访达中显示配置文件", "Reveal Config File"), systemImage: "arrow.up.forward.square")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .neutral, horizontalPadding: 9, verticalPadding: 4))
            }
            .padding(.top, 7)
        }
        .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: entries)
    }

    private func groupedPathList(
        entries: [String],
        selected: Binding<String?>,
        selectionGroup: RuleSelectionGroup,
        icon: String,
        iconTint: Color,
        emptyText: String,
        onAdd: @escaping () -> Void,
        onRemoveSelected: @escaping () -> Void,
        onRevealConfig: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if entries.isEmpty {
                Text(emptyText)
                    .workbenchCaption()
                    .padding(.vertical, 4)
                    .transition(.opacity)
            } else {
                ForEach(Array(entries.enumerated()), id: \.element) { idx, entry in
                    let isSelected = selected.wrappedValue == entry
                    HStack(spacing: 8) {
                        Image(systemName: icon)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(iconTint)
                            .frame(width: 15)
                        Text(entry)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.inkPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .prismHoverRow(isSelected: isSelected, cornerRadius: 7)
                    .onTapGesture {
                        toggleRuleSelection(entry, in: selectionGroup)
                    }
                    .transition(rowTransition)

                    if idx < entries.count - 1 {
                        let nextEntry = entries[idx + 1]
                        let hideDivider = selected.wrappedValue == entry || selected.wrappedValue == nextEntry
                        HairlineDivider()
                            .padding(.leading, 28)
                            .opacity(hideDivider ? 0 : 1)
                    }
                }
            }

            HairlineDivider().padding(.top, 8)

            HStack(spacing: 6) {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))

                let canRemove = selected.wrappedValue != nil
                Button(action: onRemoveSelected) {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
                .disabled(!canRemove)

                Spacer()

                Button(action: onRevealConfig) {
                    Label(l10n.tr("在访达中显示配置文件", "Reveal Config File"), systemImage: "arrow.up.forward.square")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .neutral, horizontalPadding: 9, verticalPadding: 4))
            }
            .padding(.top, 7)
        }
        .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: entries)
    }

    private func addCleanRule(_ path: String) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
            do { try store.addCleanProtectionPath(path); errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func removeCleanRule(_ path: String) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
            do { try store.removeCleanProtectionPath(path); selectedCleanRule = nil; errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func addOptimizeRule(_ path: String) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
            do { try store.addOptimizeProtectionPath(path); errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func removeOptimizeRule(_ path: String) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
            do { try store.removeOptimizeProtectionPath(path); selectedOptimizeRule = nil; errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func addUninstallRule(_ path: String) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
            do { try store.addUninstallProtectionPath(path); errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func removeUninstallRule(_ path: String) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
            do { try store.removeUninstallProtectionPath(path); selectedUninstallRule = nil; errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func addScanRoot(_ path: String) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
            do { try store.addProjectScanRoot(path); errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func removeScanRoot(_ path: String) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
            do { try store.removeProjectScanRoot(path); selectedScanRoot = nil; errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func pickPath(allowFiles: Bool, onPicked: (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = allowFiles
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { onPicked(url.path) }
    }

    private func revealConfigInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                NSWorkspace.shared.activateFileViewerSelecting([parent])
            } else {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                    errorMessage = l10n.tr("配置目录尚未创建：\(parent.path)", "Config folder does not exist yet: \(parent.path)")
                }
            }
        }
    }
}

private struct RuleSegmentPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
