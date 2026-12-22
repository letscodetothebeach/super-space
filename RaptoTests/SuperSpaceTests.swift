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

@Suite("Super Space menu bar item")
struct SuperSpaceMenuBarLabelTests {

    @Test("Tile and Full show their symbol and the desktop number")
    func layoutAndNumber() {
        #expect(MenuBarLabelContent.make(hasAccessibility: true, isPaused: false, layout: .tile, desktopNumber: 2)
            == MenuBarLabelContent(symbol: "rectangle.split.1x2", text: "2"))
        #expect(MenuBarLabelContent.make(hasAccessibility: true, isPaused: false, layout: .full, desktopNumber: 4)
            == MenuBarLabelContent(symbol: "rectangle.inset.filled", text: "4"))
    }

    @Test("Off shows the dashed symbol; a missing desktop number leaves the text empty")
    func offAndNoNumber() {
        #expect(MenuBarLabelContent.make(hasAccessibility: true, isPaused: false, layout: nil, desktopNumber: 1)
            == MenuBarLabelContent(symbol: "rectangle.dashed", text: "1"))
        #expect(MenuBarLabelContent.make(hasAccessibility: true, isPaused: false, layout: .tile, desktopNumber: nil)
            == MenuBarLabelContent(symbol: "rectangle.split.1x2", text: ""))
    }

    @Test("Paused replaces the layout with the pause icon and no number")
    func paused() {
        #expect(MenuBarLabelContent.make(hasAccessibility: true, isPaused: true, layout: .full, desktopNumber: 3)
            == MenuBarLabelContent(symbol: "pause.rectangle", text: ""))
    }

    @Test("Without window access the warning wins over pause and layout")
    func noPermission() {
        #expect(MenuBarLabelContent.make(hasAccessibility: false, isPaused: false, layout: .tile, desktopNumber: 2)
            == MenuBarLabelContent(symbol: "exclamationmark.triangle.fill", text: ""))
        #expect(MenuBarLabelContent.make(hasAccessibility: false, isPaused: true, layout: nil, desktopNumber: 2)
            == MenuBarLabelContent(symbol: "exclamationmark.triangle.fill", text: ""))
    }
}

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

    @Test("Fast drags most of the way, then lets go where the drag ended", arguments: [false, true])
    func fastDrag(modern: Bool) {
        var events: [CGEvent] = []
        DockSpaceSwipe.sendFlick(
            towardHigherIndex: true, count: 1, at: nil, modern: modern, velocity: 40,
            dragFraction: 0.75, dragTime: 0.05, emit: { events.append($0) }, sleep: { _ in }
        )
        let swipes = events.filter { $0.getIntegerValueField(CGEventField(rawValue: 55)!) == 30 }
        let phases = swipes.map { $0.getIntegerValueField(CGEventField(rawValue: 132)!) }
        #expect(phases.first == 1 && phases.last == 4 && phases.dropFirst().dropLast().allSatisfy { $0 == 2 })
        #expect(swipes.count >= 6)
        if modern {
            // Read back from the trackpad payload; the macOS 26 event does not keep it in memory.
            let progress = swipes.map { abs($0.getDoubleValueField(CGEventField(rawValue: 124)!)) }
            #expect(progress == progress.sorted())
            #expect(abs((progress.last ?? 0) - 0.75) < 0.001)
        }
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

    // MARK: Tile memory

    private func restore(_ remembered: [[CGWindowID]], _ current: [CGWindowID]) -> [[CGWindowID]] {
        AutoTilingService.restoredTileSlots(
            remembered: remembered, current: current, slotCount: min(current.count, SuperLayout.tileSlots)
        )
    }

    @Test("Back to Tile: the same windows go back to their slots and stack positions")
    func tileMemorySameWindows() {
        let remembered: [[CGWindowID]] = [[3], [1], [5, 2, 4]]
        #expect(restore(remembered, [5, 4, 3, 2, 1]) == remembered)
    }

    @Test("Back to Tile: a closed window's slot takes the next window from the stack")
    func tileMemoryOneClosed() {
        #expect(restore([[3], [1], [5, 2, 4]], [5, 4, 3, 2]) == [[3], [4], [5, 2]])
        #expect(restore([[3], [1], [2]], [3, 2]) == [[3], [2]])
    }

    @Test("Back to Tile: a window opened meanwhile fills an empty slot, else joins the last stack")
    func tileMemoryNewWindow() {
        #expect(restore([[3], [1]], [9, 3, 1]) == [[3], [1], [9]])
        #expect(restore([[3], [1], [2]], [9, 3, 2, 1]) == [[3], [1], [2, 9]])
    }

    @Test("Back to Tile: an emptied slot takes the newest window that has no place")
    func tileMemorySlotEmptied() {
        #expect(restore([[3], [1], [2]], [9, 8, 3, 2]) == [[3], [9], [2, 8]])
        #expect(restore([[3], [1], [2]], [9, 2]) == [[9], [2]])
    }

    @Test("Back to Tile: more windows than slots stack in the bottom right slot")
    func tileMemoryMoreWindowsThanSlots() {
        let slots = restore([[1], [2], [3, 4]], [9, 8, 4, 3, 2, 1])
        #expect(slots == [[1], [2], [3, 4, 9, 8]])
    }

    @Test("Back to Tile: a stack in any slot goes back as it was")
    func tileMemoryKeepsStacksInAnySlot() {
        #expect(restore([[1, 5], [2, 6], [3, 4]], [6, 5, 4, 3, 2, 1]) == [[1, 5], [2, 6], [3, 4]])
        #expect(restore([[1, 5, 7], [2], [3]], [7, 5, 3, 2, 1]) == [[1, 5, 7], [2], [3]])
        // A window closed from a stack in slot 1 leaves that stack smaller
        #expect(restore([[1, 5, 7], [2], [3]], [5, 3, 2, 1]) == [[1, 5], [2], [3]])
    }

    @Test("Back to Tile: a new window still joins the last stack, not an earlier one")
    func tileMemoryNewWindowJoinsLast() {
        #expect(restore([[1, 5], [2], [3]], [9, 5, 3, 2, 1]) == [[1, 5], [2], [3, 9]])
    }

    @Test("Back to Tile: a slot emptied by closed windows takes the back of the largest stack")
    func tileMemoryRefillFromLargestStack() {
        #expect(restore([[1], [2, 6], [3, 4, 5]], [6, 5, 4, 3, 2]) == [[5], [2, 6], [3, 4]])
        #expect(restore([[1], [2, 6], [3, 4]], [6, 4, 3, 2]) == [[4], [2, 6], [3]])
        #expect(restore([[1], [2, 6, 7], [3, 4]], [7, 6, 4, 3, 2]) == [[7], [2, 6], [3, 4]])
    }

    // MARK: Merge drop

    private func merge(_ slots: [[CGWindowID]], _ id: CGWindowID, into target: Int) -> [[CGWindowID]]? {
        WindowLayoutManager.mergedSlots(slots, moving: id, intoSlot: target)
    }

    @Test("A drop on slot 1, 2 or 3 puts the window in front of that stack")
    func mergeIntoAnySlot() {
        #expect(merge([[1, 6], [2], [3, 4]], 6, into: 1) == [[1], [6, 2], [3, 4]])
        #expect(merge([[1, 6], [2], [3, 4]], 4, into: 0) == [[4, 1, 6], [2], [3]])
        #expect(merge([[1], [2, 6], [3, 4]], 3, into: 0) == [[3, 1], [2, 6], [4]])
        #expect(merge([[1, 6], [2], [3, 4]], 2, into: 2) == [[1, 6], [4], [2, 3]])
        #expect(merge([[1, 6], [7, 2], [3]], 3, into: 1) == [[1, 6], [3, 7], [2]])
    }

    @Test("A source left empty takes the back of the largest stack, the last on a tie")
    func mergeRefillsSource() {
        // The two stacks tie, so the last slot gives its back window
        #expect(merge([[1], [2], [3, 4]], 1, into: 1) == [[4], [1, 2], [3]])
        // The largest stack is not the last one
        #expect(merge([[1], [2, 5, 6, 7], [3, 4]], 1, into: 2) == [[7], [2, 5, 6], [1, 3, 4]])
        // One window per slot: the merged stack gives its back window away, so it ends as a swap
        #expect(merge([[1], [2], [3]], 1, into: 1) == [[2], [1], [3]])
    }

    @Test("Every slot is filled whenever there are enough windows")
    func mergeNeverLeavesAnEmptySlotBesideAStack() {
        for target in 0..<3 {
            for id: CGWindowID in 1...5 {
                guard let result = merge([[1], [2], [3, 4, 5]], id, into: target) else { continue }
                #expect(result.allSatisfy { !$0.isEmpty })
                #expect(result.flatMap { $0 }.sorted() == [1, 2, 3, 4, 5])
            }
        }
    }

    @Test("A drop on the window's own slot, or on nothing, changes nothing")
    func mergeOnOwnSlot() {
        let slots: [[CGWindowID]] = [[1], [2, 5], [3, 4]]
        #expect(merge(slots, 5, into: 1) == nil)
        #expect(merge(slots, 1, into: 0) == nil)
        #expect(merge(slots, 9, into: 0) == nil)
        #expect(merge(slots, 1, into: 3) == nil)
    }

    @Test("Refilling takes nothing from slots that hold one window")
    func refillNeedsAStack() {
        var slots: [[CGWindowID]] = [[], [1]]
        WindowLayoutManager.refillEmptySlots(&slots)
        #expect(slots == [[], [1]])
    }

    @Test("Full stacks the focused window first, then the Tile order")
    func fullStackOrder() {
        let tile: [[CGWindowID]] = [[3], [1], [5, 2]]
        #expect(AutoTilingService.fullStackOrder(tileSlots: tile, focused: 2, current: [9, 5, 3, 2, 1])
            == [2, 3, 1, 5, 9])
        #expect(AutoTilingService.fullStackOrder(tileSlots: tile, focused: nil, current: [5, 3, 1])
            == [3, 1, 5])
    }

    @Test("Toggling Full and Tile again and again keeps the same arrangement")
    func repeatedTogglesAreStable() {
        let current: [CGWindowID] = [6, 5, 4, 3, 2, 1]
        var memory: [[CGWindowID]] = [[4], [1], [6, 2, 3, 5]]
        var fullStacks: [[CGWindowID]] = []
        for _ in 0..<5 {
            let full = AutoTilingService.fullStackOrder(tileSlots: memory, focused: 1, current: current)
            fullStacks.append(full)
            // Full -> Tile, then the next leave remembers what was laid out
            let tile = restore(memory, full.sorted(by: >))
            #expect(tile == [[4], [1], [6, 2, 3, 5]])
            memory = tile
        }
        #expect(fullStacks.allSatisfy { $0 == fullStacks[0] })
        #expect(fullStacks.first == [1, 4, 6, 2, 3, 5])
    }
}

@Suite("Apps page lists")
struct SuperSpaceAppListsTests {

    @Test("Adding keeps the order, skips apps already listed and repeats in the input")
    func additionsDedupe() {
        let existing: Set<String> = ["com.apple.Spotlight"]
        let added = SuperSpaceAppLists.additions(
            ["com.a", "com.apple.Spotlight", "com.b", "com.a", "com.c"], to: existing
        )
        #expect(added == ["com.a", "com.b", "com.c"])
    }

    @Test("Blank identifiers are dropped and surrounding spaces removed")
    func additionsTrim() {
        let added = SuperSpaceAppLists.additions(["  com.a \n", "", "   ", "com.a"], to: [])
        #expect(added == ["com.a"])
    }

    @Test("Adding one app that is already listed adds nothing")
    func addingExistingIsNoOp() {
        #expect(SuperSpaceAppLists.additions(["com.a"], to: ["com.a"]).isEmpty)
        #expect(SuperSpaceAppLists.additions(["com.a"], to: []) == ["com.a"])
    }

    @Test("Copying from Rapto adds its apps to both lists and leaves the current apps in place")
    func importMergesWithoutRemoving() {
        let current: Set<String> = ["com.apple.systempreferences", "com.current"]
        let rapto = SuperSpaceAppLists.Lists(
            neverTile: ["com.apple.systempreferences", "com.zen", "com.zen"],
            shortcutsOff: ["com.terminal"]
        )
        let neverTile = SuperSpaceAppLists.additions(rapto.neverTile, to: current)
        let shortcutsOff = SuperSpaceAppLists.additions(rapto.shortcutsOff, to: [])
        #expect(neverTile == ["com.zen"])
        #expect(shortcutsOff == ["com.terminal"])
        #expect(current.union(neverTile) == ["com.apple.systempreferences", "com.current", "com.zen"])
    }

    @Test("Rapto's lists are read from the stored keys; missing keys are empty lists")
    func readsRaptoKeys() {
        let store = TestDefaults(prefix: "superspace-apps")
        defer { store.remove() }

        #expect(SuperSpaceAppLists.lists(in: store.defaults).isEmpty)
        #expect(SuperSpaceAppLists.lists(in: nil) == .empty)

        store.defaults.set(["com.zen"], forKey: SuperSpaceAppLists.neverTileKey)
        store.defaults.set(["com.terminal", "com.vim"], forKey: SuperSpaceAppLists.shortcutsOffKey)
        let lists = SuperSpaceAppLists.lists(in: store.defaults)
        #expect(lists == SuperSpaceAppLists.Lists(neverTile: ["com.zen"], shortcutsOff: ["com.terminal", "com.vim"]))
        #expect(!lists.isEmpty)
    }
}
