//
//  SuperSpaceTests.swift
//  RaptoTests
//
//  Super Space's own rules: Tile stacks extra windows in the last slot, the default
//  shortcuts, and the animated desktop switch.
//

import Testing
import Foundation
import CoreGraphics
@testable import Rapto

@Suite("Super Space")
struct SuperSpaceTests {

    private func window(_ id: CGWindowID) -> WindowInfo {
        WindowInfo(
            windowID: id, ownerPID: pid_t(100 + id), title: "W\(id)", ownerName: "App\(id)",
            bundleIdentifier: "com.test.app\(id)", frame: CGRect(x: 0, y: 0, width: 800, height: 600)
        )
    }

    @Test("Tile: windows past the third join the bottom right slot, in order")
    func overflowStacksInLastSlot() {
        let windows = (1...5).map { window(CGWindowID($0)) }
        let slots = AutoTilingService.fillSlotsStackingInLast(windows, slotCount: 3)
        #expect(slots.map { $0.map(\.windowID) } == [[1], [2], [3, 4, 5]])
    }

    @Test("Full: every window is stacked in the one slot")
    func fullStacksEverything() {
        let windows = (1...4).map { window(CGWindowID($0)) }
        let slots = AutoTilingService.fillSlotsStackingInLast(windows, slotCount: 1)
        #expect(slots.map { $0.map(\.windowID) } == [[1, 2, 3, 4]])
    }

    @Test("Fewer windows than slots leave the last slots empty")
    func fewerWindowsThanSlots() {
        let slots = AutoTilingService.fillSlotsStackingInLast([window(1)], slotCount: 3)
        #expect(slots.map(\.count) == [1, 0, 0])
        #expect(AutoTilingService.fillSlotsStackingInLast([window(1)], slotCount: 0).isEmpty)
    }

    @Test("Tile opens at most three slots: Full, halves, then 1 + 2")
    func tileTemplates() {
        let preferences = AutoTilingPreferences.default
        #expect(preferences.maxWindows == SuperLayout.tileSlots)
        #expect(preferences.templateFor1Window == PredefinedTemplates.full.id)
        #expect(preferences.templateFor2Windows == PredefinedTemplates.halvesVertical.id)
        #expect(preferences.templateFor3Windows == PredefinedTemplates.onePlusTwoLeft.id)
        #expect(SuperLayout.full.maxWindows == 1)
    }

    @Test("Full survives the engine's window limit: one slot, the full screen template")
    func fullLimitIsOne() {
        let preferences = AutoTilingPreferences.default
        #expect(preferences.effectiveWindowCount(for: 5, maxWindows: SuperLayout.full.maxWindows) == 1)
        #expect(preferences.templateID(for: preferences.effectiveWindowCount(for: 5, maxWindows: 1)) == PredefinedTemplates.full.id)
        #expect(preferences.effectiveWindowCount(for: 5, maxWindows: SuperLayout.tile.maxWindows) == 3)
        #expect(preferences.effectiveWindowCount(for: 1) == 1)
    }

    @Test("Default shortcuts: focus, swap, layout, stack, pause and desktops, each key used once")
    func defaultShortcuts() {
        let bindings = HotkeyPreset.superSpace.bindings
        let opt = UInt32(0x0800), optShift = UInt32(0x0800 | 0x0200), ctrlShift = UInt32(0x1000 | 0x0200)
        #expect(bindings[.focusUp] == HotkeyBinding(keyCode: 0x20, modifiers: optShift))
        #expect(bindings[.focusLeft] == HotkeyBinding(keyCode: 0x04, modifiers: optShift))
        #expect(bindings[.swapDown] == HotkeyBinding(keyCode: 0x26, modifiers: ctrlShift))
        #expect(bindings[.toggleLayout] == HotkeyBinding(keyCode: 0x03, modifiers: opt))
        #expect(bindings[.cycleSuperLayout] == HotkeyBinding(keyCode: 0x03, modifiers: optShift))
        #expect(bindings[.cycleGroupForward] == HotkeyBinding(keyCode: 0x30, modifiers: opt))
        #expect(bindings[.cycleGroupBackward] == HotkeyBinding(keyCode: 0x30, modifiers: optShift))
        #expect(bindings[.togglePause] == HotkeyBinding(keyCode: 0x23, modifiers: optShift))
        // Option+W (the window switcher) has no default any more
        #expect(bindings[.openWindowSwitcher] == nil)
        #expect(!bindings.values.contains(HotkeyBinding(keyCode: 0x0D, modifiers: opt)))
        #expect(HotkeyAction.switchToDesktopNumbered.allSatisfy { bindings[$0] != nil })
        #expect(bindings[.moveLeft] == nil && bindings[.openWindowFlow] == nil && bindings[.resizeGrowWidth] == nil)
        #expect(Set(bindings.values).count == bindings.count)
    }

    @Test("Layout cycle goes Tile, Full, Off, then Tile again")
    func layoutCycleOrder() {
        #expect(SuperLayout.next(after: .tile) == .full)
        #expect(SuperLayout.next(after: .full) == nil)
        #expect(SuperLayout.next(after: nil) == .tile)
        // Three presses bring a desktop back to where it started
        #expect(SuperLayout.next(after: SuperLayout.next(after: SuperLayout.next(after: .tile))) == .tile)
    }

    @Test("Desktop animation: off switches at once, the speeds release slower and slower")
    func animationVelocities() {
        #expect(DesktopSwitchAnimation.off.releaseVelocity == nil)
        let speeds = [DesktopSwitchAnimation.fast, .normal, .slow].compactMap(\.releaseVelocity)
        #expect(speeds.count == 3 && speeds == speeds.sorted(by: >))
    }

    @Test("A flick is a touch, a move and a release at the chosen velocity", arguments: [false, true])
    func flick(modern: Bool) {
        var events: [CGEvent] = []
        let point = CGPoint(x: 100, y: 200)
        DockSpaceSwipe.sendFlick(
            towardHigherIndex: true, count: 2, at: point, modern: modern, velocity: 10,
            emit: { events.append($0) }, sleep: { _ in }
        )
        let swipes = events.filter { $0.getIntegerValueField(CGEventField(rawValue: 55)!) == 30 }
        let phases = swipes.map { $0.getIntegerValueField(CGEventField(rawValue: 132)!) }
        #expect(phases == [1, 2, 4, 1, 2, 4])
        #expect(events.count == swipes.count * 2)
        #expect(events.allSatisfy { $0.location == point })
        let released = abs(swipes[2].getDoubleValueField(CGEventField(rawValue: 129)!))
        #expect(abs(released - 10) < 0.01)
    }

    @Test("Several desktops wait for each slide before the next flick")
    func flickJump() {
        var slept: TimeInterval = 0
        DockSpaceSwipe.sendFlick(
            towardHigherIndex: false, count: 3, at: nil, modern: false, velocity: 4,
            emit: { _ in }, sleep: { slept += $0 }
        )
        #expect(slept >= 2 * 0.25)
    }
}
