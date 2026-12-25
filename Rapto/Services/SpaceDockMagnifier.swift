//
//  SpaceDockMagnifier.swift
//  Rapto
//
//  The state of one dock's hover magnification: whether the panel is enlarged, where the pointer
//  is, and how far the effect has faded in. The dock view reads it; the controller drives it.
//

import SwiftUI
import AppKit
import Combine

@MainActor
final class SpaceDockMagnifier: ObservableObject {
    /// 0 at rest, 1 fully magnified. Animated here, never by SwiftUI.
    @Published private(set) var amount: CGFloat = 0
    /// The pointer in rest coordinates: x relative to the centre of the pill at rest.
    @Published private(set) var pointer: CGFloat = 0
    /// Rest centres of the icons, captured when the pointer entered. Nil while the dock is at rest.
    @Published private(set) var magnification: SpaceDockMagnification?
    /// The icon behind each entry of `magnification.restCenters`.
    private(set) var keys: [SpaceBarGlyphKey] = []
    private var indexByKey: [SpaceBarGlyphKey: Int] = [:]
    /// The panel is larger than the pill, so it takes clicks around the pill too.
    private(set) var isExpanded = false

    /// Called when `isExpanded` changes, so the panel can be resized to match.
    var onExpansionChange: ((Bool) -> Void)?
    /// Reduce Motion: skip the fade and go straight to the end state.
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static let duration: TimeInterval = 0.12

    private var target: CGFloat = 0
    private var animationStart: CGFloat = 0
    private var animationBegan = Date()
    private var timer: Timer?
    private var lastCollapse = Date.distantPast

    var isActive: Bool { magnification != nil }

    /// The view needs a moment after a collapse to report the icons at rest again.
    var canBegin: Bool { magnification == nil && Date().timeIntervalSince(lastCollapse) > 0.05 }

    /// Whether the dock is fully back at rest: no layout kept, nothing animating.
    var isAtRest: Bool { magnification == nil && !isExpanded && timer == nil }

    /// The scale of one icon, 1 when the dock is not magnified.
    func scale(for key: SpaceBarGlyphKey) -> CGFloat {
        guard let magnification, let index = indexByKey[key] else { return 1 }
        return magnification.scale(at: index, pointer: pointer, amount: amount)
    }

    /// The icon under the pointer, once the magnification has mostly faded in.
    var hoveredKey: SpaceBarGlyphKey? {
        guard let magnification, amount > 0.6, let index = magnification.nearestIndex(to: pointer),
              abs(magnification.restCenters[index] - pointer) <= magnification.pitch * 0.75 else { return nil }
        return keys[index]
    }

    /// The pointer has come onto the pill at rest: remember where the icons are, enlarge the panel
    /// and fade the magnification in. `restCenters` are relative to the centre of the pill.
    func begin(keys: [SpaceBarGlyphKey], restCenters: [CGFloat], iconSize: CGFloat, pitch: CGFloat, maxScale: CGFloat, pointer: CGFloat) {
        guard canBegin, !restCenters.isEmpty, keys.count == restCenters.count else { return }
        let order = restCenters.indices.sorted { restCenters[$0] < restCenters[$1] }
        self.keys = order.map { keys[$0] }
        indexByKey = Dictionary(uniqueKeysWithValues: self.keys.enumerated().map { ($1, $0) })
        magnification = SpaceDockMagnification(
            restCenters: order.map { restCenters[$0] },
            iconSize: iconSize,
            pitch: pitch,
            maxScale: maxScale
        )
        self.pointer = pointer
        amount = 0
        setExpanded(true)
        animate(to: 1)
    }

    func move(to pointer: CGFloat) {
        guard magnification != nil, pointer != self.pointer else { return }
        self.pointer = pointer
    }

    /// Fade back to rest, then shrink the panel. The pointer coming back before that picks up again.
    func fadeIn() {
        guard magnification != nil, target != 1 else { return }
        animate(to: 1)
    }

    func fadeOut() {
        guard magnification != nil, target != 0 else { return }
        animate(to: 0)
    }

    /// Back to rest at once: the icons changed, the dock is hidden or paused, or the setting is off.
    func collapseNow() {
        timer?.invalidate()
        timer = nil
        target = 0
        guard magnification != nil || isExpanded || amount != 0 else { return }
        amount = 0
        finishCollapse()
    }

    /// Whether the captured icons still are the icons of the dock.
    func matches(keys current: Set<SpaceBarGlyphKey>) -> Bool {
        Set(keys) == current
    }

    private func animate(to newTarget: CGFloat) {
        target = newTarget
        timer?.invalidate()
        timer = nil
        if reducesMotion() || amount == newTarget {
            amount = newTarget
            if newTarget == 0 { finishCollapse() }
            return
        }
        animationStart = amount
        animationBegan = Date()
        let timer = Timer(timeInterval: 1.0 / 90, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let progress = CGFloat(Date().timeIntervalSince(animationBegan) / Self.duration)
        if progress >= 1 {
            timer?.invalidate()
            timer = nil
            amount = target
            if target == 0 { finishCollapse() }
            return
        }
        amount = animationStart + (target - animationStart) * SpaceDockMagnification.eased(progress)
    }

    private func finishCollapse() {
        lastCollapse = Date()
        magnification = nil
        keys = []
        indexByKey = [:]
        setExpanded(false)
    }

    private func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }
        isExpanded = expanded
        onExpansionChange?(expanded)
    }
}
