//
//  DisplayChangeTests.swift
//  RaptoTests
//
//  The Move to Other Display shortcut, and what happens to windows when a display is connected or
//  disconnected. Every rule is driven with synthetic displays and windows, in CG coordinates.
//

import Testing
import Foundation
import CoreGraphics
@testable import Rapto

/// The setup of the report: a 2560x1440 main display and the 1512x982 built-in to its left, 282 pt lower.
fileprivate enum Rig {
    static let dell = DisplayInfo(
        id: "dell", frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 0, y: 25, width: 2560, height: 1415))
    static let builtIn = DisplayInfo(
        id: "builtin", frame: CGRect(x: -1512, y: 282, width: 1512, height: 982),
        visibleFrame: CGRect(x: -1512, y: 307, width: 1512, height: 957))
}

@Suite("Move to Other Display")
struct MoveToOtherDisplayTests {
    @Test("Option+G is the default and uses a key no other default uses")
    func defaultBinding() {
        let bindings = HotkeyPreset.superSpace.bindings
        #expect(bindings[.moveToNextScreen] == HotkeyBinding(keyCode: 0x05, modifiers: UInt32(0x0800)))
        #expect(Set(bindings.values).count == bindings.count)
        #expect(HotkeyAction.moveToNextScreen.rawValue == "move_to_next_screen")
        #expect(HotkeyAction.moveToNextScreen.displayName == "Move to Other Display")
    }

    @Test("It has a row on the Shortcuts page")
    func hasRow() {
        #expect(SuperSpaceShortcutRows.allActions.contains(.moveToNextScreen))
    }

    @Test("It is found by Settings search")
    func searchable() {
        #expect(SettingsSearch.filter(query: "other display").contains { $0.id == "shortcuts.moveToOtherDisplay" })
    }

    @Test("A user with saved shortcuts gets the new default unless Option+G is already theirs")
    func savedBindingsGetTheDefault() {
        let base = HotkeyPreset.superSpace.bindings
        let other = HotkeyBinding(keyCode: 0x0F, modifiers: UInt32(0x0800))
        let merged = HotkeyPresetStorage.customBindings(base: base, custom: [.focusUp: other])
        #expect(merged[.moveToNextScreen] == base[.moveToNextScreen])

        let taken = HotkeyBinding(keyCode: 0x05, modifiers: UInt32(0x0800))
        let masked = HotkeyPresetStorage.customBindings(base: base, custom: [.focusUp: taken])
        #expect(masked[.moveToNextScreen] == nil)
        #expect(masked[.focusUp] == taken)

        let remapped = HotkeyBinding(keyCode: 0x2D, modifiers: UInt32(0x0800))
        #expect(HotkeyPresetStorage.customBindings(base: base, custom: [.moveToNextScreen: remapped])[.moveToNextScreen] == remapped)
        #expect(HotkeyPresetStorage.customBindings(base: base, custom: [.moveToNextScreen: .cleared])[.moveToNextScreen] == nil)
    }

    @Test("One display or a native full screen window: nothing to do")
    func noOps() {
        #expect(!OtherDisplayMove.isPossible(displayCount: 1, isNativeFullScreen: false))
        #expect(!OtherDisplayMove.isPossible(displayCount: 2, isNativeFullScreen: true))
        #expect(OtherDisplayMove.isPossible(displayCount: 2, isNativeFullScreen: false))
    }

    @Test("The window keeps its relative place and size, fully inside the target")
    func relativePlace() {
        let window = CGRect(x: 756, y: 307, width: 756, height: 478)  // right half of the built-in, top
        let frame = OtherDisplayMove.targetFrame(window: window, source: Rig.builtIn, target: Rig.dell, origin: nil)
        #expect(abs(frame.minX - 1280) < 0.5 && abs(frame.width - 1280) < 0.5)
        #expect(Rig.dell.visibleFrame.contains(frame))
    }

    @Test("A window that sticks out of the source is pulled inside the target")
    func clampsIntoTarget() {
        let window = CGRect(x: -1700, y: 200, width: 700, height: 500)  // left of and above the built-in
        let frame = OtherDisplayMove.targetFrame(window: window, source: Rig.builtIn, target: Rig.dell, origin: nil)
        #expect(Rig.dell.visibleFrame.contains(frame))
        #expect(frame.size.width > 0)
    }

    @Test("A window larger than the target shrinks to it")
    func largerThanTarget() {
        let window = CGRect(x: 0, y: 25, width: 2560, height: 1415)
        let frame = OtherDisplayMove.targetFrame(window: window, source: Rig.dell, target: Rig.builtIn, origin: nil)
        #expect(frame == Rig.builtIn.visibleFrame)
    }

    @Test("Pressing twice brings the window back to where it was")
    func twiceComesBack() {
        let start = CGRect(x: 300, y: 200, width: 900, height: 700)
        let there = OtherDisplayMove.targetFrame(window: start, source: Rig.dell, target: Rig.builtIn, origin: nil)
        let origin = OtherDisplayMove.Origin(fromDisplayID: "dell", toDisplayID: "builtin", frame: start)
        let back = OtherDisplayMove.targetFrame(window: there, source: Rig.builtIn, target: Rig.dell, origin: origin)
        #expect(back == start)
        // An origin for another pair of displays is ignored: the relative mapping applies.
        let stale = OtherDisplayMove.Origin(fromDisplayID: "dell", toDisplayID: "third", frame: CGRect(x: 5, y: 40, width: 100, height: 100))
        #expect(OtherDisplayMove.targetFrame(window: there, source: Rig.builtIn, target: Rig.dell, origin: stale)
                == DisplayGeometry.relativeFrame(there, from: Rig.builtIn.visibleFrame, to: Rig.dell.visibleFrame))
    }

    @Test("The way back is kept inside a visible frame that has changed")
    func wayBackFollowsResolutionChange() {
        let start = CGRect(x: 2000, y: 900, width: 900, height: 700)
        let origin = OtherDisplayMove.Origin(fromDisplayID: "dell", toDisplayID: "builtin", frame: start)
        let smaller = DisplayInfo(id: "dell", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                  visibleFrame: CGRect(x: 0, y: 25, width: 1920, height: 1055))
        let back = OtherDisplayMove.targetFrame(window: CGRect(x: -1000, y: 400, width: 500, height: 400),
                                                source: Rig.builtIn, target: smaller, origin: origin)
        #expect(smaller.visibleFrame.contains(back))
    }
}

@Suite("Display geometry")
struct DisplayGeometryTests {
    @Test("AppKit and CG conversions use the height of the display that is main now")
    func conversionFollowsMain() {
        // Built-in at AppKit (-1512, -300) with the Dell main (height 1440): CG y = 1440 - 682 = 758... checked both ways.
        let appKit = CGRect(x: -1512, y: -300, width: 1512, height: 982)
        let cgOnDell = DisplayGeometry.cgRect(fromAppKit: appKit, mainHeight: 1440)
        #expect(cgOnDell == CGRect(x: -1512, y: 758, width: 1512, height: 982))
        #expect(DisplayGeometry.appKitRect(fromCG: cgOnDell, mainHeight: 1440) == appKit)
        // The built-in becomes main: its origin is the new CG origin, the Dell is higher and to the right.
        let dellAppKit = CGRect(x: 1512, y: -458, width: 2560, height: 1440)
        let cgOnBuiltIn = DisplayGeometry.cgRect(fromAppKit: dellAppKit, mainHeight: 982)
        #expect(cgOnBuiltIn == CGRect(x: 1512, y: 0, width: 2560, height: 1440))
        #expect(DisplayGeometry.appKitRect(fromCG: cgOnBuiltIn, mainHeight: 982) == dellAppKit)
    }

    @Test("A frame fully inside is untouched; a larger one shrinks; one outside moves in")
    func fit() {
        let visible = CGRect(x: 0, y: 25, width: 1000, height: 800)
        #expect(DisplayGeometry.fit(CGRect(x: 100, y: 100, width: 300, height: 300), in: visible) == CGRect(x: 100, y: 100, width: 300, height: 300))
        #expect(DisplayGeometry.fit(CGRect(x: -50, y: -50, width: 3000, height: 3000), in: visible) == visible)
        #expect(DisplayGeometry.fit(CGRect(x: 900, y: 700, width: 300, height: 300), in: visible) == CGRect(x: 700, y: 525, width: 300, height: 300))
    }
}

// MARK: - Arrangements

/// The built-in next to the Dell on any side, and the arrangements that follow a disconnect.
fileprivate enum Layouts {
    enum Side: CaseIterable { case left, right, above, below }

    static func display(_ id: String, _ frame: CGRect) -> DisplayInfo {
        DisplayInfo(id: id, frame: frame,
                    visibleFrame: CGRect(x: frame.minX, y: frame.minY + 25, width: frame.width, height: frame.height - 25))
    }

    static let dell = display("dell", CGRect(x: 0, y: 0, width: 2560, height: 1440))

    static func builtIn(_ side: Side) -> DisplayInfo {
        switch side {
        case .left: return display("builtin", CGRect(x: -1512, y: 282, width: 1512, height: 982))
        case .right: return display("builtin", CGRect(x: 2560, y: 282, width: 1512, height: 982))
        case .above: return display("builtin", CGRect(x: 500, y: -982, width: 1512, height: 982))
        case .below: return display("builtin", CGRect(x: 500, y: 1440, width: 1512, height: 982))
        }
    }

    static func both(_ side: Side) -> [DisplayInfo] { [dell, builtIn(side)] }

    /// The Dell is gone: the built-in is the main display and the origin of the coordinates is its corner.
    static let builtInAlone = [display("builtin", CGRect(x: 0, y: 0, width: 1512, height: 982))]
    /// The lid is closed: only the Dell is left, the origin has not moved.
    static let dellAlone = [dell]
}

private func normal(_ id: CGWindowID, _ frame: CGRect, last: String? = nil) -> RescueCandidate {
    RescueCandidate(windowID: id, bundleID: "test.app\(id)", frame: frame, lastDisplayID: last, eligibility: .normal)
}

// MARK: - Settling

@MainActor
@Suite("Display change settling")
struct DisplaySettlingTests {
    private final class Clock { var now: TimeInterval = 100 }

    private func controller(_ clock: Clock, signature: @escaping () -> DisplaySettleSignature) -> DisplaySettleController {
        let controller = DisplaySettleController()
        controller.runsTimer = false
        controller.clock = { clock.now }
        controller.signature = signature
        return controller
    }

    private let stable = DisplaySettleSignature(displays: Layouts.both(.left), windowFrames: [1: CGRect(x: 0, y: 25, width: 800, height: 600)])

    @Test("The phase ends after 0.7 s with nothing changing, and only once")
    func endsAfterQuietPeriod() {
        let clock = Clock()
        var outcomes: [DisplaySettleTracker.Outcome] = []
        let controller = controller(clock) { stable }
        controller.onSettled = { outcomes.append($0) }
        controller.begin(reason: "screen parameters")
        #expect(controller.isSettling)
        for _ in 0..<4 { clock.now += 0.15; controller.poll() }       // 0.6 s
        #expect(controller.isSettling && outcomes.isEmpty)
        clock.now += 0.15; controller.poll()                           // 0.75 s after the first look
        #expect(!controller.isSettling)
        #expect(outcomes.count == 1)
        #expect(outcomes.first?.reason == "screen parameters" && outcomes.first?.hitCap == false)
        clock.now += 1; controller.poll()
        #expect(outcomes.count == 1)
    }

    @Test("A burst of events restarts the wait every time: three within 5 s end once, after the last")
    func burst() {
        let clock = Clock()
        var outcomes: [DisplaySettleTracker.Outcome] = []
        var moving = false
        var step = 0.0
        let controller = controller(clock) {
            if moving { step += 1 }            // macOS is moving windows: every look is different
            return DisplaySettleSignature(displays: Layouts.both(.left), windowFrames: [1: CGRect(x: step, y: 25, width: 800, height: 600)])
        }
        controller.onSettled = { outcomes.append($0) }
        var startedCount = 0
        controller.onStarted = { _ in startedCount += 1 }
        for second in [0.0, 1.2, 2.4] {
            while clock.now < 100 + second { clock.now += 0.15; controller.poll() }
            moving = true
            controller.begin(reason: second == 0 ? "display reconfiguration (begin)" : "screen parameters")
        }
        for _ in 0..<2 { clock.now += 0.15; controller.poll() }
        moving = false
        #expect(startedCount == 1)
        #expect(outcomes.isEmpty)
        for _ in 0..<10 { clock.now += 0.15; controller.poll() }
        #expect(outcomes.count == 1)
        #expect(outcomes[0].reason == "display reconfiguration (begin)")
        #expect(outcomes[0].eventCount == 3)
        #expect(outcomes[0].duration > 3.0 && outcomes[0].duration < 5.0)
    }

    @Test("Window frames that keep changing hold the phase, up to the 5 s cap")
    func capReached() {
        let clock = Clock()
        var frame = 0.0
        var outcomes: [DisplaySettleTracker.Outcome] = []
        let controller = controller(clock) {
            frame += 1
            return DisplaySettleSignature(displays: Layouts.both(.left), windowFrames: [1: CGRect(x: frame, y: 25, width: 800, height: 600)])
        }
        controller.onSettled = { outcomes.append($0) }
        controller.begin(reason: "wake")
        for _ in 0..<60 { clock.now += 0.1; controller.poll() }
        #expect(outcomes.count == 1)
        #expect(outcomes[0].hitCap)
        #expect(outcomes[0].duration >= 5.0 && outcomes[0].duration < 5.2)
        #expect(!controller.isSettling)
    }

    @Test("A changed display arrangement restarts the wait")
    func arrangementChangeRestarts() {
        let clock = Clock()
        var displays = Layouts.both(.left)
        var outcomes: [DisplaySettleTracker.Outcome] = []
        let controller = controller(clock) { DisplaySettleSignature(displays: displays, windowFrames: [:]) }
        controller.onSettled = { outcomes.append($0) }
        controller.begin(reason: "screen parameters")
        for _ in 0..<4 { clock.now += 0.15; controller.poll() }
        displays = Layouts.builtInAlone                     // the Dell is gone, the origin moved
        for _ in 0..<4 { clock.now += 0.15; controller.poll() }
        #expect(outcomes.isEmpty)
        for _ in 0..<2 { clock.now += 0.15; controller.poll() }
        #expect(outcomes.count == 1)
    }

    @Test("With no display at all the phase waits for the cap and never settles early")
    func zeroDisplays() {
        let clock = Clock()
        var outcomes: [DisplaySettleTracker.Outcome] = []
        let controller = controller(clock) { DisplaySettleSignature(displays: [], windowFrames: [:]) }
        controller.onSettled = { outcomes.append($0) }
        controller.begin(reason: "lid")
        for _ in 0..<40 { clock.now += 0.1; controller.poll() }
        #expect(outcomes.isEmpty)
        for _ in 0..<12 { clock.now += 0.1; controller.poll() }
        #expect(outcomes.count == 1 && outcomes[0].hitCap)
    }

    @Test("Sleep, wake, lock and unlock are phases like any other: each starts a fresh one after the last ended")
    func reasonsAfterEnd() {
        let clock = Clock()
        var reasons: [String] = []
        let controller = controller(clock) { stable }
        controller.onSettled = { reasons.append($0.reason) }
        for reason in ["sleep", "wake", "lock", "unlock"] {
            controller.begin(reason: reason)
            for _ in 0..<8 { clock.now += 0.15; controller.poll() }
        }
        #expect(reasons == ["sleep", "wake", "lock", "unlock"])
    }

    @Test("Paused, locked, in the background or with no display: the pass waits; otherwise it runs")
    func deferral() {
        func decide(_ count: Int = 2, paused: Bool = false, active: Bool = true, locked: Bool = false) -> DisplayReconcileDecision {
            DisplayReconcileDecision.decide(screenCount: count, isPaused: paused, sessionActive: active, screenLocked: locked)
        }
        #expect(decide() == .reconcile)
        #expect(decide(paused: true) == .later(.paused))
        #expect(decide(active: false) == .later(.sessionInactive))
        #expect(decide(locked: true) == .later(.screenLocked))
        #expect(decide(0) == .later(.noDisplay))
        #expect(decide(0, paused: true) == .later(.noDisplay))
    }
}

// MARK: - Rescue

@Suite("Window rescue")
struct WindowRescueTests {
    @Test("1%, 49%, 51% and 100% of the window on the display", arguments: [(0.01, true), (0.49, true), (0.51, false), (1.0, false)])
    func visibleShare(share: Double, lost: Bool) {
        let width: CGFloat = 1000
        let frame = CGRect(x: 2560 - width * share, y: 200, width: width, height: 600)   // hangs off the right edge
        #expect(WindowRescuePlanner.isLost(frame, on: Layouts.dellAlone) == lost)
        let plan = WindowRescuePlanner.plan(candidates: [normal(1, frame)], displays: Layouts.dellAlone)
        #expect(plan.moves.count == (lost ? 1 : 0))
        if lost { #expect(Layouts.dell.visibleFrame.contains(plan.moves[0].to)) }
    }

    @Test("Less than half of the window visible by height counts the same way", arguments: [(0.49, true), (0.51, false)])
    func visibleShareBelow(share: Double, lost: Bool) {
        let frame = CGRect(x: 400, y: 1440 - 800 * share, width: 900, height: 800)         // hangs off the bottom
        #expect(WindowRescuePlanner.isLost(frame, on: Layouts.dellAlone) == lost)
    }

    @Test("A title bar above the top of the screen is lost even when the rest is visible")
    func titleBarAbove() {
        let frame = CGRect(x: 500, y: -40, width: 800, height: 600)
        #expect(WindowRescuePlanner.isLost(frame, on: Layouts.dellAlone))
        let move = WindowRescuePlanner.plan(candidates: [normal(1, frame)], displays: Layouts.dellAlone).moves[0]
        #expect(move.to.minY >= Layouts.dell.visibleFrame.minY)
        #expect(move.to.size == frame.size)
    }

    @Test("A title bar under the menu bar is not reachable either")
    func titleBarUnderMenuBar() {
        #expect(WindowRescuePlanner.isLost(CGRect(x: 500, y: 0, width: 800, height: 600), on: Layouts.dellAlone))
        #expect(!WindowRescuePlanner.isLost(CGRect(x: 500, y: 25, width: 800, height: 600), on: Layouts.dellAlone))
    }

    @Test("A window larger than the display is shrunk to its visible frame, only then")
    func largerThanDisplay() {
        let frame = CGRect(x: -200, y: -100, width: 3000, height: 1800)
        let move = WindowRescuePlanner.plan(candidates: [normal(1, frame)], displays: Layouts.dellAlone).moves[0]
        #expect(move.to == Layouts.dell.visibleFrame)
        let smaller = CGRect(x: 4000, y: 100, width: 900, height: 700)
        #expect(WindowRescuePlanner.plan(candidates: [normal(2, smaller)], displays: Layouts.dellAlone).moves[0].to.size == smaller.size)
    }

    @Test("It goes to the display it overlaps most, else the last known, else the nearest")
    func targetChoice() {
        let displays = Layouts.both(.left)
        let overlapsBuiltIn = CGRect(x: -1900, y: 300, width: 800, height: 600)
        #expect(WindowRescuePlanner.target(for: overlapsBuiltIn, lastDisplayID: "dell", in: displays)?.id == "builtin")
        // Overlaps nothing: the last known display wins over a nearer one
        let nowhere = CGRect(x: 5000, y: 3000, width: 800, height: 600)
        #expect(WindowRescuePlanner.target(for: nowhere, lastDisplayID: "builtin", in: displays)?.id == "builtin")
        #expect(WindowRescuePlanner.target(for: nowhere, lastDisplayID: "gone", in: displays)?.id == "dell")
        #expect(WindowRescuePlanner.target(for: nowhere, lastDisplayID: nil, in: displays)?.id == "dell")
    }

    @Test("Wherever the built-in sits, a window parked far off lands on a display, fully inside its visible frame",
          arguments: Layouts.Side.allCases)
    fileprivate func builtInOnEverySide(side: Layouts.Side) {
        let displays = Layouts.both(side)
        let parked = CGRect(x: -6000, y: -6000, width: 900, height: 700)
        let move = WindowRescuePlanner.plan(candidates: [normal(1, parked)], displays: displays).moves[0]
        let target = displays.first { $0.id == move.displayID }!
        #expect(target.visibleFrame.contains(move.to))
    }

    @Test("Tiled, floating, Never Tile and Off-mode windows are all rescued; the planner does not look at tiling")
    func everyNormalWindow() {
        let reasons: [Set<ExclusionReason>] = [[], [.userBlacklist], [.tooSmall], [.fixedSize], [.titleHeuristic], [.appSpecificRule]]
        for (index, set) in reasons.enumerated() {
            let eligibility = RescueEligibility.from(reasons: set, decision: set.isEmpty ? .tilable : .notTilable)
            #expect(eligibility == .normal)
            let frame = CGRect(x: 9000 + CGFloat(index), y: 100, width: 700, height: 500)
            let plan = WindowRescuePlanner.plan(
                candidates: [RescueCandidate(windowID: CGWindowID(index + 1), bundleID: nil, frame: frame, lastDisplayID: nil, eligibility: eligibility)],
                displays: Layouts.dellAlone)
            #expect(plan.moves.count == 1)
        }
    }

    @Test("Minimized, hidden, full screen, system panels, sheets and non-standard windows are skipped, and counted by reason")
    func skipped() {
        let cases: [(Set<ExclusionReason>, WindowTilability, RescueSkipReason)] = [
            ([.minimized], .notTilable, .minimized), ([.hiddenApp], .notTilable, .hidden),
            ([.fullscreen], .notTilable, .fullScreen), ([.systemDialog], .notTilable, .systemPanel),
            ([.floatingWindow], .notTilable, .systemPanel), ([.sheet], .notTilable, .sheet), ([.modal], .notTilable, .sheet),
            ([.unknownSubrole], .unknown, .nonStandard), ([.axUnavailable], .unknown, .notMovable),
            ([.accessRestricted], .notTilable, .notMovable)
        ]
        var candidates: [RescueCandidate] = []
        for (index, entry) in cases.enumerated() {
            candidates.append(RescueCandidate(
                windowID: CGWindowID(index + 1), bundleID: nil, frame: CGRect(x: 9000, y: 100, width: 700, height: 500),
                lastDisplayID: nil, eligibility: RescueEligibility.from(reasons: entry.0, decision: entry.1)))
        }
        let plan = WindowRescuePlanner.plan(candidates: candidates, displays: Layouts.dellAlone)
        #expect(plan.moves.isEmpty)
        #expect(plan.skipped.map(\.reason) == cases.map(\.2))
        #expect(plan.skippedCount(.systemPanel) == 2 && plan.skippedCount(.sheet) == 2 && plan.skippedCount(.minimized) == 1)
    }

    @Test("With no display at all nothing is planned and nothing crashes")
    func noDisplay() {
        let plan = WindowRescuePlanner.plan(candidates: [normal(1, CGRect(x: 0, y: 0, width: 800, height: 600))], displays: [])
        #expect(plan.moves.isEmpty && plan.skipped.count == 1)
        #expect(!WindowRescuePlanner.isLost(CGRect(x: 0, y: 0, width: 800, height: 600), on: []))
        #expect(DisplayGeometry.owner(of: CGRect(x: 0, y: 0, width: 100, height: 100), in: []) == nil)
        var memory = DisplayPlacementMemory()
        memory.record(displays: [], placements: [])
        #expect(memory.snapshots.isEmpty)
        #expect(memory.restorePlan(displays: [], windows: [.init(windowID: 1, frame: .zero, isMovable: true)]).isEmpty)
    }

    @Test("An empty frame cannot be moved")
    func emptyFrame() {
        let plan = WindowRescuePlanner.plan(candidates: [normal(1, .zero)], displays: Layouts.dellAlone)
        #expect(plan.moves.isEmpty && plan.skippedCount(.notMovable) == 1)
    }

    @Test("The write is verified, and a slow app gets one or two more tries, never more")
    func retries() {
        let target = CGRect(x: 100, y: 100, width: 800, height: 600)
        let visible = CGRect(x: 0, y: 25, width: 2560, height: 1415)
        #expect(RescueRetryPolicy.isPlaced(target, target: target, visible: visible))
        #expect(RescueRetryPolicy.isPlaced(target.offsetBy(dx: 2, dy: -3), target: target, visible: visible))
        #expect(!RescueRetryPolicy.isPlaced(CGRect(x: 9000, y: 100, width: 800, height: 600), target: target, visible: visible))
        #expect(!RescueRetryPolicy.isPlaced(nil, target: target, visible: visible))
        // An app with a minimum size that ends up elsewhere inside the visible frame is good enough
        #expect(RescueRetryPolicy.isPlaced(CGRect(x: 90, y: 90, width: 1200, height: 900), target: target, visible: visible))
        #expect(RescueRetryPolicy.shouldRetry(attempt: 1, placed: false))
        #expect(RescueRetryPolicy.shouldRetry(attempt: 2, placed: false))
        #expect(!RescueRetryPolicy.shouldRetry(attempt: 3, placed: false))
        #expect(!RescueRetryPolicy.shouldRetry(attempt: 1, placed: true))
    }

    @Test("Membership: a window whose center is on no display but overlaps one belongs to it; one with no part on a display has left")
    func membership() {
        let displays = Layouts.both(.left)
        let sliver = CGRect(x: 2550, y: 400, width: 900, height: 600)            // center at x=3000, off the Dell
        #expect(DisplayGeometry.member(of: sliver, in: displays)?.id == "dell")
        #expect(DisplayGeometry.member(of: CGRect(x: 6000, y: 6000, width: 500, height: 500), in: displays) == nil)
        #expect(DisplayGeometry.member(of: CGRect(x: -500, y: 400, width: 900, height: 600), in: displays)?.id == "builtin")
        #expect(DisplayGeometry.owner(of: sliver, in: displays)?.id == "dell")
        let beyondBoth = CGRect(x: 6000, y: 6000, width: 500, height: 500)
        #expect(DisplayGeometry.owner(of: beyondBoth, lastKnownID: "builtin", in: displays)?.id == "builtin")
        #expect(DisplayGeometry.owner(of: beyondBoth, lastKnownID: nil, in: displays)?.id == "dell")
        // The center decides while it is on a display
        let straddling = CGRect(x: -500, y: 400, width: 900, height: 600)        // center x=-50: the built-in
        #expect(DisplayGeometry.owner(of: straddling, in: displays)?.id == "builtin")
    }

    @Test("Rescue runs once per desktop after a change; a desktop visited later is looked at then")
    func ledger() {
        var ledger = RescueLedger()
        #expect(!ledger.needsRescue(desktop: "A"))                  // no display change yet: a parked window stays parked
        ledger.displayChanged()
        #expect(ledger.needsRescue(desktop: "A") && ledger.needsRescue(desktop: "B"))
        ledger.markRescued(desktop: "A")                             // A was visible during the change
        #expect(!ledger.needsRescue(desktop: "A") && ledger.needsRescue(desktop: "B"))
        ledger.markRescued(desktop: "B")                             // B, visited later
        #expect(!ledger.needsRescue(desktop: "B"))
        ledger.displayChanged()                                      // the next change opens both again
        #expect(ledger.needsRescue(desktop: "A") && ledger.needsRescue(desktop: "B"))
    }
}

// MARK: - Reconnect

@Suite("Windows go back to a display that returns")
struct PlacementRestoreTests {
    private func window(_ id: CGWindowID, _ frame: CGRect) -> DisplayPlacementMemory.LiveWindow {
        .init(windowID: id, frame: frame, isMovable: true)
    }

    /// Windows 1, 2 on the Dell and 3 on the built-in, recorded while both were connected.
    fileprivate func recorded(side: Layouts.Side = .left) -> (memory: DisplayPlacementMemory, frames: [CGWindowID: CGRect]) {
        let displays = Layouts.both(side)
        let frames: [CGWindowID: CGRect] = [
            1: CGRect(x: 100, y: 100, width: 1200, height: 800),
            2: CGRect(x: 1400, y: 300, width: 900, height: 700),
            3: Layouts.builtIn(side).visibleFrame.insetBy(dx: 40, dy: 40)
        ]
        var memory = DisplayPlacementMemory()
        memory.record(displays: displays, placements: [
            .make(windowID: 1, frame: frames[1]!, on: displays[0]),
            .make(windowID: 2, frame: frames[2]!, on: displays[0]),
            .make(windowID: 3, frame: frames[3]!, on: displays[1])
        ])
        return (memory, frames)
    }

    /// The same place after the built-in has become main (origin at its corner) and after the Dell is main again
    /// and the built-in sits to its left: macOS keeps a window's place on its display, so the point moves with it.
    private func translate(_ frame: CGRect, from: DisplayInfo, to: DisplayInfo) -> CGRect {
        frame.offsetBy(dx: to.frame.minX - from.frame.minX, dy: to.frame.minY - from.frame.minY)
    }

    @Test("Disconnect the external main display, reconnect: its windows return, the built-in's stays")
    func disconnectMainAndReconnect() {
        let (memory, frames) = recorded()
        // Dell gone: the built-in is main and the origin moved. macOS leaves the Dell's windows where they were
        // in the old coordinates; window 2 is off the new main display, window 1 still overlaps it; 3 moved with its display.
        let afterDisconnect = Layouts.builtInAlone
        let stale1 = frames[1]!, stale2 = frames[2]!
        let three = translate(frames[3]!, from: Layouts.builtIn(.left), to: afterDisconnect[0])
        let plan = WindowRescuePlanner.plan(
            candidates: [normal(1, stale1, last: "dell"), normal(2, stale2, last: "dell"), normal(3, three, last: "builtin")],
            displays: afterDisconnect)
        #expect(plan.moves.map(\.windowID) == [2])
        #expect(afterDisconnect[0].visibleFrame.contains(plan.moves[0].to))
        // Reconnect: the Dell is main again and the built-in moves back to its left; windows 1 and 2 are on the
        // built-in and travel with it. They go back to the Dell where they were.
        let back = Layouts.builtIn(.left)
        let now = [window(1, translate(stale1, from: afterDisconnect[0], to: back)),
                   window(2, translate(plan.moves[0].to, from: afterDisconnect[0], to: back)),
                   window(3, translate(three, from: afterDisconnect[0], to: back))]
        let moves = memory.restorePlan(displays: Layouts.both(.left), windows: now)
        #expect(Set(moves.map(\.windowID)) == [1, 2])
        for move in moves {
            #expect(move.displayID == "dell")
            let original = frames[move.windowID]!
            #expect(abs(move.frame.minX - original.minX) < 0.5 && abs(move.frame.minY - original.minY) < 0.5)
            #expect(abs(move.frame.width - original.width) < 0.5 && abs(move.frame.height - original.height) < 0.5)
        }
    }

    @Test("Disconnecting only the secondary display: its windows come back to it")
    func disconnectSecondary() {
        let (memory, frames) = recorded()
        let onDell = CGRect(x: 300, y: 200, width: 900, height: 700)
        let moves = memory.restorePlan(displays: Layouts.both(.left), windows: [window(1, frames[1]!), window(2, frames[2]!), window(3, onDell)])
        #expect(moves.map(\.windowID) == [3])
        #expect(moves[0].displayID == "builtin")
        #expect(Layouts.builtIn(.left).visibleFrame.contains(moves[0].frame))
    }

    @Test("A blink: displays gone and back, macOS moved a window meanwhile: every window ends where it was", arguments: Layouts.Side.allCases)
    fileprivate func blink(side: Layouts.Side) {
        let (memory, frames) = recorded(side: side)
        let displays = Layouts.both(side)
        let moved = displays[1].visibleFrame.insetBy(dx: 100, dy: 100)
        let moves = memory.restorePlan(displays: displays, windows: [window(1, moved), window(2, frames[2]!), window(3, frames[3]!)])
        #expect(moves.map(\.windowID) == [1])
        #expect(moves[0].displayID == "dell")
        #expect(abs(moves[0].frame.minX - frames[1]!.minX) < 0.5 && abs(moves[0].frame.minY - frames[1]!.minY) < 0.5)
    }

    @Test("A window that is already on its display is not touched, and a window with no memory is left to the rescue")
    func untouched() {
        let (memory, frames) = recorded()
        let moves = memory.restorePlan(displays: Layouts.both(.left),
                                       windows: [window(1, frames[1]!), window(2, frames[2]!), window(3, frames[3]!), window(99, CGRect(x: 0, y: 100, width: 500, height: 500))])
        #expect(moves.isEmpty)
    }

    @Test("An arrangement Rapto has not seen has no memory: nothing is restored")
    func unknownArrangement() {
        let (memory, frames) = recorded()
        #expect(memory.restorePlan(displays: Layouts.builtInAlone, windows: [window(1, frames[1]!)]).isEmpty)
        let withThird = Layouts.both(.left) + [Layouts.display("third", CGRect(x: 9000, y: 0, width: 800, height: 600))]
        #expect(memory.restorePlan(displays: withThird, windows: [window(1, CGRect(x: 0, y: 25, width: 100, height: 100))]).isEmpty)
    }

    @Test("The origin moving does not matter: frames are kept relative to their display")
    func originMoves() {
        let (memory, frames) = recorded()
        // The same two displays come back with the built-in as main this time: everything shifted
        let shifted = [Layouts.display("builtin", CGRect(x: 0, y: 0, width: 1512, height: 982)),
                       Layouts.display("dell", CGRect(x: 1512, y: -282, width: 2560, height: 1440))]
        let moves = memory.restorePlan(displays: shifted, windows: [window(1, CGRect(x: 100, y: 100, width: 600, height: 400))])
        #expect(moves.count == 1 && moves[0].displayID == "dell")
        #expect(abs(moves[0].frame.minX - (1512 + frames[1]!.minX)) < 0.5)
        #expect(abs(moves[0].frame.minY - (-282 + frames[1]!.minY)) < 0.5)
    }

    @Test("A display that comes back at another resolution gets the windows at the same share of the screen")
    func resolutionChange() {
        let (memory, frames) = recorded()
        let smallerDell = Layouts.display("dell", CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let displays = [smallerDell, Layouts.builtIn(.left)]
        let moves = memory.restorePlan(displays: displays, windows: [window(1, Layouts.builtIn(.left).visibleFrame.insetBy(dx: 50, dy: 50))])
        #expect(moves.count == 1)
        let share = frames[1]!.width / Layouts.dell.visibleFrame.width
        #expect(abs(moves[0].frame.width / smallerDell.visibleFrame.width - share) < 0.001)
        #expect(smallerDell.visibleFrame.contains(moves[0].frame))
    }

    @Test("Lid closed with the external display only: the built-in's windows are rescued onto it, and return when the lid opens")
    func lidClosed() {
        let (memory, frames) = recorded()
        let stale3 = frames[3]!
        let plan = WindowRescuePlanner.plan(candidates: [normal(3, stale3, last: "builtin")], displays: Layouts.dellAlone)
        #expect(plan.moves.count == 1 && plan.moves[0].displayID == "dell")
        #expect(Layouts.dell.visibleFrame.contains(plan.moves[0].to))
        let moves = memory.restorePlan(displays: Layouts.both(.left), windows: [window(3, plan.moves[0].to)])
        #expect(moves.map(\.windowID) == [3] && moves[0].displayID == "builtin")
    }

    @Test("Tile with a stack and Full keep their slot and stack order through a disconnect and reconnect")
    func stacksKeepOrder() {
        let displays = Layouts.both(.left)
        let visible = Layouts.dell.visibleFrame
        let left = CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height)
        let topRight = CGRect(x: visible.midX, y: visible.minY, width: visible.width / 2, height: visible.height / 2)
        let bottomRight = CGRect(x: visible.midX, y: visible.midY, width: visible.width / 2, height: visible.height / 2)
        var placements: [WindowPlacement] = [
            .make(windowID: 10, frame: left, on: displays[0], slotIndex: 0, stackIndex: 0),
            .make(windowID: 20, frame: topRight, on: displays[0], slotIndex: 1, stackIndex: 0)
        ]
        for (stack, id) in [CGWindowID(30), 31, 32].enumerated() {
            placements.append(.make(windowID: id, frame: bottomRight, on: displays[0], slotIndex: 2, stackIndex: stack))
        }
        let full = Layouts.builtIn(.left).visibleFrame
        for (stack, id) in [CGWindowID(40), 41, 42, 43].enumerated() {
            placements.append(.make(windowID: id, frame: full, on: displays[1], slotIndex: 0, stackIndex: stack))
        }
        var memory = DisplayPlacementMemory()
        memory.record(displays: displays, placements: placements)

        // Everything ended up on the built-in, in one pile
        let pile = Layouts.builtIn(.left).visibleFrame.insetBy(dx: 60, dy: 60)
        let live = [10, 20, 30, 31, 32].map { window(CGWindowID($0), pile) }
        let moves = memory.restorePlan(displays: displays, windows: live)
        #expect(moves.count == 5 && moves.allSatisfy { $0.displayID == "dell" })
        #expect(moves.map(\.slotIndex) == [0, 1, 2, 2, 2])
        // The stack is written back to front so the front window stays in front
        #expect(moves.filter { $0.slotIndex == 2 }.map(\.windowID) == [32, 31, 30])
        #expect(moves.filter { $0.slotIndex == 2 }.map(\.stackIndex) == [2, 1, 0])
        #expect(Set(moves.filter { $0.slotIndex == 2 }.map { "\($0.frame)" }).count == 1)
        // The order the Auto Tiling service restores Tile and Full from is the same list
        let remembered: [[CGWindowID]] = [[10], [20], [30, 31, 32]]
        #expect(AutoTilingService.restoredTileSlots(remembered: remembered, current: [32, 31, 30, 20, 10], slotCount: 3) == remembered)
        #expect(AutoTilingService.fullStackOrder(tileSlots: [[40, 41, 42, 43]], focused: nil, current: [43, 42, 41, 40]) == [40, 41, 42, 43])
    }

    @Test("Windows that were closed are forgotten, and only four arrangements are kept")
    func pruneAndLimit() {
        var (memory, _) = recorded()
        memory.prune(keeping: [1, 3])
        #expect(Set(memory.placements(for: Layouts.both(.left)).keys) == [1, 3])
        for index in 0..<6 {
            let displays = [Layouts.display("d\(index)", CGRect(x: 0, y: 0, width: 1000, height: 800))]
            memory.record(displays: displays, placements: [.make(windowID: 1, frame: CGRect(x: 0, y: 25, width: 100, height: 100), on: displays[0])])
        }
        #expect(memory.snapshots.count == DisplayPlacementMemory.maxArrangements)
    }

    @Test("A window sent to the other display by shortcut stays there when the first display is disconnected and returns")
    func moveThenDisconnect() {
        let displays = Layouts.both(.left)
        let start = CGRect(x: 300, y: 200, width: 900, height: 700)
        let target = OtherDisplayMove.targetFrame(window: start, source: displays[0], target: displays[1], origin: nil)
        var memory = DisplayPlacementMemory()
        memory.record(displays: displays, placements: [.make(windowID: 1, frame: target, on: displays[1])])
        // The Dell is disconnected: the shortcut does nothing with one display
        #expect(!OtherDisplayMove.isPossible(displayCount: 1, isNativeFullScreen: false))
        // The Dell returns: the window is not pulled back to it
        #expect(memory.restorePlan(displays: displays, windows: [window(1, target)]).isEmpty)
        // The way back of the move belongs to the pair of displays it was made for
        let origin = OtherDisplayMove.Origin(fromDisplayID: "dell", toDisplayID: "builtin", frame: start)
        let third = Layouts.display("third", CGRect(x: 5000, y: 0, width: 1920, height: 1080))
        let toThird = OtherDisplayMove.targetFrame(window: target, source: displays[1], target: third, origin: origin)
        #expect(toThird == DisplayGeometry.relativeFrame(target, from: displays[1].visibleFrame, to: third.visibleFrame))
    }
}
