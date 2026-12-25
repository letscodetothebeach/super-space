//
//  SpaceBarView.swift
//  Rapto
//
//  The Space Dock: the desktops pill drawn in the menu bar.
//
//  Layout of the panel, from the outside in:
//  - the root fills the panel and carries the coordinate space of drags. At rest the panel is exactly
//    the pill; while the pointer is on the dock it is larger (see `SpaceDockMagnifier`), and the
//    pill sits at its top, centred.
//  - the pill: rounded, with one plate per desktop, each plate holding the number and app icons.
//    Its own coordinate space is the one every frame is reported in, so the reports do not change
//    when the panel grows.
//  - an app icon owns a cell as wide as its icon at rest plus a gap.
//
//  The layout never changes while the dock is magnified. Icons grow by a scale transform from their
//  top centre, and everything moves sideways by an offset from `SpaceDockMagnification.displaced`;
//  plates and the pill stretch so that their edges follow. Only the small views that apply those
//  transforms observe the magnifier, so a frame of the hover re-evaluates them and nothing else.
//

import SwiftUI

struct SpaceBarView: View {
    let displayID: String
    @ObservedObject var controller: SpaceBarController
    /// Not observed here: the views that draw the magnification observe it, so this view's body
    /// does not run again for every frame of a hover.
    private let magnifier: SpaceDockMagnifier
    @ObservedObject private var responsiveness = AppResponsiveness.shared
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var drag: GlyphDrag?
    /// The desktop under the pointer: an inactive desktop stays dimmed until pointed at
    @State private var hoveredSpaceID: SpaceBarSpace.ID?
    @State private var isAddButtonHovered = false
    /// Where the numbers, separators, buttons and desktops were laid out, in the pill's coordinates. They
    /// change when the layout does, never during a hover.
    @State private var restFrames: [String: CGRect] = [:]

    init(displayID: String, controller: SpaceBarController) {
        self.displayID = displayID
        self.controller = controller
        self.magnifier = controller.magnifier(for: displayID)
    }

    private struct GlyphDrag {
        let glyphID: String
        let sourceID: UInt64
        var translation: CGSize
        var targetID: UInt64?
    }

    private var display: SpaceBarDisplay? {
        controller.displays.first { $0.id == displayID }
    }

    // MARK: Measurements

    private static let cellGap = SpaceDockMagnification.cellGap
    private static let pillRadius: CGFloat = 10
    /// Space between the pill's edge and the plates, so the plates' corners sit concentric with it.
    private static let pillInset: CGFloat = 2
    private static let plateRadius = pillRadius - pillInset
    /// The root of the panel: where drags are measured.
    static let coordinateSpaceName = "SpaceBarRoot"
    /// The pill itself, as laid out at rest: where every frame is reported.
    static let pillSpaceName = "SpaceDockPill"
    private static let pillSpace = CoordinateSpace.named(pillSpaceName)

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                if let display, !display.spaces.isEmpty {
                    bar(display)
                }
            }
            .fixedSize()
            .coordinateSpace(name: Self.pillSpaceName)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: SpaceBarSizeKey.self, value: geo.size)
                }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .coordinateSpace(name: Self.coordinateSpaceName)
        .background(SpaceDockFrameAnchor(magnifier: magnifier))
        .onContinuousHover { _ in
            controller.pointerMoved(displayID: displayID)
        }
        .onPreferenceChange(SpaceBarSizeKey.self) { size in
            controller.updateSize(size, for: displayID)
        }
        .onPreferenceChange(SpaceBarRestFramesKey.self) { frames in
            restFrames = frames
        }
        .onPreferenceChange(SpaceBarSegmentFramesKey.self) { frames in
            controller.updateSegmentFrames(frames, for: displayID)
        }
        .onPreferenceChange(SpaceBarGlyphFramesKey.self) { frames in
            controller.updateGlyphFrames(frames, for: displayID)
        }
        .onDisappear {
            if drag != nil {
                drag = nil
                controller.endGlyphDrag()
            }
        }
        .onChange(of: controller.isPaused) { _, paused in
            if paused, drag != nil {
                drag = nil
                controller.endGlyphDrag()
            }
        }
    }

    private var look: SpaceBarStyle { controller.look(displayID: displayID) }
    /// Glass and plain are light or dark like their surroundings; the dark pill is always dark
    private var followsMenuBar: Bool { look != .dark }
    private var isPlain: Bool { look == .plain }
    /// Everything in the pill is sized from the app icon, which follows the menu bar height
    private var iconSize: CGFloat { controller.iconSize(displayID: displayID) }
    /// Glass and plain follow the menu bar, or the system's appearance when the dock hangs below the bar
    private var isDark: Bool { controller.isDark(displayID: displayID) }
    /// Same ink as the menu bar's own text
    private var ink: Color { isDark ? .white : Color(white: 0.08) }
    /// Neumorphic glass draws its own sculpted plate for the current desktop
    private var usesSculptedPlate: Bool { look == .glass && themeManager.current.isNeumorphic }
    private var magnifies: Bool { controller.isMagnifying && !controller.isPaused }
    private var cellHeight: CGFloat { iconSize + 2 }

    private func bar(_ display: SpaceBarDisplay) -> some View {
        HStack(spacing: isPlain ? 2 : 1) {
            if !controller.hasAccessibilityPermission {
                SpaceDockDisplaced(magnifier: magnifier, id: "warning", restFrames: restFrames, segmentID: nil) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: iconSize * 0.72, weight: .semibold))
                        .foregroundStyle(Color.orange)
                        .frame(width: iconSize + 2, height: cellHeight)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            controller.handleAccessibilityWarningTap(displayID: displayID)
                        }
                        .help(WindowAccess.usesScopedPermissions ? WindowAccessScope.denied.explanation :
                              "Accessibility is turned off — Super Space can't move windows. Click for details.")
                        .accessibilityLabel(WindowAccess.usesScopedPermissions ? "No access" : "Accessibility is turned off")
                }
            }

            ForEach(display.spaces) { space in
                if space.isFullScreen {
                    fullScreenSegment(space)
                } else {
                    spaceSegment(space)
                }
            }
            addDesktopButton
        }
        .padding(.horizontal, isPlain ? 0 : Self.pillInset)
        .padding(.vertical, isPlain ? 1 : Self.pillInset)
        .background {
            GeometryReader { geo in
                SpaceDockStretched(magnifier: magnifier, restMinX: 0, restMaxX: geo.size.width) {
                    SpaceBarChrome(look: look, isDark: isDark, hasVeil: controller.needsVeil(displayID: displayID), reduceTransparency: reduceTransparency)
                }
                // A reader puts its content at the top left; the stretch is about the centre
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .environment(\.colorScheme, isDark ? .dark : .light)
    }

    // MARK: Add button

    private var addDesktopButton: some View {
        let isTarget = drag?.targetID == SpaceBarController.addDesktopSegmentID
        let shape = RoundedRectangle(cornerRadius: Self.plateRadius, style: .continuous)
        return SpaceDockDisplaced(magnifier: magnifier, id: "add", restFrames: restFrames, segmentID: SpaceBarController.addDesktopSegmentID) {
            Image(systemName: "plus")
                .font(.system(size: iconSize * 0.6, weight: .semibold))
                .foregroundStyle(ink.opacity(isTarget || isAddButtonHovered ? 0.95 : 0.55))
                .frame(width: iconSize + 6, height: cellHeight)
                .background {
                    shape.fill(ink.opacity(isTarget ? 0.2 : (isAddButtonHovered ? 0.1 : 0)))
                }
                .overlay {
                    shape.strokeBorder(ink.opacity(isTarget ? 0.7 : 0), lineWidth: 1)
                }
                .opacity(controller.isPaused ? 0.45 : 1)
                .contentShape(Rectangle())
                .onHover { isAddButtonHovered = $0 }
                .onTapGesture {
                    controller.addDesktop(displayID: displayID)
                }
                .help(controller.isPaused ? "Super Space is paused — right-click to resume" : "Add a desktop. Drop an app here to move its window to a new desktop.")
                .accessibilityLabel("Add desktop")
                .accessibilityAddTraits(.isButton)
        }
    }

    // MARK: Desktop segments

    /// Inactive desktops are dimmed so the current one stands out; pointing at one, or dragging
    /// an app onto it, brings it back to full strength.
    private func segmentOpacity(_ space: SpaceBarSpace, isPointedAt: Bool) -> Double {
        if space.isCurrent || isDropTarget(space) { return 1 }
        if isPointedAt { return followsMenuBar ? 0.95 : 0.9 }
        return 0.4
    }

    private func spaceSegment(_ space: SpaceBarSpace) -> some View {
        let showsGlyphs = !space.glyphs.isEmpty && (space.isCurrent || controller.showsOtherApps)
        return HStack(spacing: 0) {
            SpaceDockDisplaced(magnifier: magnifier, id: "number-\(space.id)", restFrames: restFrames, segmentID: nil) {
                Text("\(space.number)")
                    .font(.system(size: iconSize * 0.75, weight: space.isCurrent ? .bold : .semibold, design: .rounded))
                    .foregroundStyle(ink.opacity(space.isCurrent ? 1 : (followsMenuBar ? 0.6 : 0.5)))
                    .frame(minWidth: iconSize - 2, minHeight: cellHeight)
                    .padding(.horizontal, 2)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        controller.switchTo(spaceID: space.id, displayID: displayID)
                    }
            }

            if showsGlyphs {
                SpaceDockDisplaced(magnifier: magnifier, id: "separator-\(space.id)", restFrames: restFrames, segmentID: nil) {
                    Capsule()
                        .fill(ink.opacity(0.14))
                        .frame(width: 1, height: iconSize - 4)
                        .padding(.horizontal, 2)
                }

                HStack(spacing: 0) {
                    ForEach(space.glyphs) { glyph in
                        glyphCell(glyph, on: space, isFullScreen: false)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .background {
            GeometryReader { geo in
                let rest = geo.frame(in: Self.pillSpace)
                SpaceDockStretched(magnifier: magnifier, restMinX: rest.minX, restMaxX: rest.maxX) {
                    let plate = RoundedRectangle(cornerRadius: Self.plateRadius, style: .continuous)
                    if isDropTarget(space) {
                        plate.fill(ink.opacity(0.22))
                    } else if space.isCurrent {
                        if usesSculptedPlate {
                            NeuSurface(shape: plate, level: .inset(.small))
                        } else {
                            // The plate macOS draws behind an open menu bar item, with a hairline
                            plate
                                .fill(ink.opacity(isPlain ? (isDark ? 0.22 : 0.12) : (isDark ? 0.16 : 0.10)))
                                .overlay { plate.strokeBorder(ink.opacity(isDark ? 0.2 : 0.12), lineWidth: 0.5) }
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .modifier(SpaceDockSegmentDimming(
            magnifier: magnifier,
            hovered: hoveredSpaceID == space.id,
            rest: restFrames["segment-\(space.id)"] ?? .zero,
            opacity: { segmentOpacity(space, isPointedAt: $0) },
            keepsColour: space.isCurrent || isDropTarget(space)
        ))
        .onHover { inside in
            if inside {
                hoveredSpaceID = space.id
            } else if hoveredSpaceID == space.id {
                hoveredSpaceID = nil
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .preference(key: SpaceBarSegmentFramesKey.self, value: [space.id: geo.frame(in: Self.pillSpace)])
                    .preference(key: SpaceBarRestFramesKey.self, value: ["segment-\(space.id)": geo.frame(in: Self.pillSpace)])
            }
        )
        .help("Right-click for mode and layout")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Desktop \(space.number)")
    }

    /// An app in full screen: just its icon. Windows can't be dragged in or out.
    private func fullScreenSegment(_ space: SpaceBarSpace) -> some View {
        let name = space.glyphs.first?.appName ?? "App"
        let plate = RoundedRectangle(cornerRadius: Self.plateRadius, style: .continuous)
        return HStack(spacing: 0) {
            ForEach(space.glyphs) { glyph in
                glyphCell(glyph, on: space, isFullScreen: true)
            }
        }
        .padding(.horizontal, 2)
        .background {
            GeometryReader { geo in
                let rest = geo.frame(in: Self.pillSpace)
                SpaceDockStretched(magnifier: magnifier, restMinX: rest.minX, restMaxX: rest.maxX) {
                    ZStack {
                        if space.isCurrent {
                            plate
                                .fill(ink.opacity(isPlain ? (isDark ? 0.22 : 0.12) : (isDark ? 0.16 : 0.10)))
                                .overlay { plate.strokeBorder(ink.opacity(isDark ? 0.2 : 0.12), lineWidth: 0.5) }
                        } else {
                            plate.strokeBorder(ink.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                        }
                        // The plate takes the click, wherever the magnification has stretched it to
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                controller.switchTo(spaceID: space.id, displayID: displayID)
                            }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .opacity(space.isCurrent ? 1 : 0.72)
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: SpaceBarSegmentFramesKey.self,
                    value: [space.id: geo.frame(in: Self.pillSpace)]
                )
            }
        )
        .help(magnifies ? "" : "\(name) in full screen")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), full screen")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: App icons

    private func glyphCell(_ glyph: SpaceBarGlyph, on space: SpaceBarSpace, isFullScreen: Bool) -> some View {
        let key = SpaceBarGlyphKey(spaceID: space.id, pid: glyph.pid)
        let badge = glyph.count > 1 ? (glyph.count > 9 ? "9+" : "\(glyph.count)") : nil
        return SpaceDockMagnifiedGlyph(magnifier: magnifier, key: key, iconSize: iconSize, name: glyph.appName, badge: badge) { scale in
            glyphIcon(glyph, scale: scale)
                .onTapGesture {
                    if isFullScreen {
                        controller.switchTo(spaceID: space.id, displayID: displayID)
                    } else {
                        controller.focus(glyph, on: space.id, displayID: displayID)
                    }
                }
                .gesture(dragGesture(for: glyph, on: space), isEnabled: !isFullScreen)
        }
        .frame(width: iconSize, height: iconSize)
        .background(
            GeometryReader { geo in
                // The icon at rest, in the pill's own coordinates: the grown icon is worked out from it
                Color.clear.preference(
                    key: SpaceBarGlyphFramesKey.self,
                    value: [key: geo.frame(in: Self.pillSpace)]
                )
            }
        )
        .opacity(responsiveness.notRespondingPIDs.contains(glyph.pid) ? 0.35 : 1)
        .help(magnifies ? "" : (isFullScreen ? "\(glyph.appName) in full screen" : helpText(for: glyph)))
        .offset(isDragging(glyph, from: space) ? drag?.translation ?? .zero : .zero)
        .padding(.top, 1)
        // The cell keeps its size at rest; a magnified icon is drawn over its neighbours
        .frame(width: iconSize + Self.cellGap, height: cellHeight, alignment: .top)
        .accessibilityLabel(glyph.count > 1 ? "\(glyph.appName), \(glyph.count) windows" : glyph.appName)
    }

    /// The icon as it is at `scale`. The caller scales it as a whole.
    private func glyphIcon(_ glyph: SpaceBarGlyph, scale: CGFloat) -> some View {
        SpaceDockIconImage(icon: glyph.icon, size: iconSize, scale: scale)
            .contentShape(Rectangle())
    }

    private func dragGesture(for glyph: SpaceBarGlyph, on space: SpaceBarSpace) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named(Self.coordinateSpaceName))
            .onChanged { value in
                guard !controller.isPaused else { return }
                let targetID = controller.spaceID(atX: value.location.x, displayID: displayID)
                drag = GlyphDrag(
                    glyphID: glyph.id,
                    sourceID: space.id,
                    translation: CGSize(width: value.translation.width, height: max(-3, min(3, value.translation.height))),
                    targetID: targetID
                )
                controller.updateGlyphDrag(
                    pid: glyph.pid,
                    sourceSpaceID: space.id,
                    targetSpaceID: targetID,
                    displayID: displayID
                )
            }
            .onEnded { value in
                drag = nil
                controller.endGlyphDrag()
                guard !controller.isPaused else { return }
                guard let target = controller.spaceID(atX: value.location.x, displayID: displayID),
                      target != space.id, !isFullScreen(target) else { return }
                let optionHeld = NSEvent.modifierFlags.contains(.option)
                if optionHeld {
                    HintKeyStore.recordCompletedUse(of: .spaceBarOptionKey)
                }
                let follow = controller.movesFollowWindow != optionHeld
                if target == SpaceBarController.addDesktopSegmentID {
                    controller.moveToNewDesktop(glyph, from: space.id, displayID: displayID, follow: follow)
                } else {
                    controller.move(glyph, from: space.id, to: target, displayID: displayID, follow: follow)
                }
            }
    }

    private func isDragging(_ glyph: SpaceBarGlyph, from space: SpaceBarSpace) -> Bool {
        drag?.glyphID == glyph.id && drag?.sourceID == space.id
    }

    private func isDropTarget(_ space: SpaceBarSpace) -> Bool {
        guard let drag, let target = drag.targetID else { return false }
        return target == space.id && target != drag.sourceID
    }

    private func isFullScreen(_ spaceID: UInt64) -> Bool {
        display?.spaces.first { $0.id == spaceID }?.isFullScreen == true
    }

    private func helpText(for glyph: SpaceBarGlyph) -> String {
        let name = glyph.count == 1 ? (glyph.windows.first?.title ?? glyph.appName) : "\(glyph.appName) (\(glyph.count))"
        if responsiveness.notRespondingPIDs.contains(glyph.pid) {
            return "\(name)\nNot responding"
        }
        let option = controller.movesFollowWindow ? "Hold Option to stay here." : "Hold Option to go there too."
        return "\(name)\nDrag to another desktop to move the window (\(option))\nRight-click for \(glyph.appName) & desktop options."
    }
}

/// The name of the pointed-at app, in the manner of the Apple Dock's label.
private struct NameLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: 170)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(0.72))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                    }
            }
            .fixedSize()
    }
}

private struct SpaceBarGlyphFramesKey: PreferenceKey {
    static let defaultValue: [SpaceBarGlyphKey: CGRect] = [:]
    static func reduce(value: inout [SpaceBarGlyphKey: CGRect], nextValue: () -> [SpaceBarGlyphKey: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct SpaceBarRestFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct SpaceBarSegmentFramesKey: PreferenceKey {
    static let defaultValue: [UInt64: CGRect] = [:]
    static func reduce(value: inout [UInt64: CGRect], nextValue: () -> [UInt64: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The pill's surface, drawn to fill the space it is given.
private struct SpaceBarChrome: View {
    let look: SpaceBarStyle
    let isDark: Bool
    let hasVeil: Bool
    let reduceTransparency: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        switch look {
        case .dark:
            shape
                .fill(.ultraThinMaterial)
                .overlay { shape.fill(Color.black.opacity(0.28)) }
                .overlay { shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5) }
        case .glass:
            // A background of the content, so the glass never clips an icon growing out of the pill
            shape.fill((isDark ? Color.black : .white).opacity(hasVeil ? 0.2 : 0))
                .raptoGlass(in: shape, reduceTransparency: reduceTransparency)
        case .plain:
            Color.clear
        }
    }
}

private struct SpaceBarSizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 {
            value = next
        }
    }
}

// MARK: - Views that apply the magnification

/// Keeps the magnifier's display link bound to the dock's own view.
struct SpaceDockFrameAnchor: NSViewRepresentable {
    let magnifier: SpaceDockMagnifier

    func makeNSView(context: Context) -> NSView {
        let view = PassiveView()
        magnifier.attach(to: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        magnifier.attach(to: view)
    }

    private final class PassiveView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Something laid out between two x positions at rest, drawn between the same two positions once the
/// magnification has spread them apart. Its height stays.
private struct SpaceDockStretched<Content: View>: View {
    @ObservedObject var magnifier: SpaceDockMagnifier
    let restMinX: CGFloat
    let restMaxX: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        let stretch = magnifier.stretch(restMinX: restMinX, restMaxX: restMaxX)
        content
            .frame(width: max(restMaxX - restMinX + stretch.extra, 0))
            .offset(x: stretch.shift)
            .transaction { $0.animation = nil }
    }
}

/// A number, separator or button: laid out once, moved sideways by the magnification.
private struct SpaceDockDisplaced<Content: View>: View {
    @ObservedObject var magnifier: SpaceDockMagnifier
    let id: String
    let restFrames: [String: CGRect]
    /// Reports the frame at rest when the thing is a drop target of its own (the add button).
    let segmentID: UInt64?
    @ViewBuilder let content: Content

    var body: some View {
        // The container is not moved: its frame is the one at rest, which is what gets reported
        ZStack {
            content
                .offset(x: magnifier.shift(restMidX: restFrames[id]?.midX ?? 0))
                .transaction { $0.animation = nil }
        }
        .background {
            GeometryReader { geo in
                let rest = geo.frame(in: .named(SpaceBarView.pillSpaceName))
                Color.clear
                    .preference(key: SpaceBarRestFramesKey.self, value: [id: rest])
                    .preference(key: SpaceBarSegmentFramesKey.self, value: segmentID.map { [$0: rest] } ?? [:])
            }
        }
    }
}

/// An app icon. It is laid out at its rest size and grown by a transform from its top centre, so a
/// frame of the hover moves pixels and lays out nothing. Taps and drags are attached inside the
/// transform, so they hit the icon as it is drawn.
private struct SpaceDockMagnifiedGlyph<Icon: View>: View {
    @ObservedObject var magnifier: SpaceDockMagnifier
    let key: SpaceBarGlyphKey
    let iconSize: CGFloat
    let name: String
    /// The window count, when the app has several windows
    let badge: String?
    @ViewBuilder let icon: (CGFloat) -> Icon

    var body: some View {
        let scale = magnifier.scale(for: key)
        let isLabelled = magnifier.isActive && magnifier.frame.labelKey == key
        icon(scale)
            .scaleEffect(scale, anchor: .top)
            .overlay(alignment: .topTrailing) {
                if let badge {
                    // Not part of the scaled icon, so its text is drawn at its own size. It grows with the
                    // icon, but less, so it stays a badge, and sits at the icon's grown corner.
                    let badgeScale = 1 + (scale - 1) * 0.5
                    Text(badge)
                        .font(.system(size: 9 * badgeScale, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .fixedSize()
                        .padding(.horizontal, 3 * badgeScale)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(Color.black.opacity(0.82)))
                        .overlay { Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5) }
                        .offset(x: 4 * badgeScale + iconSize * (scale - 1) / 2, y: -3 * badgeScale)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if isLabelled {
                    NameLabel(text: name)
                        .offset(y: iconSize * scale + 6)
                        .opacity(magnifier.frame.labelOpacity)
                        .allowsHitTesting(false)
                }
            }
            .offset(x: magnifier.shift(for: key))
            .zIndex(isLabelled ? 1 : 0)
            .transaction { $0.animation = nil }
    }
}

/// An inactive desktop is dimmed until pointed at. Pointing is the pointer over the segment as it is
/// drawn: under the magnification that is not where it was laid out.
private struct SpaceDockSegmentDimming: ViewModifier {
    @ObservedObject var magnifier: SpaceDockMagnifier
    /// The hover of the segment at its rest position
    let hovered: Bool
    /// The segment as laid out at rest
    let rest: CGRect
    let opacity: (Bool) -> Double
    let keepsColour: Bool

    func body(content: Content) -> some View {
        let pointed = magnifier.isActive
            ? magnifier.isPointer(overRestMinX: rest.minX, restMaxX: rest.maxX)
            : hovered
        content
            .opacity(opacity(pointed))
            .saturation(keepsColour || pointed ? 1 : 0.35)
            .animation(.easeOut(duration: 0.15), value: pointed)
    }
}
