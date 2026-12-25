//
//  SpaceDockSmoothnessTests.swift
//  RaptoTests
//
//  The hover of the Space Dock must not lay the dock out again: the pill and its icons are laid out
//  once and moved by transforms. A preview of the dock is hosted offscreen and the pointer is moved
//  across it; no size or frame may be reported on the way.
//

import Testing
import SwiftUI
import AppKit
@testable import Rapto

#if !RAPTO_HEADLESS_TESTS
@MainActor
@Suite("Space Dock hover does not lay out")
struct SpaceDockSmoothnessTests {
    private func glyphs(_ range: Range<Int>, space: Int) -> [SpaceBarGlyph] {
        range.map { index in
            let pid = pid_t(9000 + index)
            let windows = [SpaceBarWindowRef(windowID: CGWindowID(pid), pid: pid, title: "App \(index)", ownerName: "App \(index)")]
            return SpaceBarGlyph(pid: pid, appName: "App \(index)", icon: NSImage(), windows: windows)
        }
    }

    private func makeHost() -> (SpaceBarController, SpaceDockMagnifier, NSWindow, NSHostingView<SpaceBarView>) {
        let controller = SpaceBarController(isPreview: true)
        controller.magnification = .medium
        controller.setPreview(displays: [SpaceBarDisplay(id: "Main", spaces: [
            SpaceBarSpace(id: 1, key: "a", number: 1, isCurrent: true, isFullScreen: false, glyphs: glyphs(0..<5, space: 1)),
            SpaceBarSpace(id: 2, key: "b", number: 2, isCurrent: false, isFullScreen: false, glyphs: glyphs(5..<8, space: 2))
        ])], menuBarIsDark: true)
        let magnifier = controller.magnifier(for: "Main")
        magnifier.reducesMotion = { false }
        magnifier.advancesItself = false
        let size = CGSize(width: 600, height: 120)
        let host = NSHostingView(rootView: SpaceBarView(displayID: "Main", controller: controller))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        return (controller, magnifier, window, host)
    }

    private func settle(_ host: NSView) {
        let end = Date().addingTimeInterval(0.4)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            host.layoutSubtreeIfNeeded()
        }
    }

    @Test("Sweeping the pointer across the dock reports no size or frame")
    func sweepReportsNothing() {
        let (controller, magnifier, window, host) = makeHost()
        defer { window.orderOut(nil) }
        settle(host)
        let rest = controller.displayedPillFrame(displayID: "Main")
        #expect(rest.width > 50)

        // The dock's stand-in on screen is the host; the pill is centred at its top
        let dock = CGRect(x: 0, y: 0, width: 600, height: 120)
        let pillMinX = (dock.width - rest.width) / 2
        let y = dock.maxY - rest.height / 2
        controller.pointerMoved(displayID: "Main", mouse: CGPoint(x: pillMinX + 20, y: y), dockFrame: dock)
        #expect(magnifier.isActive)
        settle(host)

        let before = controller.geometryReportCount
        for step in 0..<120 {
            let x = pillMinX + 10 + (rest.width - 20) * CGFloat(step) / 119
            controller.pointerMoved(displayID: "Main", mouse: CGPoint(x: x, y: y), dockFrame: dock)
            magnifier.advance(by: 1.0 / 60)
            host.layoutSubtreeIfNeeded()
            CATransaction.flush()
        }
        settle(host)
        #expect(controller.geometryReportCount == before)
        #expect(magnifier.frame.amount > 0.99)

        // What is on screen follows the pointer: the icon nearest it is the biggest
        let grown = controller.displayedGlyphFrames(displayID: "Main")
        let widest = grown.values.max { $0.width < $1.width }
        #expect((widest?.width ?? 0) > 20)
    }

    @Test("The panel does not need to change: the pill stays where it is while magnified")
    func pillTopStaysPut() {
        let (controller, magnifier, window, host) = makeHost()
        defer { window.orderOut(nil) }
        settle(host)
        let rest = controller.displayedPillFrame(displayID: "Main")
        let dock = CGRect(x: 0, y: 0, width: 600, height: 120)
        let pillMinX = (dock.width - rest.width) / 2
        controller.pointerMoved(displayID: "Main", mouse: CGPoint(x: pillMinX + 30, y: dock.maxY - 10), dockFrame: dock)
        for _ in 0..<30 { magnifier.advance(by: 1.0 / 60) }
        let pill = controller.displayedPillFrame(displayID: "Main")
        #expect(pill.minY == rest.minY)
        #expect(pill.height == rest.height)
        #expect(pill.width > rest.width)
    }

    @Test("Leaving the dock fades the magnification out and brings the dock back to rest")
    func leavingCollapses() {
        let (controller, magnifier, window, host) = makeHost()
        defer { window.orderOut(nil) }
        settle(host)
        let rest = controller.displayedPillFrame(displayID: "Main")
        let dock = CGRect(x: 0, y: 0, width: 600, height: 120)
        let pillMinX = (dock.width - rest.width) / 2
        controller.pointerMoved(displayID: "Main", mouse: CGPoint(x: pillMinX + 30, y: dock.maxY - 10), dockFrame: dock)
        for _ in 0..<30 { magnifier.advance(by: 1.0 / 60) }
        #expect(magnifier.frame.amount == 1)
        controller.pointerMoved(displayID: "Main", mouse: CGPoint(x: 5, y: 5), dockFrame: dock)
        for _ in 0..<30 { magnifier.advance(by: 1.0 / 60) }
        #expect(!magnifier.isActive)
        #expect(magnifier.frame == .rest)
    }

    @Test("A preview never reaches the desktops: its actions do nothing")
    func previewActionsAreInert() {
        let controller = SpaceBarController(isPreview: true)
        controller.switchTo(spaceID: 1, displayID: "Main")
        controller.addDesktop(displayID: "Main")
        let glyph = SpaceBarGlyph(pid: 1, appName: "App", icon: NSImage(), windows: [])
        controller.focus(glyph, on: 1, displayID: "Main")
        controller.move(glyph, from: 1, to: 2, displayID: "Main", follow: true)
        var outcome: SpaceBarAddDesktopOutcome?
        controller.addDesktop(displayID: "Main", handle: nil) { outcome = $0 }
        if case .cancelled? = outcome {} else { Issue.record("A preview must not add a desktop") }
    }
}
#endif
