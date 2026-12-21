//
//  HotkeyBinding+Menu.swift
//  Rapto
//
//  A hotkey as a menu key equivalent, so the menu bar menu shows each item's shortcut the way
//  macOS menus do.
//

import Carbon.HIToolbox
import SwiftUI

extension HotkeyBinding {
    /// The menu key equivalent, or nil for a key a menu cannot show.
    var menuShortcut: KeyboardShortcut? {
        guard !isCleared, let key = Self.menuKey(for: keyCode) else { return nil }
        var flags: SwiftUI.EventModifiers = []
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        return KeyboardShortcut(key, modifiers: flags)
    }

    private static func menuKey(for keyCode: UInt32) -> KeyEquivalent? {
        switch keyCode {
        case 0x7B: return .leftArrow
        case 0x7C: return .rightArrow
        case 0x7E: return .upArrow
        case 0x7D: return .downArrow
        case 0x30: return .tab
        case 0x31: return .space
        case 0x24, 0x4C: return .return
        case 0x33: return .delete
        case 0x75: return .deleteForward
        case 0x35: return .escape
        default:
            guard let character = layoutCharacter(for: keyCode)?.lowercased().first else { return nil }
            return KeyEquivalent(character)
        }
    }
}
