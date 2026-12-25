//
//  SpaceDockHoverTests.swift
//  RaptoTests
//
//  The motion of the Space Dock's hover magnification, the rule that holds periodic work back while
//  it runs, and the frames worked out from the layout at rest. Pure values: no windows, no display link.
//

import Testing
import CoreGraphics
import Foundation
@testable import Rapto

@Suite("Space Dock hover motion")
struct SpaceDockHoverAnimatorTests {
    private func run(_ animator: inout SpaceDockHoverAnimator, seconds: TimeInterval, fps: Double) {
        let dt = 1 / fps
        for _ in 0..<Int((seconds * fps).rounded()) { animator.step(by: dt) }
    }

    @Test("Entering starts at amount 0 on the real pointer: nothing jumps")
    func enteringDoesNotJump() {
        var animator = SpaceDockHoverAnimator(pointer: 42)
        #expect(animator.amount == 0)
        #expect(animator.pointer == 42)
        animator.fade(to: 1)
        animator.step(by: 1.0 / 60)
        #expect(animator.pointer == 42)
        #expect(animator.amount > 0 && animator.amount < 1)
    }

    @Test("The shown pointer follows with a time constant of about 25 ms, at any frame rate")
    func smoothingIsFrameRateIndependent() {
        var results: [CGFloat] = []
        for fps in [40.0, 80, 160, 320] {
            var animator = SpaceDockHoverAnimator(pointer: 0)
            animator.moveTarget(to: 100)
            run(&animator, seconds: 0.025, fps: fps)
            results.append(animator.pointer)
        }
        // After one time constant 63% of the gap is closed
        for value in results { #expect(abs(value - 63.2) < 1.5) }
        #expect(results.max()! - results.min()! < 1.5)
    }

    @Test("The shown pointer lands on the target and stops asking for frames")
    func snapsWhenClose() {
        var animator = SpaceDockHoverAnimator(pointer: 0)
        animator.moveTarget(to: 50)
        #expect(!animator.isSettled)
        run(&animator, seconds: 0.6, fps: 60)
        #expect(animator.pointer == 50)
        #expect(animator.step(by: 1.0 / 60) == false)
    }

    @Test("Fade in takes about 0.15 s, fade out about 0.2 s, and both ease out")
    func fadeTimes() {
        var animator = SpaceDockHoverAnimator()
        animator.fade(to: 1)
        run(&animator, seconds: 0.07, fps: 100)
        let midway = animator.amount
        // Ease-out: more than half done at less than half the time
        #expect(midway > 0.6 && midway < 1)
        run(&animator, seconds: 0.09, fps: 100)
        #expect(animator.amount == 1)

        animator.fade(to: 0)
        run(&animator, seconds: 0.19, fps: 100)
        #expect(animator.amount > 0)
        run(&animator, seconds: 0.03, fps: 100)
        #expect(animator.amount == 0)
    }

    @Test("Entering again while fading out continues from the current amount")
    func reEnteringContinues() {
        var animator = SpaceDockHoverAnimator()
        animator.fade(to: 1)
        run(&animator, seconds: 0.2, fps: 100)
        animator.fade(to: 0)
        run(&animator, seconds: 0.08, fps: 100)
        let before = animator.amount
        #expect(before > 0.1 && before < 0.95)
        animator.fade(to: 1)
        // The next frame is at most a small step from where it was, never a jump
        animator.step(by: 1.0 / 100)
        #expect(abs(animator.amount - before) < 0.15)
        #expect(animator.amount >= before)
        run(&animator, seconds: 0.2, fps: 100)
        #expect(animator.amount == 1)
    }

    @Test("Fading in a second time while already fading in changes nothing")
    func repeatedFadeInIsIdempotent() {
        var animator = SpaceDockHoverAnimator()
        animator.fade(to: 1)
        run(&animator, seconds: 0.05, fps: 100)
        let before = animator
        animator.fade(to: 1)
        #expect(animator == before)
    }

    @Test("Reduce Motion goes straight to the end state")
    func reduceMotion() {
        var animator = SpaceDockHoverAnimator(pointer: 0, reducesMotion: true)
        animator.fade(to: 1)
        #expect(animator.amount == 1)
        animator.moveTarget(to: 80)
        #expect(animator.pointer == 80)
        animator.fade(to: 0)
        #expect(animator.amount == 0)
    }

    @Test("A long pause between frames does not jump past the target")
    func longFrameIsClamped() {
        var animator = SpaceDockHoverAnimator(pointer: 0)
        animator.moveTarget(to: 100)
        animator.step(by: 5)
        #expect(animator.pointer <= 100)
        #expect(animator.pointer > 90)
    }
}

@Suite("Space Dock hover work gate")
struct DockHoverWorkGateTests {
    @Test("Nothing is held back while no dock is magnified")
    func idle() {
        var gate = DockHoverWorkGate()
        #expect(!gate.shouldDefer(at: 100))
        let result1 = gate.deferPoll("poll", at: 100)
        #expect(!result1)
        let empty100 = gate.takeCatchUps(at: 100)
        #expect(empty100.isEmpty)
    }

    @Test("A poll waits while the pointer moves over the dock and is made up at rest")
    func defersAndCatchesUp() {
        var gate = DockHoverWorkGate()
        gate.setHovering(true, at: 10)
        let result2 = gate.deferPoll("poll", at: 10.5)
        #expect(result2)
        gate.notePointerMovement(at: 11)
        let result3 = gate.deferPoll("poll", at: 12)
        #expect(result3)
        let empty12 = gate.takeCatchUps(at: 12)
        #expect(empty12.isEmpty)
        gate.setHovering(false, at: 12.2)
        let result4 = gate.takeCatchUps(at: 12.2)
        #expect(result4 == ["poll"])
        let empty12_3 = gate.takeCatchUps(at: 12.3)
        #expect(empty12_3.isEmpty)
    }

    @Test("A parked pointer cannot hold work back for more than 5 s")
    func cappedAtFiveSeconds() {
        var gate = DockHoverWorkGate()
        gate.setHovering(true, at: 0)
        gate.notePointerMovement(at: 3)
        let result5 = gate.deferPoll("poll", at: 7.9)
        #expect(result5)
        let result6 = gate.deferPoll("poll", at: 8.0)
        #expect(!result6)
        let result7 = gate.deferPoll("poll", at: 60)
        #expect(!result7)
        // Moving again holds work back again
        gate.notePointerMovement(at: 61)
        let result8 = gate.deferPoll("poll", at: 62)
        #expect(result8)
    }

    @Test("Entering counts as movement, so a fresh hover is not released at once")
    func enteringStartsTheClock() {
        var gate = DockHoverWorkGate()
        gate.setHovering(true, at: 500)
        #expect(gate.shouldDefer(at: 501))
        #expect(!gate.shouldDefer(at: 505))
    }

    @Test("A poll that ran by itself is not made up again, and polls are kept apart by name")
    func namesAndPayment() {
        var gate = DockHoverWorkGate()
        gate.setHovering(true, at: 0)
        let result9 = gate.deferPoll("a", at: 1)
        #expect(result9)
        let result10 = gate.deferPoll("b", at: 1)
        #expect(result10)
        // "a" gets to run after the cap; whatever it owed is paid by that run
        let result11 = gate.deferPoll("a", at: 9)
        #expect(!result11)
        gate.setHovering(false, at: 9)
        let result12 = gate.takeCatchUps(at: 9)
        #expect(result12 == ["b"])
    }

    @Test("Movement is ignored while no dock is magnified")
    func movementOutsideHover() {
        var gate = DockHoverWorkGate()
        gate.notePointerMovement(at: 50)
        gate.setHovering(true, at: 100)
        #expect(!gate.shouldDefer(at: 106))
    }
}

@Suite("Space Dock frames from the layout at rest")
struct SpaceDockRestFrameTests {
    private let restWidth: CGFloat = 200
    private let panelWidth: CGFloat = 400

    private func magnification() -> (SpaceDockMagnification, [CGRect]) {
        // Ten 16 pt icons in 20 pt cells, laid out from x = 0 in a pill 200 wide
        let frames = (0..<10).map { CGRect(x: CGFloat($0) * 20 + 2, y: 3, width: 16, height: 16) }
        let centers = frames.map { $0.midX - restWidth / 2 }
        return (SpaceDockMagnification(restCenters: centers, iconSize: 16, pitch: 20, maxScale: 2), frames)
    }

    @Test("At amount 0 the frames are the rest frames, centred in the panel")
    func restIsIdentity() {
        let (m, frames) = magnification()
        for rest in frames {
            let grown = m.grownFrame(of: rest, restWidth: restWidth, panelWidth: panelWidth, pointer: -30, amount: 0)
            #expect(abs(grown.minX - (rest.minX + 100)) < 0.0001)
            #expect(abs(grown.width - rest.width) < 0.0001)
        }
    }

    @Test("An icon grows downward from its top and its centre follows the spreading")
    func grownIcon() {
        let (m, frames) = magnification()
        let pointer = m.restCenters[4]
        let rest = frames[4]
        let grown = m.grownFrame(of: rest, restWidth: restWidth, panelWidth: panelWidth, pointer: pointer, amount: 1)
        #expect(abs(grown.width - 32) < 0.0001)
        #expect(abs(grown.height - 32) < 0.0001)
        #expect(grown.minY == rest.minY)
        // The icon under the pointer stays under the pointer
        #expect(abs(grown.midX - (panelWidth / 2 + pointer)) < 0.0001)
    }

    @Test("A plate stretches: its edges are the displaced rest edges and its height stays")
    func stretchedPlate() {
        let (m, _) = magnification()
        let pointer: CGFloat = -20
        let plate = CGRect(x: 40, y: 0, width: 60, height: 24)
        let stretched = m.stretchedFrame(of: plate, restWidth: restWidth, panelWidth: panelWidth, pointer: pointer, amount: 1)
        #expect(stretched.height == 24)
        #expect(stretched.minY == 0)
        #expect(stretched.width >= plate.width)
        let left = panelWidth / 2 + m.displaced(plate.minX - restWidth / 2, pointer: pointer, amount: 1)
        #expect(abs(stretched.minX - left) < 0.0001)
    }

    @Test("The whole pill grows by exactly the extra width the icons take")
    func pillGrowth() {
        let (m, _) = magnification()
        for pointer in stride(from: CGFloat(-110), through: 110, by: 11) {
            let pill = m.stretchedFrame(
                of: CGRect(x: 0, y: 0, width: restWidth, height: 24),
                restWidth: restWidth, panelWidth: panelWidth, pointer: pointer, amount: 1
            )
            #expect(abs(pill.width - (restWidth + m.totalExtra(pointer: pointer, amount: 1))) < 0.0001)
        }
    }

    @Test("The point under the pointer does not move however the dock is magnified")
    func pointerIsFixed() {
        let (m, _) = magnification()
        for pointer in stride(from: CGFloat(-95), through: 95, by: 19) {
            let x = m.panelX(pointer + restWidth / 2, restWidth: restWidth, panelWidth: panelWidth, pointer: pointer, amount: 1)
            #expect(abs(x - (panelWidth / 2 + pointer)) < 0.0001)
        }
    }

    @Test("An icon's scale by its rest centre is the scale by its index")
    func scaleByCenter() {
        let (m, _) = magnification()
        for index in m.restCenters.indices {
            #expect(m.scale(at: index, pointer: 13, amount: 0.7) == m.scale(atRestCenter: m.restCenters[index], pointer: 13, amount: 0.7))
        }
    }

    @Test("Icon bitmaps: the rest size alone at rest, then a bigger one fades in, never a level scaled down much")
    func iconLevels() {
        let atRest = SpaceDockIconLevels.layers(restPixels: 36, scale: 1)
        #expect(atRest.base == 36 && atRest.over == nil)
        let starting = SpaceDockIconLevels.layers(restPixels: 36, scale: 1.06)
        #expect(starting.base == 36 && starting.over == 54)
        #expect(abs(starting.opacity - 0.5) < 0.01)
        let grown = SpaceDockIconLevels.layers(restPixels: 36, scale: 1.3)
        #expect(grown.base == 54 && grown.over == nil)
        let largest = SpaceDockIconLevels.layers(restPixels: 36, scale: 3)
        #expect(largest.base == 108 && largest.over == nil)
        let beyond = SpaceDockIconLevels.layers(restPixels: 36, scale: 3.4)
        #expect(beyond.base == 108 && beyond.over == nil)
        // Whatever the scale, the bitmap shown is at most 1.5 times larger than needed (plus the fade window)
        for step in 0...200 {
            let scale = 1 + CGFloat(step) * 0.01
            let layers = SpaceDockIconLevels.layers(restPixels: 36, scale: scale)
            let needed = 36 * scale
            #expect(CGFloat(layers.base) / needed <= 1.5 + 0.0001 || layers.base == 36)
        }
    }
}
