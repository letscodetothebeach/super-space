//
//  AppState+DisplayChange.swift
//  Rapto
//
//  A display is connected or disconnected. macOS moves windows around, sometimes changes which display
//  is main (and with it the coordinate origin), and reports it in bursts. Rapto waits until all of
//  that has settled, then runs one reconcile pass: update the known displays, restore or clear
//  layouts and put windows back on a display that returned, rescue windows that are off screen, tile
//  each display once and update the indicators.
//
//  The decisions are in pure types: DisplaySettleTracker, WindowRescuePlanner, DisplayPlacementMemory.
//

import AppKit
import Combine
import os.log

private let logger = Logger(subsystem: "app.rapto.mac", category: "DisplayChange")

extension AppState {
    // MARK: - The gate

    /// True while a display change settles, and while no display is connected at all. Nothing writes a
    /// window frame, retiles, snaps back or saves a layout or Tile memory in that time: any frame
    /// computed now belongs to an arrangement that is about to change.
    var isDisplayChangeInProgress: Bool {
        displaySettling.isSettling || (startsServices && screenManager.screenCount == 0)
    }

    // MARK: - Displays

    func currentDisplays() -> [DisplayInfo] {
        screenManager.allScreens().map { screenManager.displayInfo(for: $0) }
    }

    // MARK: - Starting and ending the phase

    /// Starts watching: the notification, the begin callback, sleep, wake, lock, unlock.
    func startDisplayChangeMonitoring() {
        guard displayChangeObservers.isEmpty else { return }
        displaySettling.signature = { [weak self] in
            DisplaySettleSignature(displays: self?.currentDisplays() ?? [], windowFrames: WindowManager.onScreenFrames())
        }
        displaySettling.onStarted = { [weak self] reason in self?.displayChangeStarted(reason: reason) }
        displaySettling.onSettled = { [weak self] outcome in self?.displayChangeSettled(outcome) }

        displayReconfigurationMonitor.onChange = { [weak self] isBegin in
            self?.displayEventSinceReconcile = true
            self?.displaySettling.begin(reason: isBegin ? "display reconfiguration (begin)" : "display reconfiguration")
        }
        displayReconfigurationMonitor.start()

        let workspace = NSWorkspace.shared.notificationCenter
        let workspaceEvents: [(Notification.Name, String)] = [
            (NSWorkspace.willSleepNotification, "sleep"),
            (NSWorkspace.didWakeNotification, "wake"),
            (NSWorkspace.screensDidSleepNotification, "display sleep"),
            (NSWorkspace.screensDidWakeNotification, "display wake"),
            (NSWorkspace.sessionDidResignActiveNotification, "session inactive"),
            (NSWorkspace.sessionDidBecomeActiveNotification, "session active")
        ]
        for (name, reason) in workspaceEvents {
            displayChangeObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displaySettling.begin(reason: reason) }
            })
        }
        let distributed = DistributedNotificationCenter.default()
        for (name, reason) in [("com.apple.screenIsLocked", "lock"), ("com.apple.screenIsUnlocked", "unlock")] {
            displayChangeObservers.append(distributed.addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displaySettling.begin(reason: reason) }
            })
        }

        // Enumerating every window is a poll that can take tens of milliseconds: it waits while the Space
        // Dock is being magnified, and is made up when the dock is at rest.
        DockHoverActivity.shared.onCatchUp(Self.placementPollName) { [weak self] in self?.recordSettledPlacements() }
        let recorder = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard !DockHoverActivity.shared.deferPoll(Self.placementPollName) else { return }
                self?.recordSettledPlacements()
            }
        }
        RunLoop.main.add(recorder, forMode: .common)
        placementRecorder = recorder

        // The windows are rescued once at launch too, without a settling phase: the layouts are being restored then.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.rescueAtLaunch()
        }
    }

    private static let placementPollName = "display-placement-recorder"

    private static let reasonsBeforeWindowsMove: Set<String> = [
        "display reconfiguration (begin)", "sleep", "display sleep", "lock", "session inactive"
    ]

    /// A phase has just started: drop the work that was scheduled for the old arrangement.
    private func displayChangeStarted(reason: String) {
        displayChangeGeneration += 1
        autoTilingService?.cancelScheduledWork()
        // macOS has not moved windows yet when the begin callback or a sleep or lock notice comes first, so what
        // the windows look like now is the last settled placement for the old arrangement. Any other first sign
        // (the notification, a wake) comes after windows may have moved: the last periodic record stands.
        if Self.reasonsBeforeWindowsMove.contains(reason) {
            recordSettledPlacements(force: true)
        }
        logger.notice("Display arrangement at start: displays=\(self.screenManager.screenCount, privacy: .public)")
    }

    /// The displays and windows stopped changing.
    private func displayChangeSettled(_ outcome: DisplaySettleTracker.Outcome) {
        let decision = DisplayReconcileDecision.decide(
            screenCount: screenManager.screenCount, isPaused: isPaused,
            sessionActive: UserSession.isActive, screenLocked: UserSession.isScreenLocked
        )
        switch decision {
        case .later(let deferral):
            pendingDisplayReconcile = true
            logger.notice("Display change settled but the reconcile waits: \(deferral.rawValue, privacy: .public)")
        case .reconcile:
            reconcileAfterDisplayChange(outcome)
        }
    }

    /// Resume, unlock, wake or a session that is back in front: do what was missed.
    func runPendingDisplayReconcile(reason: String) {
        guard pendingDisplayReconcile else { return }
        displaySettling.begin(reason: reason)
    }

    // MARK: - The reconcile pass

    private func reconcileAfterDisplayChange(_ outcome: DisplaySettleTracker.Outcome) {
        pendingDisplayReconcile = false
        let displays = currentDisplays()
        // A display that blinked ends with the same arrangement, but macOS may have moved windows meanwhile
        let displaysChanged = displayEventSinceReconcile || lastReconciledDisplays != displays
        displayEventSinceReconcile = false
        rescueLedger.displayChanged()
        let sizes = displays.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" }.joined(separator: ",")
        logger.notice("""
            Reconcile start: reason=\(outcome.reason, privacy: .public) displays=\(displays.count, privacy: .public) \
            sizes=\(sizes, privacy: .public) arrangementChanged=\(displaysChanged, privacy: .public)
            """)

        // 1 and 2: known displays, layouts, and the windows of a display that came back
        let restoredWindows = restorePlacements(displays: displays, windows: windowManager.enumerateWindows())
        let lostBefore = lostScreenIDs
        handleScreensChanged()
        let restoredScreens = lostBefore.subtracting(lostScreenIDs)

        // 3: windows that are off every display
        let rescue = rescueLostWindows(displays: displays, reason: outcome.reason)
        for screen in screenManager.allScreens() {
            let desktop = spaceID(for: screen)
            if !desktop.isEmpty { rescueLedger.markRescued(desktop: desktop) }
        }

        // 4: each display once, only when something moved. A wake or unlock that changed nothing leaves the layouts alone.
        var tiled = 0
        if displaysChanged || restoredWindows > 0 || rescue.moved > 0 {
            for screen in screenManager.allScreens() {
                let screenID = screenManager.identifier(for: screen)
                guard autoTilingService?.isActive(forScreenID: screenID) == true,
                      !restoredScreens.contains(screenID), !isScreenPendingResume(screenID) else { continue }
                autoTilingService?.redistributeNow(forScreenID: screenID)
                tiled += 1
            }
        }
        // Requests that came during the phase (a desktop switch's saved layout) now, not at the next timer tick
        autoTilingService?.runPendingRedistributions()
        scheduleCheckAfterReconcile()
        lastReconciledDisplays = displays
        // The way back of a window sent to another display by shortcut is only good while both displays are there
        let connected = Set(displays.map(\.id))
        lastDisplayMoves = lastDisplayMoves.filter { connected.contains($0.value.fromDisplayID) && connected.contains($0.value.toDisplayID) }

        // 5: indicators
        windowHighlightService?.refresh()
        updateHighlightForCurrentMode()
        groupIndicatorManager?.updateIndicators()
        objectWillChange.send()

        let skipped = RescueSkipReason.allCases
            .map { "\($0.rawValue)=\(rescue.skipped[$0, default: 0])" }.joined(separator: " ")
        logger.notice("""
            Reconcile done: restoredWindows=\(restoredWindows, privacy: .public) restoredScreens=\(restoredScreens.count, privacy: .public) \
            tiled=\(tiled, privacy: .public) rescued=\(rescue.moved, privacy: .public) failed=\(rescue.failed, privacy: .public) \
            untouched=\(rescue.untouched, privacy: .public) skipped: \(skipped, privacy: .public)
            """)
    }

    /// Desktop restores and slow apps can still move windows just after the pass. One more look catches a
    /// window that ended up off screen because of that; it does nothing when all is well.
    private func scheduleCheckAfterReconcile() {
        let generation = displayChangeGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.displayChangeGeneration == generation, !self.isDisplayChangeInProgress, !self.isPaused,
                  UserSession.isActive, NSEvent.pressedMouseButtons == 0 else { return }
            let summary = self.rescueLostWindows(displays: self.currentDisplays(), reason: "check after display change")
            logger.notice("Check after display change: rescued=\(summary.moved, privacy: .public) untouched=\(summary.untouched, privacy: .public)")
            if summary.moved > 0 { self.autoTilingService?.redistributeNow() }
        }
    }

    // MARK: - Where windows were

    /// The placements of the windows on screen now, for the current arrangement. A window that is
    /// already lost is not recorded: that is the temporary state, not a place to go back to.
    private func capturePlacements(displays: [DisplayInfo], windows: [WindowInfo]) -> [WindowPlacement] {
        var slotOf: [CGWindowID: (screenID: String, slot: Int, stack: Int, frame: CGRect)] = [:]
        for screenID in layoutManager.screensWithActiveLayouts {
            for slot in layoutManager.state(forScreenID: screenID).slots {
                for (stack, window) in slot.windows.enumerated() {
                    slotOf[window.windowID] = (screenID, slot.index, stack, slot.frame)
                }
            }
        }
        var placements: [WindowPlacement] = []
        for window in windows where !WindowRescuePlanner.isLost(window.frame, on: displays) {
            if let tiled = slotOf[window.windowID], let display = displays.first(where: { $0.id == tiled.screenID }),
               DisplayGeometry.owner(of: window.frame, in: displays)?.id == display.id {
                placements.append(.make(
                    windowID: window.windowID, frame: tiled.frame, on: display, spaceID: layoutManager.state(forScreenID: tiled.screenID).spaceID,
                    slotIndex: tiled.slot, stackIndex: tiled.stack
                ))
            } else if let display = DisplayGeometry.owner(of: window.frame, in: displays) {
                placements.append(.make(windowID: window.windowID, frame: window.frame, on: display))
            }
        }
        return placements
    }

    /// Called every second while nothing is changing, and once when a phase starts before windows move.
    func recordSettledPlacements(force: Bool = false) {
        // Until a missed change is reconciled, windows are where macOS left them, not where they belong
        guard !pendingDisplayReconcile, force || !displaySettling.isSettling,
              UserSession.isActive, !UserSession.isScreenLocked, screenManager.screenCount > 0 else { return }
        let displays = currentDisplays()
        placementMemory.record(displays: displays, placements: capturePlacements(displays: displays, windows: windowManager.enumerateWindows()))
        placementRecordCount += 1
        if placementRecordCount % 20 == 0 { prunePlacementMemory() }
    }

    /// Windows that were closed are forgotten.
    private func prunePlacementMemory() {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        placementMemory.prune(keeping: Set(list.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }))
    }

    /// Windows that left a display that is back go back to it. Only windows on the visible desktops are
    /// looked at (the others are not in the list), nothing moves between desktops.
    private func restorePlacements(displays: [DisplayInfo], windows: [WindowInfo]) -> Int {
        prunePlacementMemory()
        let live = windows.map { DisplayPlacementMemory.LiveWindow(windowID: $0.windowID, frame: $0.frame, isMovable: true) }
        let byID = Dictionary(windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        var restored = 0
        for move in placementMemory.restorePlan(displays: displays, windows: live) {
            guard let window = byID[move.windowID], isNormalMovableWindow(window) else { continue }
            if accessibilityService.setWindowFrame(window, frame: move.frame) { restored += 1 }
        }
        if restored > 0 {
            logger.notice("Windows put back on a display that returned: count=\(restored, privacy: .public)")
        }
        return restored
    }

    private func isNormalMovableWindow(_ window: WindowInfo) -> Bool {
        let classification = WindowClassifier.shared.classify(window)
        return RescueEligibility.from(reasons: classification.reasons, decision: classification.decision) == .normal
    }

    // MARK: - Rescue

    struct RescueSummary {
        var moved = 0
        var failed = 0
        var untouched = 0
        var skipped: [RescueSkipReason: Int] = [:]
    }

    /// Moves every normal window that is mostly off the displays onto the display it overlaps most.
    /// Used only after a display change, at launch, and on the first visit to a desktop after one.
    @discardableResult
    func rescueLostWindows(displays: [DisplayInfo], reason: String) -> RescueSummary {
        var summary = RescueSummary()
        guard !displays.isEmpty else { return summary }
        let windows = windowManager.enumerateWindows(includeIgnored: true)
        var candidates: [RescueCandidate] = []
        for window in windows {
            // Looking at a window through Accessibility is slow: only windows that are lost are looked at.
            guard WindowRescuePlanner.isLost(window.frame, on: displays) else {
                summary.untouched += 1
                continue
            }
            let classification = WindowClassifier.shared.classify(window)
            let lastDisplay = placementMemory.placement(of: window.windowID, for: displays)?.displayID
                ?? lastReconciledPlacementDisplay(of: window.windowID)
            candidates.append(RescueCandidate(
                windowID: window.windowID, bundleID: window.bundleIdentifier, frame: window.frame, lastDisplayID: lastDisplay,
                eligibility: RescueEligibility.from(reasons: classification.reasons, decision: classification.decision)
            ))
        }
        let plan = WindowRescuePlanner.plan(candidates: candidates, displays: displays)
        summary.untouched += plan.untouched
        for reason in RescueSkipReason.allCases { summary.skipped[reason] = plan.skippedCount(reason) }
        guard !plan.moves.isEmpty else { return summary }

        let byID = Dictionary(windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let outcome = performRescue(plan.moves, windows: byID, attempt: 1, generation: displayChangeGeneration)
        summary.moved = outcome.placed
        summary.failed = outcome.failed
        let ids = plan.moves.map { "\($0.windowID)" }.joined(separator: ",")
        let bundles = plan.moves.compactMap(\.bundleID).joined(separator: ",")
        logger.notice("""
            Rescue (\(reason, privacy: .public)): windows=\(ids, privacy: .public) bundles=\(bundles, privacy: .public) \
            placed=\(outcome.placed, privacy: .public) unplaced=\(outcome.failed, privacy: .public)
            """)
        return summary
    }

    /// The display a window was last on, from any remembered arrangement that still has it.
    private func lastReconciledPlacementDisplay(of windowID: CGWindowID) -> String? {
        for snapshot in placementMemory.snapshots.values {
            if let placement = snapshot[windowID] { return placement.displayID }
        }
        return nil
    }

    /// Writes the frames and reads them back. A slow app that has not moved yet is tried again after a
    /// short wait, at most twice more; a new settling phase stops the retries.
    private func performRescue(
        _ moves: [RescueMove], windows: [CGWindowID: WindowInfo], attempt: Int, generation: Int
    ) -> (placed: Int, failed: Int) {
        var placed = 0
        var unplaced: [RescueMove] = []
        let displays = currentDisplays()
        for move in moves {
            guard let window = windows[move.windowID] else { continue }
            _ = accessibilityService.setWindowFrame(window, frame: move.to)
            let visible = displays.first { $0.id == move.displayID }?.visibleFrame ?? move.to
            let actual = accessibilityService.getWindowFrame(window) ?? WindowManager.liveFrame(of: move.windowID)
            if RescueRetryPolicy.isPlaced(actual, target: move.to, visible: visible) {
                placed += 1
            } else {
                unplaced.append(move)
            }
        }
        let retry = unplaced.filter { _ in RescueRetryPolicy.shouldRetry(attempt: attempt, placed: false) }
        if !retry.isEmpty {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(RescueRetryPolicy.retryDelay))
                guard let self, self.displayChangeGeneration == generation, !self.isDisplayChangeInProgress, !self.isPaused else { return }
                let fresh = Dictionary(self.windowManager.enumerateWindows(includeIgnored: true).map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
                let again = self.performRescue(retry, windows: fresh, attempt: attempt + 1, generation: generation)
                // The reconcile pass tiled without these windows in place
                if again.placed > 0 { self.autoTilingService?.redistributeNow() }
                logger.notice("Rescue retry \(attempt + 1, privacy: .public): placed=\(again.placed, privacy: .public) failed=\(again.failed, privacy: .public)")
            }
        }
        return (placed, unplaced.count)
    }

    private func rescueAtLaunch() {
        guard startsServices, !isPaused, !isDisplayChangeInProgress else { return }
        rescueLedger.displayChanged()
        let displays = currentDisplays()
        let summary = rescueLostWindows(displays: displays, reason: "launch")
        for screen in screenManager.allScreens() {
            let desktop = spaceID(for: screen)
            if !desktop.isEmpty { rescueLedger.markRescued(desktop: desktop) }
        }
        lastReconciledDisplays = displays
        if summary.moved > 0 { autoTilingService?.redistributeNow() }
    }

    /// The first time a desktop is visited after a display change, its windows are looked at: they
    /// could not be while the desktop was out of sight.
    func rescueOnFirstVisit(ofDesktop desktop: String, screenID: String) {
        guard startsServices, !desktop.isEmpty, rescueLedger.needsRescue(desktop: desktop) else { return }
        let generation = displayChangeGeneration
        // The desktop's own layout restore comes first.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, self.displayChangeGeneration == generation, !self.isDisplayChangeInProgress, !self.isPaused,
                  self.rescueLedger.needsRescue(desktop: desktop) else { return }
            self.rescueLedger.markRescued(desktop: desktop)
            let summary = self.rescueLostWindows(displays: self.currentDisplays(), reason: "desktop visited")
            if summary.moved > 0, self.autoTilingService?.isActive(forScreenID: screenID) == true {
                self.autoTilingService?.redistributeNow(forScreenID: screenID)
            }
        }
    }
}
