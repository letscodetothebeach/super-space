//
//  DisplayGeometry.swift
//  Rapto
//
//  Pure geometry for placing a window on a display, in Core Graphics coordinates (origin at the
//  top left of the main display). The functions take the displays as values so tests can build any
//  arrangement, including ones where the main display, and with it the origin, has changed.
//

import CoreGraphics
import Foundation

/// One display as the placement rules see it. Frames are in CG coordinates.
nonisolated struct DisplayInfo: Equatable, Sendable {
    /// `ScreenManager.identifier(for:)` of the display
    let id: String
    let frame: CGRect
    /// The frame without the menu bar and the Dock
    let visibleFrame: CGRect
}

nonisolated enum DisplayGeometry {
    // MARK: - Coordinates

    /// AppKit (origin bottom left of the main display) to CG (origin top left of the main display).
    /// `mainHeight` is the height of the display that holds the menu bar. It changes when the main
    /// display changes, so it is always passed in and never cached.
    static func cgRect(fromAppKit rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// CG back to AppKit. The same flip, so it is its own inverse.
    static func appKitRect(fromCG rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    // MARK: - Fitting

    /// `frame` fully inside `visible`: shrunk only when it is larger, then moved the shortest way.
    static func fit(_ frame: CGRect, in visible: CGRect) -> CGRect {
        guard visible.width > 0, visible.height > 0 else { return frame }
        let width = min(frame.width, visible.width)
        let height = min(frame.height, visible.height)
        let x = min(max(frame.minX, visible.minX), visible.maxX - width)
        let y = min(max(frame.minY, visible.minY), visible.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Where a window goes when it moves to another display with the same share of the screen:
    /// the same relative position and size in the target's visible frame, kept fully inside it.
    static func relativeFrame(_ frame: CGRect, from source: CGRect, to target: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0 else { return fit(frame, in: target) }
        let scaled = CGRect(
            x: target.minX + (frame.minX - source.minX) / source.width * target.width,
            y: target.minY + (frame.minY - source.minY) / source.height * target.height,
            width: frame.width / source.width * target.width,
            height: frame.height / source.height * target.height
        )
        return fit(scaled, in: target)
    }

    // MARK: - Which display

    /// How much of `frame` lies on `display`, 0 to 1.
    static func visibleShare(of frame: CGRect, on display: CGRect) -> CGFloat {
        let area = frame.width * frame.height
        guard area > 0 else { return 0 }
        let overlap = frame.intersection(display)
        guard !overlap.isNull else { return 0 }
        return overlap.width * overlap.height / area
    }

    /// The display holding `point`, else nil.
    static func display(containing point: CGPoint, in displays: [DisplayInfo]) -> DisplayInfo? {
        displays.first { $0.frame.contains(point) }
    }

    /// The display nearest to `point`, measured to the display's frame, not its center: a point just
    /// past the edge of a display belongs to that display even when another one is nearer its center.
    static func nearestDisplay(to point: CGPoint, in displays: [DisplayInfo]) -> DisplayInfo? {
        displays.min { distance(from: point, to: $0.frame) < distance(from: point, to: $1.frame) }
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return hypot(dx, dy)
    }

    /// The display whose layout a window is a member of: the one holding its center, else the one it
    /// overlaps most. A window with no part on any display is on none: it has left (moved by an app, by
    /// macOS, by a display change) and is brought back by the rescue, not tiled from where it is.
    static func member(of frame: CGRect, in displays: [DisplayInfo]) -> DisplayInfo? {
        if let hit = display(containing: CGPoint(x: frame.midX, y: frame.midY), in: displays) { return hit }
        return displays
            .map { (display: $0, share: visibleShare(of: frame, on: $0.frame)) }
            .filter { $0.share > 0 }
            .max { $0.share < $1.share }?.display
    }

    /// The display a window belongs to. A window whose center is on a display belongs to it. Otherwise
    /// (the center is on no display, which happens when macOS or a disconnect has moved it away) it is
    /// the display it overlaps most, else `lastKnown`, else the nearest. Nil only without displays.
    static func owner(of frame: CGRect, lastKnownID: String? = nil, in displays: [DisplayInfo]) -> DisplayInfo? {
        guard !displays.isEmpty else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if let hit = display(containing: center, in: displays) { return hit }
        let overlaps = displays.map { (display: $0, share: visibleShare(of: frame, on: $0.frame)) }
        if let best = overlaps.filter({ $0.share > 0 }).max(by: { $0.share < $1.share }) { return best.display }
        if let lastKnownID, let known = displays.first(where: { $0.id == lastKnownID }) { return known }
        return nearestDisplay(to: center, in: displays)
    }
}

/// The frame a window takes when it is moved to the other display by shortcut, and the way back.
nonisolated struct OtherDisplayMove {
    /// Where a moved window came from, so that moving it back puts it where it was.
    struct Origin: Equatable {
        let fromDisplayID: String
        let toDisplayID: String
        let frame: CGRect
    }

    /// Nil when there is nothing to do: fewer than two displays or a native full screen window.
    static func isPossible(displayCount: Int, isNativeFullScreen: Bool) -> Bool {
        displayCount > 1 && !isNativeFullScreen
    }

    /// The frame on the target display. A window that is moved straight back goes to the frame it
    /// had (kept inside the visible frame, which may have changed); anything else keeps its relative
    /// place and size.
    static func targetFrame(
        window: CGRect,
        source: DisplayInfo,
        target: DisplayInfo,
        origin: Origin?
    ) -> CGRect {
        if let origin, origin.fromDisplayID == target.id, origin.toDisplayID == source.id {
            return DisplayGeometry.fit(origin.frame, in: target.visibleFrame)
        }
        return DisplayGeometry.relativeFrame(window, from: source.visibleFrame, to: target.visibleFrame)
    }
}
