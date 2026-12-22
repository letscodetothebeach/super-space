//
//  DisplayPlacementMemory.swift
//  Rapto
//
//  Where every window was when the displays last were settled, kept per display arrangement (the set
//  of connected display IDs). When a display comes back and the arrangement is one Rapto has seen,
//  the windows that left it go back to it. Memory only, never written to disk.
//
//  Frames are kept relative to the display's visible frame, not as points: the origin of the
//  coordinates moves when the main display changes, and a display can come back at another resolution.
//

import CoreGraphics
import Foundation

nonisolated struct WindowPlacement: Equatable, Sendable {
    let windowID: CGWindowID
    let displayID: String
    /// The desktop the window was on; only windows on a visible desktop are put back
    let spaceID: String?
    /// The slot of a tiled window and its place in that slot's stack, front first
    let slotIndex: Int?
    let stackIndex: Int?
    /// The window's frame (the slot's frame when tiled) in 0...1 of the display's visible frame
    let relativeFrame: CGRect

    var isTiled: Bool { slotIndex != nil }

    static func make(
        windowID: CGWindowID, frame: CGRect, on display: DisplayInfo, spaceID: String? = nil,
        slotIndex: Int? = nil, stackIndex: Int? = nil
    ) -> WindowPlacement {
        let visible = display.visibleFrame
        let width = max(visible.width, 1), height = max(visible.height, 1)
        return WindowPlacement(
            windowID: windowID, displayID: display.id, spaceID: spaceID, slotIndex: slotIndex, stackIndex: stackIndex,
            relativeFrame: CGRect(
                x: (frame.minX - visible.minX) / width, y: (frame.minY - visible.minY) / height,
                width: frame.width / width, height: frame.height / height
            )
        )
    }

    /// The frame on `display` as it is laid out now.
    func frame(on display: DisplayInfo) -> CGRect {
        let visible = display.visibleFrame
        return CGRect(
            x: visible.minX + relativeFrame.minX * visible.width, y: visible.minY + relativeFrame.minY * visible.height,
            width: relativeFrame.width * visible.width, height: relativeFrame.height * visible.height
        )
    }
}

nonisolated struct PlacementRestoreMove: Equatable, Sendable {
    let windowID: CGWindowID
    let displayID: String
    let frame: CGRect
    let slotIndex: Int?
    let stackIndex: Int?
}

nonisolated struct DisplayPlacementMemory: Equatable, Sendable {
    /// Windows that can be put back: where they are now, and whether they are normal movable windows.
    struct LiveWindow: Equatable, Sendable {
        let windowID: CGWindowID
        let frame: CGRect
        let isMovable: Bool
    }

    static let maxArrangements = 4

    private(set) var snapshots: [Set<String>: [CGWindowID: WindowPlacement]] = [:]
    /// Least recently recorded first
    private var order: [Set<String>] = []

    static func key(for displays: [DisplayInfo]) -> Set<String> { Set(displays.map(\.id)) }

    func placements(for displays: [DisplayInfo]) -> [CGWindowID: WindowPlacement] {
        snapshots[Self.key(for: displays)] ?? [:]
    }

    func placement(of windowID: CGWindowID, for displays: [DisplayInfo]) -> WindowPlacement? {
        snapshots[Self.key(for: displays)]?[windowID]
    }

    /// Settled placements of the current arrangement. The windows listed replace their old entries;
    /// others (on desktops that are not visible) keep theirs.
    mutating func record(displays: [DisplayInfo], placements: [WindowPlacement]) {
        guard !displays.isEmpty else { return }
        let key = Self.key(for: displays)
        var entries = snapshots[key] ?? [:]
        for placement in placements { entries[placement.windowID] = placement }
        snapshots[key] = entries
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > Self.maxArrangements, let oldest = order.first {
            order.removeFirst()
            snapshots.removeValue(forKey: oldest)
        }
    }

    /// Forget windows that no longer exist.
    mutating func prune(keeping existing: Set<CGWindowID>) {
        for key in Array(snapshots.keys) {
            snapshots[key] = snapshots[key]?.filter { existing.contains($0.key) }
        }
    }

    /// The windows that left a display of this arrangement and go back to it. A window that is already
    /// on its remembered display stays; a window with no memory for this arrangement, or whose display
    /// is not connected, is left to the rescue. Stacks are written back to front so the front stays front.
    func restorePlan(displays: [DisplayInfo], windows: [LiveWindow]) -> [PlacementRestoreMove] {
        guard let remembered = snapshots[Self.key(for: displays)] else { return [] }
        var moves: [PlacementRestoreMove] = []
        for window in windows where window.isMovable {
            guard let placement = remembered[window.windowID],
                  let home = displays.first(where: { $0.id == placement.displayID }),
                  let current = DisplayGeometry.owner(of: window.frame, in: displays),
                  current.id != home.id else { continue }
            let frame = DisplayGeometry.fit(placement.frame(on: home), in: home.visibleFrame)
            moves.append(PlacementRestoreMove(
                windowID: window.windowID, displayID: home.id, frame: frame,
                slotIndex: placement.slotIndex, stackIndex: placement.stackIndex
            ))
        }
        return moves.sorted {
            if $0.displayID != $1.displayID { return $0.displayID < $1.displayID }
            if ($0.slotIndex ?? -1) != ($1.slotIndex ?? -1) { return ($0.slotIndex ?? -1) < ($1.slotIndex ?? -1) }
            return ($0.stackIndex ?? 0) > ($1.stackIndex ?? 0)
        }
    }
}
