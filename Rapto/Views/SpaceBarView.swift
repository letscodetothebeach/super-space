//
//  SpaceBarView.swift
//  Rapto
//
//  The Space Dock: the desktops pill drawn in the menu bar.
//
//  Layout of the panel, from the outside in:
//  - the root fills the panel and carries the coordinate space every frame is reported in. At rest
//    the panel is exactly the pill; while the pointer is on the dock it is larger (see
//    `SpaceDockMagnifier`), and the pill sits at its top, centred, moved by `pillOffset`.
//  - the pill: rounded, with one plate per desktop, each plate holding the number and app icons.
//  - an app icon owns a cell as wide as its (possibly magnified) icon plus a gap, and as tall as
//    the icon at rest. A magnified icon is taller than its cell and grows downward out of the pill.
//

import SwiftUI

struct SpaceBarView: View {
    let displayID: String
    @ObservedObject var controller: SpaceBarController
    @ObservedObject private var magnifier: SpaceDockMagnifier
    @ObservedObject private var responsiveness = AppResponsiveness.shared
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var drag: GlyphDrag?
    /// The desktop under the pointer: an inactive desktop stays dimmed until pointed at
    @State private var hoveredSpaceID: SpaceBarSpace.ID?
    @State private var isAddButtonHovered = false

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
    static let coordinateSpaceName = "SpaceBarRoot"

    var body: some View {
        let magnification = magnifier.magnification
        let extra = magnification?.totalExtra(pointer: magnifier.pointer, amount: magnifier.amount) ?? 0
        let offsetX = magnification?.pillOffset(pointer: magnifier.pointer, amount: magnifier.amount) ?? 0
        ZStack(alignment: .top) {
            Group {
                if let display, !display.spaces.isEmpty {
                    bar(display)
                }
            }
            .fixedSize()
            .background(
                GeometryReader { geo in
                    // The panel is sized from the pill at rest, so what the magnification adds is taken off
                    Color.clear
                        .preference(
                            key: SpaceBarSizeKey.self,
                            value: CGSize(width: geo.size.width - extra, height: geo.size.height)
                        )
                        .preference(
                            key: SpaceBarPillFrameKey.self,
                            value: geo.frame(in: .named(Self.coordinateSpaceName))
                        )
                }
            )
            .offset(x: offsetX)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .coordinateSpace(name: Self.coordinateSpaceName)
        .onContinuousHover { _ in
            controller.pointerMoved(displayID: displayID)
        }
        .onPreferenceChange(SpaceBarSizeKey.self) { size in
            controller.updateSize(size, for: displayID)
        }
        .onPreferenceChange(SpaceBarPillFrameKey.self) { frame in
            controller.updatePillFrame(frame, for: displayID)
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
    /// Glass and plain follow the menu bar: light over light wallpapers, dark over dark ones
    private var followsMenuBar: Bool { look != .dark }
    private var isPlain: Bool { look == .plain }
    /// Everything in the pill is sized from the app icon, which follows the menu bar height
    private var iconSize: CGFloat { controller.iconSize(displayID: displayID) }
    private var isDark: Bool { !followsMenuBar || controller.menuBarIsDark }
    /// Same ink as the menu bar's own text
    private var ink: Color { isDark ? .white : Color(white: 0.08) }
    /// Neumorphic glass draws its own sculpted plate for the current desktop
    private var usesSculptedPlate: Bool { look == .glass && themeManager.current.isNeumorphic }
    private var magnifies: Bool { controller.magnification.isOn && !controller.isPaused }
    private var cellHeight: CGFloat { iconSize + 2 }

    private func bar(_ display: SpaceBarDisplay) -> some View {
        HStack(spacing: isPlain ? 2 : 1) {
            if !controller.hasAccessibilityPermission {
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
        .modifier(SpaceBarChromeModifier(look: look, isDark: isDark, reduceTransparency: reduceTransparency))
        .environment(\.colorScheme, isDark ? .dark : .light)
    }

    // MARK: Add button

    private var addDesktopButton: some View {
        let isTarget = drag?.targetID == SpaceBarController.addDesktopSegmentID
        let shape = RoundedRectangle(cornerRadius: Self.plateRadius, style: .continuous)
        return Image(systemName: "plus")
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
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: SpaceBarSegmentFramesKey.self,
                        value: [SpaceBarController.addDesktopSegmentID: geo.frame(in: .named(Self.coordinateSpaceName))]
                    )
                }
            )
            .help(controller.isPaused ? "Super Space is paused — right-click to resume" : "Add a desktop. Drop an app here to move its window to a new desktop.")
            .accessibilityLabel("Add desktop")
            .accessibilityAddTraits(.isButton)
    }

    // MARK: Desktop segments

    private func isPointedAt(_ space: SpaceBarSpace) -> Bool {
        hoveredSpaceID == space.id || magnifier.hoveredKey?.spaceID == space.id
    }

    /// Inactive desktops are dimmed so the current one stands out; pointing at one, or dragging
    /// an app onto it, brings it back to full strength.
    private func segmentOpacity(_ space: SpaceBarSpace) -> Double {
        if space.isCurrent || isDropTarget(space) { return 1 }
        if isPointedAt(space) { return followsMenuBar ? 0.95 : 0.9 }
        return 0.4
    }

    private func spaceSegment(_ space: SpaceBarSpace) -> some View {
        let showsGlyphs = !space.glyphs.isEmpty && (space.isCurrent || controller.showsOtherApps)
        return HStack(spacing: 0) {
            Text("\(space.number)")
                .font(.system(size: iconSize * 0.75, weight: space.isCurrent ? .bold : .semibold, design: .rounded))
                .foregroundStyle(ink.opacity(space.isCurrent ? 1 : (followsMenuBar ? 0.6 : 0.5)))
                .frame(minWidth: iconSize - 2, minHeight: cellHeight)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
                .onTapGesture {
                    controller.switchTo(spaceID: space.id, displayID: displayID)
                }

            if showsGlyphs {
                Capsule()
                    .fill(ink.opacity(0.14))
                    .frame(width: 1, height: iconSize - 4)
                    .padding(.horizontal, 2)

                HStack(spacing: 0) {
                    ForEach(space.glyphs) { glyph in
                        glyphCell(glyph, on: space, isFullScreen: false)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .background {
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
        .opacity(segmentOpacity(space))
        .saturation(space.isCurrent || isPointedAt(space) || isDropTarget(space) ? 1 : 0.35)
        .animation(.easeOut(duration: 0.15), value: hoveredSpaceID)
        .onHover { inside in
            if inside {
                hoveredSpaceID = space.id
            } else if hoveredSpaceID == space.id {
                hoveredSpaceID = nil
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: SpaceBarSegmentFramesKey.self,
                    value: [space.id: geo.frame(in: .named(Self.coordinateSpaceName))]
                )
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
            if space.isCurrent {
                plate
                    .fill(ink.opacity(isPlain ? (isDark ? 0.22 : 0.12) : (isDark ? 0.16 : 0.10)))
                    .overlay { plate.strokeBorder(ink.opacity(isDark ? 0.2 : 0.12), lineWidth: 0.5) }
            } else {
                plate.strokeBorder(ink.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
        }
        .opacity(space.isCurrent ? 1 : 0.72)
        .contentShape(Rectangle())
        .onTapGesture {
            controller.switchTo(spaceID: space.id, displayID: displayID)
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: SpaceBarSegmentFramesKey.self,
                    value: [space.id: geo.frame(in: .named(Self.coordinateSpaceName))]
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
        let scale = magnifier.scale(for: key)
        let side = iconSize * scale
        let isHovered = magnifier.hoveredKey == key
        return Image(nsImage: glyph.icon)
            .resizable()
            .interpolation(.high)
            .frame(width: side, height: side)
            .overlay(alignment: .topTrailing) {
                if glyph.count > 1 {
                    // Grows with the icon, but less, so it stays a badge
                    let badgeScale = 1 + (scale - 1) * 0.5
                    Text(glyph.count > 9 ? "9+" : "\(glyph.count)")
                        .font(.system(size: 9 * badgeScale, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .fixedSize()
                        .padding(.horizontal, 3 * badgeScale)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(Color.black.opacity(0.82)))
                        .overlay { Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5) }
                        .offset(x: 4 * badgeScale, y: -3 * badgeScale)
                }
            }
            .overlay(alignment: .top) {
                if isHovered {
                    NameLabel(text: glyph.appName)
                        .offset(y: side + 6)
                        .allowsHitTesting(false)
                }
            }
            .opacity(responsiveness.notRespondingPIDs.contains(glyph.pid) ? 0.35 : 1)
            .contentShape(Rectangle())
            .background(
                GeometryReader { geo in
                    // The icon itself, grown or not: where a click, a drop or a right-click lands
                    Color.clear.preference(
                        key: SpaceBarGlyphFramesKey.self,
                        value: [key: geo.frame(in: .named(Self.coordinateSpaceName))]
                    )
                }
            )
            .help(magnifies ? "" : (isFullScreen ? "\(glyph.appName) in full screen" : helpText(for: glyph)))
            .offset(isDragging(glyph, from: space) ? drag?.translation ?? .zero : .zero)
            .onTapGesture {
                if isFullScreen {
                    controller.switchTo(spaceID: space.id, displayID: displayID)
                } else {
                    controller.focus(glyph, on: space.id, displayID: displayID)
                }
            }
            .gesture(dragGesture(for: glyph, on: space), isEnabled: !isFullScreen)
            .padding(.top, 1)
            // The cell keeps the icon's rest height: a bigger icon overflows it downward
            .frame(width: side + Self.cellGap, height: cellHeight, alignment: .top)
            .zIndex(isHovered ? 1 : 0)
            .accessibilityLabel(glyph.count > 1 ? "\(glyph.appName), \(glyph.count) windows" : glyph.appName)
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

private struct SpaceBarSegmentFramesKey: PreferenceKey {
    static let defaultValue: [UInt64: CGRect] = [:]
    static func reduce(value: inout [UInt64: CGRect], nextValue: () -> [UInt64: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct SpaceBarPillFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 {
            value = next
        }
    }
}

private struct SpaceBarChromeModifier: ViewModifier {
    let look: SpaceBarStyle
    let isDark: Bool
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        switch look {
        case .dark:
            content.background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay { shape.fill(Color.black.opacity(0.28)) }
                    .overlay { shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5) }
            }
        case .glass:
            // In a background, so the glass never clips an icon growing out of the pill
            content.background {
                Color.clear.raptoGlass(in: shape, reduceTransparency: reduceTransparency)
            }
        case .plain:
            content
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
