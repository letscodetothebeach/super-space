//
//  DisplayChangeTests.swift
//  RaptoTests
//
//  The Move to Other Display shortcut, and what happens to windows when a display is connected or
//  disconnected. Every rule is driven with synthetic displays and windows, in CG coordinates.
//

import Testing
import Foundation
import CoreGraphics
@testable import Rapto

/// The setup of the report: a 2560x1440 main display and the 1512x982 built-in to its left, 282 pt lower.
private enum Rig {
    static let dell = DisplayInfo(
        id: "dell", frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 0, y: 25, width: 2560, height: 1415))
    static let builtIn = DisplayInfo(
        id: "builtin", frame: CGRect(x: -1512, y: 282, width: 1512, height: 982),
        visibleFrame: CGRect(x: -1512, y: 307, width: 1512, height: 957))
}

@Suite("Move to Other Display")
struct MoveToOtherDisplayTests {
    @Test("Option+G is the default and uses a key no other default uses")
    func defaultBinding() {
        let bindings = HotkeyPreset.superSpace.bindings
        #expect(bindings[.moveToNextScreen] == HotkeyBinding(keyCode: 0x05, modifiers: UInt32(0x0800)))
        #expect(Set(bindings.values).count == bindings.count)
        #expect(HotkeyAction.moveToNextScreen.rawValue == "move_to_next_screen")
        #expect(HotkeyAction.moveToNextScreen.displayName == "Move to Other Display")
    }

    @Test("It has a row on the Shortcuts page")
    func hasRow() {
        #expect(SuperSpaceShortcutRows.allActions.contains(.moveToNextScreen))
    }

    @Test("It is found by Settings search")
    func searchable() {
        #expect(SettingsSearch.filter(query: "other display").contains { $0.id == "shortcuts.moveToOtherDisplay" })
    }

    @Test("A user with saved shortcuts gets the new default unless Option+G is already theirs")
    func savedBindingsGetTheDefault() {
        let base = HotkeyPreset.superSpace.bindings
        let other = HotkeyBinding(keyCode: 0x0F, modifiers: UInt32(0x0800))
        let merged = HotkeyPresetStorage.customBindings(base: base, custom: [.focusUp: other])
        #expect(merged[.moveToNextScreen] == base[.moveToNextScreen])

        let taken = HotkeyBinding(keyCode: 0x05, modifiers: UInt32(0x0800))
        let masked = HotkeyPresetStorage.customBindings(base: base, custom: [.focusUp: taken])
        #expect(masked[.moveToNextScreen] == nil)
        #expect(masked[.focusUp] == taken)

        let remapped = HotkeyBinding(keyCode: 0x2D, modifiers: UInt32(0x0800))
        #expect(HotkeyPresetStorage.customBindings(base: base, custom: [.moveToNextScreen: remapped])[.moveToNextScreen] == remapped)
        #expect(HotkeyPresetStorage.customBindings(base: base, custom: [.moveToNextScreen: .cleared])[.moveToNextScreen] == nil)
    }

    @Test("One display or a native full screen window: nothing to do")
    func noOps() {
        #expect(!OtherDisplayMove.isPossible(displayCount: 1, isNativeFullScreen: false))
        #expect(!OtherDisplayMove.isPossible(displayCount: 2, isNativeFullScreen: true))
        #expect(OtherDisplayMove.isPossible(displayCount: 2, isNativeFullScreen: false))
    }

    @Test("The window keeps its relative place and size, fully inside the target")
    func relativePlace() {
        let window = CGRect(x: 756, y: 307, width: 756, height: 478)  // right half of the built-in, top
        let frame = OtherDisplayMove.targetFrame(window: window, source: Rig.builtIn, target: Rig.dell, origin: nil)
        #expect(abs(frame.minX - 1280) < 0.5 && abs(frame.width - 1280) < 0.5)
        #expect(Rig.dell.visibleFrame.contains(frame))
    }

    @Test("A window that sticks out of the source is pulled inside the target")
    func clampsIntoTarget() {
        let window = CGRect(x: -1700, y: 200, width: 700, height: 500)  // left of and above the built-in
        let frame = OtherDisplayMove.targetFrame(window: window, source: Rig.builtIn, target: Rig.dell, origin: nil)
        #expect(Rig.dell.visibleFrame.contains(frame))
        #expect(frame.size.width > 0)
    }

    @Test("A window larger than the target shrinks to it")
    func largerThanTarget() {
        let window = CGRect(x: 0, y: 25, width: 2560, height: 1415)
        let frame = OtherDisplayMove.targetFrame(window: window, source: Rig.dell, target: Rig.builtIn, origin: nil)
        #expect(frame == Rig.builtIn.visibleFrame)
    }

    @Test("Pressing twice brings the window back to where it was")
    func twiceComesBack() {
        let start = CGRect(x: 300, y: 200, width: 900, height: 700)
        let there = OtherDisplayMove.targetFrame(window: start, source: Rig.dell, target: Rig.builtIn, origin: nil)
        let origin = OtherDisplayMove.Origin(fromDisplayID: "dell", toDisplayID: "builtin", frame: start)
        let back = OtherDisplayMove.targetFrame(window: there, source: Rig.builtIn, target: Rig.dell, origin: origin)
        #expect(back == start)
        // An origin for another pair of displays is ignored: the relative mapping applies.
        let stale = OtherDisplayMove.Origin(fromDisplayID: "dell", toDisplayID: "third", frame: CGRect(x: 5, y: 40, width: 100, height: 100))
        #expect(OtherDisplayMove.targetFrame(window: there, source: Rig.builtIn, target: Rig.dell, origin: stale)
                == DisplayGeometry.relativeFrame(there, from: Rig.builtIn.visibleFrame, to: Rig.dell.visibleFrame))
    }

    @Test("The way back is kept inside a visible frame that has changed")
    func wayBackFollowsResolutionChange() {
        let start = CGRect(x: 2000, y: 900, width: 900, height: 700)
        let origin = OtherDisplayMove.Origin(fromDisplayID: "dell", toDisplayID: "builtin", frame: start)
        let smaller = DisplayInfo(id: "dell", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                  visibleFrame: CGRect(x: 0, y: 25, width: 1920, height: 1055))
        let back = OtherDisplayMove.targetFrame(window: CGRect(x: -1000, y: 400, width: 500, height: 400),
                                                source: Rig.builtIn, target: smaller, origin: origin)
        #expect(smaller.visibleFrame.contains(back))
    }
}

@Suite("Display geometry")
struct DisplayGeometryTests {
    @Test("AppKit and CG conversions use the height of the display that is main now")
    func conversionFollowsMain() {
        // Built-in at AppKit (-1512, -300) with the Dell main (height 1440): CG y = 1440 - 682 = 758... checked both ways.
        let appKit = CGRect(x: -1512, y: -300, width: 1512, height: 982)
        let cgOnDell = DisplayGeometry.cgRect(fromAppKit: appKit, mainHeight: 1440)
        #expect(cgOnDell == CGRect(x: -1512, y: 758, width: 1512, height: 982))
        #expect(DisplayGeometry.appKitRect(fromCG: cgOnDell, mainHeight: 1440) == appKit)
        // The built-in becomes main: its origin is the new CG origin, the Dell is higher and to the right.
        let dellAppKit = CGRect(x: 1512, y: -458, width: 2560, height: 1440)
        let cgOnBuiltIn = DisplayGeometry.cgRect(fromAppKit: dellAppKit, mainHeight: 982)
        #expect(cgOnBuiltIn == CGRect(x: 1512, y: 0, width: 2560, height: 1440))
        #expect(DisplayGeometry.appKitRect(fromCG: cgOnBuiltIn, mainHeight: 982) == dellAppKit)
    }

    @Test("A frame fully inside is untouched; a larger one shrinks; one outside moves in")
    func fit() {
        let visible = CGRect(x: 0, y: 25, width: 1000, height: 800)
        #expect(DisplayGeometry.fit(CGRect(x: 100, y: 100, width: 300, height: 300), in: visible) == CGRect(x: 100, y: 100, width: 300, height: 300))
        #expect(DisplayGeometry.fit(CGRect(x: -50, y: -50, width: 3000, height: 3000), in: visible) == visible)
        #expect(DisplayGeometry.fit(CGRect(x: 900, y: 700, width: 300, height: 300), in: visible) == CGRect(x: 700, y: 525, width: 300, height: 300))
    }
}
