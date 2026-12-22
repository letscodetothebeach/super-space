//
//  SuperSpaceShortcutRows.swift
//  Rapto
//
//  The rows of Super Space's Shortcuts page, as data: the page draws them, and a test checks that
//  every action bound in the Super Space preset has a row, so no key can be left without a place
//  to change it.
//

import Foundation

enum SuperSpaceShortcutRows {
    struct Section {
        let title: String
        let icon: String
        let actions: [HotkeyAction]
        /// Shown under a disclosure group after `actions`, with its title.
        let foldedTitle: String?
        let foldedActions: [HotkeyAction]
    }

    static let sections: [Section] = [
        Section(title: "Focus", icon: "arrow.up.left.and.arrow.down.right",
                actions: [.focusUp, .focusLeft, .focusDown, .focusRight], foldedTitle: nil, foldedActions: []),
        Section(title: "Swap", icon: "arrow.left.arrow.right",
                actions: [.swapUp, .swapLeft, .swapDown, .swapRight], foldedTitle: nil, foldedActions: []),
        Section(title: "Layout", icon: "rectangle.split.2x1",
                actions: [.toggleLayout, .cycleSuperLayout], foldedTitle: nil, foldedActions: []),
        Section(title: "Display", icon: "display.2",
                actions: [.moveToNextScreen], foldedTitle: nil, foldedActions: []),
        Section(title: "Stack", icon: "square.stack",
                actions: [.cycleGroupForward, .cycleGroupBackward], foldedTitle: nil, foldedActions: []),
        Section(title: "Desktops", icon: "rectangle.stack",
                actions: [.switchToPreviousDesktop, .switchToNextDesktop],
                foldedTitle: "Desktop 1 to 9", foldedActions: HotkeyAction.switchToDesktopNumbered),
        Section(title: "Pause", icon: "pause.circle",
                actions: [.togglePause], foldedTitle: nil, foldedActions: [])
    ]

    /// Every action that has a row.
    static var allActions: [HotkeyAction] {
        sections.flatMap { $0.actions + $0.foldedActions }
    }
}
