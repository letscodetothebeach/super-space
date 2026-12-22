//
//  WindowRescue.swift
//  Rapto
//
//  After a display change a window can end up mostly or completely off every display: a sliver on
//  the screen, or nothing. The rescue rule and the target frame are decided here, from values only.
//  All frames are in CG coordinates of the arrangement that is current when the plan is made.
//

import CoreGraphics
import Foundation

/// Why a window is not rescued even when it is off screen.
nonisolated enum RescueSkipReason: String, Sendable, CaseIterable {
    case minimized
    case hidden
    case fullScreen
    case systemPanel
    case sheet
    case nonStandard
    /// Not reachable through Accessibility, or an empty frame: it cannot be moved.
    case notMovable
}

nonisolated enum RescueEligibility: Equatable, Sendable {
    case normal
    case skip(RescueSkipReason)

    /// From the window classifier's answer. Only the reasons that make a window something other than a
    /// normal movable window count: a window Rapto does not tile (Never Tile, too small, fixed size)
    /// is still a normal window that has to be reachable.
    static func from(reasons: Set<ExclusionReason>, decision: WindowTilability) -> RescueEligibility {
        if reasons.contains(.minimized) { return .skip(.minimized) }
        if reasons.contains(.hiddenApp) { return .skip(.hidden) }
        if reasons.contains(.fullscreen) { return .skip(.fullScreen) }
        if reasons.contains(.systemDialog) || reasons.contains(.floatingWindow) { return .skip(.systemPanel) }
        if reasons.contains(.sheet) || reasons.contains(.modal) { return .skip(.sheet) }
        if reasons.contains(.unknownSubrole) { return .skip(.nonStandard) }
        if reasons.contains(.axUnavailable) || reasons.contains(.accessRestricted) || reasons.contains(.noConfidentMatch) {
            return .skip(.notMovable)
        }
        return .normal
    }
}

nonisolated struct RescueCandidate: Equatable, Sendable {
    let windowID: CGWindowID
    let bundleID: String?
    let frame: CGRect
    /// The display the window was last known on (the last settled placement), if it is still connected
    let lastDisplayID: String?
    let eligibility: RescueEligibility
}

nonisolated struct RescueMove: Equatable, Sendable {
    let windowID: CGWindowID
    let bundleID: String?
    let from: CGRect
    let to: CGRect
    let displayID: String
}

nonisolated struct RescuePlan: Equatable, Sendable {
    struct Skipped: Equatable, Sendable {
        let windowID: CGWindowID
        let reason: RescueSkipReason
    }

    var moves: [RescueMove] = []
    var skipped: [Skipped] = []
    /// Windows that are reachable and stay where they are
    var untouched = 0

    func skippedCount(_ reason: RescueSkipReason) -> Int {
        skipped.filter { $0.reason == reason }.count
    }
}

nonisolated enum WindowRescuePlanner {
    /// A window with less than this share of its area on the displays is lost.
    static let minimumVisibleShare: CGFloat = 0.5
    /// A window whose title bar, this tall, has less than the same share inside the visible area
    /// of the displays is lost too: it cannot be grabbed (above the top of the screen, under the menu bar).
    static let titleBarHeight: CGFloat = 28

    /// The rule: lost when less than half of the window is on a display, or less than half of its
    /// title bar is where it can be reached.
    static func isLost(_ frame: CGRect, on displays: [DisplayInfo]) -> Bool {
        guard !displays.isEmpty else { return false }
        let area = share(of: frame, on: displays.map(\.frame))
        guard area >= minimumVisibleShare else { return true }
        let titleBar = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: min(titleBarHeight, frame.height))
        return share(of: titleBar, on: displays.map(\.visibleFrame)) < minimumVisibleShare
    }

    /// Where a lost window goes: the display it overlaps most, else the one it was last on, else the nearest.
    static func target(for frame: CGRect, lastDisplayID: String?, in displays: [DisplayInfo]) -> DisplayInfo? {
        guard !displays.isEmpty else { return nil }
        let overlaps = displays.map { (display: $0, share: DisplayGeometry.visibleShare(of: frame, on: $0.frame)) }
        if let best = overlaps.filter({ $0.share > 0 }).max(by: { $0.share < $1.share }) { return best.display }
        if let lastDisplayID, let known = displays.first(where: { $0.id == lastDisplayID }) { return known }
        return DisplayGeometry.nearestDisplay(to: CGPoint(x: frame.midX, y: frame.midY), in: displays)
    }

    /// The whole decision for a set of windows.
    static func plan(candidates: [RescueCandidate], displays: [DisplayInfo]) -> RescuePlan {
        var plan = RescuePlan()
        for candidate in candidates {
            if case .skip(let reason) = candidate.eligibility {
                plan.skipped.append(.init(windowID: candidate.windowID, reason: reason))
                continue
            }
            guard candidate.frame.width > 0, candidate.frame.height > 0, !displays.isEmpty else {
                plan.skipped.append(.init(windowID: candidate.windowID, reason: .notMovable))
                continue
            }
            guard isLost(candidate.frame, on: displays),
                  let display = target(for: candidate.frame, lastDisplayID: candidate.lastDisplayID, in: displays) else {
                plan.untouched += 1
                continue
            }
            let destination = DisplayGeometry.fit(candidate.frame, in: display.visibleFrame)
            plan.moves.append(RescueMove(
                windowID: candidate.windowID, bundleID: candidate.bundleID,
                from: candidate.frame, to: destination, displayID: display.id
            ))
        }
        return plan
    }

    /// The share of `frame` covered by the rects (which do not overlap each other), 0 to 1.
    private static func share(of frame: CGRect, on rects: [CGRect]) -> CGFloat {
        let area = frame.width * frame.height
        guard area > 0 else { return 0 }
        let covered = rects.reduce(CGFloat(0)) { total, rect in
            let overlap = frame.intersection(rect)
            return overlap.isNull ? total : total + overlap.width * overlap.height
        }
        return min(1, covered / area)
    }
}

/// A slow app may not have moved its window yet when the frame is read back: one more look after a
/// short wait, once or twice, never a loop.
nonisolated enum RescueRetryPolicy {
    static let maxAttempts = 3
    static let retryDelay: TimeInterval = 0.3
    static let tolerance: CGFloat = 4

    /// Placed when the frame is where it was asked to be, or, for an app that keeps a minimum size, when
    /// it is at least fully inside the visible frame.
    static func isPlaced(_ actual: CGRect?, target: CGRect, visible: CGRect) -> Bool {
        guard let actual else { return false }
        let matches = abs(actual.minX - target.minX) <= tolerance && abs(actual.minY - target.minY) <= tolerance
            && abs(actual.width - target.width) <= tolerance && abs(actual.height - target.height) <= tolerance
        return matches || visible.insetBy(dx: -tolerance, dy: -tolerance).contains(actual)
    }

    /// `attempt` counts from 1: the write that was just verified.
    static func shouldRetry(attempt: Int, placed: Bool) -> Bool {
        !placed && attempt < maxAttempts
    }
}

/// Windows of desktops that are not visible during a display change are looked at when the desktop is
/// first visited afterwards. Each display change opens a new generation; a desktop that was rescued in
/// the current generation is not rescued again, and a window parked off the edge by the user at any
/// other time is left alone.
nonisolated struct RescueLedger: Equatable, Sendable {
    private(set) var generation = 0
    private var rescuedIn: [String: Int] = [:]

    mutating func displayChanged() { generation += 1 }

    func needsRescue(desktop: String) -> Bool {
        generation > 0 && (rescuedIn[desktop] ?? 0) < generation
    }

    mutating func markRescued(desktop: String) { rescuedIn[desktop] = generation }
}
