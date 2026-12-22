//
//  StackBarDropZoneTests.swift
//  RaptoTests
//
//  The Stack Bar's drop zones, its glass setting, the front-marker override and the cycle path,
//  with synthetic windows and temporary storage only.
//

import Testing
import Foundation
import CoreGraphics
import AppKit
@testable import Rapto

@Suite("Stack Bar drop zones")
struct StackBarDropZoneTests {
    private let slot = CGRect(x: 100, y: 40, width: 800, height: 600)
    private let screenHeight: CGFloat = 1080

    private var zones: [GroupIndicatorDropZone] {
        GroupIndicatorDropZones.zones(forSlotCG: slot, primaryScreenHeight: screenHeight, windowCount: 3, size: .medium)
    }

    private func zone(_ position: GroupIndicatorPosition) -> GroupIndicatorDropZone {
        zones.first { $0.position == position }!
    }

    @Test("There is a zone for each of the eight positions, in the bar's size and orientation there")
    func zoneFrames() {
        let all = zones
        #expect(all.map(\.position) == GroupIndicatorPosition.allCases)
        #expect(all.count == 8)

        let horizontal = GroupIndicatorGeometry.badgeSize(windowCount: 3, size: .medium, orientation: .horizontal)
        let vertical = GroupIndicatorGeometry.badgeSize(windowCount: 3, size: .medium, orientation: .vertical)
        let margin = GroupIndicatorGeometry.slotMargin
        let appKitSlot = NSRect(x: slot.minX, y: screenHeight - slot.maxY, width: slot.width, height: slot.height)

        for zone in all {
            let expected = zone.position.orientation == .vertical ? vertical : horizontal
            #expect(zone.frame.size == expected, "\(zone.position) size")
            #expect(appKitSlot.insetBy(dx: margin - 1, dy: margin - 1).contains(zone.frame), "\(zone.position) inside the window")
            #expect(zone.frame == GroupIndicatorGeometry.frame(
                forSlotCG: slot, primaryScreenHeight: screenHeight, windowCount: 3, size: .medium, position: zone.position
            ))
        }
        #expect(Set(all.map { "\($0.frame.origin)" }).count == 8, "no two zones overlap exactly")
    }

    @Test("Corners hug the corners and edge zones are centered on their edge")
    func zonePlacement() {
        let appKitSlot = NSRect(x: slot.minX, y: screenHeight - slot.maxY, width: slot.width, height: slot.height)
        let margin = GroupIndicatorGeometry.slotMargin
        #expect(zone(.topLeft).frame.minX == appKitSlot.minX + margin)
        #expect(zone(.topLeft).frame.maxY == appKitSlot.maxY - margin)
        #expect(zone(.bottomRight).frame.maxX == appKitSlot.maxX - margin)
        #expect(zone(.bottomRight).frame.minY == appKitSlot.minY + margin)
        #expect(abs(zone(.top).frame.midX - appKitSlot.midX) <= 1)
        #expect(abs(zone(.bottom).frame.midX - appKitSlot.midX) <= 1)
        #expect(abs(zone(.left).frame.midY - appKitSlot.midY) <= 1)
        #expect(abs(zone(.right).frame.midY - appKitSlot.midY) <= 1)
    }

    @Test("A drop at a zone's center picks that zone")
    func nearestAtCenters() {
        let all = zones
        for zone in all {
            let center = CGPoint(x: zone.frame.midX, y: zone.frame.midY)
            #expect(GroupIndicatorDropZones.nearest(to: center, in: all) == zone.position)
        }
    }

    @Test("A drop picks the closest zone from anywhere in the window")
    func nearestFromAnywhere() {
        let all = zones
        let appKit = NSRect(x: slot.minX, y: screenHeight - slot.maxY, width: slot.width, height: slot.height)
        // Near each corner of the window, and beyond it
        #expect(GroupIndicatorDropZones.nearest(to: CGPoint(x: appKit.minX + 5, y: appKit.maxY - 5), in: all) == .topLeft)
        #expect(GroupIndicatorDropZones.nearest(to: CGPoint(x: appKit.maxX - 5, y: appKit.maxY - 5), in: all) == .topRight)
        #expect(GroupIndicatorDropZones.nearest(to: CGPoint(x: appKit.minX + 5, y: appKit.minY + 5), in: all) == .bottomLeft)
        #expect(GroupIndicatorDropZones.nearest(to: CGPoint(x: appKit.maxX + 300, y: appKit.minY - 300), in: all) == .bottomRight)
        // Middle of each edge, a little inside
        #expect(GroupIndicatorDropZones.nearest(to: CGPoint(x: appKit.midX, y: appKit.maxY - 60), in: all) == .top)
        #expect(GroupIndicatorDropZones.nearest(to: CGPoint(x: appKit.midX, y: appKit.minY + 60), in: all) == .bottom)
        #expect(GroupIndicatorDropZones.nearest(to: CGPoint(x: appKit.minX + 60, y: appKit.midY), in: all) == .left)
        #expect(GroupIndicatorDropZones.nearest(to: CGPoint(x: appKit.maxX - 60, y: appKit.midY), in: all) == .right)
        #expect(GroupIndicatorDropZones.nearest(to: .zero, in: []) == nil)
    }

    @Test("The same drop point always gives the same zone, also in the dead center")
    func nearestIsDeterministic() {
        let all = zones
        let center = CGPoint(x: slot.midX, y: screenHeight - slot.midY)
        let first = GroupIndicatorDropZones.nearest(to: center, in: all)
        #expect(first != nil)
        for _ in 0..<5 { #expect(GroupIndicatorDropZones.nearest(to: center, in: all) == first) }
    }
}

@Suite("Stack Bar glass setting")
struct StackBarGlassSettingTests {
    private func makeDefaults() -> (UserDefaults, () -> Void) {
        let name = "StackBarGlassTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    @Test("Clear glass is the default and the other looks exist")
    func defaultGlass() {
        #expect(GroupIndicatorGlass.defaultValue == .clear)
        #expect(GroupIndicatorGlass.allCases == [.clear, .clearFrost, .frosted])
        #expect(GroupIndicatorGlass.clear.style == .clear)
        #expect(GroupIndicatorGlass.clearFrost.style == .clear)
        #expect(GroupIndicatorGlass.frosted.style == .regular)
        // The clearest look has no frost and the lightest dim; frost adds layers
        #expect(GroupIndicatorGlass.clear.frostAlpha == 0)
        #expect(GroupIndicatorGlass.clearFrost.frostAlpha > 0)
        #expect(GroupIndicatorGlass.clear.dimAlpha < GroupIndicatorGlass.clearFrost.dimAlpha)
    }

    @Test("A fresh install has no stored glass and gets the default")
    func freshInstall() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        #expect(GroupIndicatorGlass.load(from: defaults, finishMigration: true) == .clear)
        #expect(defaults.string(forKey: GroupIndicatorGlass.defaultsKey) == nil)
    }

    @Test("The old Transparency value picks the closest glass")
    func legacyMapping() {
        #expect(GroupIndicatorGlass.migrated(legacyTransparency: 1) == .clear)
        #expect(GroupIndicatorGlass.migrated(legacyTransparency: 0.6) == .clear)
        #expect(GroupIndicatorGlass.migrated(legacyTransparency: 0.5) == .clear)
        #expect(GroupIndicatorGlass.migrated(legacyTransparency: 0.35) == .clearFrost)
        #expect(GroupIndicatorGlass.migrated(legacyTransparency: 0.1) == .frosted)
        #expect(GroupIndicatorGlass.migrated(legacyTransparency: 0) == .frosted)
        #expect(GroupIndicatorGlass.migrated(legacyTransparency: .nan) == .clear)
    }

    @Test("Loading migrates the old key once: the glass is stored and the old key goes")
    func migrationStoresAndRemoves() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        defaults.set(0.05, forKey: GroupIndicatorGlass.legacyTransparencyKey)
        #expect(GroupIndicatorGlass.load(from: defaults, finishMigration: true) == .frosted)
        #expect(defaults.string(forKey: GroupIndicatorGlass.defaultsKey) == "Frosted")
        #expect(defaults.object(forKey: GroupIndicatorGlass.legacyTransparencyKey) == nil)
        #expect(GroupIndicatorGlass.load(from: defaults, finishMigration: true) == .frosted)
    }

    @Test("Without finishing the migration the stored values are left alone")
    func readOnlyLoad() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        defaults.set(0.3, forKey: GroupIndicatorGlass.legacyTransparencyKey)
        #expect(GroupIndicatorGlass.load(from: defaults, finishMigration: false) == .clearFrost)
        #expect(defaults.object(forKey: GroupIndicatorGlass.legacyTransparencyKey) != nil)
        #expect(defaults.string(forKey: GroupIndicatorGlass.defaultsKey) == nil)
    }

    @Test("A stored glass wins over the old value, and an unknown stored value falls back")
    func storedWins() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        defaults.set("ClearFrost", forKey: GroupIndicatorGlass.defaultsKey)
        defaults.set(0.0, forKey: GroupIndicatorGlass.legacyTransparencyKey)
        #expect(GroupIndicatorGlass.load(from: defaults, finishMigration: true) == .clearFrost)
        #expect(defaults.object(forKey: GroupIndicatorGlass.legacyTransparencyKey) == nil)

        defaults.set("Nonsense", forKey: GroupIndicatorGlass.defaultsKey)
        #expect(GroupIndicatorGlass.load(from: defaults, finishMigration: true) == .clear)
    }

    @Test("The glass is part of a settings backup as a string; the old key still imports")
    func backupKeys() {
        #expect(SettingsBackup.settingKeys.contains("groupIndicatorGlass"))
        #expect(SettingsBackup.expectedValueKind(forKey: "groupIndicatorGlass") == .string)
        #expect(SettingsBackup.settingKeys.contains("groupIndicatorTransparency"))
    }
}

@Suite("Stack Bar front marker")
struct StackBarFrontMarkerTests {
    private let key = "display|space|slot"

    @Test("After a press the marker stays on the new window while the window server still shows the old one")
    func holdsUntilServerCatchesUp() {
        var override = GroupIndicatorFrontOverride()
        override.note(2, replacing: 1, key: key, now: 100)
        #expect(override.resolve(key: key, serverFront: 1, members: [1, 2, 3], now: 100.1) == 2)
        #expect(override.resolve(key: key, serverFront: nil, members: [1, 2, 3], now: 100.1) == 2)
        // The window server agrees: the override is spent
        #expect(override.resolve(key: key, serverFront: 2, members: [1, 2, 3], now: 100.2) == 2)
        #expect(override.current(key: key, now: 100.3) == nil || override.resolve(key: key, serverFront: 1, members: [1, 2, 3], now: 100.3) == 1)
    }

    @Test("Something else coming to the front, a closed window or time running out ends the override")
    func endsOverride() {
        var other = GroupIndicatorFrontOverride()
        other.note(2, replacing: 1, key: key, now: 0)
        #expect(other.resolve(key: key, serverFront: 3, members: [1, 2, 3], now: 0.1) == 3)

        var gone = GroupIndicatorFrontOverride()
        gone.note(2, replacing: 1, key: key, now: 0)
        #expect(gone.resolve(key: key, serverFront: 1, members: [1, 3], now: 0.1) == 1)

        var late = GroupIndicatorFrontOverride()
        late.note(2, replacing: 1, key: key, now: 0)
        #expect(late.resolve(key: key, serverFront: 1, members: [1, 2], now: GroupIndicatorFrontOverride.lifetime + 0.1) == 1)
        #expect(late.current(key: key, now: GroupIndicatorFrontOverride.lifetime + 0.1) == nil)
    }

    @Test("Rapid presses keep the latest window marked even when the window server shows a half-way answer")
    func rapidPresses() {
        var override = GroupIndicatorFrontOverride()
        override.note(2, replacing: 1, key: key, now: 0)
        override.note(3, replacing: 2, key: key, now: 0.05)
        #expect(override.current(key: key, now: 0.06) == 3)
        #expect(override.resolve(key: key, serverFront: 1, members: [1, 2, 3], now: 0.07) == 3)
        #expect(override.resolve(key: key, serverFront: 2, members: [1, 2, 3], now: 0.08) == 3)
        #expect(override.resolve(key: key, serverFront: 3, members: [1, 2, 3], now: 0.09) == 3)
    }

    @Test("Bars that are gone lose their override")
    func prune() {
        var override = GroupIndicatorFrontOverride()
        override.note(2, replacing: 1, key: key, now: 0)
        override.prune(keeping: ["other"])
        #expect(override.current(key: key, now: 0.1) == nil)
        #expect(override.resolve(key: key, serverFront: 1, members: [1, 2], now: 0.1) == 1)
    }
}

@Suite("Stack Bar cycle path")
@MainActor
struct StackBarCycleTests {
    private final class CountingIndicators: FloatingGroupIndicatorManager {
        var polls = 0
        override func updateIndicators() { polls += 1 }
    }

    private func makeWindow(id: CGWindowID, frame: CGRect) -> WindowInfo {
        WindowInfo(
            windowID: id, ownerPID: pid_t(900 + id), title: "W\(id)", ownerName: "App\(id)",
            bundleIdentifier: "com.test.app\(id)", frame: frame
        )
    }

    @Test("A cycle key press moves the bar's marker at once, without waiting for a window poll")
    func cycleUpdatesModelWithoutPoll() throws {
        let state = AppState(startServices: false)
        let screen = state.screenManager.activeScreen()
        let screenID = state.screenManager.identifier(for: screen)
        let spaceID = state.spaceID(for: screen)
        let visible = state.screenManager.convertToCGCoordinates(frame: state.screenManager.visibleFrame(for: screen), for: screen)
        let first = makeWindow(id: 401, frame: visible)
        let second = makeWindow(id: 402, frame: visible)
        let third = makeWindow(id: 403, frame: visible)
        state.layoutManager.setLayout(template: PredefinedTemplates.halvesVertical, windows: [first],
                                      forScreenID: screenID, spaceID: spaceID)
        state.layoutManager.addWindowToSlot(second, slotIndex: 0, forScreenID: screenID)
        state.layoutManager.addWindowToSlot(third, slotIndex: 0, forScreenID: screenID)

        let indicators = CountingIndicators(appState: state)
        let model = GroupIndicatorModel(
            items: [401, 402, 403].map { GroupIndicatorItem(id: $0, icon: nil, isNotResponding: false) },
            activeWindowID: 401, size: .medium, position: .topRight,
            isScrollEnabled: false, onSelect: { _ in }, onStep: { _ in }
        )
        indicators.installBarForTesting(key: "bar", windows: [first, second, third], model: model)
        state.groupIndicatorManager = indicators

        // The window server keeps reporting 401 in front: no poll has run
        state.activeWindowsProvider = { [first, second, third] }
        state.frontmostAppPIDProvider = { first.ownerPID }
        state.spaceBarController.frontmostPIDProvider = { first.ownerPID }
        state.spaceBarController.focusedWindowIDProvider = { _ in 401 }
        var raised: [CGWindowID] = []
        state.actionRaiseWindowHandler = { window, _ in
            raised.append(window.windowID)
            return true
        }

        #expect(state.cycleActiveWindowGroup(direction: .forward).isPerformed)
        #expect(model.activeWindowID == 402)
        #expect(indicators.polls == 0)
        #expect(raised == [402])

        // A quick second press, still before any poll: the marker follows
        #expect(state.cycleActiveWindowGroup(direction: .forward).isPerformed)
        #expect(model.activeWindowID == 403)
        #expect(indicators.polls == 0)

        #expect(state.cycleActiveWindowGroup(direction: .backward).isPerformed)
        #expect(model.activeWindowID == 402)
        #expect(indicators.polls == 0)

        // One refresh is queued for after the last press, not one per press
        let refresh = try #require(state.indicatorUpdateWorkItem)
        refresh.perform()
        refresh.cancel()
        #expect(indicators.polls == 1)
    }
}
