//
//  SpaceDockMagnifier.swift
//  Rapto
//
//  The state of one dock's hover magnification: whether the panel is enlarged, where the pointer
//  is, and how far the effect has faded in. The dock view reads it; the controller drives it.
//
//  Pointer events only store the latest position. A display link bound to the dock's view moves the
//  shown pointer towards it once per frame and publishes one combined value, so the dock draws once
//  per display frame however many events arrive, and not at all while nothing moves.
//

import SwiftUI
import AppKit
import Combine
import QuartzCore

/// Everything that changes from frame to frame, published as one value.
nonisolated struct SpaceDockHoverFrame: Equatable, Sendable {
    /// 0 at rest, 1 fully magnified.
    var amount: CGFloat = 0
    /// The shown pointer in rest coordinates: x relative to the centre of the pill at rest.
    var pointer: CGFloat = 0
    /// The icon that carries the name label: the one last pointed at, kept while the pointer crosses a gap.
    var labelKey: SpaceBarGlyphKey?

    static let rest = SpaceDockHoverFrame()

    /// The label fades in over the last part of the magnification.
    var labelOpacity: Double { Double(min(max((amount - 0.8) / 0.2, 0), 1)) }
}

@MainActor
final class SpaceDockMagnifier: ObservableObject {
    /// The one per-frame value. Only views that draw the magnification observe this object.
    @Published private(set) var frame = SpaceDockHoverFrame.rest
    /// The icons as laid out at rest, captured when the pointer entered. Nil while the dock is at rest.
    /// It changes when the pointer enters and leaves, never during a hover.
    @Published private(set) var magnification: SpaceDockMagnification?
    /// The icon behind each entry of `magnification.restCenters`.
    private(set) var keys: [SpaceBarGlyphKey] = []
    private var indexByKey: [SpaceBarGlyphKey: Int] = [:]
    /// The pill's width at rest: the icons' frames are in the pill's own coordinates.
    private(set) var restWidth: CGFloat = 0
    /// The panel is larger than the pill, so it takes clicks around the pill too.
    private(set) var isExpanded = false

    /// Called when `isExpanded` changes, so the panel can be resized to match.
    var onExpansionChange: ((Bool) -> Void)?
    /// Called when the dock stops being at rest or returns to it.
    var onActiveChange: ((Bool) -> Void)?
    /// Reduce Motion: skip the smoothing and the fade and go straight to the end state.
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Tests and the measuring harness advance the frames themselves.
    var advancesItself = true

    private var animator = SpaceDockHoverAnimator()
    private weak var hostView: NSView?
    private var displayLink: CADisplayLink?
    private var fallbackTimer: Timer?
    private var frameTarget: FrameTarget?
    private var lastTimestamp: CFTimeInterval?
    private var lastLabelKey: SpaceBarGlyphKey?
    private var lastCollapse = Date.distantPast

    var isActive: Bool { magnification != nil }

    /// The view needs a moment after a collapse to report the icons at rest again.
    var canBegin: Bool { magnification == nil && Date().timeIntervalSince(lastCollapse) > 0.05 }

    /// Whether the dock is fully back at rest: no layout kept, nothing animating.
    var isAtRest: Bool { magnification == nil && !isExpanded && displayLink == nil && fallbackTimer == nil }

    var isRunningFrames: Bool { displayLink != nil || fallbackTimer != nil }

    /// The scale of one icon, 1 when the dock is not magnified.
    func scale(for key: SpaceBarGlyphKey) -> CGFloat {
        guard let magnification, let index = indexByKey[key] else { return 1 }
        return magnification.scale(at: index, pointer: frame.pointer, amount: frame.amount)
    }

    // MARK: Where things are drawn

    /// How far an icon's centre has moved from where it was laid out.
    func shift(for key: SpaceBarGlyphKey) -> CGFloat {
        guard let magnification, let index = indexByKey[key] else { return 0 }
        let rest = magnification.restCenters[index]
        return magnification.displaced(rest, pointer: frame.pointer, amount: frame.amount) - rest
    }

    /// How far something laid out with its centre at `x` (in the pill's coordinates) has moved.
    func shift(restMidX x: CGFloat) -> CGFloat {
        guard let magnification else { return 0 }
        let rest = x - restWidth / 2
        return magnification.displaced(rest, pointer: frame.pointer, amount: frame.amount) - rest
    }

    /// A plate or the pill, laid out between `restMinX` and `restMaxX`: how far its centre has moved and
    /// how much wider it is.
    func stretch(restMinX: CGFloat, restMaxX: CGFloat) -> (shift: CGFloat, extra: CGFloat) {
        guard let magnification else { return (0, 0) }
        let a = restMinX - restWidth / 2
        let b = restMaxX - restWidth / 2
        let moved = (
            magnification.displaced(a, pointer: frame.pointer, amount: frame.amount),
            magnification.displaced(b, pointer: frame.pointer, amount: frame.amount)
        )
        return (((moved.0 + moved.1) - (a + b)) / 2, (moved.1 - moved.0) - (b - a))
    }

    /// Whether the shown pointer is over the span laid out between `restMinX` and `restMaxX`.
    func isPointer(overRestMinX restMinX: CGFloat, restMaxX: CGFloat) -> Bool {
        guard magnification != nil, frame.amount > 0.6 else { return false }
        let span = stretch(restMinX: restMinX, restMaxX: restMaxX)
        let center = (restMinX + restMaxX) / 2 - restWidth / 2 + span.shift
        return abs(frame.pointer - center) <= (restMaxX - restMinX + span.extra) / 2
    }

    /// Where the view that drives the frames is on screen. A dock without a panel, the preview in Settings,
    /// takes its place and its centre from it.
    var hostScreenFrame: CGRect? {
        guard let view = hostView, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    /// The view whose display drives the frames.
    func attach(to view: NSView?) {
        hostView = view
    }

    /// The pointer has come onto the pill at rest: remember where the icons are, enlarge the panel
    /// and fade the magnification in. `restCenters` are relative to the centre of the pill.
    func begin(
        keys: [SpaceBarGlyphKey], restCenters: [CGFloat], restWidth: CGFloat,
        iconSize: CGFloat, pitch: CGFloat, maxScale: CGFloat, pointer: CGFloat
    ) {
        guard canBegin, !restCenters.isEmpty, keys.count == restCenters.count else { return }
        let order = restCenters.indices.sorted { restCenters[$0] < restCenters[$1] }
        self.keys = order.map { keys[$0] }
        indexByKey = Dictionary(uniqueKeysWithValues: self.keys.enumerated().map { ($1, $0) })
        self.restWidth = restWidth
        lastLabelKey = nil
        animator = SpaceDockHoverAnimator(pointer: pointer, reducesMotion: reducesMotion())
        animator.fade(to: 1)
        frame = SpaceDockHoverFrame(amount: animator.amount, pointer: animator.pointer, labelKey: nil)
        magnification = SpaceDockMagnification(
            restCenters: order.map { restCenters[$0] },
            iconSize: iconSize,
            pitch: pitch,
            maxScale: maxScale
        )
        setExpanded(true)
        onActiveChange?(true)
        publish()
        startFramesIfNeeded()
    }

    /// The latest pointer position, in rest coordinates. It is drawn on the next display frame.
    func move(to pointer: CGFloat) {
        guard magnification != nil else { return }
        animator.reducesMotion = reducesMotion()
        animator.moveTarget(to: pointer)
        if animator.reducesMotion {
            publish()
        } else {
            startFramesIfNeeded()
        }
    }

    /// A change of the magnification setting while the dock is magnified (the preview in Settings, while
    /// its slider is dragged): the same icons, grown to the new scale.
    func setMaxScale(_ scale: CGFloat) {
        guard let current = magnification, current.maxScale != max(scale, 1) else { return }
        magnification = SpaceDockMagnification(
            restCenters: current.restCenters, iconSize: current.iconSize, pitch: current.pitch, maxScale: scale
        )
        publish()
    }

    func fadeIn() {
        guard magnification != nil else { return }
        fade(to: 1)
    }

    /// Fade back to rest, then shrink the panel. The pointer coming back before that picks up again.
    func fadeOut() {
        guard magnification != nil else { return }
        fade(to: 0)
    }

    /// Back to rest at once: the icons changed, the dock is hidden or paused, or the setting is off.
    func collapseNow() {
        stopFrames()
        animator.reset()
        guard magnification != nil || isExpanded || frame != .rest else { return }
        frame = .rest
        finishCollapse()
    }

    /// Whether the captured icons still are the icons of the dock.
    func matches(keys current: Set<SpaceBarGlyphKey>) -> Bool {
        Set(keys) == current
    }

    /// One display frame, `dt` seconds after the last. Called by the display link, and by tests.
    func advance(by dt: TimeInterval) {
        guard magnification != nil else {
            stopFrames()
            return
        }
        animator.step(by: dt)
        publish()
        if animator.targetAmount == 0, animator.amount == 0 {
            stopFrames()
            finishCollapse()
        } else if animator.isSettled {
            stopFrames()
        }
    }

    // MARK: Frames

    private func fade(to target: CGFloat) {
        animator.reducesMotion = reducesMotion()
        let wasAtTarget = animator.targetAmount == target
        animator.fade(to: target)
        guard !wasAtTarget else { return }
        if animator.reducesMotion || animator.amount == target {
            advance(by: 0)
        } else {
            startFramesIfNeeded()
        }
    }

    private func publish() {
        guard let magnification else { return }
        var next = SpaceDockHoverFrame(amount: animator.amount, pointer: animator.pointer, labelKey: lastLabelKey)
        if let index = magnification.nearestIndex(to: animator.pointer),
           abs(magnification.restCenters[index] - animator.pointer) <= magnification.pitch * 0.75 {
            lastLabelKey = keys[index]
            next.labelKey = lastLabelKey
        }
        if next != frame { frame = next }
    }

    private func startFramesIfNeeded() {
        guard advancesItself, !isRunningFrames, !animator.isSettled else { return }
        lastTimestamp = nil
        let target = FrameTarget(self)
        frameTarget = target
        if let hostView, hostView.window != nil {
            let link = hostView.displayLink(target: target, selector: #selector(FrameTarget.tick(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            // Not in a window yet (a view that is being set up): a plain timer does the same job
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak target] _ in
                MainActor.assumeIsolated { target?.fallbackTick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            fallbackTimer = timer
        }
    }

    private func stopFrames() {
        displayLink?.invalidate()
        displayLink = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        frameTarget = nil
        lastTimestamp = nil
    }

    fileprivate func linkFrame(_ link: CADisplayLink) {
        let dt = lastTimestamp.map { link.timestamp - $0 } ?? link.duration
        lastTimestamp = link.timestamp
        advance(by: dt)
    }

    fileprivate func fallbackFrame() {
        let now = CACurrentMediaTime()
        let dt = lastTimestamp.map { now - $0 } ?? 1.0 / 60
        lastTimestamp = now
        advance(by: dt)
    }

    private func finishCollapse() {
        lastCollapse = Date()
        let wasActive = magnification != nil
        magnification = nil
        keys = []
        indexByKey = [:]
        lastLabelKey = nil
        frame = .rest
        setExpanded(false)
        if wasActive { onActiveChange?(false) }
    }

    private func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }
        isExpanded = expanded
        onExpansionChange?(expanded)
    }

    /// The display link keeps its target alive, so the magnifier is reached through a weak reference.
    private final class FrameTarget: NSObject {
        private weak var magnifier: SpaceDockMagnifier?

        @MainActor init(_ magnifier: SpaceDockMagnifier) { self.magnifier = magnifier }

        @MainActor @objc func tick(_ link: CADisplayLink) { magnifier?.linkFrame(link) }
        @MainActor func fallbackTick() { magnifier?.fallbackFrame() }
    }
}
