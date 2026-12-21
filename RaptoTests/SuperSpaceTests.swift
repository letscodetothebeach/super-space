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

    @Test("Default shortcuts: focus, swap, layout, inspector and desktops, each key used once")
    func defaultShortcuts() {
        let bindings = HotkeyPreset.superSpace.bindings
        let optShift = UInt32(0x0800 | 0x0200), ctrlShift = UInt32(0x1000 | 0x0200)
        #expect(bindings[.focusUp] == HotkeyBinding(keyCode: 0x20, modifiers: optShift))
        #expect(bindings[.focusLeft] == HotkeyBinding(keyCode: 0x04, modifiers: optShift))
        #expect(bindings[.swapDown] == HotkeyBinding(keyCode: 0x26, modifiers: ctrlShift))
        #expect(bindings[.toggleLayout] == HotkeyBinding(keyCode: 0x03, modifiers: 0x0800))
        #expect(bindings[.openWindowSwitcher] == HotkeyBinding(keyCode: 0x0D, modifiers: 0x0800))
        #expect(HotkeyAction.switchToDesktopNumbered.allSatisfy { bindings[$0] != nil })
        #expect(bindings[.moveLeft] == nil && bindings[.openWindowFlow] == nil && bindings[.resizeGrowWidth] == nil)
        #expect(Set(bindings.values).count == bindings.count)
    }

    @Test("Desktop animation: off switches at once, the speeds grow slower")
    func animationDurations() {
        #expect(DesktopSwitchAnimation.off.duration == nil)
        let speeds = [DesktopSwitchAnimation.fast, .normal, .slow].compactMap(\.duration)
        #expect(speeds.count == 3 && speeds == speeds.sorted())
    }

    @Test("An animated swipe steps the progress up to a whole desktop and ends there", arguments: [false, true])
    func animatedSwipe(modern: Bool) {
        var events: [CGEvent] = []
        var slept: TimeInterval = 0
        let point = CGPoint(x: 100, y: 200)
        DockSpaceSwipe.sendAnimated(
            towardHigherIndex: true, count: 1, at: point, modern: modern, duration: 0.24,
            emit: { events.append($0) }, sleep: { slept += $0 }
        )
        let swipes = events.filter { $0.getIntegerValueField(CGEventField(rawValue: 55)!) == 30 }
        let progress = swipes.map { $0.getDoubleValueField(CGEventField(rawValue: 124)!) }
        // began, the steps, ended; each with its companion event
        #expect(events.count == swipes.count * 2)
        #expect(swipes.count >= 6)
        #expect(events.allSatisfy { $0.location == point })
        if modern {
            // macOS 27 reads the progress back from the trackpad payload; the macOS 26 event does not keep it in memory.
            let magnitudes = progress.map(abs)
            #expect(magnitudes == magnitudes.sorted())
            #expect(abs((magnitudes.last ?? 0) - 1) < 0.001)
        }
        #expect(abs(slept - 0.24) < 0.01)
    }

    @Test("Several desktops at once keep about the same total time")
    func animatedJump() {
        var slept: TimeInterval = 0
        DockSpaceSwipe.sendAnimated(
            towardHigherIndex: false, count: 3, at: nil, modern: false, duration: 0.45,
            emit: { _ in }, sleep: { slept += $0 }
        )
        #expect(slept < 0.45 + 0.2)
    }
}
