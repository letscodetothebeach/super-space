//
//  SpaceDockSettingsPageTests.swift
//  RaptoTests
//
//  The right-click menu of the Space Dock offers its settings page, and the preview in Settings can
//  not reach the desktops.
//

import Testing
import AppKit
@testable import Rapto

#if !RAPTO_HEADLESS_TESTS
@MainActor
@Suite("Space Dock settings page")
struct SpaceDockSettingsPageTests {
    private func menu(glyph: SpaceBarGlyph?) -> NSMenu? {
        guard let screen = NSScreen.screens.first else { return nil }
        let appState = AppState()
        let displayID = ScreenManager.displayUUID(for: screen)
        let space = SpaceBarSpace(id: 1, key: "dock-settings-test", number: 1, isCurrent: true, isFullScreen: false, glyphs: [])
        return appState.makeSpaceBarMenu(for: space, glyph: glyph, displayID: displayID, availableUpdateVersion: nil, switcherSnapshotProvider: { [] })
    }

    @Test("The desktop menu has Space Dock Settings, next to Settings")
    func desktopMenu() throws {
        guard let menu = menu(glyph: nil) else { return }
        let titles = menu.items.map(\.title)
        let dock = try #require(titles.firstIndex(of: AppState.spaceDockSettingsMenuTitle))
        #expect(AppState.spaceDockSettingsMenuTitle == "Space Dock Settings…")
        #expect(titles.contains("Settings…"))
        #expect(abs(dock - (titles.firstIndex(of: "Settings…") ?? dock)) == 1)
        #expect(menu.items[dock].isEnabled)
    }

    @Test("The app menu, opened on an app icon, has it too")
    func appMenu() {
        let glyph = SpaceBarGlyph(pid: 99990, bundleIdentifier: "com.example.dock-settings-test", appName: "Example", icon: NSImage(), windows: [])
        guard let menu = menu(glyph: glyph) else { return }
        #expect(menu.items.contains { $0.title == AppState.spaceDockSettingsMenuTitle })
        #expect(menu.items.contains { $0.title == "Example" && $0.submenu != nil })
    }
}
#endif
