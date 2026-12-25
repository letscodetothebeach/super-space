//
//  DockHoverWorkGate.swift
//  Rapto
//
//  Keeps periodic main-thread work out of the way while the pointer is magnifying the Space Dock.
//  A poll that takes 30 ms drops two frames of the hover animation, so polls wait until the dock is
//  at rest, at most a few seconds. Work that answers an event (a hotkey, a desktop switch, a drag, a
//  display change, a window notification) never asks the gate.
//

import Foundation

/// The decision, as a value type with time passed in.
nonisolated struct DockHoverWorkGate: Equatable, Sendable {
    /// A parked pointer cannot hold work back longer than this after it last moved.
    static let maxDeferral: TimeInterval = 5

    private(set) var isHovering = false
    private(set) var lastPointerMovement: TimeInterval = -.infinity
    private var owed = Set<String>()

    /// A dock became magnified (or faded out completely). Entering counts as movement.
    mutating func setHovering(_ hovering: Bool, at now: TimeInterval) {
        guard hovering != isHovering else { return }
        isHovering = hovering
        if hovering { lastPointerMovement = now }
    }

    mutating func notePointerMovement(at now: TimeInterval) {
        guard isHovering else { return }
        lastPointerMovement = now
    }

    func shouldDefer(at now: TimeInterval) -> Bool {
        isHovering && now - lastPointerMovement < Self.maxDeferral
    }

    /// A poll asks whether to skip this run. When it must, the gate remembers that the poll is owed;
    /// when it may run, whatever it owed is paid by that run.
    mutating func deferPoll(_ name: String, at now: TimeInterval) -> Bool {
        guard shouldDefer(at: now) else {
            owed.remove(name)
            return false
        }
        owed.insert(name)
        return true
    }

    /// Polls skipped earlier that may run now, once the dock is back at rest. Empty while deferring.
    mutating func takeCatchUps(at now: TimeInterval) -> [String] {
        guard !shouldDefer(at: now), !owed.isEmpty else { return [] }
        defer { owed.removeAll() }
        return owed.sorted()
    }
}

/// The shared gate of the app, and the catch-up of every poll that was skipped.
@MainActor
final class DockHoverActivity {
    static let shared = DockHoverActivity()

    private var gate = DockHoverWorkGate()
    private var catchUps: [String: () -> Void] = [:]
    private var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    init() {}

    /// Registers what to run once when a skipped poll can be made up. A later registration replaces it.
    func onCatchUp(_ name: String, _ work: @escaping () -> Void) {
        catchUps[name] = work
    }

    func setHovering(_ hovering: Bool) {
        gate.setHovering(hovering, at: now())
        if !hovering { runCatchUps() }
    }

    func notePointerMovement() {
        gate.notePointerMovement(at: now())
    }

    /// True when the poll called `name` must skip this run. It is made up when the dock is at rest.
    func deferPoll(_ name: String) -> Bool {
        gate.deferPoll(name, at: now())
    }

    private func runCatchUps() {
        for name in gate.takeCatchUps(at: now()) {
            catchUps[name]?()
        }
    }
}
