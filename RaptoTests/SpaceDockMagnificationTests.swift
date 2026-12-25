//
//  SpaceDockMagnificationTests.swift
//  RaptoTests
//
//  The geometry of the Space Dock's hover magnification and the size settings. Pure values:
//  no windows, no desktop.
//

import Testing
import CoreGraphics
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
        #expect(SpaceDockMagnificationLevel(storedValue: nil) == .medium)
        #expect(SpaceDockMagnificationLevel(storedValue: "2x") == .medium)
        #expect(SpaceDockMagnificationLevel(storedValue: "off") == .off)
        #expect(SpaceDockMagnificationLevel.off.maxScale == 1)
        #expect(SpaceDockMagnificationLevel.small.maxScale == 1.5)
        #expect(SpaceDockMagnificationLevel.medium.maxScale == 2)
        #expect(SpaceDockMagnificationLevel.large.maxScale == 2.5)
    }

    @Test("The new Space Dock settings are backed up with the right kind of value")
    func backupKnowsTheSettings() {
        #expect(SettingsBackup.settingKeys.contains("spaceBarSize"))
        #expect(SettingsBackup.settingKeys.contains("spaceBarMagnification"))
        #expect(SettingsBackup.settingKeys.contains("spaceBarShowsOtherApps"))
        #expect(SettingsBackup.expectedValueKind(forKey: "spaceBarSize") == .string)
        #expect(SettingsBackup.expectedValueKind(forKey: "spaceBarMagnification") == .string)
        #expect(SettingsBackup.expectedValueKind(forKey: "spaceBarShowsOtherApps") == .bool)
    }

    @Test("Settings search finds the Space Dock rows")
    func searchFindsTheRows() {
        #expect(SettingsSearch.filter(query: "magnification").contains { $0.id == "general.spaceDockMagnification" })
        #expect(SettingsSearch.filter(query: "magnify").contains { $0.id == "general.spaceDockMagnification" })
        #expect(SettingsSearch.filter(query: "dock size").contains { $0.id == "general.spaceDockSize" })
        #expect(SettingsSearch.filter(query: "other desktops").contains { $0.id == "general.spaceDockOtherApps" })
        #expect(SettingsSearch.filter(query: "numbers only").contains { $0.id == "general.spaceDockOtherApps" })
    }
}
