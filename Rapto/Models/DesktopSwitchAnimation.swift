//
//  DesktopSwitchAnimation.swift
//  Rapto
//
//  How a desktop switch started by Super Space looks: no animation, or the macOS slide
//  driven at one of three speeds.
//

import Foundation

enum DesktopSwitchAnimation: String, CaseIterable, Identifiable {
    case off
    case fast
    case normal
    case slow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .fast: return "Fast"
        case .normal: return "Normal"
        case .slow: return "Slow"
        }
    }

    /// How hard the synthetic trackpad flick is released, in desktops per second; nil switches at once.
    /// The Dock then plays its own slide, which a faster release shortens.
    var releaseVelocity: Double? {
        guard self != .off else { return nil }
        // A hidden preference tunes the speeds on a real Mac without a new build:
        // defaults write <bundle id> desktopSwitchVelocity.normal -float 8
        let tuned = UserDefaults.standard.double(forKey: "desktopSwitchVelocity." + rawValue)
        if tuned > 0 { return tuned }
        switch self {
        case .off: return nil
        case .fast: return 40
        case .normal: return 10
        case .slow: return 4
        }
    }

    /// How far the flick drags the desktop itself before letting go (0 to 1), and over how long.
    /// The Dock then slides only the rest, so a long, quick drag looks nearly instant but still moves.
    var drag: (fraction: Double, time: TimeInterval) {
        let defaults = UserDefaults.standard
        let fraction = defaults.object(forKey: "desktopSwitchDrag." + rawValue) as? Double
        let time = defaults.object(forKey: "desktopSwitchDragTime." + rawValue) as? Double
        switch self {
        case .fast: return (fraction ?? 0.75, time ?? 0.05)
        default: return (fraction ?? 0, time ?? 0)
        }
    }

    static var current: DesktopSwitchAnimation {
        UserDefaults.standard.string(forKey: SuperSpaceDefaults.desktopAnimationKey)
            .flatMap(DesktopSwitchAnimation.init(rawValue:)) ?? .normal
    }
}
