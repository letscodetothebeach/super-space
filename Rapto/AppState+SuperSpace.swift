//
//  AppState+SuperSpace.swift
//  Rapto
//
//  The few actions Super Space keeps: two layouts per desktop (Full, Tile), focus and swap
//  that cross into a stack or onto the next display, and desktop switching by shortcut.
//

import AppKit
import Combine

/// The two layouts a desktop can have. Both run on Auto Tiling; they differ only in how
/// many slots the desktop may use.
enum SuperLayout: String, CaseIterable, Identifiable {
    /// One slot that fills the screen; every window is stacked in it.
    case full
    /// One, two, then three slots (1 : 1,1); the fourth window onwards joins the bottom right slot.
    case tile

    var id: String { rawValue }

    /// The most slots Tile ever opens.
    static let tileSlots = 3

    static let newDesktopKey = "newDesktopLayout"

    /// The layout of a desktop that has none of its own yet. Off is `defaultModeForNewSpaces == .none`.
    static var newDesktopDefault: SuperLayout {
        UserDefaults.standard.string(forKey: newDesktopKey).flatMap(SuperLayout.init(rawValue:)) ?? .tile
    }

    var displayName: String {
        switch self {
        case .full: return "Full"
        case .tile: return "Tile"
        }
    }

    var maxWindows: Int {
        switch self {
        case .full: return 1
        case .tile: return Self.tileSlots
        }
    }

    /// The next step of the layout cycle: Tile, then Full, then Off (nil), then Tile again.
    /// A desktop that is not on Auto Tiling counts as Off.
    nonisolated static func next(after current: SuperLayout?) -> SuperLayout? {
        switch current {
        case .tile: return .full
        case .full: return nil
        case nil: return .tile
        }
    }

    var symbolName: String {
        switch self {
        case .full: return "rectangle.inset.filled"
        case .tile: return "rectangle.split.2x1"
        }
    }
}

extension AppState {
    // MARK: - Layout

    /// The layout of the current desktop on `screen`, or nil when Super Space leaves it alone.
    func superLayout(for screen: NSScreen) -> SuperLayout? {
        guard mode(for: screen) == .autoTiling else { return nil }
        let screenID = screenManager.identifier(for: screen)
        return autoTilingMaxWindows(forScreenID: screenID) == 1 ? .full : .tile
    }

    /// Sets the layout of the current desktop on `screen` and turns tiling on there if it was off.
    func setSuperLayout(_ layout: SuperLayout, for screen: NSScreen) {
        guard !isPaused else { return }
        let screenID = screenManager.identifier(for: screen)
        let previous = superLayout(for: screen)
        if previous != layout {
            // Leaving Tile remembers where every window was; coming back puts them there again.
            autoTilingService?.superLayoutWillChange(forScreenID: screenID, wasTile: previous == .tile, toTile: layout == .tile)
        }
        if mode(for: screen) != .autoTiling {
            setMode(.autoTiling, for: screen)
        }
        setAutoTilingMaxWindows(layout.maxWindows, forScreenID: screenID)
        objectWillChange.send()
    }

    /// Turns tiling off on the current desktop of `screen`; its windows stay where they are.
    func turnOffTiling(for screen: NSScreen) {
        guard !isPaused, mode(for: screen) != .none else { return }
        setMode(.none, for: screen)
        objectWillChange.send()
    }

    /// Full <-> Tile on the desktop being worked on.
    func toggleSuperLayout() {
        guard !isPaused else { return }
        let screen = screenForAction()
        let next: SuperLayout = superLayout(for: screen) == .tile ? .full : .tile
        setSuperLayout(next, for: screen)
        debugLog("SuperSpace", "Layout on \(screen.localizedName): \(next.displayName)")
    }

    /// Tile → Full → Off → Tile on the desktop being worked on, on the same display as the layout toggle.
    func cycleSuperLayout() {
        guard !isPaused else { return }
        let screen = screenForAction()
        let next = SuperLayout.next(after: superLayout(for: screen))
        if let next {
            setSuperLayout(next, for: screen)
        } else {
            turnOffTiling(for: screen)
        }
        debugLog("SuperSpace", "Layout on \(screen.localizedName): \(next?.displayName ?? "Off")")
    }

    // MARK: - Focus and swap

    /// Focus the neighbouring slot. With no neighbour, cycle the stack the window is in
    /// (Full, or the bottom right slot of Tile), else go to the display on that side.
    @discardableResult
    func superFocus(_ direction: HotkeyManager.SwapDirection) -> RaptoActionResult {
        let result = focusWindowInDirection(direction)
        if result.isPerformed { return result }

        if focusedWindowIsStacked() {
            let cycle: CycleDirection = (direction == .right || direction == .down) ? .forward : .backward
            let cycled = cycleActiveWindowGroup(direction: cycle)
            if cycled.isPerformed { return cycled }
        }
        if direction == .left || direction == .right, let crossed = focusAdjacentDisplay(direction) {
            return crossed
        }
        return result
    }

    /// Swap with the neighbouring slot; past the left or right edge, the window moves to that display.
    @discardableResult
    func superSwap(_ direction: HotkeyManager.SwapDirection) -> RaptoActionResult {
        let result = swapWithAdjacentSlot(direction: direction)
        if result.isPerformed { return result }
        guard screenManager.isMultiMonitor, direction == .left || direction == .right else { return result }
        let screen = screenForAction()
        let side: ScreenDirection = direction == .left ? .left : .right
        guard screenManager.nextScreen(from: screen, direction: side) != nil else { return result }
        moveWindowToScreen(direction: direction == .left ? .left : .right)
        return .performed("Moved the window to the display on the \(direction == .left ? "left" : "right")")
    }

    private func focusedWindowIsStacked() -> Bool {
        let windows = activeWindowsProvider?() ?? windowManager.enumerateWindows()
        guard let focused = resolveFocusedWindowForAction(in: windows) else { return false }
        let screenID = screenManager.identifier(for: screenManager.screen(for: focused))
        let state = layoutManager.state(forScreenID: screenID)
        guard let index = state.slotIndex(for: focused.windowID), let slot = state.slot(at: index) else { return false }
        return slot.windows.count > 1
    }

    /// Focus the slot nearest the shared edge on the display to the left or right.
    private func focusAdjacentDisplay(_ direction: HotkeyManager.SwapDirection) -> RaptoActionResult? {
        guard screenManager.isMultiMonitor else { return nil }
        let screen = screenForAction()
        guard let target = screenManager.nextScreen(from: screen, direction: direction == .left ? .left : .right) else {
            return nil
        }
        let windows = activeWindowsProvider?() ?? windowManager.enumerateWindows()
        let targetID = screenManager.identifier(for: target)
        let state = layoutManager.state(forScreenID: targetID)
        let occupied = state.slots.filter { !$0.isEmpty }
        let nearest = direction == .right
            ? occupied.min { $0.frame.minX < $1.frame.minX }
            : occupied.max { $0.frame.maxX < $1.frame.maxX }
        if state.isActive, state.belongsTo(spaceID: spaceID(for: target)), let nearest {
            return focusWindow(in: nearest, visibleWindows: windows)
        }
        // An untiled display: bring forward its front window.
        let targetFrame = screenManager.convertToCGCoordinates(frame: target.frame, for: target)
        guard let front = windows.first(where: { targetFrame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }) else {
            return nil
        }
        raiseWindowViaAccessibility(front)
        return .performed("Focused \(front.ownerName)")
    }

    // MARK: - Desktops

    /// Switch the desktop of the display being worked on.
    func switchSuperDesktop(_ target: SpaceBarMoveTarget) {
        guard !isPaused else { return }
        let screen = screenForAction()
        let displayID = screenManager.displayIdentifier(for: screen)
        if case .failure(let error) = spaceBarController.switchDesktopResult(to: target, onDisplayID: displayID) {
            debugLog("SuperSpace", "Desktop switch failed: \(error.message)")
        }
    }

    /// Registers the Super Space actions that have no older Rapto registration.
    func registerSuperSpaceHotkeys(from preset: HotkeyPreset) {
        if let binding = preset.bindings[.toggleLayout] {
            hotkeyManager.registerAdditionalHotkeyWithID(keyCode: binding.keyCode, modifiers: binding.modifiers) { [weak self] in
                Task { @MainActor in self?.toggleSuperLayout() }
            }
        }
        if let binding = preset.bindings[.cycleSuperLayout] {
            hotkeyManager.registerAdditionalHotkeyWithID(keyCode: binding.keyCode, modifiers: binding.modifiers) { [weak self] in
                Task { @MainActor in self?.cycleSuperLayout() }
            }
        }
        if let binding = preset.bindings[.moveToNextScreen] {
            hotkeyManager.registerAdditionalHotkeyWithID(keyCode: binding.keyCode, modifiers: binding.modifiers) { [weak self] in
                Task { @MainActor in self?.moveWindowToScreen(direction: .next) }
            }
        }
        // Same path as the menu's Pause item. Kept registered while paused, see HotkeyManager.registerPauseToggleHotkey.
        if let binding = preset.bindings[.togglePause] {
            hotkeyManager.registerPauseToggleHotkey(keyCode: binding.keyCode, modifiers: binding.modifiers) { [weak self] in
                Task { @MainActor in self?.isPaused.toggle() }
            }
        }
        var desktops: [(HotkeyAction, SpaceBarMoveTarget)] = [
            (.switchToPreviousDesktop, .previous),
            (.switchToNextDesktop, .next)
        ]
        for (index, action) in HotkeyAction.switchToDesktopNumbered.enumerated() {
            desktops.append((action, .number(index + 1)))
        }
        for (action, target) in desktops {
            guard let binding = preset.bindings[action] else { continue }
            hotkeyManager.registerAdditionalHotkeyWithID(keyCode: binding.keyCode, modifiers: binding.modifiers) { [weak self] in
                Task { @MainActor in self?.switchSuperDesktop(target) }
            }
        }
    }
}
