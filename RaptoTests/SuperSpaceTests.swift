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

@Suite("Stack Bar")
struct StackBarTests {
    private let slot = CGRect(x: 100, y: 40, width: 800, height: 600)
    private let screenHeight: CGFloat = 1080
    private let margin = GroupIndicatorGeometry.slotMargin

    private func frame(_ position: GroupIndicatorPosition, count: Int = 3, size: GroupIndicatorSize = .medium, in slot: CGRect? = nil) -> CGRect {
        GroupIndicatorGeometry.frame(
            forSlotCG: slot ?? self.slot,
            primaryScreenHeight: screenHeight,
            windowCount: count,
            size: size,
            position: position
        )
    }

    /// The frame in CG coordinates (top-left origin), to compare with the slot directly.
    private func cgFrame(_ position: GroupIndicatorPosition, count: Int = 3, size: GroupIndicatorSize = .medium, in slot: CGRect? = nil) -> CGRect {
        let appKit = frame(position, count: count, size: size, in: slot)
        return CGRect(x: appKit.minX, y: screenHeight - appKit.maxY, width: appKit.width, height: appKit.height)
    }

    @Test("All eight positions sit inside the window frame, inset by the margin")
    func eightPositions() {
        let horizontal = GroupIndicatorGeometry.badgeSize(windowCount: 3, size: .medium, orientation: .horizontal)
        let vertical = GroupIndicatorGeometry.badgeSize(windowCount: 3, size: .medium, orientation: .vertical)

        let topLeft = cgFrame(.topLeft)
        #expect(topLeft.size == horizontal)
        #expect(topLeft.minX == slot.minX + margin && topLeft.minY == slot.minY + margin)

        let top = cgFrame(.top)
        #expect(top.size == horizontal)
        #expect(abs(top.midX - slot.midX) <= 1 && top.minY == slot.minY + margin)

        let topRight = cgFrame(.topRight)
        #expect(topRight.maxX == slot.maxX - margin && topRight.minY == slot.minY + margin)

        let left = cgFrame(.left)
        #expect(left.size == vertical)
        #expect(left.minX == slot.minX + margin && abs(left.midY - slot.midY) <= 1)

        let right = cgFrame(.right)
        #expect(right.size == vertical)
        #expect(right.maxX == slot.maxX - margin && abs(right.midY - slot.midY) <= 1)

        let bottomLeft = cgFrame(.bottomLeft)
        #expect(bottomLeft.minX == slot.minX + margin && bottomLeft.maxY == slot.maxY - margin)

        let bottom = cgFrame(.bottom)
        #expect(bottom.size == horizontal)
        #expect(abs(bottom.midX - slot.midX) <= 1 && bottom.maxY == slot.maxY - margin)

        let bottomRight = cgFrame(.bottomRight)
        #expect(bottomRight.maxX == slot.maxX - margin && bottomRight.maxY == slot.maxY - margin)

        for position in GroupIndicatorPosition.allCases {
            let inner = slot.insetBy(dx: margin, dy: margin)
            #expect(inner.contains(cgFrame(position)), "\(position) leaves the window")
        }
    }

    @Test("Vertical positions are vertical and the others horizontal")
    func orientationFollowsEdge() {
        for position in GroupIndicatorPosition.allCases {
            let expected: GroupIndicatorOrientation = (position == .left || position == .right) ? .vertical : .horizontal
            #expect(position.orientation == expected)
        }
    }

    @Test("A bar longer than the window edge sticks to the leading margin")
    func tooLongForTheEdge() {
        let short = CGRect(x: 0, y: 100, width: 600, height: 120)
        let left = cgFrame(.left, count: 6, size: .large, in: short)
        #expect(left.minY == short.minY + margin)
        let narrow = CGRect(x: 0, y: 100, width: 150, height: 400)
        let top = cgFrame(.top, count: 6, size: .large, in: narrow)
        #expect(top.minX == narrow.minX + margin)
    }

    @Test("Old stored Left and Right still read: top corners for a horizontal bar, side edges for a vertical one")
    func oldValuesDecode() {
        #expect(GroupIndicatorPosition(rawValue: "Left") == .left)
        #expect(GroupIndicatorPosition(rawValue: "Right") == .right)

        #expect(GroupIndicatorPosition.migrated(position: "Left", orientation: "Horizontal") == .topLeft)
        #expect(GroupIndicatorPosition.migrated(position: "Right", orientation: "Horizontal") == .topRight)
        #expect(GroupIndicatorPosition.migrated(position: "Left", orientation: "Vertical") == .left)
        #expect(GroupIndicatorPosition.migrated(position: "Right", orientation: "Vertical") == .right)
        // Without a stored orientation (already migrated) the value is kept.
        #expect(GroupIndicatorPosition.migrated(position: "Left", orientation: nil) == .left)
        #expect(GroupIndicatorPosition.migrated(position: "BottomRight", orientation: "Horizontal") == .bottomRight)
        #expect(GroupIndicatorPosition.migrated(position: "Nonsense", orientation: nil) == nil)
    }

    @Test("Every position round-trips through its stored value")
    func rawValuesRoundTrip() {
        let raws = GroupIndicatorPosition.allCases.map(\.rawValue)
        #expect(Set(raws).count == 8)
        for position in GroupIndicatorPosition.allCases {
            #expect(GroupIndicatorPosition(rawValue: position.rawValue) == position)
        }
    }

    @Test("Auto-hide: a collapsed bar opens once the pointer has stayed on it past the short fly-by delay")
    func autoHideExpandsAfterDelay() {
        var state = GroupIndicatorAutoHide()
        #expect(state.phase == .collapsed)
        #expect(state.update(pointerInside: false, now: 0) == .collapsed)
        #expect(state.update(pointerInside: true, now: 1) == .collapsed)
        #expect(state.update(pointerInside: true, now: 1 + GroupIndicatorAutoHide.expandDelay - 0.02) == .collapsed)
        #expect(state.update(pointerInside: true, now: 1 + GroupIndicatorAutoHide.expandDelay + 0.01) == .expanded)
    }

    @Test("Auto-hide: passing over the mini bar without resting does not open it")
    func autoHideIgnoresFlyBy() {
        var state = GroupIndicatorAutoHide()
        state.update(pointerInside: true, now: 10)
        state.update(pointerInside: false, now: 10.03)
        // Back in: the wait starts again from the new entry.
        state.update(pointerInside: true, now: 10.04)
        #expect(state.update(pointerInside: true, now: 10.07) == .collapsed)
        #expect(state.update(pointerInside: true, now: 10.04 + GroupIndicatorAutoHide.expandDelay + 0.01) == .expanded)
    }

    @Test("Auto-hide: an open bar closes shortly after the pointer leaves, and stays open if it comes back")
    func autoHideCollapsesAfterDelay() {
        var state = GroupIndicatorAutoHide()
        state.update(pointerInside: true, now: 0)
        #expect(state.update(pointerInside: true, now: 1) == .expanded)
        #expect(state.update(pointerInside: false, now: 2) == .expanded)
        #expect(state.update(pointerInside: false, now: 2 + GroupIndicatorAutoHide.collapseDelay - 0.05) == .expanded)
        // The pointer returns in time: the countdown is cancelled.
        #expect(state.update(pointerInside: true, now: 2.2) == .expanded)
        #expect(state.update(pointerInside: false, now: 2.4) == .expanded)
        #expect(state.update(pointerInside: false, now: 2.4 + GroupIndicatorAutoHide.collapseDelay + 0.01) == .collapsed)
    }

    @Test("Auto-hide: a cycling key press opens the bar, holds it, and it closes after the last press")
    func autoHideRevealForCycle() {
        var state = GroupIndicatorAutoHide()
        state.reveal(now: 5)
        #expect(state.phase == .expanded)
        // Longer than the close delay, still held open for the new front icon to be seen
        #expect(state.update(pointerInside: false, now: 5 + GroupIndicatorAutoHide.collapseDelay + 0.3) == .expanded)
        // A second press restarts the hold.
        state.reveal(now: 6)
        #expect(state.update(pointerInside: false, now: 6 + GroupIndicatorAutoHide.revealHold - 0.1) == .expanded)
        #expect(state.update(pointerInside: false, now: 6 + GroupIndicatorAutoHide.revealHold + 0.01) == .collapsed)
    }

    @Test("Auto-hide says when to look again, so no polling timer is needed")
    func autoHideNextCheck() {
        var state = GroupIndicatorAutoHide()
        #expect(state.nextCheck(now: 0) == nil)
        state.update(pointerInside: true, now: 1)
        #expect(state.nextCheck(now: 1) == GroupIndicatorAutoHide.expandDelay)
        let partway = state.nextCheck(now: 1.02) ?? -1
        #expect(abs(partway - (GroupIndicatorAutoHide.expandDelay - 0.02)) < 0.0001)
        state.update(pointerInside: true, now: 1.1)
        #expect(state.phase == .expanded)
        #expect(state.nextCheck(now: 1.1) == nil)
        state.update(pointerInside: false, now: 2)
        #expect(state.nextCheck(now: 2) == GroupIndicatorAutoHide.collapseDelay)
        state.update(pointerInside: false, now: 2.3)
        #expect(state.phase == .collapsed)
        #expect(state.nextCheck(now: 2.3) == nil)

        // A revealed bar waits out the hold, not only the close delay
        var revealed = GroupIndicatorAutoHide()
        revealed.reveal(now: 10)
        let hold = revealed.nextCheck(now: 10) ?? 0
        #expect(abs(hold - GroupIndicatorAutoHide.revealHold) < 0.0001)
    }

    @Test("Auto-hide opens almost at once and closes in a quarter second, like the Dock")
    func autoHideDelays() {
        #expect((0...0.08).contains(GroupIndicatorAutoHide.expandDelay))
        #expect((0.2...0.3).contains(GroupIndicatorAutoHide.collapseDelay))
    }

    @Test("The mini bar is thin, grows with the window count and stays inside the full bar at every position")
    func miniBarGeometry() {
        for position in GroupIndicatorPosition.allCases {
            let full = cgFrame(position)
            let mini = GroupIndicatorGeometry.frame(
                forSlotCG: slot, primaryScreenHeight: screenHeight, windowCount: 3,
                size: .medium, position: position, collapsed: true
            )
            let miniCG = CGRect(x: mini.minX, y: screenHeight - mini.maxY, width: mini.width, height: mini.height)
            #expect(full.insetBy(dx: -1, dy: -1).contains(miniCG), "\(position) mini bar leaves the full bar")
            #expect(min(mini.width, mini.height) <= 12)
        }
        let two = GroupIndicatorGeometry.miniBadgeSize(windowCount: 2, orientation: .horizontal)
        let four = GroupIndicatorGeometry.miniBadgeSize(windowCount: 4, orientation: .horizontal)
        #expect(four.width > two.width && four.height == two.height)
        let vertical = GroupIndicatorGeometry.miniBadgeSize(windowCount: 2, orientation: .vertical)
        #expect(vertical.width == two.height && vertical.height == two.width)
    }

    @Test("Auto-hide is a stored bool and is not in the registered defaults, so it starts off")
    func autoHideDefaultOff() {
        #expect(SuperSpaceDefaults.values["groupIndicatorAutoHide"] == nil)
        #expect(SettingsBackup.settingKeys.contains("groupIndicatorAutoHide"))
        #expect(SettingsBackup.expectedValueKind(forKey: "groupIndicatorAutoHide") == .bool)
    }

    // No AppState and no register(): both change the defaults of the whole test process,
    // which other suites read (the shortcut preset).
    @Test("Defaults: bar shown, top right, clear glass")
    func defaults() {
        #expect(GroupIndicatorPosition.defaultValue == .topRight)
        #expect(GroupIndicatorGlass.defaultValue == .clear)

        // Registering defaults is process-wide, so the table is read instead of registered here.
        #expect(SuperSpaceDefaults.values["groupIndicatorsHidden"] as? Bool == false)
    }
}

@Suite("Super Space shortcut rows")
struct SuperSpaceShortcutRowsTests {

    @Test("Every action bound in the Super Space preset has a row on the Shortcuts page")
    func everyBoundActionHasARow() {
        let rows = Set(SuperSpaceShortcutRows.allActions)
        let bound = Set(HotkeyPreset.superSpace.bindings.keys)
        #expect(bound.subtracting(rows).isEmpty, "No row for: \(bound.subtracting(rows).map(\.displayName).sorted())")
    }

    @Test("No action has two rows, and every row can be bound")
    func rowsAreUnique() {
        let actions = SuperSpaceShortcutRows.allActions
        #expect(Set(actions).count == actions.count)
        // The page covers focus, swap, layouts, the other display, stack, pause and the desktops 1 to 9 plus previous and next.
        #expect(actions.count == 4 + 4 + 2 + 1 + 2 + 1 + 2 + 9)
    }
}
