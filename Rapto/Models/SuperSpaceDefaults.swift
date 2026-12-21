//
//  SuperSpaceDefaults.swift
//  Rapto
//
//  First-launch values: the setup the owner used every day in Rapto, so a new install
//  needs no tuning. Registered defaults never overwrite a saved choice.
//

import Foundation

enum SuperSpaceDefaults {
    /// Space-switch animation when changing desktops by shortcut or from the Space Dock.
    static let desktopAnimationKey = "desktopSwitchAnimation"

    static func register(in defaults: UserDefaults = .standard) {
        defaults.register(defaults: values)
    }

    /// Kept apart from `register` so tests can read it: registered defaults are shared by the whole process.
    static let values: [String: Any] = [
        "defaultModeForNewSpaces": TilingMode.autoTiling.rawValue,
        "windowGap": 8.0,
        "screenEdgeGap": 0.0,
        "highlightActiveWindow": true,
        "highlightBorderWidth": 1.0,
        "groupIndicatorsHidden": false,
        "showsSpaceBar": true,
        "spaceBarStyle": SpaceBarStyle.glass.rawValue,
        "appTheme": "liquidGlass",
        "focusModeEnabled": false,
        "focusModeDoubleTapEnabled": false,
        "floatingDoubleTapEnabled": false,
        "hasCompletedOnboarding": true,
        "hasCompletedSetupGuide": true,
        "showsHints": false,
        // The Super Space shortcuts (HotkeyPreset.superSpace); tests use their own defaults and keep Rapto's.
        "hotkeyPresetType": HotkeyPresetType.superSpace.rawValue,
        "hotkeyBasePresetType": HotkeyPresetType.superSpace.rawValue,
        desktopAnimationKey: DesktopSwitchAnimation.normal.rawValue
    ]
}
