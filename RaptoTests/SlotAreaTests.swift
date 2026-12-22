//
//  SlotAreaTests.swift
//  RaptoTests
//
//  A display that changes size and origin (a laptop screen that is 1800 points wide alone and 1512 next to
//  an external display). Slot frames are converted to the new area exactly once, whichever path does it.
//

import AppKit
import Testing
@testable import Rapto

@MainActor
@Suite("Slot frames and their display area")
struct SlotAreaTests {
    /// The visible area is set by the test, as a display change would.
    private final class ChangingArea: ScreenManager {
        /// In CG coordinates
        var area = CGRect.zero
        override func visibleFrame(for screen: NSScreen? = nil) -> CGRect { convertFromCGCoordinates(frame: area) }
    }

    private final class NoLiveWindows: WindowManager {
        override func enumerateWindows(includeIgnored: Bool = false) -> [WindowInfo] { [] }
    }

    private static let alone = CGRect(x: 0, y: 39, width: 1800, height: 1130)
    private static let beside = CGRect(x: -1512, y: 315, width: 1512, height: 949)

    @MainActor
    private final class Scene {
        let screens = ChangingArea(startMonitoring: false)
        let layout: WindowLayoutManager
        let service: AutoTilingService
        let screen: NSScreen
        let screenID: String
        let template: GridTemplate
        let windows: [WindowInfo]
        let app = AppState(startServices: false)

        init(template: GridTemplate = PredefinedTemplates.halvesVertical) throws {
            self.template = template
            screen = try #require(screens.allScreens().first)
            screenID = screens.identifier(for: screen)
            screens.area = SlotAreaTests.alone
            layout = WindowLayoutManager(screenManager: screens, useAppPreferences: false)
            service = AutoTilingService(
                accessibilityService: app.accessibilityService, screenManager: screens,
                windowManager: NoLiveWindows(), layoutManager: layout, observeSystemEvents: false
            )
            windows = template.zones.indices.map { index in
                WindowInfo(windowID: CGWindowID(940001 + index), ownerPID: pid_t(940001 + index), title: "Test",
                           ownerName: "App \(index)", bundleIdentifier: "test.area.\(index)",
                           frame: CGRect(x: 0, y: 0, width: 400, height: 400))
            }
            layout.existingWindowIDs = { [windows] in Set(windows.map(\.windowID)) }
        }

        func zoneFrames() -> [CGRect] {
            zones.map {
                screens.convertToCGCoordinates(
                    frame: screens.calculateAbsoluteFrame(relativeFrame: $0.relativeFrame, in: screens.visibleFrame(for: screen)), for: screen
                )
            }
        }

        var zones: [Zone] { template.zones.sorted { $0.fillOrder < $1.fillOrder } }

        func layOut(_ frames: [CGRect]) {
            let slots = zones.enumerated().map { Slot(id: $1.id, index: $0, frame: frames[$0], windows: [windows[$0]]) }
            layout.setLayoutWithSlots(template: template, slots: slots, forScreenID: screenID, spaceID: "A")
            layout.setMode(.idle)
        }

        func nextFrames() -> [CGRect] {
            service.slotFrames(for: template, sortedZones: zones, windowCount: windows.count, on: screen, screenID: screenID)
        }
    }

    private func close(_ a: [CGRect], _ b: [CGRect]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { AccessibilityService.framesMatch($0, $1, tolerance: 1.5) }
    }

    @Test("A layout restored after the display changed is not converted a second time")
    func restoredThenRetiled() throws {
        let scene = try Scene()
        scene.service.startDynamic(forScreenID: scene.screenID, skipInitialRedistribute: true)
        defer { scene.service.stop() }
        scene.layOut(scene.zoneFrames())
        scene.layout.saveLayoutInfo(forSpaceID: "A", screenID: scene.screenID)

        scene.screens.area = Self.beside
        let loaded = try #require(scene.layout.loadSavedLayout(forSpaceID: "A", screenID: scene.screenID))
        #expect(loaded.wasRescaled)
        try #require(scene.layout.restoreLayout(
            from: loaded.info, template: scene.template, currentWindows: scene.windows, forScreenID: scene.screenID,
            spaceID: "A", allowIdentityFallbackWithoutOverlap: true
        ))
        // The defect put these at x = -2782, with the width scaled twice
        #expect(close(scene.nextFrames(), scene.zoneFrames()))
        scene.layout.rescaleFrames(forScreenID: scene.screenID, from: Self.alone, to: Self.beside)
        #expect(close(scene.layout.state(forScreenID: scene.screenID).slots.map(\.frame), scene.zoneFrames()))
    }

    @Test("Frames saved before they were converted keep the area they were made for")
    func savedWithTheirOwnArea() throws {
        let scene = try Scene()
        scene.layOut(scene.zoneFrames())
        scene.screens.area = Self.beside
        scene.layout.saveLayoutInfo(forSpaceID: "A", screenID: scene.screenID)
        let loaded = try #require(scene.layout.loadSavedLayout(forSpaceID: "A", screenID: scene.screenID))
        #expect(close(loaded.info.slots.compactMap(\.frame), scene.zoneFrames()))
    }

    @Test("There and back several times ends where it began")
    func roundTrips() throws {
        let scene = try Scene()
        scene.layOut(scene.zoneFrames())
        for _ in 0..<5 {
            for area in [Self.beside, Self.alone] {
                let old = scene.screens.area
                scene.screens.area = area
                #expect(close(scene.nextFrames(), scene.zoneFrames()))
                scene.layout.rescaleFrames(forScreenID: scene.screenID, from: old, to: area)
            }
        }
        #expect(close(scene.layout.state(forScreenID: scene.screenID).slots.map(\.frame), scene.zoneFrames()))
    }

    @Test("A record that an earlier version saved with the wrong area is repaired when it is read")
    func mismatchedRecordIsRepaired() throws {
        let scene = try Scene()
        scene.screens.area = Self.beside
        // Frames of the display alone, recorded with the area next to the external display
        scene.layOut([CGRect(x: 0, y: 39, width: 898, height: 1130), CGRect(x: 902, y: 39, width: 898, height: 1130)])
        scene.layout.saveLayoutInfo(forSpaceID: "A", screenID: scene.screenID)
        let loaded = try #require(scene.layout.loadSavedLayout(forSpaceID: "A", screenID: scene.screenID))
        #expect(loaded.info.slots.allSatisfy { $0.frame == nil })
        #expect(loaded.info.slots.compactMap(\.bundleIdentifier).count == scene.windows.count)
        #expect(loaded.info.visibleFrame == Self.beside)
    }

    @Test("Which frames can belong to an area")
    func framesBelong() {
        #expect(WindowLayoutManager.framesBelong([Self.beside], to: Self.beside))
        #expect(WindowLayoutManager.framesBelong([Self.beside.insetBy(dx: -60, dy: -20)], to: Self.beside))
        #expect(!WindowLayoutManager.framesBelong([Self.alone], to: Self.beside))
        #expect(!WindowLayoutManager.framesBelong([CGRect(x: -2782, y: 547, width: 1270, height: 797)], to: Self.beside))
    }
}
