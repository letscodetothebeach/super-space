//
//  FloatingGroupIndicator.swift
//  Rapto
//
//  Floating indicator that shows on grouped windows.
//  Shows an app icon per window; click an icon to activate that window, scroll to move left/right.
//

import SwiftUI
import AppKit
import Combine

/// Where the Stack Bar sits inside the stacked window's frame: a corner or the middle of an edge.
/// "Left" and "Right" are the stored values of older versions and now mean the middle of the
/// left and right edge; `migrated(position:orientation:)` maps the old corner choice.
nonisolated enum GroupIndicatorPosition: String, CaseIterable, Identifiable {
    case topLeft = "TopLeft"
    case top = "Top"
    case topRight = "TopRight"
    case left = "Left"
    case right = "Right"
    case bottomLeft = "BottomLeft"
    case bottom = "Bottom"
    case bottomRight = "BottomRight"

    var id: String { rawValue }

    /// Same as the previous default: a horizontal pill in the top right corner.
    static let defaultValue: GroupIndicatorPosition = .topRight

    /// The bar runs along its edge: vertical on the left and right edges, horizontal elsewhere.
    var orientation: GroupIndicatorOrientation {
        switch self {
        case .left, .right: return .vertical
        default: return .horizontal
        }
    }

    var title: String {
        switch self {
        case .topLeft: return "Top Left"
        case .top: return "Top"
        case .topRight: return "Top Right"
        case .left: return "Left"
        case .right: return "Right"
        case .bottomLeft: return "Bottom Left"
        case .bottom: return "Bottom"
        case .bottomRight: return "Bottom Right"
        }
    }

    /// Reads a stored position. Older versions stored only "Left" or "Right" plus an orientation:
    /// horizontal meant the top corner, vertical the middle of the side edge. Pass the old
    /// orientation when the stored settings still have one; nil leaves the value as it is.
    static func migrated(position raw: String, orientation legacyOrientation: String?) -> GroupIndicatorPosition? {
        guard let position = GroupIndicatorPosition(rawValue: raw) else { return nil }
        guard let legacyOrientation, legacyOrientation != GroupIndicatorOrientation.vertical.rawValue else {
            return position
        }
        switch position {
        case .left: return .topLeft
        case .right: return .topRight
        default: return position
        }
    }
}

nonisolated enum GroupIndicatorOrientation: String, CaseIterable, Identifiable {
    case horizontal = "Horizontal"
    case vertical = "Vertical"

    var id: String { rawValue }
}

nonisolated enum GroupIndicatorSize: String, CaseIterable, Identifiable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"
    
    var id: String { rawValue }
    
    var iconSize: CGFloat {
        switch self {
        case .small: return 18
        case .medium: return 24
        case .large: return 32
        }
    }

    /// Square tap-target and active-pill footprint for one window icon.
    var cellSize: CGFloat {
        switch self {
        case .small: return 26
        case .medium: return 34
        case .large: return 44
        }
    }

    var iconSpacing: CGFloat {
        switch self {
        case .small: return 2
        case .medium: return 4
        case .large: return 5
        }
    }

    /// Uniform inset between the outer capsule and the icon cells.
    var outerPadding: CGFloat {
        switch self {
        case .small: return 3
        case .medium: return 4
        case .large: return 5
        }
    }

    /// Length of the miniature active-window accent indicator along the primary axis.
    var activeBarLength: CGFloat {
        switch self {
        case .small: return 5
        case .medium: return 7
        case .large: return 9
        }
    }

    /// Length of the vertical side accent bar along the icon's edge.
    var verticalBarLength: CGFloat {
        switch self {
        case .small: return 7
        case .medium: return 9
        case .large: return 11
        }
    }

    /// Thickness of the miniature active-window accent indicator.
    var activeBarThickness: CGFloat {
        switch self {
        case .small: return 2.0
        case .medium: return 2.25
        case .large: return 2.5
        }
    }

    /// Inset of the active accent bar from the edge of its icon cell.
    var activeBarInset: CGFloat {
        switch self {
        case .small: return 1.0
        case .medium: return 1.25
        case .large: return 1.5
        }
    }

    /// Thickness of the capsule along its minor axis (`32 / 42 / 54 pt`).
    var capsuleThickness: CGFloat {
        cellSize + outerPadding * 2
    }
}

/// Auto-hide timing for one Stack Bar, kept free of timers and the pointer so it can be tested:
/// feed it where the pointer is and what time it is. A collapsed bar opens as soon as the pointer
/// has stayed on it for `expandDelay`, just long enough to ignore a fly-by; an open bar closes once
/// the pointer has been away for `collapseDelay`, like the Dock. `nextCheck` says when to look again,
/// so the owner needs no polling timer.
nonisolated struct GroupIndicatorAutoHide: Equatable {
    enum Phase: Equatable { case collapsed, expanded }

    static let expandDelay: TimeInterval = 0.06
    static let collapseDelay: TimeInterval = 0.25
    /// A cycle key press keeps the bar open at least this long, so the new front icon can be seen.
    static let revealHold: TimeInterval = 1.2

    private(set) var phase: Phase = .collapsed
    private var pointerInside = false
    /// When the pointer last went in or out.
    private var since: TimeInterval = 0
    private var holdUntil: TimeInterval = 0

    /// A key press opens the bar as if the pointer had rested on it, and keeps it open for `revealHold`
    /// (and the usual close delay after the pointer leaves, if it is on the bar).
    mutating func reveal(now: TimeInterval) {
        phase = .expanded
        holdUntil = now + Self.revealHold
        if !pointerInside { since = now }
    }

    @discardableResult
    mutating func update(pointerInside inside: Bool, now: TimeInterval) -> Phase {
        if inside != pointerInside {
            pointerInside = inside
            since = now
        }
        switch phase {
        case .collapsed where inside && now - since >= Self.expandDelay:
            phase = .expanded
        case .expanded where !inside && now - since >= Self.collapseDelay && now >= holdUntil:
            phase = .collapsed
        default:
            break
        }
        return phase
    }

    /// Seconds until the phase can change if nothing else happens; nil when it cannot (a collapsed bar
    /// with the pointer away, an open bar with the pointer on it).
    func nextCheck(now: TimeInterval) -> TimeInterval? {
        switch phase {
        case .collapsed where pointerInside:
            return max(0, Self.expandDelay - (now - since))
        case .expanded where !pointerInside:
            return max(0, Self.collapseDelay - (now - since), holdUntil - now)
        default:
            return nil
        }
    }
}

/// Pure geometry helpers for the floating group indicator, kept side-effect free for unit testing.
nonisolated enum GroupIndicatorGeometry {
    static let slotMargin: CGFloat = 8

    private static let miniDot: CGFloat = 4
    private static let miniDotSpacing: CGFloat = 4
    private static let miniPadding: CGFloat = 3

    /// The collapsed bar: a thin pill with one small dot per window.
    static func miniBadgeSize(windowCount: Int, orientation: GroupIndicatorOrientation) -> CGSize {
        let count = CGFloat(max(1, windowCount))
        let primary = count * miniDot + (count - 1) * miniDotSpacing + (miniPadding + 2) * 2
        let cross = miniDot + miniPadding * 2
        return orientation == .horizontal ? CGSize(width: primary, height: cross) : CGSize(width: cross, height: primary)
    }

    static func badgeSize(
        windowCount: Int,
        size: GroupIndicatorSize,
        orientation: GroupIndicatorOrientation
    ) -> CGSize {
        let count = max(1, windowCount)
        let primary = CGFloat(count) * size.cellSize
            + CGFloat(max(0, count - 1)) * size.iconSpacing
            + size.outerPadding * 2
        let cross = size.capsuleThickness
        switch orientation {
        case .horizontal:
            return CGSize(width: primary, height: cross)
        case .vertical:
            return CGSize(width: cross, height: primary)
        }
    }

    /// Computes the indicator window frame in AppKit coordinates (bottom-left origin)
    /// from a slot frame in CG coordinates (top-left origin). The bar is inset `slotMargin`
    /// inside the frame; a bar in the middle of an edge is centered and kept inside the margins.
    static func frame(
        forSlotCG slotFrame: CGRect,
        primaryScreenHeight: CGFloat,
        windowCount: Int,
        size: GroupIndicatorSize,
        position: GroupIndicatorPosition,
        collapsed: Bool = false
    ) -> NSRect {
        let badge = collapsed
            ? miniBadgeSize(windowCount: windowCount, orientation: position.orientation)
            : badgeSize(windowCount: windowCount, size: size, orientation: position.orientation)

        func centered(_ length: CGFloat, in range: ClosedRange<CGFloat>, on mid: CGFloat) -> CGFloat {
            // A bar longer than the room it has sticks to the leading margin, like a corner bar.
            let lower = range.lowerBound
            let upper = max(lower, range.upperBound - length)
            return min(max(mid - length / 2, lower), upper)
        }

        let minX = slotFrame.minX + slotMargin
        let minY = slotFrame.minY + slotMargin
        let xRange = minX...(slotFrame.maxX - slotMargin)
        let yRange = minY...(slotFrame.maxY - slotMargin)

        let xPos: CGFloat
        switch position {
        case .topLeft, .left, .bottomLeft:
            xPos = minX
        case .topRight, .right, .bottomRight:
            xPos = max(minX, slotFrame.maxX - badge.width - slotMargin)
        case .top, .bottom:
            xPos = centered(badge.width, in: xRange, on: slotFrame.midX)
        }

        let cgY: CGFloat
        switch position {
        case .topLeft, .top, .topRight:
            cgY = minY
        case .bottomLeft, .bottom, .bottomRight:
            cgY = max(minY, slotFrame.maxY - badge.height - slotMargin)
        case .left, .right:
            cgY = centered(badge.height, in: yRange, on: slotFrame.midY)
        }

        let appKitY = primaryScreenHeight - (cgY + badge.height)
        return NSRect(x: xPos.rounded(), y: appKitY.rounded(), width: badge.width, height: badge.height)
    }
}

class FloatingGroupIndicatorWindow: NSPanel {
    
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.stationary, .fullScreenAuxiliary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
    }
    
    /// Area (AppKit coordinates) the bar follows the pointer in while it is dragged
    var dragBounds: NSRect?
    /// The bar was picked up: the drop zones show
    var onDragBegan: (() -> Void)?
    /// The pointer moved during a drag (screen coordinates, AppKit)
    var onDragMoved: ((NSPoint) -> Void)?
    /// The drag ended with a drop at the pointer position, or was cancelled with Escape
    var onDragEnded: ((DragEnd) -> Void)?
    /// The drag was cut short because the bar went away (rebuilt, hidden, closed)
    var onDragAborted: (() -> Void)?
    private(set) var isBeingDragged = false

    enum DragEnd: Equatable {
        case dropped(pointer: NSPoint)
        case cancelled
    }

    private let dragThreshold: CGFloat = 4
    private var pendingMouseDown: NSEvent?
    private var dragCancelled = false
    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var escapeWatch: Timer?

    // MARK: - Workaround: Delayed mouseDown to tell click from drag
    // SwiftUI's tap gesture would fire on mouseUp even after a drag, because the window moves with
    // the cursor. So mouseDown is held back and only delivered if the mouse is released without dragging.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            pendingMouseDown = event
            dragStartMouse = NSEvent.mouseLocation
            dragStartOrigin = frame.origin
            isBeingDragged = false
            dragCancelled = false
            return

        case .leftMouseDragged:
            guard pendingMouseDown != nil else { break }
            if dragCancelled { return }
            let mouse = NSEvent.mouseLocation
            let dx = mouse.x - dragStartMouse.x
            let dy = mouse.y - dragStartMouse.y
            if !isBeingDragged {
                guard hypot(dx, dy) >= dragThreshold else { return }
                isBeingDragged = true
                NSCursor.closedHand.push()
                startEscapeWatch()
                onDragBegan?()
            }
            setFrameOrigin(clampedOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy)))
            onDragMoved?(mouse)
            return

        case .leftMouseUp:
            guard let mouseDown = pendingMouseDown else { break }
            pendingMouseDown = nil
            if isBeingDragged {
                finishDrag(.dropped(pointer: NSEvent.mouseLocation))
                return
            }
            // The press was a drag that Escape cancelled: the release is not a click
            if dragCancelled {
                dragCancelled = false
                return
            }
            super.sendEvent(mouseDown)

        default:
            break
        }
        super.sendEvent(event)
    }

    // Indicators are rebuilt while a drag can be going on: give the cursor back, mouseUp won't come here
    override func orderOut(_ sender: Any?) {
        abortDrag()
        super.orderOut(sender)
    }

    override func close() {
        abortDrag()
        super.close()
    }

    private func finishDrag(_ end: DragEnd) {
        isBeingDragged = false
        NSCursor.pop()
        stopEscapeWatch()
        onDragEnded?(end)
    }

    private func abortDrag() {
        pendingMouseDown = nil
        guard isBeingDragged else { return }
        isBeingDragged = false
        NSCursor.pop()
        stopEscapeWatch()
        onDragAborted?()
    }

    /// A non-activating panel gets no key events, and mouse events stop while the pointer rests,
    /// so Escape is read from the keyboard state a few times a second.
    private func startEscapeWatch() {
        escapeWatch?.invalidate()
        escapeWatch = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isBeingDragged else { return }
                // 0x35 is the Escape key
                if CGEventSource.keyState(.combinedSessionState, key: 0x35) {
                    self.dragCancelled = true
                    self.finishDrag(.cancelled)
                }
            }
        }
    }

    private func stopEscapeWatch() {
        escapeWatch?.invalidate()
        escapeWatch = nil
    }

    func clampedOrigin(_ origin: NSPoint) -> NSPoint {
        guard let bounds = dragBounds else { return origin }
        let x = min(max(origin.x, bounds.minX), max(bounds.minX, bounds.maxX - frame.width))
        let y = min(max(origin.y, bounds.minY), max(bounds.minY, bounds.maxY - frame.height))
        return NSPoint(x: x, y: y)
    }
}

/// Selecting an icon changes the slot's front window, but the icons must stay put.
/// Remember only IDs off desktop and use fresh window data whenever the group is visible.
struct GroupIconOrder {
    private var orders: [String: [CGWindowID]] = [:]

    mutating func update(key: String, assigned: [WindowInfo], visible: [WindowInfo]) -> [WindowInfo] {
        let byID = Dictionary(visible.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let members = Set(assigned.map(\.windowID)).union(byID.keys)
        var ids = (orders[key] ?? []).filter { members.contains($0) }
        var seen = Set(ids)
        // Keep a member's place even if it is briefly missing during the desktop animation.
        for window in assigned + visible where seen.insert(window.windowID).inserted {
            ids.append(window.windowID)
        }
        orders[key] = ids
        return ids.compactMap { byID[$0] }
    }
}

@MainActor
class FloatingGroupIndicatorManager {
    
    /// Two desktops on the same display can share a layout and slot IDs.
    private typealias IndicatorKey = String
    
    private var indicatorWindows: [IndicatorKey: FloatingGroupIndicatorWindow] = [:]
    private var indicatorModels: [IndicatorKey: GroupIndicatorModel] = [:]
    private weak var appState: AppState?
    
    var indicatorSize: GroupIndicatorSize = .large {
        didSet {
            if oldValue != indicatorSize {
                // Force full refresh when size changes
                lastSlotState.removeAll()
            }
        }
    }
    
    /// Cache for last slot state (to avoid unnecessary updates)
    private var lastSlotState: [IndicatorKey: SlotCacheEntry] = [:]
    
    private var iconOrder = GroupIconOrder()
    
    /// Windows shown in each indicator, in stable left-to-right icon order.
    /// Kept stable so icons don't jump around when a different window becomes active.
    private var orderedWindows: [IndicatorKey: [WindowInfo]] = [:]
    
    /// The icon marked as front right after a cycle key or an icon click, until the window server catches up
    private var frontOverride = GroupIndicatorFrontOverride()
    
    /// Where the bar was last placed: what a drag needs to show the drop zones and to snap
    private struct DragLayout {
        var slotCG: CGRect
        var slotAppKit: NSRect
        var windowCount: Int
        var primaryScreenHeight: CGFloat
    }
    private var dragLayouts: [IndicatorKey: DragLayout] = [:]
    private var dropZonesWindow: StackBarDropZonesWindow?
    private var dragZones: [GroupIndicatorDropZone] = []
    /// Bars gliding to a new frame (a drop zone, open or closed): the poll leaves their frame alone until they arrive
    private var glidingKeys: Set<IndicatorKey> = []
    private let snapDuration: TimeInterval = 0.22
    /// Auto-hide state of each bar, and the timer that watches the pointer while auto-hide is on
    private var autoHideStates: [IndicatorKey: GroupIndicatorAutoHide] = [:]
    /// Pointer moves arrive as events, not by polling; the one-shot timer only waits out a delay.
    private var pointerMonitors: [Any] = []
    private var autoHideDeadline: Timer?
    private let collapseAnimationDuration: TimeInterval = 0.18
    /// The pointer counts as on the mini bar a little beyond its few points of size
    private let autoHideHitSlop: CGFloat = 6
    
    private struct SlotCacheEntry: Equatable {
        let orderedWindowIDs: [CGWindowID]
        let activeWindowID: CGWindowID?
        let frame: CGRect
        let size: GroupIndicatorSize
        let position: GroupIndicatorPosition
        let glass: GroupIndicatorGlass
        let isCollapsed: Bool
        /// Their icons are dimmed
        let notRespondingWindowIDs: [CGWindowID]

        func with(isCollapsed: Bool) -> SlotCacheEntry {
            SlotCacheEntry(
                orderedWindowIDs: orderedWindowIDs,
                activeWindowID: activeWindowID,
                frame: frame,
                size: size,
                position: position,
                glass: glass,
                isCollapsed: isCollapsed,
                notRespondingWindowIDs: notRespondingWindowIDs
            )
        }

        func with(activeWindowID: CGWindowID?) -> SlotCacheEntry {
            SlotCacheEntry(
                orderedWindowIDs: orderedWindowIDs,
                activeWindowID: activeWindowID,
                frame: frame,
                size: size,
                position: position,
                glass: glass,
                isCollapsed: isCollapsed,
                notRespondingWindowIDs: notRespondingWindowIDs
            )
        }
    }
    
    init(appState: AppState) {
        self.appState = appState
    }
    
    func updateIndicators() {
        guard let appState = appState else { 
            debugLog("FloatingIndicator", "⚠️ updateIndicators() - appState is nil!")
            return 
        }
        defer { syncAutoHideMonitoring() }

        if appState.isPaused {
            hideAll()
            return
        }
        
        // Indicator windows are .stationary and would float over the Mission Control thumbnails
        if MissionControlWatcher.shared.isOpen {
            hideAll()
            return
        }

        // The Stack Bar shows for a slot with 2+ windows unless the user turned it off; cycling keys work either way.
        if !appState.isGroupingEnabled || appState.groupIndicatorsHidden {
            hideAll()
            return
        }
        
        let hasFloatingWindows = !(appState.floatingWindowService?.getFloatingWindowIDs().isEmpty ?? true)
        if hasFloatingWindows {
            hideAll()
            return
        }
        
        // The focused window is expanded and indicators would obscure it
        let screensWithFocus = appState.focusModeService?.screensShowingFocusedWindow() ?? []
        
        let allWindowsInZOrder = getAllWindowsInZOrder()
        
        let windowFramesByID = Dictionary(
            allWindowsInZOrder.map { ($0.windowID, $0.frame) },
            uniquingKeysWith: { first, _ in first }
        )
        
        let windowLevel: NSWindow.Level = .floating
        
        // Collect slots from ALL screens with active layouts, not just the active screen
        // This ensures indicators appear on all monitors
        // Store (slot, screenID) pairs to know which screen each slot belongs to
        // Drag to Snap groups have no layout slot: their windows are the ones snapped to the zone (memberIDs)
        var allSlotsWithScreen: [(slot: Slot, screenID: String, key: IndicatorKey, memberIDs: Set<CGWindowID>?)] = []
        for (screenID, screenState) in appState.layoutManager.screenStates where !appState.isScreenPendingResume(screenID) {
            if screenState.isActive {
                let space = screenState.spaceID ?? appState.screenManager.screen(for: screenID).map { appState.spaceID(for: $0) }
                for slot in screenState.slots {
                    let key = "\(screenID)|\(space ?? "")|\(slot.id.uuidString)"
                    allSlotsWithScreen.append((slot: slot, screenID: screenID, key: key, memberIDs: nil))
                }
            }
        }
        for group in appState.dragSnapService?.snapGroups(windowFrames: windowFramesByID) ?? [] {
            // Inset, so a window snapped right next to the zone doesn't count as covering it
            let slot = Slot(id: UUID(), index: -1, frame: group.frame.insetBy(dx: 2, dy: 2))
            allSlotsWithScreen.append((slot: slot, screenID: group.screenID, key: group.key, memberIDs: group.windowIDs))
        }
        
        let allVisibleWindows = appState.windowManager.enumerateWindows()
        
        // For each slot, find the windows physically inside the slot area, using CGWindowList positions
        // instead of slot.windows (which can be stale). The slot supplies order and identifies small members.
        let visibleSlots = allSlotsWithScreen.map { item -> (slot: Slot, screenID: String, key: IndicatorKey, visibleCount: Int, visibleWindows: [WindowInfo]) in
            let assignedIDs = Set(item.slot.windows.map(\.windowID))
            let visibleWindows = allVisibleWindows.filter { window in
                if let memberIDs = item.memberIDs { return memberIDs.contains(window.windowID) }
                guard let actualFrame = windowFramesByID[window.windowID] else { return false }
                // Use center-point check instead of intersects to prevent false positives
                // from windows barely overlapping adjacent slots or crossing monitor boundaries
                let windowCenter = CGPoint(x: actualFrame.midX, y: actualFrame.midY)
                guard item.slot.frame.contains(windowCenter) else { return false }
                // A small window of an app over the slot, like a browser's new tab bar, is not part of the group
                let fillsSlot = actualFrame.width >= item.slot.frame.width * 0.8
                    && actualFrame.height >= item.slot.frame.height * 0.8
                if fillsSlot || assignedIDs.contains(window.windowID) { return true }
                return false
            }
            return (slot: item.slot, screenID: item.screenID, key: item.key, visibleCount: visibleWindows.count, visibleWindows: visibleWindows)
        }
        
        let slotsWithVisibleGroups = visibleSlots.filter { $0.visibleCount >= 2 && !screensWithFocus.contains($0.screenID) }
        let currentKeys = Set(slotsWithVisibleGroups.map(\.key))
        
        let existingSlotKeys = Set(allSlotsWithScreen.map(\.key))
        orderedWindows = orderedWindows.filter { existingSlotKeys.contains($0.key) }
        frontOverride.prune(keeping: existingSlotKeys)
        dragLayouts = dragLayouts.filter { currentKeys.contains($0.key) }
        glidingKeys.formIntersection(currentKeys)
        
        for key in indicatorWindows.keys {
            if !currentKeys.contains(key) {
                debugLog("FloatingIndicator", " 🔴 Closing indicator for key: \(key) (slot no longer has 2+ visible windows)")
                indicatorWindows[key]?.close()
                indicatorWindows.removeValue(forKey: key)
                indicatorModels.removeValue(forKey: key)
                lastSlotState.removeValue(forKey: key)
            }
        }
        
        for slotData in slotsWithVisibleGroups {
            let slot = slotData.slot
            let screenID = slotData.screenID
            let visibleWindowCount = slotData.visibleCount
            let visibleWindows = slotData.visibleWindows
            let indicatorKey = slotData.key
            
            let slotWindowIDs = Set(visibleWindows.map { $0.windowID })
            let hasOverlay = hasOverlayingWindows(slot: slot, slotWindowIDs: slotWindowIDs, allWindows: allWindowsInZOrder)

            if hasOverlay {
                if let existingWindow = indicatorWindows[indicatorKey] {
                    existingWindow.close()
                    indicatorWindows.removeValue(forKey: indicatorKey)
                    indicatorModels.removeValue(forKey: indicatorKey)
                    lastSlotState.removeValue(forKey: indicatorKey)
                }
                continue
            }
            
            let size = indicatorSize
            let indicatorPosition = appState.groupIndicatorPosition
            let indicatorGlass = appState.groupIndicatorGlass
            let collapsed = isCollapsed(key: indicatorKey)

            // Use primary screen height for CG to AppKit coordinate conversion
            // NSScreen.main changes based on active window, but CG coordinates are always
            // relative to primary screen (top-left origin)
            let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 1440
            let indicatorFrame = GroupIndicatorGeometry.frame(
                forSlotCG: slot.frame,
                primaryScreenHeight: primaryScreenHeight,
                windowCount: visibleWindowCount,
                size: size,
                position: indicatorPosition,
                collapsed: collapsed
            )

            let slotAppKitFrame = NSRect(
                x: slot.frame.minX,
                y: primaryScreenHeight - slot.frame.maxY,
                width: slot.frame.width,
                height: slot.frame.height
            )
            dragLayouts[indicatorKey] = DragLayout(
                slotCG: slot.frame,
                slotAppKit: slotAppKitFrame,
                windowCount: visibleWindowCount,
                primaryScreenHeight: primaryScreenHeight
            )
            let targetFrame = indicatorFrame
            
            // visibleWindows is in z-order (front to back), so the first one is the active window
            let stableWindows: [WindowInfo]
            if slot.index == -1, let snap = appState.dragSnapService {
                let ids = snap.snapGroupOrder(groupKey: indicatorKey, memberIDsInZOrder: visibleWindows.map(\.windowID))
                let byID = Dictionary(visibleWindows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
                stableWindows = ids.compactMap { byID[$0] }
            } else {
                stableWindows = iconOrder.update(key: indicatorKey, assigned: slot.windows, visible: visibleWindows)
            }
            orderedWindows[indicatorKey] = stableWindows
            let activeWindowID = frontOverride.resolve(
                key: indicatorKey,
                serverFront: visibleWindows.first?.windowID,
                members: Set(visibleWindows.map(\.windowID)),
                now: ProcessInfo.processInfo.systemUptime
            )
            let notRespondingFlags = stableWindows.map { !AppResponsiveness.isResponding($0.ownerPID) }
            
            let cacheEntry = SlotCacheEntry(
                orderedWindowIDs: stableWindows.map { $0.windowID },
                activeWindowID: activeWindowID,
                frame: slot.frame,
                size: size,
                position: indicatorPosition,
                glass: indicatorGlass,
                isCollapsed: collapsed,
                notRespondingWindowIDs: zip(stableWindows, notRespondingFlags).compactMap { $1 ? $0.windowID : nil }
            )
            
            // An indicator left on a different desktop needs to be made again here.
            if let staleWindow = indicatorWindows[indicatorKey], staleWindow.isVisible, !staleWindow.isOnActiveSpace {
                debugLog("FloatingIndicator", "Indicator for \(indicatorKey) is on another desktop, making it again")
                staleWindow.close()
                indicatorWindows.removeValue(forKey: indicatorKey)
                indicatorModels.removeValue(forKey: indicatorKey)
                lastSlotState.removeValue(forKey: indicatorKey)
            }

            if let existingWindow = indicatorWindows[indicatorKey] {
                configureDrag(for: existingWindow, key: indicatorKey, slotFrame: slotAppKitFrame)
                // Update position - use display: false to avoid triggering SwiftUI update conflicts
                // The window will redraw on the next display cycle automatically
                if !existingWindow.isBeingDragged && !glidingKeys.contains(indicatorKey) {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    existingWindow.setFrame(targetFrame, display: false)
                    CATransaction.commit()
                }
                existingWindow.level = windowLevel
                
                if lastSlotState[indicatorKey] != cacheEntry {
                    let grewGroup = cacheEntry.orderedWindowIDs.count > (lastSlotState[indicatorKey]?.orderedWindowIDs.count ?? 0)
                    // Defer content update to next run loop to avoid AttributeGraph conflicts
                    let windowRef = existingWindow
                    let slotIndex = slot.index
                    let screenIDCopy = screenID
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self, self.appState?.isPaused != true else { return }
                        guard self.indicatorWindows.values.contains(where: { $0 === windowRef }) else { return }
                        self.updateContent(for: windowRef, key: indicatorKey, slotIndex: slotIndex, screenID: screenIDCopy, windows: stableWindows, activeWindowID: activeWindowID)
                        if grewGroup {
                            self.appState?.didShowGroupBadge(frame: windowRef.frame, screenID: screenIDCopy)
                        }
                    }
                    lastSlotState[indicatorKey] = cacheEntry
                }
            } else {
                // Create new indicator - defer to next run loop to avoid AttributeGraph conflicts
                let window = FloatingGroupIndicatorWindow(contentRect: targetFrame)
                window.level = windowLevel
                configureDrag(for: window, key: indicatorKey, slotFrame: slotAppKitFrame)
                indicatorWindows[indicatorKey] = window
                lastSlotState[indicatorKey] = cacheEntry
                
                let slotIndex = slot.index
                let screenIDCopy = screenID
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.appState?.isPaused != true else { return }
                    // Verify this indicator wasn't closed by hideAll()/cleanup before async executed
                    guard self.indicatorWindows.values.contains(where: { $0 === window }) else { return }
                    self.updateContent(for: window, key: indicatorKey, slotIndex: slotIndex, screenID: screenIDCopy, windows: stableWindows, activeWindowID: activeWindowID)
                    window.orderFront(nil)
                    self.appState?.didShowGroupBadge(frame: window.frame, screenID: screenIDCopy)
                }
            }
        }
    }
    
    private func updateContent(for window: FloatingGroupIndicatorWindow, key: IndicatorKey, slotIndex: Int, screenID: String, windows: [WindowInfo], activeWindowID: CGWindowID?) {
        guard let appState = appState else { return }

        let items: [GroupIndicatorItem] = windows.map { win in
            let frozen = !AppResponsiveness.isResponding(win.ownerPID)
            return GroupIndicatorItem(
                id: win.windowID,
                icon: getAppIcon(for: win),
                isNotResponding: frozen
            )
        }
        let resolvedActiveID = activeWindowID ?? windows.first?.windowID

        let onSelect: (Int) -> Void = { [weak self] index in
            guard let self = self, let windows = self.orderedWindows[key], index < windows.count else { return }
            debugLog("FloatingIndicator", "=== SELECT icon \(index) === slot \(slotIndex) on screen \(screenID)")
            self.activateWindow(windows[index].windowID, key: key, slotIndex: slotIndex, screenID: screenID)
        }
        let onStep: (Int) -> Void = { [weak self] offset in
            debugLog("FloatingIndicator", "=== STEP \(offset) === slot \(slotIndex) on screen \(screenID)")
            self?.stepActiveWindow(by: offset, key: key, slotIndex: slotIndex, screenID: screenID)
        }

        let glass = appState.groupIndicatorGlass
        if let model = indicatorModels[key],
           let surface = window.contentView as? StackBarGlassView,
           let hostingView = surface.content as? ScrollWheelHostingView<GroupIndicatorBadge> {
            let geometryChanged = model.items.count != items.count
                || model.size != indicatorSize
                || model.position != appState.groupIndicatorPosition
                || model.isCollapsed != isCollapsed(key: key)
            model.update(
                items: items,
                activeWindowID: resolvedActiveID,
                size: indicatorSize,
                position: appState.groupIndicatorPosition,
                isCollapsed: isCollapsed(key: key),
                isScrollEnabled: appState.enableScrollToSwitch,
                onSelect: onSelect,
                onStep: onStep
            )
            surface.look = glass
            hostingView.isScrollEnabled = appState.enableScrollToSwitch
            hostingView.onScrollUp = { [weak model] in model?.onStep(-1) }
            hostingView.onScrollDown = { [weak model] in model?.onStep(1) }
            if geometryChanged {
                window.invalidateShadow()
            }
            return
        }

        let model = GroupIndicatorModel(
            items: items,
            activeWindowID: resolvedActiveID,
            size: indicatorSize,
            position: appState.groupIndicatorPosition,
            isCollapsed: isCollapsed(key: key),
            isScrollEnabled: appState.enableScrollToSwitch,
            onSelect: onSelect,
            onStep: onStep
        )
        indicatorModels[key] = model
        let hostingView = ScrollWheelHostingView(rootView: GroupIndicatorBadge(model: model))
        hostingView.isScrollEnabled = appState.enableScrollToSwitch
        hostingView.onScrollUp = { [weak model] in model?.onStep(-1) }
        hostingView.onScrollDown = { [weak model] in model?.onStep(1) }
        window.contentView = StackBarGlassView(content: hostingView, look: glass)
        window.invalidateShadow()
    }
    
    /// Activate the neighbour of the current active window in icon order (-1 = left, +1 = right), wrapping around
    private func stepActiveWindow(by offset: Int, key: IndicatorKey, slotIndex: Int, screenID: String) {
        guard let windows = orderedWindows[key], windows.count > 1 else { return }
        
        let currentID: CGWindowID?
        if let pending = frontOverride.current(key: key, now: ProcessInfo.processInfo.systemUptime) {
            currentID = pending
        } else {
            let ids = Set(windows.map { $0.windowID })
            currentID = getAllWindowsInZOrder().first(where: { ids.contains($0.windowID) })?.windowID
        }
        
        let currentIndex = windows.firstIndex(where: { $0.windowID == currentID }) ?? 0
        let nextIndex = ((currentIndex + offset) % windows.count + windows.count) % windows.count
        activateWindow(windows[nextIndex].windowID, key: key, slotIndex: slotIndex, screenID: screenID)
    }
    
    private func activateWindow(_ windowID: CGWindowID, key: IndicatorKey, slotIndex: Int, screenID: String) {
        guard let appState = appState, !appState.isPaused else { return }
        guard let cached = orderedWindows[key]?.first(where: { $0.windowID == windowID }) else { return }
        let window = appState.windowManager.refreshWindowInfo(for: windowID) ?? cached
        
        // Raising it would wait for an answer that does not come
        guard AppResponsiveness.isResponding(window.ownerPID) else {
            appState.showNotRespondingNotice(for: window.ownerPID)
            return
        }
        
        let screenState = appState.layoutManager.state(forScreenID: screenID)
        if slotIndex >= 0, slotIndex < screenState.slots.count, screenState.slots[slotIndex].contains(windowID: windowID) {
            appState.layoutManager.setActiveWindow(windowID, in: slotIndex, forScreenID: screenID)
        }
        
        // Same-app windows stacked at one position can't be told apart by position, so raise by z-order
        let hasSameAppSiblings = (orderedWindows[key] ?? []).contains { $0.windowID != windowID && $0.ownerPID == window.ownerPID }
        debugLog("FloatingIndicator", "Activating window \(windowID) (\(window.ownerName)), hasSameAppSiblings=\(hasSameAppSiblings)")
        
        if hasSameAppSiblings {
            appState.accessibilityService.raiseWindowByZOrder(window)
        } else {
            appState.accessibilityService.raiseWindow(window)
        }
        
        activateAppIfStillBehind(window)
        markFront(windowID, key: key)
        NotificationCenter.default.post(name: .raptoTourDidCycleGroup, object: nil)
        updateIndicators()
        // The window server may report the new z-order with a delay
        let capturedPauseGen = appState.pauseGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self,
                  let appState = self.appState,
                  !appState.isPaused,
                  appState.pauseGeneration == capturedPauseGen else { return }
            self.updateIndicators()
        }
    }
    
    // MARK: - Workaround: a locked 1Password keeps the focus
    // Its lock screen turns on secure input, and then macOS ignores the request to make another app frontmost.
    private func activateAppIfStillBehind(_ window: WindowInfo) {
        guard let appState, !appState.isPaused else { return }
        let capturedPauseGen = appState.pauseGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self,
                  let appState = self.appState,
                  !appState.isPaused,
                  appState.pauseGeneration == capturedPauseGen else { return }
            let front = NSWorkspace.shared.frontmostApplication
            guard front?.processIdentifier != window.ownerPID,
                  let target = NSRunningApplication(processIdentifier: window.ownerPID) else { return }
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            let securePID = session?["kCGSSessionSecureInputPID"] as? Int ?? 0
            debugLog("FloatingIndicator", "'\(window.ownerName)' is still behind '\(front?.localizedName ?? "?")' (secure input PID \(securePID)), activating again")
            if #available(macOS 14.0, *) {
                target.activate(from: .current, options: [])
            } else {
                target.activate(options: [])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                let now = NSWorkspace.shared.frontmostApplication
                debugLog("FloatingIndicator", "After activating again, frontmost is '\(now?.localizedName ?? "?")'")
            }
        }
    }

    // MARK: - Cycling

    /// Option+Tab and Option+Shift+Tab: the window `windowID` is about to be raised. Marks its icon at
    /// once, without waiting for the window server to report the new order, and with Auto-hide on opens
    /// the bars so the new front window shows (they close again a moment after the last press).
    func noteCycled(to windowID: CGWindowID) {
        let began = CACurrentMediaTime()
        for (key, windows) in orderedWindows where windows.contains(where: { $0.windowID == windowID }) {
            markFront(windowID, key: key)
        }
        var opened = false
        if appState?.groupIndicatorAutoHide == true {
            let now = ProcessInfo.processInfo.systemUptime
            for key in indicatorWindows.keys {
                var state = autoHideStates[key] ?? GroupIndicatorAutoHide()
                if state.phase == .collapsed { opened = true }
                state.reveal(now: now)
                autoHideStates[key] = state
            }
        }
        // Opens a collapsed bar and schedules its close after the hold
        if appState?.groupIndicatorAutoHide == true { pointerMoved() }
        StackBarTiming.log("marker updated", since: began, extra: opened ? "opened a collapsed bar" : "")
    }

    /// Test seam: a bar without a window, to check that a cycle press moves the marker without a poll.
    func installBarForTesting(key: String, windows: [WindowInfo], model: GroupIndicatorModel) {
        orderedWindows[key] = windows
        indicatorModels[key] = model
    }

    /// Marks the icon of `windowID` as the front one in the bar `key` right away.
    private func markFront(_ windowID: CGWindowID, key: IndicatorKey) {
        frontOverride.note(
            windowID,
            replacing: indicatorModels[key]?.activeWindowID,
            key: key,
            now: ProcessInfo.processInfo.systemUptime
        )
        indicatorModels[key]?.activeWindowID = windowID
        if let cached = lastSlotState[key] {
            lastSlotState[key] = cached.with(activeWindowID: windowID)
        }
    }

    // MARK: - Auto-hide

    private func isCollapsed(key: IndicatorKey) -> Bool {
        guard appState?.groupIndicatorAutoHide == true else { return false }
        return (autoHideStates[key]?.phase ?? .collapsed) == .collapsed
    }

    /// Runs while auto-hide is on and a bar exists. A non-activating panel gets no reliable hover events
    /// while it is tiny, so pointer moves come from event monitors: the global one for the pointer over
    /// other apps, the local one for the pointer over this app's own windows (the bar itself).
    private func syncAutoHideMonitoring() {
        let needed = appState?.groupIndicatorAutoHide == true && !indicatorWindows.isEmpty
        if needed {
            guard pointerMonitors.isEmpty else { return }
            let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
            if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerMoved() }
            }) {
                pointerMonitors.append(global)
            }
            if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
                MainActor.assumeIsolated { self?.pointerMoved() }
                return event
            }) {
                pointerMonitors.append(local)
            }
            // The pointer may already be on a bar
            pointerMoved()
        } else {
            pointerMonitors.forEach { NSEvent.removeMonitor($0) }
            pointerMonitors.removeAll()
            autoHideDeadline?.invalidate()
            autoHideDeadline = nil
            autoHideStates.removeAll()
        }
    }

    /// The pointer moved, or a delay ran out: update every bar's state, show the change at once and
    /// schedule the next look for the soonest delay still running.
    private func pointerMoved() {
        guard appState?.groupIndicatorAutoHide == true else {
            syncAutoHideMonitoring()
            return
        }
        let began = CACurrentMediaTime()
        let mouse = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        var changed = false
        var wait: TimeInterval?
        for (key, window) in indicatorWindows where window.isVisible {
            var state = autoHideStates[key] ?? GroupIndicatorAutoHide()
            let before = state.phase
            let inside = window.isBeingDragged
                || window.frame.insetBy(dx: -autoHideHitSlop, dy: -autoHideHitSlop).contains(mouse)
            state.update(pointerInside: inside, now: now)
            autoHideStates[key] = state
            if state.phase != before { changed = true }
            if let next = state.nextCheck(now: now) { wait = min(wait ?? next, next) }
        }
        if changed {
            applyCollapsedStates()
            StackBarTiming.log("auto-hide: bar changed", since: began)
        }
        autoHideDeadline?.invalidate()
        autoHideDeadline = nil
        if let wait {
            autoHideDeadline = Timer.scheduledTimer(withTimeInterval: max(wait, 0.001), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerMoved() }
            }
        }
    }

    /// Shows each bar open or collapsed as its auto-hide state says, without a window poll: the bar grows
    /// or shrinks toward its pinned corner or edge while the icons fade, in a fraction of a second.
    private func applyCollapsedStates() {
        let animated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (key, window) in indicatorWindows {
            guard let layout = dragLayouts[key], let model = indicatorModels[key], let appState,
                  !window.isBeingDragged, !glidingKeys.contains(key) else { continue }
            let collapsed = isCollapsed(key: key)
            guard model.isCollapsed != collapsed else { continue }
            let target = GroupIndicatorGeometry.frame(
                forSlotCG: layout.slotCG,
                primaryScreenHeight: layout.primaryScreenHeight,
                windowCount: layout.windowCount,
                size: indicatorSize,
                position: appState.groupIndicatorPosition,
                collapsed: collapsed
            )
            model.isCollapsed = collapsed
            if let cached = lastSlotState[key] {
                lastSlotState[key] = cached.with(isCollapsed: collapsed)
            }
            glide(window, key: key, to: target, duration: animated ? collapseAnimationDuration : 0)
        }
    }

    /// Moves a bar's window to `frame`, animated. The poll leaves the frame alone until it arrives.
    private func glide(_ window: FloatingGroupIndicatorWindow, key: IndicatorKey, to frame: NSRect, duration: TimeInterval) {
        guard duration > 0, window.isVisible else {
            glidingKeys.remove(key)
            window.setFrame(frame, display: true)
            window.invalidateShadow()
            return
        }
        glidingKeys.insert(key)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(frame, display: true)
        }, completionHandler: { [weak self, weak window] in
            MainActor.assumeIsolated {
                self?.glidingKeys.remove(key)
                window?.invalidateShadow()
            }
        })
    }

    // MARK: - Dragging to a drop zone

    private func configureDrag(for window: FloatingGroupIndicatorWindow, key: IndicatorKey, slotFrame: NSRect) {
        window.dragBounds = slotFrame
        window.onDragBegan = { [weak self] in self?.beginDrag(key: key) }
        window.onDragMoved = { [weak self] pointer in self?.moveDrag(to: pointer) }
        window.onDragEnded = { [weak self] end in self?.endDrag(key: key, end) }
        window.onDragAborted = { [weak self] in self?.hideDropZones() }
    }

    /// Shows the eight places the bar can land, in the size and orientation it has at each.
    private func beginDrag(key: IndicatorKey) {
        guard let layout = dragLayouts[key], let window = indicatorWindows[key] else { return }
        dragZones = GroupIndicatorDropZones.zones(
            forSlotCG: layout.slotCG,
            primaryScreenHeight: layout.primaryScreenHeight,
            windowCount: layout.windowCount,
            size: indicatorSize
        )
        let zonesWindow = dropZonesWindow ?? StackBarDropZonesWindow()
        dropZonesWindow = zonesWindow
        zonesWindow.show(over: layout.slotAppKit, zones: dragZones)
        zonesWindow.model.highlighted = GroupIndicatorDropZones.nearest(to: NSEvent.mouseLocation, in: dragZones)
        // The bar stays above the zones it is being dragged over
        window.orderFront(nil)
    }

    private func moveDrag(to pointer: NSPoint) {
        dropZonesWindow?.model.highlighted = GroupIndicatorDropZones.nearest(to: pointer, in: dragZones)
    }

    private func hideDropZones() {
        dropZonesWindow?.orderOut(nil)
        dragZones = []
    }

    private func endDrag(key: IndicatorKey, _ end: FloatingGroupIndicatorWindow.DragEnd) {
        let zones = dragZones
        hideDropZones()
        guard let appState, let window = indicatorWindows[key], let layout = dragLayouts[key] else { return }
        switch end {
        case .dropped(let pointer):
            let position = GroupIndicatorDropZones.nearest(to: pointer, in: zones) ?? appState.groupIndicatorPosition
            debugLog("FloatingIndicator", "Indicator \(key) dropped on \(position.rawValue)")
            snap(window, key: key, layout: layout, to: position)
        case .cancelled:
            debugLog("FloatingIndicator", "Indicator \(key) drag cancelled")
            snap(window, key: key, layout: layout, to: appState.groupIndicatorPosition)
        }
    }

    /// Glides the bar into the zone for `position` and saves it as the Position setting. The bar takes the
    /// zone's shape where it was dropped, then moves in, so a change of orientation does not stretch it.
    private func snap(_ window: FloatingGroupIndicatorWindow, key: IndicatorKey, layout: DragLayout, to position: GroupIndicatorPosition) {
        guard let appState else { return }
        let target = GroupIndicatorGeometry.frame(
            forSlotCG: layout.slotCG,
            primaryScreenHeight: layout.primaryScreenHeight,
            windowCount: layout.windowCount,
            size: indicatorSize,
            position: position,
            collapsed: isCollapsed(key: key)
        )
        var start = NSRect(
            x: window.frame.midX - target.width / 2,
            y: window.frame.midY - target.height / 2,
            width: target.width,
            height: target.height
        )
        start.origin.x = min(max(start.minX, layout.slotAppKit.minX), max(layout.slotAppKit.minX, layout.slotAppKit.maxX - start.width))
        start.origin.y = min(max(start.minY, layout.slotAppKit.minY), max(layout.slotAppKit.minY, layout.slotAppKit.maxY - start.height))

        glidingKeys.insert(key)
        indicatorModels[key]?.position = position
        window.setFrame(start, display: true)
        window.invalidateShadow()
        // Saves the choice: the same setting as the Position popup in Settings
        appState.groupIndicatorPosition = position

        glide(window, key: key, to: target, duration: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : snapDuration)
    }

    /// By process, not bundle ID: web apps share their runtime's bundle ID but each has its own icon.
    private func getAppIcon(for window: WindowInfo) -> NSImage? {
        AppIdentity.shared.icon(pid: window.ownerPID)
    }

    func hideAll() {
        for window in indicatorWindows.values {
            window.close()
        }
        indicatorWindows.removeAll()
        indicatorModels.removeAll()
        lastSlotState.removeAll()
        dragLayouts.removeAll()
        glidingKeys.removeAll()
        hideDropZones()
        syncAutoHideMonitoring()
    }
    
    /// Force refresh all indicators by clearing cache
    /// Use this when slot data has changed and indicators need to be rebuilt
    func forceRefresh() {
        debugLog("FloatingIndicator", "🔄 forceRefresh() - clearing cache and updating")
        lastSlotState.removeAll()
        updateIndicators()
    }
    
    /// Get all windows in z-order (front to back) using CGWindowListCopyWindowInfo
    private func getAllWindowsInZOrder() -> [(windowID: CGWindowID, frame: CGRect)] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        
        let ownPID = ProcessInfo.processInfo.processIdentifier
        
        return windowList.compactMap { dict -> (CGWindowID, CGRect)? in
            guard let windowID = dict[kCGWindowNumber as String] as? CGWindowID,
                  let ownerPID = dict[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = dict[kCGWindowLayer as String] as? Int else {
                return nil
            }
            
            // Only normal windows (layer == 0)
            guard layer == 0 else { return nil }
            
            guard ownerPID != ownPID else { return nil }
            
            guard let boundsDict = dict[kCGWindowBounds as String] as? [String: CGFloat] else {
                return nil
            }
            
            let frame = CGRect(
                x: boundsDict["X"] ?? 0,
                y: boundsDict["Y"] ?? 0,
                width: boundsDict["Width"] ?? 0,
                height: boundsDict["Height"] ?? 0
            )
            
            // Skip tiny windows (tooltips, popovers, menu items) to avoid false overlay detection
            guard frame.width > 100 && frame.height > 100 else { return nil }
            
            return (windowID, frame)
        }
    }
    
    private func hasOverlayingWindows(slot: Slot, slotWindowIDs: Set<CGWindowID>, allWindows: [(windowID: CGWindowID, frame: CGRect)]) -> Bool {
        // Slot frames are in CG coordinates (top-left origin), like the CGWindowList bounds
        let slotFrameCG = slot.frame

        // Windows are in z-order (front to back)
        // We only care about windows that appear BEFORE any slot window in the list,
        // meaning they are above the slot windows in z-order
        
        for (windowID, windowFrame) in allWindows {
            if slotWindowIDs.contains(windowID) {
                // Once we hit a slot window, all windows after it are below it
                // So we can stop checking
                break
            }
            
            if slotFrameCG.intersects(windowFrame) {
                debugLog("FloatingIndicator", "  Window \(windowID) overlaps slot from above! windowFrame=\(windowFrame)")
                return true
            }
        }
        
        return false
    }
    
}

struct GroupIndicatorItem: Identifiable {
    let id: CGWindowID
    let icon: NSImage?
    let isNotResponding: Bool
}

@MainActor
final class GroupIndicatorModel: ObservableObject {
    @Published var items: [GroupIndicatorItem]
    @Published var activeWindowID: CGWindowID?
    @Published var size: GroupIndicatorSize
    @Published var position: GroupIndicatorPosition
    /// Auto-hide: only the thin pill with one dot per window shows.
    @Published var isCollapsed: Bool
    @Published var isScrollEnabled: Bool
    var orientation: GroupIndicatorOrientation { position.orientation }
    var onSelect: (Int) -> Void
    var onStep: (Int) -> Void

    init(
        items: [GroupIndicatorItem],
        activeWindowID: CGWindowID?,
        size: GroupIndicatorSize,
        position: GroupIndicatorPosition,
        isCollapsed: Bool = false,
        isScrollEnabled: Bool,
        onSelect: @escaping (Int) -> Void,
        onStep: @escaping (Int) -> Void
    ) {
        self.items = items
        self.activeWindowID = activeWindowID
        self.size = size
        self.position = position
        self.isCollapsed = isCollapsed
        self.isScrollEnabled = isScrollEnabled
        self.onSelect = onSelect
        self.onStep = onStep
    }

    func update(
        items: [GroupIndicatorItem],
        activeWindowID: CGWindowID?,
        size: GroupIndicatorSize,
        position: GroupIndicatorPosition,
        isCollapsed: Bool = false,
        isScrollEnabled: Bool,
        onSelect: @escaping (Int) -> Void,
        onStep: @escaping (Int) -> Void
    ) {
        self.items = items
        self.activeWindowID = activeWindowID
        self.size = size
        self.position = position
        self.isCollapsed = isCollapsed
        self.isScrollEnabled = isScrollEnabled
        self.onSelect = onSelect
        self.onStep = onStep
    }
}

struct GroupIndicatorBadge: View {
    @ObservedObject var model: GroupIndicatorModel

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var activeNamespace

    @State private var isBarHovered = false
    @State private var hoveredID: CGWindowID?

    private var isNeumorphic: Bool { themeManager.current.isNeumorphic }
    private var isDark: Bool { colorScheme == .dark }
    private var palette: ThemePalette { themeManager.current.palette }

    private var indicatorAccent: Color {
        if isNeumorphic {
            return palette.resolvedAccentColor(isDark: isDark)
        }
        return isDark ? Color.white.opacity(0.92) : Color.accentColor
    }

    var body: some View {
        Group {
            if model.isCollapsed {
                miniDots
                    .transition(.opacity)
            } else if model.orientation == .vertical {
                VStack(spacing: model.size.iconSpacing) {
                    itemButtons
                }
                .transition(.opacity)
            } else {
                HStack(spacing: model.size.iconSpacing) {
                    itemButtons
                }
                .transition(.opacity)
            }
        }
        .padding(model.isCollapsed ? 3 : model.size.outerPadding)
        .animation(
            reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.80),
            value: model.activeWindowID
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.isCollapsed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hoveredID)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isBarHovered)
        .onHover { hovering in
            isBarHovered = hovering
            if !hovering {
                hoveredID = nil
            }
        }
        .fixedSize()
    }

    /// The collapsed bar: one dot per window, the active one solid.
    @ViewBuilder
    private var miniDots: some View {
        let dots = ForEach(model.items) { item in
            Circle()
                .fill(indicatorAccent.opacity(item.id == model.activeWindowID ? 1 : 0.4))
                .frame(width: 4, height: 4)
        }
        if model.orientation == .vertical {
            VStack(spacing: 4) { dots }.padding(.vertical, 2)
        } else {
            HStack(spacing: 4) { dots }.padding(.horizontal, 2)
        }
    }

    @ViewBuilder
    private var itemButtons: some View {
        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
            let isActive = item.id == model.activeWindowID
            let isItemHovered = hoveredID == item.id

            ZStack {
                if isActive {
                    activeCellBackground
                        .matchedGeometryEffect(id: "activeCell", in: activeNamespace)
                }

                iconView(item.icon)
                    .frame(width: model.size.iconSize, height: model.size.iconSize)
                    .opacity(iconOpacity(isActive: isActive, isHovered: isItemHovered, isNotResponding: item.isNotResponding))
                    .scaleEffect(isItemHovered && !item.isNotResponding ? 1.08 : 1.0)
                    .offset(
                        x: (model.orientation == .vertical && isItemHovered && !item.isNotResponding)
                            ? (model.position == .right ? -1.0 : 1.0)
                            : 0,
                        y: (model.orientation == .horizontal && isItemHovered && !item.isNotResponding)
                            ? -1.0
                            : 0
                    )

                if isActive {
                    activeAccentIndicator
                        .matchedGeometryEffect(id: "activeDot", in: activeNamespace)
                }
            }
            .frame(width: model.size.cellSize, height: model.size.cellSize)
            .contentShape(Circle())
            .onHover { inside in
                if inside {
                    hoveredID = item.id
                } else if hoveredID == item.id {
                    hoveredID = nil
                }
            }
            .onTapGesture {
                model.onSelect(index)
            }
        }
    }

    @ViewBuilder
    private var activeCellBackground: some View {
        if isNeumorphic {
            NeuSurface(shape: Circle(), level: .inset(.small))
        } else {
            Circle()
                .fill(Color.primary.opacity(isDark ? 0.17 : 0.10))
                .overlay(
                    Circle()
                        .strokeBorder(
                            Color.white.opacity(isDark ? 0.22 : 0.65),
                            lineWidth: 0.5
                        )
                )
        }
    }

    @ViewBuilder
    private var activeAccentIndicator: some View {
        if model.orientation == .vertical {
            let alignment: Alignment = model.position == .right ? .trailing : .leading
            Capsule()
                .fill(indicatorAccent)
                .frame(width: model.size.activeBarThickness, height: model.size.verticalBarLength)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                .padding(.horizontal, model.size.activeBarInset)
        } else {
            Capsule()
                .fill(indicatorAccent)
                .frame(width: model.size.activeBarLength, height: model.size.activeBarThickness)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, model.size.activeBarInset)
        }
    }

    private func iconOpacity(isActive: Bool, isHovered: Bool, isNotResponding: Bool) -> Double {
        if isNotResponding { return 0.22 }
        if isActive { return 1.0 }
        if isHovered { return 0.92 }
        return isBarHovered ? 0.68 : 0.50
    }
    
    @ViewBuilder
    private func iconView(_ icon: NSImage?) -> some View {
        if let icon = icon {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "macwindow")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(.primary)
                .padding(model.size.iconSize * 0.15)
        }
    }
}

/// Hosts the SwiftUI indicator directly while intercepting scroll wheel events to cycle grouped windows.
final class ScrollWheelHostingView<Content: View>: NSHostingView<Content> {
    var onScrollUp: (() -> Void)?
    var onScrollDown: (() -> Void)?
    var isScrollEnabled: Bool = true

    private var lastScrollTime: Date = .distantPast
    private let scrollDebounce: TimeInterval = 0.15

    override func scrollWheel(with event: NSEvent) {
        guard isScrollEnabled else {
            super.scrollWheel(with: event)
            return
        }

        let now = Date()
        guard now.timeIntervalSince(lastScrollTime) > scrollDebounce else { return }

        let deltaY = event.scrollingDeltaY
        if deltaY > 0.5 {
            lastScrollTime = now
            onScrollUp?()
        } else if deltaY < -0.5 {
            lastScrollTime = now
            onScrollDown?()
        }
    }
}

#if DEBUG
struct GroupIndicatorBadge_Previews: PreviewProvider {
    static var previews: some View {
        let items = [
            GroupIndicatorItem(id: 1, icon: nil, isNotResponding: false),
            GroupIndicatorItem(id: 2, icon: nil, isNotResponding: false),
            GroupIndicatorItem(id: 3, icon: nil, isNotResponding: false)
        ]
        VStack(spacing: 20) {
            GroupIndicatorBadge(model: GroupIndicatorModel(
                items: items,
                activeWindowID: 2,
                size: .medium,
                position: .topRight,
                isScrollEnabled: true,
                onSelect: { _ in },
                onStep: { _ in }
            ))
            GroupIndicatorBadge(model: GroupIndicatorModel(
                items: items,
                activeWindowID: 1,
                size: .medium,
                position: .right,
                isScrollEnabled: true,
                onSelect: { _ in },
                onStep: { _ in }
            ))
        }
        .padding()
        .background(Color.gray)
        .frame(width: 240, height: 240)
    }
}
#endif
