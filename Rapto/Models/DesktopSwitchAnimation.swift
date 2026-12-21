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

    /// How long the slide to the next desktop takes, in seconds; nil switches at once.
    var duration: TimeInterval? {
        switch self {
        case .off: return nil
        case .fast: return 0.12
        case .normal: return 0.24
        case .slow: return 0.45
        }
    }

    static var current: DesktopSwitchAnimation {
        UserDefaults.standard.string(forKey: SuperSpaceDefaults.desktopAnimationKey)
            .flatMap(DesktopSwitchAnimation.init(rawValue:)) ?? .normal
    }
}
