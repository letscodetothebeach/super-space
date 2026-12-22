//
//  DisplayChangeServiceTests.swift
//  RaptoTests
//
//  The settling phase as the services see it: nothing is tiled, written or saved while displays settle,
//  and a window whose center is on no display still belongs to one. These use the real display of the
//  machine, so they run in the full Xcode suite, not in the headless subset.
//

import AppKit
import Testing
@testable import Rapto

@MainActor
@Suite("Display change in the services")
struct DisplayChangeServiceTests {
    private final class NoLiveWindows: WindowManager {
        override func enumerateWindows(includeIgnored: Bool = false) -> [WindowInfo] { [] }
    }

    private final class Clock { var now: TimeInterval = 500 }

    @MainActor
    private final class Scene {
        let app = AppState(startServices: false)
        let clock = Clock()
        let screenID: String
        let service: AutoTilingService
        let layout: WindowLayoutManager
        let template = PredefinedTemplates.halvesVertical
        var windows: [WindowInfo]
        var writes: [CGWindowID] = []

        init() throws {
            let screens = app.screenManager
            let screen = try #require(screens.allScreens().first)
            screenID = screens.identifier(for: screen)
            layout = app.layoutManager
            service = AutoTilingService(
                accessibilityService: app.accessibilityService, screenManager: screens,
                windowManager: NoLiveWindows(), layoutManager: layout, observeSystemEvents: false
            )
            let visible = screens.visibleCGFrame(for: screen)
            let halves = visible.divided(atDistance: visible.width / 2, from: .minXEdge)
            windows = [halves.slice, halves.remainder].enumerated().map { index, frame in
                WindowInfo(windowID: CGWindowID(930001 + index), ownerPID: pid_t(930001 + index), title: "Test",
                           ownerName: "App \(index)", bundleIdentifier: "test.display.\(index)", frame: frame)
            }
            app.autoTilingService = service
            app.wireDisplayChangeGate()
            service.allTemplates = [template]
            service.preferences.templateFor2Windows = template.id
            service.enumerateWindowsProvider = { [unowned self] in windows }
            service.isWindowEligibleOverride = { _ in true }
            service.windowMoveInProgress = { false }
            service.batchSetFramesHandler = { [unowned self] targets in
                writes.append(contentsOf: targets.map { $0.window.windowID })
                return Dictionary(uniqueKeysWithValues: targets.map { ($0.window.windowID, true) })
            }
            layout.existingWindowIDs = { [unowned self] in Set(windows.map(\.windowID)) }
            service.startDynamic(forScreenID: screenID)
            layout.setMode(.idle)
            writes.removeAll()
            app.displaySettling.runsTimer = false
            app.displaySettling.clock = { [clock] in clock.now }
            let stable = DisplaySettleSignature(displays: app.currentDisplays(), windowFrames: [:])
            app.displaySettling.signature = { stable }
        }

        func settle() {
            for _ in 0..<10 { clock.now += 0.15; app.displaySettling.poll() }
        }
    }

    @Test("While displays settle nothing is redistributed or written; when they have settled it is")
    func nothingWhileSettling() throws {
        let scene = try Scene()
        defer { scene.service.stop() }
        scene.app.displaySettling.begin(reason: "screen parameters")
        scene.service.redistributeNow(forScreenID: scene.screenID)
        scene.service.redistributeNow()
        scene.service.scheduleRedistribution(forScreenID: scene.screenID)
        #expect(scene.writes.isEmpty)
        scene.settle()
        #expect(!scene.app.isDisplayChangeInProgress)
        scene.service.redistributeNow(forScreenID: scene.screenID)
        scene.service.runPendingRedistributions()
        #expect(!scene.writes.isEmpty)
    }

    @Test("A tiling request made while displays settle is done afterwards, not lost")
    func requestWhileSettlingIsKept() throws {
        let scene = try Scene()
        defer { scene.service.stop() }
        scene.app.displaySettling.begin(reason: "screen parameters")
        scene.service.redistributeWindows(forScreenID: scene.screenID)
        scene.service.runPendingRedistributions()
        #expect(scene.writes.isEmpty)
        scene.settle()
        scene.service.runPendingRedistributions()
        #expect(!scene.writes.isEmpty)
    }

    @Test("A layout is not saved while displays settle, and is saved after")
    func layoutNotSavedWhileSettling() throws {
        let scene = try Scene()
        defer { scene.service.stop() }
        scene.service.redistributeNow(forScreenID: scene.screenID)
        scene.layout.setMode(.idle)
        scene.app.displaySettling.begin(reason: "display reconfiguration (begin)")
        scene.layout.saveLayoutInfo(forSpaceID: "S", screenID: scene.screenID)
        #expect(scene.layout.loadSavedLayoutInfo(forSpaceID: "S", screenID: scene.screenID) == nil)
        scene.settle()
        scene.layout.saveLayoutInfo(forSpaceID: "S", screenID: scene.screenID)
        #expect(scene.layout.loadSavedLayoutInfo(forSpaceID: "S", screenID: scene.screenID) != nil)
    }

    @Test("Tile memory is not written while displays settle")
    func tileMemoryNotWrittenWhileSettling() throws {
        let scene = try Scene()
        defer { scene.service.stop() }
        scene.service.redistributeNow(forScreenID: scene.screenID)
        scene.layout.setMode(.idle)
        scene.app.displaySettling.begin(reason: "screen parameters")
        scene.service.superLayoutWillChange(forScreenID: scene.screenID, wasTile: true, toTile: false)
        #expect(scene.service.tileMemories.isEmpty)
        scene.settle()
        scene.service.superLayoutWillChange(forScreenID: scene.screenID, wasTile: true, toTile: false)
        #expect(scene.service.tileMemories.count == 1)
    }

    @Test("A window whose center is on no display but still overlaps one is tiled, not left as a sliver")
    func sliverIsTiled() throws {
        let scene = try Scene()
        defer { scene.service.stop() }
        let screen = try #require(scene.app.screenManager.allScreens().first)
        let bounds = scene.app.screenManager.displayInfo(for: screen).frame
        let stranded = scene.windows[1].with(frame: CGRect(x: bounds.maxX - 60, y: bounds.minY + 200, width: 900, height: 700))
        scene.windows = [scene.windows[0], stranded]
        scene.service.redistributeNow(forScreenID: scene.screenID)
        #expect(scene.layout.state(forScreenID: scene.screenID).managedWindowIDs == Set(scene.windows.map(\.windowID)))
        #expect(scene.writes.contains(stranded.windowID))
    }

    @Test("A display change that ends while Rapto is paused is done when it resumes")
    func pausedThenResumed() throws {
        let scene = try Scene()
        defer { scene.service.stop() }
        scene.app.isPaused = true
        scene.app.handleScreensChanged()
        #expect(scene.app.pendingDisplayReconcile)
        scene.app.isPaused = false
        scene.app.runPendingDisplayReconcile(reason: "resume")
        #expect(scene.app.displaySettling.isSettling)
        scene.app.displaySettling.stop()
    }

    @Test("No frame is written for a window by the shortcut while displays settle")
    func shortcutDuringSettling() throws {
        let scene = try Scene()
        defer { scene.service.stop() }
        scene.app.displaySettling.begin(reason: "screen parameters")
        #expect(scene.app.isDisplayChangeInProgress)
        #expect(!scene.app.accessibilityService.setWindowFrame(scene.windows[0], frame: CGRect(x: 0, y: 0, width: 500, height: 500)))
        scene.app.lastDisplayMoves.removeAll()
        scene.app.moveWindowToScreen(direction: .next)
        #expect(scene.app.lastDisplayMoves.isEmpty)
    }
}
