//
//  DisplaySettleController.swift
//  Rapto
//
//  Runs the settling phase of a display change: the first sign starts it, every new sign restarts the
//  wait, and when displays and window frames have stayed unchanged for the quiet period (or the hard
//  cap has passed) it reports the end once. While it runs, Rapto writes no window frame, retiles nothing
//  and saves no layout; see `AppState.isDisplayChangeInProgress`.
//

import AppKit
import CoreGraphics
import os.log

private let logger = Logger(subsystem: "app.rapto.mac", category: "DisplayChange")

@MainActor
final class DisplaySettleController {
    private(set) var tracker: DisplaySettleTracker
    /// Seconds on a clock that keeps running; tests pass their own
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var signature: () -> DisplaySettleSignature = { DisplaySettleSignature(displays: [], windowFrames: [:]) }
    /// A phase has started. `capturesPlacement` is false when the event came after macOS had begun moving windows.
    var onStarted: ((_ reason: String) -> Void)?
    var onSettled: ((DisplaySettleTracker.Outcome) -> Void)?
    var pollInterval: TimeInterval = 0.15
    /// Tests turn the timer off and call `poll()` themselves
    var runsTimer = true
    private var timer: Timer?

    init(tracker: DisplaySettleTracker = DisplaySettleTracker()) {
        self.tracker = tracker
    }

    var isSettling: Bool { tracker.isSettling }

    func begin(reason: String) {
        let started = tracker.begin(reason: reason, at: clock())
        if started {
            logger.notice("Display change settling started: reason=\(reason, privacy: .public)")
            onStarted?(reason)
            if runsTimer { startTimer() }
        } else {
            logger.debug("Display change settling restarted: reason=\(reason, privacy: .public)")
        }
    }

    /// One look at the displays and windows. Called by the timer.
    func poll() {
        guard let outcome = tracker.observe(signature(), at: clock()) else { return }
        timer?.invalidate()
        timer = nil
        logger.notice("""
            Display change settled: reason=\(outcome.reason, privacy: .public) \
            duration=\(outcome.duration, format: .fixed(precision: 2), privacy: .public)s \
            events=\(outcome.eventCount, privacy: .public) hitCap=\(outcome.hitCap, privacy: .public)
            """)
        onSettled?(outcome)
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

/// `CGDisplayRegisterReconfigurationCallback` is public API. It reports a change with a begin flag
/// before macOS applies it, and again when it is done, so the phase can start before any window moves.
nonisolated final class DisplayReconfigurationMonitor: @unchecked Sendable {
    /// `isBegin` is true for the call that comes before the change
    var onChange: (@MainActor (_ isBegin: Bool) -> Void)?

    func start() {
        CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback, Unmanaged.passUnretained(self).toOpaque())
    }

    func stop() {
        CGDisplayRemoveReconfigurationCallback(displayReconfigurationCallback, Unmanaged.passUnretained(self).toOpaque())
    }

    fileprivate func deliver(isBegin: Bool) {
        // The callback runs on the thread that registered, the main thread; hop only if it does not.
        if Thread.isMainThread {
            MainActor.assumeIsolated { onChange?(isBegin) }
        } else {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.onChange?(isBegin) }
            }
        }
    }
}

nonisolated private func displayReconfigurationCallback(
    _ display: CGDirectDisplayID, _ flags: CGDisplayChangeSummaryFlags, _ userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo else { return }
    let monitor = Unmanaged<DisplayReconfigurationMonitor>.fromOpaque(userInfo).takeUnretainedValue()
    monitor.deliver(isBegin: flags.contains(.beginConfigurationFlag))
}

extension WindowManager {
    /// The frames of every window currently on screen, without looking up their apps. Cheap enough
    /// to read several times a second while a display change settles.
    nonisolated static func onScreenFrames() -> [CGWindowID: CGRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [:] }
        var frames: [CGWindowID: CGRect] = [:]
        for entry in list {
            guard let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  (entry[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
            frames[id] = frame
        }
        return frames
    }
}
