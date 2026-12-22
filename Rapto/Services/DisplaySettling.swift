//
//  DisplaySettling.swift
//  Rapto
//
//  When a display is connected or disconnected macOS keeps moving windows, and sometimes the main
//  display (so the coordinate origin), for a second or more, in bursts of events. Rapto must not
//  write a frame, retile or save a layout in that time. The settling phase decides when it is over.
//  The tracker is pure: time and observations are passed in, so tests drive it with a fake clock.
//

import CoreGraphics
import Foundation

/// What is compared from one poll to the next: the display arrangement (IDs, frames, visible frames)
/// and the frames of the windows. Settling ends when none of it has changed for the quiet period.
nonisolated struct DisplaySettleSignature: Equatable, Sendable {
    var displays: [DisplayInfo]
    var windowFrames: [CGWindowID: CGRect]
}

nonisolated struct DisplaySettleTracker {
    /// How long arrangement and window frames must stay unchanged before the phase ends.
    static let defaultQuietPeriod: TimeInterval = 0.7
    /// The phase ends after this long whatever happens, so it can never stay stuck.
    static let defaultHardCap: TimeInterval = 5.0

    struct Outcome: Equatable, Sendable {
        /// The reason of the first event of the phase
        let reason: String
        let duration: TimeInterval
        let hitCap: Bool
        /// How many events (notifications, callbacks) the phase took in
        let eventCount: Int
    }

    var quietPeriod: TimeInterval
    var hardCap: TimeInterval
    private(set) var startedAt: TimeInterval?
    private(set) var firstReason = ""
    private(set) var eventCount = 0
    private var lastChangeAt: TimeInterval = 0
    private var lastSignature: DisplaySettleSignature?

    init(quietPeriod: TimeInterval = defaultQuietPeriod, hardCap: TimeInterval = defaultHardCap) {
        self.quietPeriod = quietPeriod
        self.hardCap = hardCap
    }

    var isSettling: Bool { startedAt != nil }

    /// A sign of a display change. Starts a phase, or restarts the wait of the running one; the hard
    /// cap keeps counting from the first event. Returns true when this event started the phase.
    @discardableResult
    mutating func begin(reason: String, at now: TimeInterval) -> Bool {
        lastChangeAt = now
        guard startedAt == nil else {
            eventCount += 1
            return false
        }
        startedAt = now
        firstReason = reason
        eventCount = 1
        lastSignature = nil
        return true
    }

    /// One look at the arrangement and the windows. Returns the outcome when the phase is over.
    /// With no display at all there is nothing to settle on: only the hard cap ends the phase.
    mutating func observe(_ signature: DisplaySettleSignature, at now: TimeInterval) -> Outcome? {
        guard let startedAt else { return nil }
        if lastSignature == nil {
            lastSignature = signature          // the first look is the baseline; the wait runs from the last event
        }
        if signature != lastSignature || signature.displays.isEmpty {
            lastSignature = signature
            lastChangeAt = now
        }
        let quiet = now - lastChangeAt >= quietPeriod
        let capped = now - startedAt >= hardCap
        guard quiet || capped else { return nil }
        let outcome = Outcome(reason: firstReason, duration: now - startedAt, hitCap: !quiet && capped, eventCount: eventCount)
        self.startedAt = nil
        lastSignature = nil
        eventCount = 0
        return outcome
    }
}

/// What to do when a settling phase has ended. Rapto does nothing to windows while it is paused, locked or
/// in the background, and with no display there is nothing to arrange: the pass is kept for later and
/// runs when Rapto resumes, the screen unlocks, the Mac wakes or a display comes back.
nonisolated enum DisplayReconcileDecision: Equatable, Sendable {
    enum Deferral: String, Sendable {
        case noDisplay, paused, sessionInactive, screenLocked
    }

    case reconcile
    case later(Deferral)

    static func decide(screenCount: Int, isPaused: Bool, sessionActive: Bool, screenLocked: Bool) -> DisplayReconcileDecision {
        if screenCount == 0 { return .later(.noDisplay) }
        if isPaused { return .later(.paused) }
        if !sessionActive { return .later(.sessionInactive) }
        if screenLocked { return .later(.screenLocked) }
        return .reconcile
    }
}
