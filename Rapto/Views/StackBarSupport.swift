//
//  StackBarSupport.swift
//  Rapto
//
//  The parts of the Stack Bar that are not the bar itself: its Liquid Glass look and the surface
//  that draws it, the eight drop zones shown while the bar is dragged, and the marker override that
//  lets the front icon follow a cycle key press at once.
//

import SwiftUI
import AppKit
import os
import Combine

// MARK: - Glass

/// How the Stack Bar's Liquid Glass is dressed, ported from Super Tab's switcher panel. All three
/// use `NSGlassEffectView`; they differ in how much frost and dimming sits under the icons.
nonisolated enum GroupIndicatorGlass: String, CaseIterable, Identifiable {
    /// Clear glass with only a light dim under the icons: the clearest look that keeps them readable.
    case clear = "Clear"
    /// Clear glass under a HUD frost and a dim, calmer on busy wallpapers.
    case clearFrost = "ClearFrost"
    /// The system's regular glass, which blurs what is behind it away.
    case frosted = "Frosted"

    var id: String { rawValue }

    static let defaultValue: GroupIndicatorGlass = .clear
    static let defaultsKey = "groupIndicatorGlass"
    /// The setting of 0.1.3, a 0...1 slider. Read once to pick a glass, then removed.
    static let legacyTransparencyKey = "groupIndicatorTransparency"

    var title: String {
        switch self {
        case .clear: return "Clear"
        case .clearFrost: return "Clear + frost"
        case .frosted: return "Frosted"
        }
    }

    var style: NSGlassEffectView.Style {
        self == .frosted ? .regular : .clear
    }

    /// Opacity of the HUD frost between the glass and the icons.
    var frostAlpha: CGFloat {
        self == .clearFrost ? 0.85 : 0
    }

    /// Opacity of the dim under the icons: dark on dark appearance, light on light.
    var dimAlpha: CGFloat {
        switch self {
        case .clear: return 0.12
        case .clearFrost: return 0.2
        case .frosted: return 0
        }
    }

    /// Picks the glass closest to an old Transparency value: the old default of 0.6 and anything
    /// clearer was clear glass with a faint tint, the low end was a nearly solid tint.
    static func migrated(legacyTransparency value: Double) -> GroupIndicatorGlass {
        guard value.isFinite else { return defaultValue }
        if value >= 0.5 { return .clear }
        if value >= 0.2 { return .clearFrost }
        return .frosted
    }

    /// The stored choice, else the one that follows from the old Transparency value, else the default.
    /// With `finishMigration` the old key is removed and the migrated choice is stored.
    static func load(from defaults: UserDefaults, finishMigration: Bool) -> GroupIndicatorGlass {
        if let raw = defaults.string(forKey: defaultsKey), let stored = GroupIndicatorGlass(rawValue: raw) {
            if finishMigration { defaults.removeObject(forKey: legacyTransparencyKey) }
            return stored
        }
        guard defaults.object(forKey: legacyTransparencyKey) != nil else { return defaultValue }
        let migrated = migrated(legacyTransparency: defaults.double(forKey: legacyTransparencyKey))
        if finishMigration {
            defaults.set(migrated.rawValue, forKey: defaultsKey)
            defaults.removeObject(forKey: legacyTransparencyKey)
        }
        return migrated
    }
}

/// A veil under the icons, dark on dark and light on light. A fixed color set once would not follow the
/// appearance flipping under a live view, so it is resolved again on every appearance change.
private final class StackBarDimView: NSView {
    var alpha: CGFloat = 0 {
        didSet { if alpha != oldValue { updateAppearance() } }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateAppearance()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func updateAppearance() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = (dark ? NSColor.black : NSColor.white).withAlphaComponent(alpha).cgColor
    }
}

/// The Liquid Glass capsule behind the icons. `NSGlassEffectView` holds the icons' view as its content,
/// with an optional frost and a dim between them, the way Super Tab's panel is built. The corner radius
/// follows the shorter side, so the bar stays a capsule in either orientation and when it collapses.
final class StackBarGlassView: NSView {
    let content: NSView
    private let glass = NSGlassEffectView()
    private let contentContainer = NSView()
    private let frost = NSVisualEffectView()
    private let dim = StackBarDimView()

    var look: GroupIndicatorGlass {
        didSet { if look != oldValue { applyLook() } }
    }

    init(content: NSView, look: GroupIndicatorGlass) {
        self.content = content
        self.look = look
        super.init(frame: .zero)

        frost.material = .hudWindow
        frost.blendingMode = .behindWindow
        // A non-activating panel is never key, so the frost must not dim with window focus
        frost.state = .active
        for backdrop in [frost, dim] {
            backdrop.wantsLayer = true
            backdrop.layer?.cornerCurve = .continuous
            backdrop.layer?.masksToBounds = true
        }
        for view in [frost, dim, content] {
            view.frame = contentContainer.bounds
            view.autoresizingMask = [.width, .height]
            contentContainer.addSubview(view)
        }
        glass.contentView = contentContainer
        glass.frame = bounds
        glass.autoresizingMask = [.width, .height]
        addSubview(glass)
        applyLook()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func layout() {
        super.layout()
        let radius = min(bounds.width, bounds.height) / 2
        glass.cornerRadius = radius
        frost.layer?.cornerRadius = radius
        dim.layer?.cornerRadius = radius
    }

    private func applyLook() {
        glass.style = look.style
        frost.isHidden = look.frostAlpha == 0
        frost.alphaValue = look.frostAlpha
        dim.isHidden = look.dimAlpha == 0
        dim.alpha = look.dimAlpha
        needsLayout = true
    }
}

/// Shows a Stack Bar with its real glass inside a SwiftUI view, for the Settings preview.
struct StackBarGlassPreview: NSViewRepresentable {
    let model: GroupIndicatorModel
    let look: GroupIndicatorGlass

    func makeNSView(context: Context) -> StackBarGlassView {
        StackBarGlassView(content: NSHostingView(rootView: GroupIndicatorBadge(model: model)), look: look)
    }

    func updateNSView(_ view: StackBarGlassView, context: Context) {
        view.look = look
    }
}

// MARK: - Drop zones

/// One place the Stack Bar can rest, and the frame it has there (AppKit coordinates).
nonisolated struct GroupIndicatorDropZone: Equatable {
    let position: GroupIndicatorPosition
    let frame: NSRect
}

/// The eight places a dragged Stack Bar can land: the four corners and the middle of the four edges of
/// the stacked window. Pure, so the choice of the nearest one can be tested.
nonisolated enum GroupIndicatorDropZones {
    /// A zone per position, each the size and orientation the bar has there.
    static func zones(
        forSlotCG slotFrame: CGRect,
        primaryScreenHeight: CGFloat,
        windowCount: Int,
        size: GroupIndicatorSize
    ) -> [GroupIndicatorDropZone] {
        GroupIndicatorPosition.allCases.map { position in
            GroupIndicatorDropZone(
                position: position,
                frame: GroupIndicatorGeometry.frame(
                    forSlotCG: slotFrame,
                    primaryScreenHeight: primaryScreenHeight,
                    windowCount: windowCount,
                    size: size,
                    position: position
                )
            )
        }
    }

    /// The zone closest to a point: one that contains it wins, else the nearest edge, and the nearest
    /// center breaks a tie. Nil only when there are no zones.
    static func nearest(to point: CGPoint, in zones: [GroupIndicatorDropZone]) -> GroupIndicatorPosition? {
        func distance(from point: CGPoint, to frame: CGRect) -> CGFloat {
            let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
            let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
            return hypot(dx, dy)
        }
        func centerDistance(_ frame: CGRect) -> CGFloat {
            hypot(frame.midX - point.x, frame.midY - point.y)
        }
        return zones.min { a, b in
            let da = distance(from: point, to: a.frame)
            let db = distance(from: point, to: b.frame)
            if da != db { return da < db }
            return centerDistance(a.frame) < centerDistance(b.frame)
        }?.position
    }
}

@MainActor
final class StackBarDropZonesModel: ObservableObject {
    /// Frames relative to the zones window, bottom-left origin like AppKit
    @Published var zones: [GroupIndicatorDropZone] = []
    @Published var highlighted: GroupIndicatorPosition?
    var canvasHeight: CGFloat = 0
}

/// Soft rounded placeholders at every place the bar can land; the one nearest the pointer is stronger.
struct StackBarDropZonesView: View {
    @ObservedObject var model: StackBarDropZonesModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.zones, id: \.position) { zone in
                let isNearest = zone.position == model.highlighted
                let shape = RoundedRectangle(
                    cornerRadius: min(zone.frame.width, zone.frame.height) / 2,
                    style: .continuous
                )
                shape
                    .fill(isNearest ? Color.accentColor.opacity(0.42) : Color.white.opacity(0.16))
                    .overlay(shape.strokeBorder(Color.white.opacity(isNearest ? 0.9 : 0.45), lineWidth: isNearest ? 2 : 1))
                    .shadow(color: Color.black.opacity(isNearest ? 0.28 : 0.16), radius: 4)
                    .frame(width: zone.frame.width, height: zone.frame.height)
                    // SwiftUI measures from the top; the frames come in with a bottom-left origin
                    .offset(x: zone.frame.minX, y: model.canvasHeight - zone.frame.maxY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(isShown ? 1 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.highlighted)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isShown)
        .onAppear { isShown = true }
        .allowsHitTesting(false)
    }
}

/// A click-through panel over the stacked window that carries the drop zones while the bar is dragged.
final class StackBarDropZonesWindow: NSPanel {
    let model = StackBarDropZonesModel()

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        contentView = NSHostingView(rootView: StackBarDropZonesView(model: model))
    }

    /// Covers `slotFrame` (AppKit coordinates) with the given zones, which are in screen coordinates too.
    func show(over slotFrame: NSRect, zones: [GroupIndicatorDropZone]) {
        model.canvasHeight = slotFrame.height
        model.zones = zones.map {
            GroupIndicatorDropZone(
                position: $0.position,
                frame: $0.frame.offsetBy(dx: -slotFrame.minX, dy: -slotFrame.minY)
            )
        }
        model.highlighted = nil
        setFrame(slotFrame, display: false)
        orderFront(nil)
    }
}

// MARK: - Front marker

/// The icon marked as the front window right after a cycle key press or a click on an icon. The window
/// server reports the new order a moment after the raise, so for that moment the bar marks the window
/// it was just told to raise. The mark ends when the window server agrees, when something else becomes
/// front, or after `lifetime`.
nonisolated struct GroupIndicatorFrontOverride {
    static let lifetime: TimeInterval = 1.0

    private struct Entry {
        let windowID: CGWindowID
        /// Windows marked before this press. While the window server still shows one of them it has not
        /// caught up yet; a quick second press adds to the set, so a half-way answer does not drop the mark.
        let behind: Set<CGWindowID>
        let at: TimeInterval
    }

    private var entries: [String: Entry] = [:]

    mutating func note(_ windowID: CGWindowID, replacing previous: CGWindowID?, key: String, now: TimeInterval) {
        var behind: Set<CGWindowID> = []
        if let earlier = entries[key], now - earlier.at < Self.lifetime {
            behind = earlier.behind
            behind.insert(earlier.windowID)
        }
        if let previous { behind.insert(previous) }
        behind.remove(windowID)
        entries[key] = Entry(windowID: windowID, behind: behind, at: now)
    }

    /// The window just raised in this bar, if the mark still holds.
    func current(key: String, now: TimeInterval) -> CGWindowID? {
        guard let entry = entries[key], now - entry.at < Self.lifetime else { return nil }
        return entry.windowID
    }

    /// The window to mark: the one just raised while the window server still shows the old order,
    /// otherwise the window server's front.
    mutating func resolve(key: String, serverFront: CGWindowID?, members: Set<CGWindowID>, now: TimeInterval) -> CGWindowID? {
        guard let entry = entries[key] else { return serverFront }
        let holds = now - entry.at < Self.lifetime
            && members.contains(entry.windowID)
            && (serverFront == nil || entry.behind.isEmpty || entry.behind.contains(serverFront!))
        if holds { return entry.windowID }
        entries[key] = nil
        return serverFront
    }

    mutating func prune(keeping keys: Set<String>) {
        entries = entries.filter { keys.contains($0.key) }
    }
}

// MARK: - Timing

/// Timestamps for the Option+Tab path, to see where a press spends its time. Each step prints the
/// milliseconds since the key press in the debug log and marks a signpost interval event
/// (subsystem "Rapto", category "StackBar") for Instruments.
enum StackBarTiming {
    private static let signposter = OSSignposter(subsystem: "Rapto", category: "StackBar")

    static func log(_ step: String, since start: CFTimeInterval, extra: String = "") {
        let milliseconds = (CACurrentMediaTime() - start) * 1000
        signposter.emitEvent("StackBar", "\(step)")
        debugLog("StackBarTiming", String(format: "%@ %.2f ms %@", step, milliseconds, extra))
    }
}
