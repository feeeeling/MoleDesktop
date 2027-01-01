import CoreGraphics
import Foundation

/// Side of the primary HUD column where the side-by-side detail pane attaches.
public enum HUDDetailPlacementEdge: String, Sendable, Equatable {
    case trailing
    case leading
}

/// Strategy selected when laying out the floating HUD panel inside `screen.visibleFrame`.
public enum HUDPanelExpansionStrategy: String, Sendable, Equatable {
    /// Right side of the collapsed primary column has enough space: keep primary column fixed and expand purely rightward.
    case expandRight
    /// Right side alone is insufficient: distribute expansion across both left and right available space inside screen bounds.
    case expandBilateral
    /// Right side has no remaining room (anchored to screen's right edge): keep primary column fixed on the right and expand purely leftward.
    case expandLeft
    /// Panel is collapsed (372pt) or the display is too narrow for side-by-side layout (uses inline drawer).
    case singleColumn
}

/// Pure, deterministic geometry result for positioning and expanding the floating HUD panel.
public struct HUDPanelPlacementResult: Sendable, Equatable {
    public let frame: CGRect
    public let collapsedFrame: CGRect
    public let detailEdge: HUDDetailPlacementEdge
    public let strategy: HUDPanelExpansionStrategy
    public let canFitSideBySide: Bool
    public let isSideBySideExpanded: Bool
    public let leftGrowth: CGFloat
    public let rightGrowth: CGFloat

    public init(
        frame: CGRect,
        collapsedFrame: CGRect,
        detailEdge: HUDDetailPlacementEdge,
        strategy: HUDPanelExpansionStrategy,
        canFitSideBySide: Bool,
        isSideBySideExpanded: Bool,
        leftGrowth: CGFloat,
        rightGrowth: CGFloat
    ) {
        self.frame = frame
        self.collapsedFrame = collapsedFrame
        self.detailEdge = detailEdge
        self.strategy = strategy
        self.canFitSideBySide = canFitSideBySide
        self.isSideBySideExpanded = isSideBySideExpanded
        self.leftGrowth = leftGrowth
        self.rightGrowth = rightGrowth
    }
}

/// Pure geometry calculator governing menu-bar HUD placement, right-first expansion,
/// bilateral fallback when right space is insufficient, and strict `screen.visibleFrame` clamping.
public enum HUDPanelPlacementGeometry {
    public static let defaultPrimaryWidth: CGFloat = 372
    public static let defaultDetailWidth: CGFloat = 344
    public static let defaultDividerWidth: CGFloat = 1
    public static let defaultHorizontalPadding: CGFloat = 8
    public static let defaultTopGap: CGFloat = 6
    public static let defaultMinHeight: CGFloat = 320
    public static let defaultMaxHeightCap: CGFloat = 720
    public static let defaultScreenVerticalMargin: CGFloat = 100

    public static func maxPanelHeight(
        for screenVisibleHeight: CGFloat,
        minHeight: CGFloat = defaultMinHeight,
        maxHeightCap: CGFloat = defaultMaxHeightCap,
        verticalMargin: CGFloat = defaultScreenVerticalMargin
    ) -> CGFloat {
        let bounded = screenVisibleHeight - verticalMargin
        return min(maxHeightCap, max(minHeight, bounded))
    }

    /// Computes exact collapsed and active frames plus expansion strategy strictly inside `visibleFrame`.
    ///
    /// Rules:
    /// 1. Collapsed primary column anchors centered under `anchorRect` (clamped strictly inside horizontal margins).
    /// 2. When side-by-side detail expansion is requested and the screen can fit `primaryWidth + dividerWidth + detailWidth`:
    ///    - If available space to the **right** of the primary column is `>= extraWidth`, expand **purely rightward**
    ///      (`.expandRight`, `.trailing`), keeping the primary column locked in its exact X position.
    ///    - If right space is insufficient (`< extraWidth`):
    ///      - If right space is `<= 0.5pt` (flush against right edge), expand **purely leftward** (`.expandLeft`, `.leading`),
    ///        keeping the primary column locked on the right.
    ///      - Otherwise expand **bilaterally** (`.expandBilateral`): share up to half of `extraWidth` into available right space
    ///        and allocate the rest leftward (redistributing if left space is tighter), placing the detail pane on the side with
    ///        greater growth to minimize primary-column displacement.
    /// 3. The returned `frame` is strictly clamped within `visibleFrame` (inset by `horizontalPadding`).
    public static func compute(
        visibleFrame: CGRect,
        anchorRect: CGRect?,
        desiredHeight: CGFloat,
        isExpanded: Bool,
        sideBySideEnabled: Bool,
        primaryWidth: CGFloat = defaultPrimaryWidth,
        detailWidth: CGFloat = defaultDetailWidth,
        dividerWidth: CGFloat = defaultDividerWidth,
        horizontalPadding: CGFloat = defaultHorizontalPadding,
        topGap: CGFloat = defaultTopGap,
        minHeight: CGFloat = defaultMinHeight,
        maxHeightCap: CGFloat = defaultMaxHeightCap
    ) -> HUDPanelPlacementResult {
        let minXBound = visibleFrame.minX + horizontalPadding
        let maxXBound = visibleFrame.maxX - horizontalPadding
        let availableWidth = max(0, maxXBound - minXBound)

        let extraWidth = detailWidth + dividerWidth
        let expandedWidth = primaryWidth + extraWidth
        let canFitSideBySide = availableWidth >= expandedWidth
        let isSideBySideExpanded = isExpanded && sideBySideEnabled && canFitSideBySide

        let maxHeight = maxPanelHeight(
            for: visibleFrame.height,
            minHeight: minHeight,
            maxHeightCap: maxHeightCap
        )
        let targetHeight = min(maxHeight, max(minHeight, ceil(desiredHeight)))

        let topY: CGFloat = anchorRect.map { $0.minY - topGap } ?? (visibleFrame.maxY - topGap)
        let minYBound = visibleFrame.minY + horizontalPadding
        let maxTopY = visibleFrame.maxY - topGap
        let clampedTopY = min(topY, maxTopY)
        let rawYOrigin = clampedTopY - targetHeight
        let yOrigin = snapCoordinate(
            rawYOrigin,
            minBound: minYBound,
            maxBound: max(minYBound, visibleFrame.maxY - targetHeight)
        )

        // 1. Compute collapsed primary column resting X
        let maxCollapsedMinX = max(minXBound, maxXBound - primaryWidth)
        let rawCollapsedMinX: CGFloat
        if let anchorRect {
            rawCollapsedMinX = anchorRect.midX - primaryWidth * 0.5
        } else {
            rawCollapsedMinX = maxCollapsedMinX
        }
        let collapsedMinX = snapCoordinate(rawCollapsedMinX, minBound: minXBound, maxBound: maxCollapsedMinX)
        let collapsedFrame = CGRect(
            x: collapsedMinX,
            y: yOrigin,
            width: min(primaryWidth, availableWidth > 0 ? availableWidth : primaryWidth),
            height: targetHeight
        )

        guard canFitSideBySide else {
            return HUDPanelPlacementResult(
                frame: collapsedFrame,
                collapsedFrame: collapsedFrame,
                detailEdge: .trailing,
                strategy: .singleColumn,
                canFitSideBySide: false,
                isSideBySideExpanded: false,
                leftGrowth: 0,
                rightGrowth: 0
            )
        }

        // 2. Determine expansion direction & bilateral allocation from collapsed resting bounds
        let collapsedMaxX = collapsedMinX + primaryWidth
        let spaceRight = max(0, maxXBound - collapsedMaxX)
        let spaceLeft = max(0, collapsedMinX - minXBound)

        let detailEdge: HUDDetailPlacementEdge
        let resolvedExpandedStrategy: HUDPanelExpansionStrategy
        let leftGrowth: CGFloat

        if spaceRight >= extraWidth {
            // Right space is sufficient -> pure rightward expansion, primary column locked
            detailEdge = .trailing
            resolvedExpandedStrategy = .expandRight
            leftGrowth = 0
        } else {
            // Right space is insufficient -> distribute expansion across both sides (or pure left if flush right)
            var rGrowth = min(spaceRight, extraWidth * 0.5)
            let lGrowth = min(spaceLeft, extraWidth - rGrowth)
            let shortfall = extraWidth - (lGrowth + rGrowth)
            if shortfall > 0 {
                rGrowth = min(spaceRight, rGrowth + shortfall)
            }

            leftGrowth = lGrowth

            if rGrowth <= 0.5 {
                detailEdge = .leading
                resolvedExpandedStrategy = .expandLeft
            } else {
                // Bilateral expansion: attach detail pane on whichever side absorbs more growth
                // so the primary column moves the shorter distance.
                detailEdge = lGrowth >= rGrowth ? .leading : .trailing
                resolvedExpandedStrategy = .expandBilateral
            }
        }

        guard isSideBySideExpanded else {
            return HUDPanelPlacementResult(
                frame: collapsedFrame,
                collapsedFrame: collapsedFrame,
                detailEdge: detailEdge,
                strategy: .singleColumn,
                canFitSideBySide: true,
                isSideBySideExpanded: false,
                leftGrowth: 0,
                rightGrowth: 0
            )
        }

        let maxExpandedMinX = max(minXBound, maxXBound - expandedWidth)
        let rawExpandedMinX = collapsedMinX - leftGrowth
        let expandedMinX = snapCoordinate(rawExpandedMinX, minBound: minXBound, maxBound: maxExpandedMinX)
        let expandedFrame = CGRect(
            x: expandedMinX,
            y: yOrigin,
            width: expandedWidth,
            height: targetHeight
        )

        let actualLeftGrowth = max(0, collapsedMinX - expandedFrame.minX)
        let actualRightGrowth = max(0, expandedFrame.maxX - collapsedMaxX)

        return HUDPanelPlacementResult(
            frame: expandedFrame,
            collapsedFrame: collapsedFrame,
            detailEdge: detailEdge,
            strategy: resolvedExpandedStrategy,
            canFitSideBySide: true,
            isSideBySideExpanded: true,
            leftGrowth: actualLeftGrowth,
            rightGrowth: actualRightGrowth
        )
    }

    /// Snaps a coordinate to whole points when possible while strictly obeying `[minBound, maxBound]`.
    private static func snapCoordinate(_ value: CGFloat, minBound: CGFloat, maxBound: CGFloat) -> CGFloat {
        let clamped = min(max(value, minBound), maxBound)
        let minInt = ceil(minBound)
        let maxInt = floor(maxBound)
        if minInt <= maxInt {
            return min(max(clamped.rounded(), minInt), maxInt)
        }
        return clamped
    }
}
