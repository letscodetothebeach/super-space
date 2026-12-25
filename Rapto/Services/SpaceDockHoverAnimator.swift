//
//  SpaceDockHoverAnimator.swift
//  Rapto
//
//  The motion of the Space Dock's hover magnification as a value type: where the shown pointer is
//  and how far the effect has faded in, advanced by the time between two display frames. Pure, so
//  the feel can be tested without a window or a display link.
//

import CoreGraphics
import Foundation

nonisolated struct SpaceDockHoverAnimator: Equatable, Sendable {
    /// Time constant of the pointer smoothing: the shown pointer closes 63% of the gap in this long.
    static let pointerTimeConstant: TimeInterval = 0.025
    /// Closer than this the shown pointer snaps onto the real one, so the animation can end.
    static let snapDistance: CGFloat = 0.1
    static let fadeInDuration: TimeInterval = 0.15
    static let fadeOutDuration: TimeInterval = 0.2

    /// 0 at rest, 1 fully magnified.
    private(set) var amount: CGFloat = 0
    /// The pointer as drawn, in rest coordinates (x relative to the centre of the pill).
    private(set) var pointer: CGFloat = 0
    private(set) var targetPointer: CGFloat = 0
    private(set) var targetAmount: CGFloat = 0
    /// Amount when the current fade began, and how much of it has run.
    private var fadeStart: CGFloat = 0
    private var fadeElapsed: TimeInterval = 0
    private var fadeDuration: TimeInterval = 0
    /// Reduce Motion: no smoothing and no fade.
    var reducesMotion = false

    /// Starts at the pointer's real position with no magnification: nothing jumps on entering.
    init(pointer: CGFloat = 0, reducesMotion: Bool = false) {
        self.pointer = pointer
        self.targetPointer = pointer
        self.reducesMotion = reducesMotion
    }

    /// Whether another frame would change anything.
    var isSettled: Bool { pointer == targetPointer && amount == targetAmount }

    mutating func moveTarget(to pointer: CGFloat) {
        targetPointer = pointer
        if reducesMotion { self.pointer = pointer }
    }

    /// Fades towards `target` (0 or 1). A fade already running towards it is left alone; one the other
    /// way turns around from the current amount, so entering again while fading out does not jump.
    mutating func fade(to target: CGFloat) {
        guard target != targetAmount else { return }
        targetAmount = target
        fadeStart = amount
        fadeElapsed = 0
        // The same time from wherever it is: the ease-out starts steep, and a shorter time from half way
        // would make the turn-around visibly abrupt
        fadeDuration = target > amount ? Self.fadeInDuration : Self.fadeOutDuration
        if reducesMotion || amount == target { amount = target }
    }

    /// Back to rest at once.
    mutating func reset(pointer: CGFloat? = nil) {
        amount = 0
        targetAmount = 0
        fadeStart = 0
        fadeElapsed = 0
        fadeDuration = 0
        if let pointer {
            self.pointer = pointer
            targetPointer = pointer
        }
    }

    /// Advances by `dt` seconds. Returns whether anything changed.
    @discardableResult
    mutating func step(by dt: TimeInterval) -> Bool {
        let before = self
        let dt = min(max(dt, 0), 0.1)
        if pointer != targetPointer {
            let gap = targetPointer - pointer
            if reducesMotion || abs(gap) < Self.snapDistance {
                pointer = targetPointer
            } else {
                // Frame-rate independent: the same curve at 60, 120 or 30 frames per second
                pointer += gap * CGFloat(1 - exp(-dt / Self.pointerTimeConstant))
                if abs(targetPointer - pointer) < Self.snapDistance { pointer = targetPointer }
            }
        }
        if amount != targetAmount {
            fadeElapsed += dt
            let progress = fadeDuration > 0 ? CGFloat(fadeElapsed / fadeDuration) : 1
            if progress >= 1 {
                amount = targetAmount
            } else {
                amount = fadeStart + (targetAmount - fadeStart) * Self.easedOut(progress)
            }
        }
        return self != before
    }

    /// Ease-out (cubic) for the fade between 0 and 1.
    static func easedOut(_ progress: CGFloat) -> CGFloat {
        let t = min(max(progress, 0), 1)
        return 1 - (1 - t) * (1 - t) * (1 - t)
    }
}
