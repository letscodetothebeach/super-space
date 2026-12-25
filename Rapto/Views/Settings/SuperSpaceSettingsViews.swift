//
//  SuperSpaceSettingsViews.swift
//  Rapto
//
//  The Super Space Settings pages: General, Layout (with the Stack Bar section) and Guide.
//  Shortcuts and About reuse the Rapto views, trimmed.
//

import SwiftUI

// MARK: - General

struct SuperGeneralSettingsView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var launchAtLoginManager = LaunchAtLoginManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("General")
                .font(.largeTitle)
                .fontWeight(.bold)
                .padding(.bottom, 24)

            MacTilingWarning()
            AutoRearrangeSpacesWarning()
            SeparateSpacesWarning()

            SettingsSection("Permission", icon: "lock.shield") {
                SettingsRow(
                    "Accessibility",
                    subtitle: appState.hasAccessibilityPermission
                        ? "Granted. Super Space can move windows and switch desktops"
                        : "Needed to move windows, read shortcuts and switch desktops"
                ) {
                    if appState.hasAccessibilityPermission {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Grant Access") {
                            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                            AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.neu)
                    }
                }
            }

            SettingsSection("Startup", icon: "power") {
                SettingsRow("Launch at Login", subtitle: "Start Super Space when you log in") {
                    Toggle("", isOn: $launchAtLoginManager.isEnabled)
                        .toggleStyle(.neu)
                }
            }

            SettingsSection("Space Dock", icon: "menubar.rectangle") {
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

                Divider()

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
                    Picker("", selection: $appState.spaceBarMagnification) {
                        ForEach(SpaceDockMagnificationLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                    .disabled(!appState.showsSpaceBar)
                }

                Divider()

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
        case .glass: return "A glass pill, light or dark like the menu bar"
        case .plain: return "No pill. The desktops look like menu bar items"
        }
    }

    private var magnificationSubtitle: String {
        switch appState.spaceBarMagnification {
        case .off: return "Icons keep their size. Hover one to see its tooltip"
        case .small: return "Icons grow to 1.5 times under the pointer, and show their name"
        case .medium: return "Icons grow to 2 times under the pointer, and show their name"
        case .large: return "Icons grow to 2.5 times under the pointer, and show their name"
        }
    }
}

// MARK: - Layout

struct SuperLayoutSettingsView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage(SuperSpaceDefaults.desktopAnimationKey) private var animation: String = DesktopSwitchAnimation.normal.rawValue
    @AppStorage(SuperLayout.newDesktopKey) private var newDesktopLayout: String = SuperLayout.tile.rawValue

    /// Tile, Full or Off for a desktop that has no layout of its own yet.
    private var newDesktopChoice: Binding<String> {
        Binding(
            get: { appState.defaultModeForNewSpaces == .none ? "off" : newDesktopLayout },
            set: { value in
                if value == "off" {
                    appState.defaultModeForNewSpaces = .none
                } else {
                    newDesktopLayout = value
                    appState.defaultModeForNewSpaces = .autoTiling
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Layout")
                .font(.largeTitle)
                .fontWeight(.bold)
                .padding(.bottom, 24)

            SettingsSection("This Desktop", icon: "display.2") {
                ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { index, screen in
                    if index > 0 { Divider() }
                    DisplayLayoutRow(screen: screen, number: index + 1)
                }
            }

            SettingsSection("New Desktops", icon: "plus.square.on.square") {
                SettingsRow("Start With", subtitle: "Tile: 1, then 2 side by side, then 1 left and 2 right. From the 4th window, it joins the bottom right") {
                    Picker("", selection: newDesktopChoice) {
                        Text("Tile").tag(SuperLayout.tile.rawValue)
                        Text("Full").tag(SuperLayout.full.rawValue)
                        Text("Off").tag("off")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
            }

            SettingsSection("Desktop Switch", icon: "rectangle.2.swap") {
                SettingsRow("Animation", subtitle: "When you change desktops with a shortcut or from the Space Dock") {
                    Picker("", selection: $animation) {
                        ForEach(DesktopSwitchAnimation.allCases) { option in
                            Text(option.title).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                }
            }

            SettingsSection("Look", icon: "paintbrush") {
                SettingsRow("Window Gap", subtitle: "Space between tiled windows") {
                    gapPicker(value: appState.windowGap) { appState.setWindowGap($0) }
                }

                Divider()

                SettingsRow("Screen Edge Gap", subtitle: "Space from screen edges") {
                    gapPicker(value: appState.screenEdgeGap) { appState.setScreenEdgeGap($0) }
                }

                Divider()

                SettingsRow("Outline Active Window", subtitle: "A thin border around the focused window") {
                    Toggle("", isOn: appState.settingsBinding(\.highlightActiveWindow))
                        .toggleStyle(.neu)
                }
            }

            StackBarSettingsSection()
        }
    }

    private func gapPicker(value: CGFloat, set: @escaping (CGFloat) -> Void) -> some View {
        Picker("", selection: Binding(get: { Int(value) }, set: { set(CGFloat($0)) })) {
            ForEach([0, 4, 8, 12, 16, 24], id: \.self) { gap in
                Text("\(gap) px").tag(gap)
            }
        }
        .pickerStyle(.menu)
        .frame(width: 100)
    }
}

/// Full, Tile or Off for the current desktop of one display.
private struct DisplayLayoutRow: View {
    @EnvironmentObject var appState: AppState
    let screen: NSScreen
    let number: Int

    /// A virtual or remote display can have no name.
    private var title: String {
        screen.localizedName.isEmpty ? "Display \(number)" : screen.localizedName
    }

    private var selection: Binding<String> {
        Binding(
            get: { appState.superLayout(for: screen)?.rawValue ?? "off" },
            set: { value in
                if let layout = SuperLayout(rawValue: value) {
                    appState.setSuperLayout(layout, for: screen)
                } else {
                    appState.turnOffTiling(for: screen)
                }
            }
        )
    }

    var body: some View {
        SettingsRow(title, subtitle: "The desktop showing on this display now") {
            Picker("", selection: selection) {
                Text("Tile").tag(SuperLayout.tile.rawValue)
                Text("Full").tag(SuperLayout.full.rawValue)
                Text("Off").tag("off")
            }
            .pickerStyle(.segmented)
            .frame(width: 200)
        }
    }
}

// MARK: - Guide

struct SuperGuideSettingsView: View {
    @EnvironmentObject var appState: AppState

    private func key(_ action: HotkeyAction) -> String {
        appState.shortcutEditorState.bindings[action]?.displayString ?? "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Guide")
                .font(.largeTitle)
                .fontWeight(.bold)
                .padding(.bottom, 8)
            Text("Super Space tiles each desktop on its own, on every display. Two layouts, a few keys.")
                .foregroundStyle(.neuTextSecondary)
                .padding(.bottom, 24)

            SettingsSection("1. Allow Accessibility", icon: "lock.shield") {
                GuideLine(
                    text: appState.hasAccessibilityPermission
                        ? "Done. Super Space can arrange windows."
                        : "Open General and press Grant Access, then turn Super Space on in System Settings."
                )
            }

            SettingsSection("2. Two Layouts", icon: "rectangle.split.2x1") {
                GuideLine(text: "Tile: one window fills the screen, two sit side by side, three are 1 left and 2 right. From the 4th window, it stacks in the bottom right.")
                Divider()
                GuideLine(text: "Full: every window fills the screen, stacked.")
                Divider()
                GuideLine(text: "Switch the layout of the desktop you are on with \(key(.toggleLayout)). Cycle Tile, Full and Off with \(key(.cycleSuperLayout)).")
            }

            SettingsSection("3. Keys", icon: "keyboard") {
                GuideLine(text: "Focus a neighbour: \(key(.focusUp)) \(key(.focusLeft)) \(key(.focusDown)) \(key(.focusRight)). In a stack, the same key moves through its windows. Past the screen edge, focus goes to the next display.")
                Divider()
                GuideLine(text: "Swap with a neighbour: \(key(.swapUp)) \(key(.swapLeft)) \(key(.swapDown)) \(key(.swapRight)). Past the left or right edge, the window moves to that display.")
                Divider()
                GuideLine(text: "Move the active window to the other display with \(key(.moveToNextScreen)); with more than two displays, to the next one. Press it again to bring the window back.")
                Divider()
                GuideLine(text: "Stack: windows in one slot show their app icons in a small bar. Click an icon to bring that window to front, or go through the stack with \(key(.cycleGroupForward)) and \(key(.cycleGroupBackward)).")
                Divider()
                GuideLine(text: "Change desktop: \(key(.switchToPreviousDesktop)) and \(key(.switchToNextDesktop)), or \(key(.switchToDesktop1)) to 9.")
                Divider()
                GuideLine(text: "Pause or resume Super Space: \(key(.togglePause)).")
            }

            SettingsSection("4. Space Dock", icon: "menubar.rectangle") {
                GuideLine(text: "The menu bar shows each desktop and its apps. Click one to go there; right-click for its layout.")
            }
        }
    }
}

private struct GuideLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}
