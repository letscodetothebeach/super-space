//
//  MenuBarSnapshot.swift
//  Rapto
//
//  What the menu bar item and its menu show, as plain values. AppState is read into a snapshot
//  when something on screen may have changed; SwiftUI redraws only when the snapshot differs.
//

import Foundation

/// The symbol and text of the menu bar item.
struct MenuBarLabelContent: Equatable {
    let symbol: String
    /// The desktop number, or empty when there is none to show.
    let text: String

    /// The rules for the menu bar item: a warning without window access, a pause icon while
    /// paused, otherwise the layout of the desktop being worked on and its number.
    static func make(hasAccessibility: Bool, isPaused: Bool, layout: SuperLayout?, desktopNumber: Int?) -> MenuBarLabelContent {
        if !hasAccessibility {
            return MenuBarLabelContent(symbol: "exclamationmark.triangle.fill", text: "")
        }
        if isPaused {
            return MenuBarLabelContent(symbol: "pause.rectangle", text: "")
        }
        let symbol: String
        switch layout {
        case .tile: symbol = "rectangle.split.1x2"
        case .full: symbol = "rectangle.inset.filled"
        case nil: symbol = "rectangle.dashed"
        }
        return MenuBarLabelContent(symbol: symbol, text: desktopNumber.map(String.init) ?? "")
    }
}

struct MenuBarSnapshot: Equatable {
    struct ScreenRow: Equatable, Identifiable {
        let screenID: String
        /// "Desktop 2", or "Display · Desktop 2" with several displays.
        let title: String
        let layout: SuperLayout?

        var id: String { screenID }
    }

    /// The frontmost app when it can be managed; offered in the "Never Tile" toggle.
    struct FrontApp: Equatable {
        let name: String
        let bundleID: String
        let isIgnored: Bool
    }

    let label: MenuBarLabelContent
    /// Title of the warning row, shown while window control is limited or off; nil when fully allowed.
    let accessWarningTitle: String?
    let isPaused: Bool
    let screens: [ScreenRow]
    let frontApp: FrontApp?
    let showsSpaceDock: Bool
    /// Keys of the menu's actions in the active preset; nil when unbound.
    let toggleLayoutKey: HotkeyBinding?
    let cycleLayoutKey: HotkeyBinding?
    let pauseKey: HotkeyBinding?
}
