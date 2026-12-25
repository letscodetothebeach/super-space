//
//  SpaceDockMagnificationTests.swift
//  RaptoTests
//
//  The geometry of the Space Dock's hover magnification and the size settings. Pure values:
//  no windows, no desktop.
//

import Testing
import CoreGraphics
import Foundation
@testable import Rapto

@Suite("Space Dock magnification")
struct SpaceDockMagnificationTests {
    private func dock(count: Int = 13, iconSize: CGFloat = 16, scale: CGFloat = 2) -> SpaceDockMagnification {
        let pitch = iconSize + 4
        let centers = (0..<count).map { (CGFloat($0) - CGFloat(count - 1) / 2) * pitch }
        return SpaceDockMagnification(restCenters: centers, iconSize: iconSize, pitch: pitch, maxScale: scale)
    }

    @Test("Amount 0 changes nothing, whatever the pointer does")
    func noEffectAtAmountZero() {
        let magnification = dock()
        for pointer in stride(from: CGFloat(-200), through: 200, by: 7) {
            #expect(magnification.scales(pointer: pointer, amount: 0).allSatisfy { $0 == 1 })
            #expect(magnification.totalExtra(pointer: pointer, amount: 0) == 0)
            #expect(magnification.pillOffset(pointer: pointer, amount: 0) == 0)
        }
    }

    @Test("The icon under the pointer grows most and the scale falls off with distance")
    func monotonicOrder() {
        let magnification = dock()
        let pointer = magnification.restCenters[6]
        let scales = magnification.scales(pointer: pointer, amount: 1)
        #expect(abs(scales[6] - 2) < 0.0001)
        for step in 1..<6 {
            #expect(scales[6 + step] <= scales[6 + step - 1] + 0.0001)
            #expect(scales[6 - step] <= scales[6 - step + 1] + 0.0001)
        }
        #expect(scales[6 + 3] == 1)
        #expect(scales[0] == 1)
        // Between two icons both grow the same
        let between = (magnification.restCenters[5] + magnification.restCenters[6]) / 2
        let pair = magnification.scales(pointer: between, amount: 1)
        #expect(abs(pair[5] - pair[6]) < 0.0001)
        #expect(pair[5] > 1.5)
    }

    @Test("Growth is bounded by the largest scale and by the room the panel reserves")
    func boundedGrowth() {
        for scale in [1.5, 2.0, 2.5] as [CGFloat] {
            for iconSize in [12, 16, 20, 25] as [CGFloat] {
                let magnification = dock(iconSize: iconSize, scale: scale)
                var maxScaleSeen: CGFloat = 1
                for pointer in stride(from: CGFloat(-300), through: 300, by: 1) {
                    maxScaleSeen = max(maxScaleSeen, magnification.scales(pointer: pointer, amount: 1).max() ?? 1)
                }
                #expect(maxScaleSeen <= scale + 0.0001)
                #expect(magnification.maximumExtra() < SpaceDockMagnification.horizontalRoom)
            }
        }
        // An amount beyond 1 is clamped
        #expect(dock().scale(at: 6, pointer: 0, amount: 5) <= 2.0001)
    }

    @Test("The point under the pointer never moves, wherever the pointer is")
    func pointUnderPointerStaysFixed() {
        let magnification = dock()
        for amount in [0.25, 0.6, 1] as [CGFloat] {
            for pointer in stride(from: CGFloat(-160), through: 160, by: 3.5) {
                let displaced = magnification.displaced(pointer, pointer: pointer, amount: amount)
                #expect(abs(displaced - pointer) < 0.0001)
            }
        }
    }

    @Test("The pill grows only on the side the pointer leaves room for")
    func pillOffsetFollowsPointer() {
        let magnification = dock()
        let extra = magnification.totalExtra(pointer: 0, amount: 1)
        #expect(extra > 20)
        // Centred pointer: the pill grows evenly on both sides
        #expect(abs(magnification.pillOffset(pointer: 0, amount: 1)) < 0.5)
        // Pointer at the left end: nothing is left of it, so the pill grows to the right
        let leftEnd = magnification.restCenters[0]
        let leftExtra = magnification.totalExtra(pointer: leftEnd, amount: 1)
        #expect(magnification.pillOffset(pointer: leftEnd, amount: 1) > 0)
        #expect(magnification.pillOffset(pointer: leftEnd, amount: 1) <= leftExtra / 2 + 0.0001)
        // Right end: mirrored
        let rightEnd = magnification.restCenters[12]
        #expect(abs(magnification.pillOffset(pointer: rightEnd, amount: 1) + magnification.pillOffset(pointer: leftEnd, amount: 1)) < 0.0001)
        // The pill, grown and shifted, stays inside the room the panel reserves
        for pointer in stride(from: CGFloat(-160), through: 160, by: 2) {
            let grown = magnification.totalExtra(pointer: pointer, amount: 1)
            let offset = magnification.pillOffset(pointer: pointer, amount: 1)
            #expect(abs(offset) + grown / 2 <= SpaceDockMagnification.horizontalRoom)
        }
    }

    @Test("Cells next to the pointer are pushed away from it, never closer")
    func neighboursSpreadApart() {
        let magnification = dock()
        let pointer = magnification.restCenters[6] + 3
        let shifted = magnification.restCenters.map { magnification.displaced($0, pointer: pointer, amount: 1) }
        for index in 0..<6 {
            #expect(shifted[index] <= magnification.restCenters[index] + 0.0001)
        }
        for index in 7..<13 {
            #expect(shifted[index] >= magnification.restCenters[index] - 0.0001)
        }
        // Order is kept
        for index in 1..<13 { #expect(shifted[index] > shifted[index - 1]) }
    }

    @Test("Without icons nothing grows")
    func emptyDock() {
        let magnification = SpaceDockMagnification(restCenters: [], iconSize: 16, pitch: 20, maxScale: 2)
        #expect(magnification.totalExtra(pointer: 0, amount: 1) == 0)
        #expect(magnification.pillOffset(pointer: 0, amount: 1) == 0)
        #expect(magnification.nearestIndex(to: 0) == nil)
        #expect(magnification.maximumExtra() == 0)
    }

    @Test("The expanded panel keeps its top edge and grows evenly on both sides")
    func expandedFrameKeepsTopEdge() {
        let rest = CGRect(x: 1015, y: 1052, width: 530, height: 22)
        let room = SpaceDockMagnification.verticalRoom(iconSize: 16, maxScale: 2)
        let expanded = SpaceDockMagnification.expandedFrame(rest: rest, horizontal: 100, below: room)
        #expect(expanded.maxY == rest.maxY)
        #expect(expanded.midX == rest.midX)
        #expect(expanded.minX == 915)
        #expect(expanded.width == 730)
        #expect(room == CGFloat(44))
    }

    @Test("Magnification stays while the pointer is on the pill or a grown icon")
    func keepsMagnificationOnlyOnTheDock() {
        let pill = CGRect(x: 100, y: 0, width: 300, height: 22)
        let grownIcon = CGRect(x: 200, y: 2, width: 32, height: 32)
        let keeps = { (point: CGPoint) in
            SpaceDockMagnification.keepsMagnification(at: point, pill: pill, icons: [grownIcon])
        }
        #expect(keeps(CGPoint(x: 150, y: 10)))
        #expect(keeps(CGPoint(x: 210, y: 30)))
        #expect(!keeps(CGPoint(x: 150, y: 30)))
        #expect(!keeps(CGPoint(x: 20, y: 10)))
    }

    @Test("Easing runs from 0 to 1 and is clamped")
    func easing() {
        #expect(SpaceDockMagnification.eased(0) == 0)
        #expect(SpaceDockMagnification.eased(1) == 1)
        #expect(SpaceDockMagnification.eased(0.5) == 0.5)
        #expect(SpaceDockMagnification.eased(-1) == 0)
        #expect(SpaceDockMagnification.eased(2) == 1)
    }

    @Test("Medium is today's icon size; Small and Large scale it and the pill fits the menu bar")
    func sizes() {
        // 24 pt bar: 16, 30 pt bar: 18, 37 pt notched bar: 20
        #expect(SpaceDockSize.medium.iconSize(menuBarHeight: 24) == 16)
        #expect(SpaceDockSize.medium.iconSize(menuBarHeight: 30) == 18)
        #expect(SpaceDockSize.medium.iconSize(menuBarHeight: 37) == 20)
        for height in [22, 24, 25, 30, 37, 44] as [CGFloat] {
            let small = SpaceDockSize.small.iconSize(menuBarHeight: height)
            let medium = SpaceDockSize.medium.iconSize(menuBarHeight: height)
            let large = SpaceDockSize.large.iconSize(menuBarHeight: height)
            #expect(small < medium)
            #expect(large >= medium)
            if height >= 24 {
                #expect(large + SpaceDockSize.chromeHeight <= height)
            }
        }
        #expect(SpaceDockSize.large.iconSize(menuBarHeight: 24) == 18)
    }

    @Test("Unknown stored values fall back to the defaults")
    func storedValues() {
        #expect(SpaceDockSize(storedValue: nil) == .medium)
        #expect(SpaceDockSize(storedValue: "huge") == .medium)
        #expect(SpaceDockSize(storedValue: "large") == .large)
    }

    @Test("The new Space Dock settings are backed up with the right kind of value")
    func backupKnowsTheSettings() {
        #expect(SettingsBackup.settingKeys.contains("spaceBarSize"))
        #expect(SettingsBackup.settingKeys.contains("spaceBarMagnificationScale"))
        // Backups saved by 0.1.8 carry the old key, and still import
        #expect(SettingsBackup.settingKeys.contains("spaceBarMagnification"))
        #expect(SettingsBackup.settingKeys.contains("spaceBarShowsOtherApps"))
        #expect(SettingsBackup.expectedValueKind(forKey: "spaceBarSize") == .string)
        #expect(SettingsBackup.expectedValueKind(forKey: "spaceBarMagnification") == .string)
        #expect(SettingsBackup.expectedValueKind(forKey: "spaceBarMagnificationScale") == .number)
        #expect(SettingsBackup.expectedValueKind(forKey: "spaceBarShowsOtherApps") == .bool)
    }

    @Test("Settings search finds the Space Dock rows")
    func searchFindsTheRows() {
        #expect(SettingsSearch.filter(query: "magnification").contains { $0.id == "spaceDock.magnification" })
        #expect(SettingsSearch.filter(query: "magnify").contains { $0.id == "spaceDock.magnification" })
        #expect(SettingsSearch.filter(query: "dock size").contains { $0.id == "spaceDock.size" })
        #expect(SettingsSearch.filter(query: "other desktops").contains { $0.id == "spaceDock.otherApps" })
        #expect(SettingsSearch.filter(query: "numbers only").contains { $0.id == "spaceDock.otherApps" })
    }

    // MARK: The magnification setting as a number

    @Test("The slider snaps to Off below 1.1x, rounds to 0.05 and stops at 3x")
    func normalizing() {
        let n = SpaceDockMagnificationScale.normalized
        #expect(n(1) == 1)
        #expect(n(1.09) == 1)
        #expect(n(1.0999) == 1)
        #expect(n(1.1) == 1.1)
        #expect(n(1.12) == 1.1)
        #expect(n(1.13) == 1.15)
        #expect(n(2) == 2)
        #expect(n(2.024) == 2)
        #expect(n(2.026) == 2.05)
        #expect(n(2.99) == 3)
        #expect(n(3) == 3)
        // Nothing the slider or a file can say leaves the range
        #expect(n(0) == 1)
        #expect(n(-5) == 1)
        #expect(n(3.5) == 3)
        #expect(n(1000) == 3)
        for step in 0...400 {
            let value = n(Double(step) / 100)
            #expect(value == 1 || (value >= 1.1 && value <= 3))
            #expect(abs(value / 0.05 - (value / 0.05).rounded()) < 0.0001)
        }
    }

    @Test("A value that is not a number is the default")
    func notANumber() {
        #expect(SpaceDockMagnificationScale.normalized(.nan) == SpaceDockMagnificationScale.default)
        #expect(SpaceDockMagnificationScale.normalized(.infinity) == SpaceDockMagnificationScale.default)
        #expect(SpaceDockMagnificationScale.normalized(-.infinity) == SpaceDockMagnificationScale.default)
        #expect(SpaceDockMagnificationScale.default == 2)
    }

    @Test("The value is shown as Off or like 2.0x")
    func titles() {
        #expect(SpaceDockMagnificationScale.title(for: 1) == "Off")
        #expect(SpaceDockMagnificationScale.title(for: 2) == "2.0x")
        #expect(SpaceDockMagnificationScale.title(for: 1.5) == "1.5x")
        #expect(SpaceDockMagnificationScale.title(for: 3) == "3.0x")
        #expect(!SpaceDockMagnificationScale.isOn(1))
        #expect(SpaceDockMagnificationScale.isOn(1.1))
    }

    @Test("A fresh install gets the default and stores nothing")
    func freshInstall() {
        let store = TestDefaults(prefix: "rapto.magnification.tests")
        defer { store.remove() }
        #expect(SpaceDockMagnificationScale.load(from: store.defaults) == 2)
        #expect(store.defaults.object(forKey: "spaceBarMagnificationScale") == nil)
    }

    @Test("The 0.1.8 string setting is converted once and removed", arguments: [
        ("off", CGFloat(1)), ("small", 1.5), ("medium", 2), ("large", 2.5)
    ])
    func migration(level: String, scale: CGFloat) {
        let store = TestDefaults(prefix: "rapto.magnification.tests")
        defer { store.remove() }
        store.defaults.set(level, forKey: "spaceBarMagnification")
        #expect(SpaceDockMagnificationScale.load(from: store.defaults) == scale)
        #expect(store.defaults.object(forKey: "spaceBarMagnification") == nil)
        #expect(store.defaults.double(forKey: "spaceBarMagnificationScale") == Double(scale))
        // The second launch reads the number
        #expect(SpaceDockMagnificationScale.load(from: store.defaults) == scale)
    }

    @Test("An unknown old value is the default, and the old key goes anyway")
    func migrationOfJunk() {
        let store = TestDefaults(prefix: "rapto.magnification.tests")
        defer { store.remove() }
        store.defaults.set("huge", forKey: "spaceBarMagnification")
        #expect(SpaceDockMagnificationScale.load(from: store.defaults) == 2)
        #expect(store.defaults.object(forKey: "spaceBarMagnification") == nil)
    }

    @Test("The number wins over a leftover old key, which is removed")
    func numberWins() {
        let store = TestDefaults(prefix: "rapto.magnification.tests")
        defer { store.remove() }
        store.defaults.set(2.75, forKey: "spaceBarMagnificationScale")
        store.defaults.set("small", forKey: "spaceBarMagnification")
        #expect(SpaceDockMagnificationScale.load(from: store.defaults) == 2.75)
        #expect(store.defaults.object(forKey: "spaceBarMagnification") == nil)
    }

    @Test("A stored number out of range or off the steps is brought into range")
    func storedNumbersClamp() {
        let store = TestDefaults(prefix: "rapto.magnification.tests")
        defer { store.remove() }
        for (stored, expected) in [(9.0, CGFloat(3)), (-2.0, 1), (0.0, 1), (1.05, 1), (1.62, 1.6)] {
            store.defaults.set(stored, forKey: "spaceBarMagnificationScale")
            #expect(SpaceDockMagnificationScale.load(from: store.defaults) == expected)
        }
        // Not a number at all
        store.defaults.set("two", forKey: "spaceBarMagnificationScale")
        #expect(SpaceDockMagnificationScale.load(from: store.defaults) == 2)
    }

    @Test("A backup saved by 0.1.8, with the old key, still imports and converts")
    func oldBackupImports() throws {
        let source = TestDefaults(prefix: "rapto.magnification.tests")
        let target = TestDefaults(prefix: "rapto.magnification.tests")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(source.name)
        defer {
            source.remove()
            target.remove()
            try? FileManager.default.removeItem(at: folder)
        }
        source.defaults.set("large", forKey: "spaceBarMagnification")
        let templates = folder.appendingPathComponent("custom_templates.json")
        let file = try SettingsBackup.export(from: source.defaults, templatesFile: templates, appVersion: "0.1.8")
        let archive = try SettingsBackup.read(file)
        try SettingsBackup.apply(archive, to: target.defaults, templatesFile: templates)
        #expect(SpaceDockMagnificationScale.load(from: target.defaults) == 2.5)
        #expect(target.defaults.object(forKey: "spaceBarMagnification") == nil)
    }

    @Test("The number travels in a backup, and a damaged one is refused")
    func numberBackup() throws {
        let source = TestDefaults(prefix: "rapto.magnification.tests")
        let target = TestDefaults(prefix: "rapto.magnification.tests")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(source.name)
        defer {
            source.remove()
            target.remove()
            try? FileManager.default.removeItem(at: folder)
        }
        source.defaults.set(1.75, forKey: "spaceBarMagnificationScale")
        let templates = folder.appendingPathComponent("custom_templates.json")
        let file = try SettingsBackup.export(from: source.defaults, templatesFile: templates, appVersion: "0.2")
        try SettingsBackup.apply(try SettingsBackup.read(file), to: target.defaults, templatesFile: templates)
        #expect(SpaceDockMagnificationScale.load(from: target.defaults) == 1.75)

        // An out-of-range number imports and is brought into range when loaded; text is refused
        let outOfRange = Data(#"{"app":"Rapto","format":1,"settings":{"spaceBarMagnificationScale":42}}"#.utf8)
        let archive = try SettingsBackup.read(outOfRange)
        try SettingsBackup.apply(archive, to: target.defaults, templatesFile: templates)
        #expect(SpaceDockMagnificationScale.load(from: target.defaults) == 3)
        let text = Data(#"{"app":"Rapto","format":1,"settings":{"spaceBarMagnificationScale":"big"}}"#.utf8)
        #expect(throws: SettingsBackup.ImportError.self) { try SettingsBackup.read(text) }
    }

    // MARK: The Space Dock settings page

    @Test("The Space Dock has its own page, right after General")
    func tabIsVisible() {
        let tabs = SettingsTab.visible
        #expect(tabs.contains(.spaceDock))
        #expect(tabs.first == .general)
        #expect(tabs.firstIndex(of: .spaceDock) == tabs.firstIndex(of: .general).map { $0 + 1 })
        #expect(SettingsTab.spaceDock.rawValue == "Space Dock")
        #expect(SettingsTab.spaceDock.icon == "dock.rectangle")
    }

    @Test("Every Space Dock setting is found in search and leads to the Space Dock page")
    func searchLeadsToThePage() {
        let queries: [(String, String)] = [
            ("show space dock", "spaceDock.show"),
            ("visibility", "spaceDock.visibility"),
            ("preview", "spaceDock.preview"),
            ("style", "spaceDock.style"),
            ("dock size", "spaceDock.size"),
            ("magnification", "spaceDock.magnification"),
            ("slider", "spaceDock.magnification"),
            ("other desktops", "spaceDock.otherApps"),
            ("go with moved window", "spaceDock.goWithMovedWindow")
        ]
        for (query, id) in queries {
            let found = SettingsSearch.filter(query: query).first { $0.id == id }
            #expect(found != nil, "'\(query)' should find \(id)")
            #expect(found?.tab == .spaceDock)
        }
        // Nothing about the dock is left on General
        let onGeneral = SettingsSearch.entries.filter { $0.tab == .general }
        #expect(!onGeneral.contains { $0.id.lowercased().contains("spacedock") || $0.section == "Space Dock" })
        let dockEntries = SettingsSearch.entries.filter { $0.id.hasPrefix("spaceDock.") }
        #expect(dockEntries.count >= 8)
        #expect(dockEntries.allSatisfy { $0.tab == .spaceDock })
    }
}
