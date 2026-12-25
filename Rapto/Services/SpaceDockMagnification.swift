//
//  SpaceDockMagnification.swift
//  Rapto
//
//  The arithmetic of the Space Dock's hover magnification and its size settings. Pure value
//  types, so the geometry can be tested without a window.
//

import CoreGraphics
import Foundation

/// How far the app icons grow under the pointer, as a number: the scale of the icon right under the
/// pointer. 1 is off. Stored under `spaceBarMagnificationScale`.
nonisolated enum SpaceDockMagnificationScale {
    static let storageKey = "spaceBarMagnificationScale"
    /// The key of version 0.1.8 and earlier: "off", "small", "medium" or "large". Read once, then removed.
    static let legacyStorageKey = "spaceBarMagnification"

    static let off: CGFloat = 1
    static let maximum: CGFloat = 3
    static let `default`: CGFloat = 2
    /// Below this the setting is Off, so the slider has a clear stop at its left end.
    static let snapsToOffBelow: CGFloat = 1.1
    static let step: CGFloat = 0.05

    static func isOn(_ scale: CGFloat) -> Bool { scale > off }

    /// What the slider and the stored value allow: Off below 1.1, steps of 0.05, at most 3. A value that
    /// is not a number is the default.
    static func normalized(_ value: Double) -> CGFloat {
        guard value.isFinite else { return `default` }
        let clamped = min(max(CGFloat(value), off), maximum)
        if clamped < snapsToOffBelow { return off }
        // Dividing by the number of steps per unit, so 1.15 comes out as 1.15 and not 1.1500000000000001
        let perUnit = (1 / step).rounded()
        return min((clamped * perUnit).rounded() / perUnit, maximum)
    }

    /// "Off", or "2.0x".
    static func title(for scale: CGFloat) -> String {
        isOn(scale) ? String(format: "%.1fx", Double(scale)) : "Off"
    }

    /// The scale of a stored level of version 0.1.8; nil for anything else.
    static func scale(forLegacyLevel level: String?) -> CGFloat? {
        switch level {
        case "off": return 1
        case "small": return 1.5
        case "medium": return 2
        case "large": return 2.5
        default: return nil
        }
    }

    /// The stored scale. A number under the new key wins. Otherwise the old key is converted, and either
    /// way the old key is removed, so it is read once.
    static func load(from defaults: UserDefaults) -> CGFloat {
        defer { defaults.removeObject(forKey: legacyStorageKey) }
        if let number = defaults.object(forKey: storageKey) as? NSNumber {
            return normalized(number.doubleValue)
        }
        if let migrated = scale(forLegacyLevel: defaults.string(forKey: legacyStorageKey)) {
            defaults.set(Double(migrated), forKey: storageKey)
            return migrated
        }
        return `default`
    }
}

/// The size of the icons in the dock. Stored under `spaceBarSize`.
nonisolated enum SpaceDockSize: String, CaseIterable, Identifiable, Sendable {
    case small
    case medium
    case large

    static let `default`: SpaceDockSize = .medium

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    /// Height of the pill around the icons, beyond the icon itself.
    static let chromeHeight: CGFloat = 6

    /// Medium follows the menu bar's own icons: 16 pt in a 24 pt bar, up to 20 pt in taller ones.
    /// Small and Large scale that, and the pill never grows taller than the menu bar.
    func iconSize(menuBarHeight: CGFloat) -> CGFloat {
        let medium = min(max((menuBarHeight * 0.6).rounded(), 16), 20)
        switch self {
        case .medium:
            return medium
        case .small:
            return max(12, (medium * 0.8).rounded())
        case .large:
            let fitting = max(medium, menuBarHeight - Self.chromeHeight)
            return min((medium * 1.25).rounded(), fitting)
        }
    }

    init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .default
    }
}

/// Icon scales and the shift of the pill while the pointer moves over the dock. All x values are
/// relative to the centre of the pill at rest.
///
/// Each icon owns a cell one `pitch` wide. Under magnification the cell grows by
/// `extraWidth(of:)`, spreading its neighbours apart. The pill grows by `totalExtra` and is
/// shifted by `pillOffset`, which keeps the point under the pointer where it was: nothing
/// slides beneath the pointer while it moves.
nonisolated struct SpaceDockMagnification: Equatable, Sendable {
    /// Centres of the icon cells at rest, ascending.
    let restCenters: [CGFloat]
    let iconSize: CGFloat
    /// Width of a cell at rest: the icon and the gap to the next one.
    let pitch: CGFloat
    /// Scale of the icon right under the pointer.
    let maxScale: CGFloat

    /// Icons farther than this from the pointer keep their size: about two and a half cells.
    var radius: CGFloat { pitch * 2.5 }

    init(restCenters: [CGFloat], iconSize: CGFloat, pitch: CGFloat, maxScale: CGFloat) {
        self.restCenters = restCenters
        self.iconSize = iconSize
        self.pitch = max(pitch, 1)
        self.maxScale = max(maxScale, 1)
    }

    /// Scale of icon `index` for a pointer at `pointer`; `amount` fades the effect in (0...1).
    func scale(at index: Int, pointer: CGFloat, amount: CGFloat) -> CGFloat {
        guard restCenters.indices.contains(index) else { return 1 }
        return scale(atRestCenter: restCenters[index], pointer: pointer, amount: amount)
    }

    /// Scale of an icon whose rest centre is `center`.
    func scale(atRestCenter center: CGFloat, pointer: CGFloat, amount: CGFloat) -> CGFloat {
        let distance = abs(pointer - center)
        guard distance < radius else { return 1 }
        let falloff = cos(CGFloat.pi / 2 * distance / radius)
        return 1 + min(max(amount, 0), 1) * (maxScale - 1) * falloff * falloff
    }

    func scales(pointer: CGFloat, amount: CGFloat) -> [CGFloat] {
        restCenters.indices.map { scale(at: $0, pointer: pointer, amount: amount) }
    }

    /// How much wider the cell of icon `index` is than at rest.
    func extraWidth(at index: Int, pointer: CGFloat, amount: CGFloat) -> CGFloat {
        iconSize * (scale(at: index, pointer: pointer, amount: amount) - 1)
    }

    /// How much wider the whole pill is than at rest.
    func totalExtra(pointer: CGFloat, amount: CGFloat) -> CGFloat {
        restCenters.indices.reduce(0) { $0 + extraWidth(at: $1, pointer: pointer, amount: amount) }
    }

    /// The part of the extra width that lies left of the rest position `x`: a cell contributes its
    /// extra in proportion to how much of it is left of `x`.
    func extraLeft(of x: CGFloat, pointer: CGFloat, amount: CGFloat) -> CGFloat {
        var sum: CGFloat = 0
        for index in restCenters.indices {
            let cellMinX = restCenters[index] - pitch / 2
            let share = min(max((x - cellMinX) / pitch, 0), 1)
            if share > 0 {
                sum += extraWidth(at: index, pointer: pointer, amount: amount) * share
            }
        }
        return sum
    }

    /// Horizontal shift of the pill from where a pill of its grown width would be centred. The
    /// pill is laid out centred in the panel, then moved by this much.
    func pillOffset(pointer: CGFloat, amount: CGFloat) -> CGFloat {
        totalExtra(pointer: pointer, amount: amount) / 2 - extraLeft(of: pointer, pointer: pointer, amount: amount)
    }

    /// Where the point at rest position `x` sits once the dock is magnified, relative to the centre
    /// of the (shifted) panel.
    func displaced(_ x: CGFloat, pointer: CGFloat, amount: CGFloat) -> CGFloat {
        x + extraLeft(of: x, pointer: pointer, amount: amount) - extraLeft(of: pointer, pointer: pointer, amount: amount)
    }

    // MARK: Frames from rest frames

    /// The dock never changes its layout while magnified: icons and plates are moved by transforms.
    /// These map a frame laid out at rest, in the pill's own coordinates (origin top left of the pill at
    /// rest), to where it is drawn, in panel coordinates. `restWidth` is the pill's width at rest and
    /// `panelWidth` the width of the panel, which is centred on the pill.

    /// The panel x of the rest x `x`, in pill coordinates.
    func panelX(_ x: CGFloat, restWidth: CGFloat, panelWidth: CGFloat, pointer: CGFloat, amount: CGFloat) -> CGFloat {
        panelWidth / 2 + displaced(x - restWidth / 2, pointer: pointer, amount: amount)
    }

    /// A plate or the pill: it keeps its height and stretches, its edges following the icons.
    func stretchedFrame(of rest: CGRect, restWidth: CGFloat, panelWidth: CGFloat, pointer: CGFloat, amount: CGFloat) -> CGRect {
        let minX = panelX(rest.minX, restWidth: restWidth, panelWidth: panelWidth, pointer: pointer, amount: amount)
        let maxX = panelX(rest.maxX, restWidth: restWidth, panelWidth: panelWidth, pointer: pointer, amount: amount)
        return CGRect(x: minX, y: rest.minY, width: maxX - minX, height: rest.height)
    }

    /// An icon: it grows from its top centre, which moves with the spreading of its neighbours.
    func grownFrame(of rest: CGRect, restWidth: CGFloat, panelWidth: CGFloat, pointer: CGFloat, amount: CGFloat) -> CGRect {
        let scale = scale(atRestCenter: rest.midX - restWidth / 2, pointer: pointer, amount: amount)
        let centerX = panelX(rest.midX, restWidth: restWidth, panelWidth: panelWidth, pointer: pointer, amount: amount)
        return CGRect(x: centerX - rest.width * scale / 2, y: rest.minY, width: rest.width * scale, height: rest.height * scale)
    }

    /// The icon the pointer is closest to.
    func nearestIndex(to pointer: CGFloat) -> Int? {
        restCenters.indices.min { abs(restCenters[$0] - pointer) < abs(restCenters[$1] - pointer) }
    }

    /// The most the pill can grow, for any pointer position: bounds the room a panel must reserve.
    func maximumExtra(amount: CGFloat = 1) -> CGFloat {
        guard let first = restCenters.first, let last = restCenters.last else { return 0 }
        var best: CGFloat = 0
        var pointer = first - radius
        while pointer <= last + radius {
            best = max(best, totalExtra(pointer: pointer, amount: amount))
            pointer += 1
        }
        return best
    }

    /// Gap between two icon cells; with the icon it makes the pitch.
    static let cellGap: CGFloat = 4

    // MARK: Panel room

    /// Points added on each side of the panel while it is magnified; even, so the pill stays put.
    static let horizontalRoom: CGFloat = 100
    /// Room for the Dock-style name label under the largest icon.
    static let labelHeight: CGFloat = 22

    /// Points added below the panel for the icons growing downward and the name label.
    static func verticalRoom(iconSize: CGFloat, maxScale: CGFloat) -> CGFloat {
        (iconSize * (maxScale - 1)).rounded(.up) + labelHeight + 6
    }

    /// The panel while the pointer is on the dock: wider on both sides and taller downward. The top
    /// edge, and with it the pill, stays exactly where it is.
    static func expandedFrame(rest: CGRect, horizontal: CGFloat, below: CGFloat) -> CGRect {
        CGRect(x: rest.minX - horizontal, y: rest.minY - below, width: rest.width + 2 * horizontal, height: rest.height + below)
    }

    /// The pointer keeps the magnification while it is over the pill or over an icon, grown or not.
    static func keepsMagnification(at point: CGPoint, pill: CGRect, icons: [CGRect]) -> Bool {
        pill.contains(point) || icons.contains { $0.contains(point) }
    }

    // MARK: Animation

    /// Ease-in-out for the fade of `amount` between 0 and 1.
    static func eased(_ progress: CGFloat) -> CGFloat {
        let t = min(max(progress, 0), 1)
        return t * t * (3 - 2 * t)
    }
}
