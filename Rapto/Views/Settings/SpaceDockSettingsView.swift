//
//  SpaceDockSettingsView.swift
//  Rapto
//
//  The Space Dock page of Super Space's Settings: a live preview of the dock on a piece of menu bar,
//  then every setting of the dock. The preview is the dock's own view and geometry, hosted by a
//  controller that has no panel and cannot reach the desktops or the windows.
//

import SwiftUI
import AppKit
import Combine

struct SuperSpaceDockSettingsView: View {
    @EnvironmentObject var appState: AppState
    /// The magnification slider is being dragged: the preview shows the dock magnified at its middle icon.
    @State private var isDraggingMagnification = false
    @StateObject private var preview = SpaceDockPreviewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Space Dock")
                .font(.largeTitle)
                .fontWeight(.bold)
                .padding(.bottom, 24)

            SettingsSection("Preview", icon: "eye") {
                SpaceDockPreview(model: preview, isHolding: isDraggingMagnification)
                    .frame(maxWidth: .infinity)
                    .opacity(appState.showsSpaceBar ? 1 : 0.4)
                Text("Point at it to try the magnification. Nothing here moves a window or changes a desktop.")
                    .font(.caption)
                    .foregroundStyle(.neuTextSecondary)
            }

            SettingsSection("Show", icon: "menubar.rectangle") {
                SettingsRow("Show Space Dock", subtitle: "Your desktops and their apps in the menu bar. Click a desktop to go there") {
                    Toggle("", isOn: $appState.showsSpaceBar)
                        .toggleStyle(.neu)
                }

                Divider()

                SettingsRow("Visibility", subtitle: visibilitySubtitle) {
                    Picker("", selection: $appState.spaceBarPresentation) {
                        ForEach([SpaceBarPresentation.automatic, .always, .onHover]) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                    .disabled(!appState.showsSpaceBar)
                }
            }

            SettingsSection("Appearance", icon: "paintbrush") {
                SettingsRow("Style", subtitle: styleSubtitle) {
                    Picker("", selection: $appState.spaceBarStyle) {
                        ForEach(SpaceBarStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                    .disabled(!appState.showsSpaceBar)
                }

                Divider()

                SettingsRow("Size", subtitle: "How big the app icons are. Never taller than the menu bar") {
                    Picker("", selection: $appState.spaceBarSize) {
                        ForEach(SpaceDockSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                    .disabled(!appState.showsSpaceBar)
                }

                Divider()

                SettingsRow("Magnification", subtitle: magnificationSubtitle) {
                    HStack(spacing: 8) {
                        Text("Off")
                            .font(.caption)
                            .foregroundStyle(.neuTextSecondary)
                            .fixedSize()
                        Slider(
                            value: magnification,
                            in: Double(SpaceDockMagnificationScale.off)...Double(SpaceDockMagnificationScale.maximum),
                            onEditingChanged: { isDraggingMagnification = $0 }
                        )
                        .labelsHidden()
                        .frame(width: 150)
                        .disabled(!appState.showsSpaceBar)
                        .accessibilityLabel("Magnification")
                        .accessibilityValue(SpaceDockMagnificationScale.title(for: CGFloat(appState.spaceBarMagnificationScale)))
                        Text("Large")
                            .font(.caption)
                            .foregroundStyle(.neuTextSecondary)
                            .fixedSize()

                        Text(SpaceDockMagnificationScale.title(for: CGFloat(appState.spaceBarMagnificationScale)))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.neuTextSecondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }

            SettingsSection("Behavior", icon: "slider.horizontal.3") {
                SettingsRow("Apps on Other Desktops", subtitle: appState.spaceBarShowsOtherApps
                            ? "Every desktop shows its apps"
                            : "Only the desktop you are on shows its apps. The others show just their number, and still take a dropped app") {
                    Toggle("", isOn: $appState.spaceBarShowsOtherApps)
                        .toggleStyle(.neu)
                        .disabled(!appState.showsSpaceBar)
                }

                Divider()

                SettingsRow("Go With Moved Window", subtitle: appState.spaceBarMoveFollowsWindow
                            ? "Moving a window to another desktop takes you there. When dragging, hold Option to stay"
                            : "Moving a window to another desktop keeps you here. When dragging, hold Option to go there") {
                    Toggle("", isOn: $appState.spaceBarMoveFollowsWindow)
                        .toggleStyle(.neu)
                        .disabled(!appState.showsSpaceBar)
                }
            }
        }
    }

    /// The setting rounds to 0.05 and snaps to Off near the left end. The slider has no steps of its own,
    /// which would draw a tick for each.
    private var magnification: Binding<Double> {
        Binding(
            get: { appState.spaceBarMagnificationScale },
            set: { appState.spaceBarMagnificationScale = Double(SpaceDockMagnificationScale.normalized($0)) }
        )
    }

    private var visibilitySubtitle: String {
        switch appState.spaceBarPresentation {
        case .automatic: return "In the menu bar when it fits. Hidden until you point at it on notched screens or when the bar is full"
        case .always: return "Always in the menu bar. Below it on screens with a notch"
        case .onHover: return "Hidden until you point at the free part of the menu bar (or the notch)"
        }
    }

    private var styleSubtitle: String {
        switch appState.spaceBarStyle {
        case .dark: return "A dark pill on any wallpaper"
        case .glass: return "A glass pill, light or dark like what is around it"
        case .plain: return "No pill. Below the menu bar it uses the glass one, so it stays readable"
        }
    }

    private var magnificationSubtitle: String {
        let scale = CGFloat(appState.spaceBarMagnificationScale)
        guard SpaceDockMagnificationScale.isOn(scale) else {
            return "Icons keep their size. Hover one to see its tooltip"
        }
        return "Icons grow to \(SpaceDockMagnificationScale.title(for: scale).dropLast()) times under the pointer, and show their name"
    }
}

// MARK: - Preview

/// What the preview shows, and the controller that draws it.
@MainActor
final class SpaceDockPreviewModel: ObservableObject {
    static let displayID = "Main"
    let controller = SpaceBarController(isPreview: true)

    private static let apps: [(name: String, bundleID: String)] = [
        ("Finder", "com.apple.finder"), ("Safari", "com.apple.Safari"), ("Mail", "com.apple.mail"),
        ("Notes", "com.apple.Notes"), ("Calendar", "com.apple.iCal"),
        ("Messages", "com.apple.MobileSMS"), ("Music", "com.apple.Music"), ("Photos", "com.apple.Photos")
    ]

    init() {
        controller.setPreview(displays: [Self.sampleDisplay()], menuBarIsDark: true)
    }

    /// Two desktops with about 5 and 3 familiar apps; the first is the current one.
    static func sampleDisplay() -> SpaceBarDisplay {
        func glyph(_ index: Int, windows: Int = 1) -> SpaceBarGlyph {
            let app = apps[index]
            let pid = pid_t(-(index + 1))
            let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
            icon.size = NSSize(width: 16, height: 16)
            let refs = (0..<windows).map {
                SpaceBarWindowRef(windowID: CGWindowID(100 * (index + 1) + $0), pid: pid, title: app.name, ownerName: app.name)
            }
            return SpaceBarGlyph(pid: pid, appName: app.name, icon: icon, windows: refs)
        }
        return SpaceBarDisplay(id: displayID, spaces: [
            SpaceBarSpace(id: 1, key: "preview-1", number: 1, isCurrent: true, isFullScreen: false,
                          glyphs: [glyph(0), glyph(1), glyph(2), glyph(3, windows: 2), glyph(4)]),
            SpaceBarSpace(id: 2, key: "preview-2", number: 2, isCurrent: false, isFullScreen: false,
                          glyphs: [glyph(5), glyph(6), glyph(7)])
        ])
    }
}

/// The dock on a piece of menu bar over a wallpaper-like background. It reflects Style, Size,
/// Magnification and Apps on Other Desktops as they change, and magnifies under the pointer exactly like the
/// real dock: it is the same view, with the same geometry.
struct SpaceDockPreview: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var model: SpaceDockPreviewModel
    /// The magnification slider is held: show the dock magnified at its middle icon.
    let isHolding: Bool

    private static let largestScale = SpaceDockMagnificationScale.maximum
    private static let displayID = SpaceDockPreviewModel.displayID

    private var iconSize: CGFloat { model.controller.iconSize(displayID: Self.displayID) }
    private var barHeight: CGFloat { iconSize + SpaceDockSize.chromeHeight }
    /// Room under the bar for the largest magnification and the name label, so the preview does not
    /// change size while the slider moves.
    private var roomBelow: CGFloat {
        SpaceDockMagnification.verticalRoom(iconSize: iconSize, maxScale: Self.largestScale) + 10
    }

    var body: some View {
        let isDark = colorScheme == .dark
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .top) {
                wallpaper(isDark: isDark)
                // A piece of window under the bar, which the grown icons hang over
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.92))
                    .frame(width: max(width - 56, 0), height: roomBelow - 6)
                    .offset(y: barHeight + 6)
                    .frame(maxHeight: .infinity, alignment: .top)
                menuBar(isDark: isDark, width: width)
                SpaceBarView(displayID: Self.displayID, controller: model.controller)
                    .frame(width: width, height: barHeight + roomBelow, alignment: .top)
            }
            .frame(width: width, height: barHeight + roomBelow)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .frame(height: barHeight + roomBelow)
        .onAppear { apply(isDark: isDark) }
        .onChange(of: appState.spaceBarStyle) { _, _ in apply(isDark: isDark) }
        .onChange(of: appState.spaceBarSize) { _, _ in apply(isDark: isDark) }
        .onChange(of: appState.spaceBarShowsOtherApps) { _, _ in apply(isDark: isDark) }
        .onChange(of: appState.spaceBarMagnificationScale) { _, _ in
            apply(isDark: isDark)
            if isHolding { model.controller.holdPreview(true, displayID: Self.displayID) }
        }
        .onChange(of: colorScheme) { _, _ in apply(isDark: colorScheme == .dark) }
        .onChange(of: isHolding) { _, holding in
            model.controller.holdPreview(holding, displayID: Self.displayID)
        }
        .onDisappear { model.controller.holdPreview(false, displayID: Self.displayID) }
        .accessibilityHidden(true)
    }

    private func apply(isDark: Bool) {
        let controller = model.controller
        controller.style = appState.spaceBarStyle
        controller.dockSize = appState.spaceBarSize
        controller.showsOtherApps = appState.spaceBarShowsOtherApps
        controller.magnificationScale = SpaceDockMagnificationScale.normalized(appState.spaceBarMagnificationScale)
        controller.setPreview(displays: controller.displays, menuBarIsDark: isDark)
    }

    private func wallpaper(isDark: Bool) -> some View {
        ZStack {
            LinearGradient(
                colors: isDark ? [.indigo, .purple, .orange] : [Color(red: 0.55, green: 0.72, blue: 0.95), .pink.opacity(0.7), .yellow.opacity(0.8)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle().fill(Color.yellow.opacity(0.45)).frame(width: 90).offset(x: -150, y: 50)
            Circle().fill(Color.cyan.opacity(0.4)).frame(width: 110).offset(x: 160, y: -30)
        }
    }

    /// The menu bar: a translucent strip with a few stand-ins for its own items at either end. On a
    /// narrow preview only the outermost remain, so they stay clear of the dock.
    private func menuBar(isDark: Bool, width: CGFloat) -> some View {
        let ink = isDark ? Color.white : Color.black
        let wide = width >= 560
        return ZStack {
            Rectangle().fill(isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.5))
            HStack(spacing: 8) {
                Circle().fill(ink.opacity(0.7)).frame(width: 9, height: 9)
                if wide {
                    Capsule().fill(ink.opacity(0.55)).frame(width: 34, height: 6)
                    Capsule().fill(ink.opacity(0.35)).frame(width: 26, height: 6)
                }
                Spacer()
                if wide {
                    Capsule().fill(ink.opacity(0.35)).frame(width: 14, height: 6)
                }
                Capsule().fill(ink.opacity(0.55)).frame(width: 38, height: 6)
            }
            .padding(.horizontal, 12)
        }
        .frame(width: width, height: barHeight)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
