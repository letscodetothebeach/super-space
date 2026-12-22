//
//  StackBarSettingsSection.swift
//  Rapto
//
//  The Stack Bar section of Super Space's Layout page: show or hide, position, size,
//  glass, and a live preview of the bar on a sample window.
//

import SwiftUI
import AppKit

struct StackBarSettingsSection: View {
    @EnvironmentObject var appState: AppState

    private var isShown: Binding<Bool> {
        Binding(
            get: { !appState.groupIndicatorsHidden },
            set: { appState.groupIndicatorsHidden = !$0 }
        )
    }

    private func shortcut(for action: HotkeyAction) -> String {
        appState.currentHotkeyPreset().displayString(for: action) ?? "Not set"
    }

    private func keyCap(_ text: String) -> some View {
        Text(text)
            .font(.callout.monospaced())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
    }

    var body: some View {
        SettingsSection("Stack Bar", icon: "square.stack") {
            SettingsRow("Show Stack Bar", subtitle: "The row of app icons on a window with a stack. Option+Tab cycles the stack either way") {
                Toggle("", isOn: isShown)
                    .toggleStyle(.neu)
            }

            Divider()

            SettingsRow("Cycle the Stack", subtitle: "Next and previous window in the stack of the focused window") {
                HStack(spacing: 6) {
                    keyCap(shortcut(for: .cycleGroupForward))
                    keyCap(shortcut(for: .cycleGroupBackward))
                }
            }

            Divider()

            SettingsRow("Position", subtitle: "Where it sits inside the stacked window. You can also drag the bar to one of the eight spots") {
                Picker("", selection: $appState.groupIndicatorPosition) {
                    ForEach(GroupIndicatorPosition.allCases) { position in
                        Text(position.title).tag(position)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 130)
                .disabled(!isShown.wrappedValue)
            }

            Divider()

            SettingsRow("Size") {
                Picker("", selection: $appState.groupIndicatorSize) {
                    ForEach(GroupIndicatorSize.allCases) { size in
                        Text(size.rawValue).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                .disabled(!isShown.wrappedValue)
            }

            Divider()

            SettingsRow("Glass", subtitle: "Clear lets the window behind show through. Frosted blurs it away") {
                Picker("", selection: $appState.groupIndicatorGlass) {
                    ForEach(GroupIndicatorGlass.allCases) { glass in
                        Text(glass.title).tag(glass)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 130)
                .disabled(!isShown.wrappedValue)
            }

            Divider()

            SettingsRow("Auto-hide", subtitle: "Shrinks to a thin bar. Rest the pointer on it to open it; it closes again a moment after you leave") {
                Toggle("", isOn: $appState.groupIndicatorAutoHide)
                    .toggleStyle(.neu)
                    .disabled(!isShown.wrappedValue)
            }

            Divider()

            StackBarPreview(
                position: appState.groupIndicatorPosition,
                size: appState.groupIndicatorSize,
                glass: appState.groupIndicatorGlass
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .opacity(isShown.wrappedValue ? 1 : 0.4)
        }
    }
}

/// The Stack Bar drawn on a sample window over a colorful backdrop, using the same frame math and
/// view and glass as the real bar, so position, size and glass can be judged without a stack of windows.
private struct StackBarPreview: View {
    let position: GroupIndicatorPosition
    let size: GroupIndicatorSize
    let glass: GroupIndicatorGlass

    private static let windowSize = CGSize(width: 320, height: 190)
    private static let backdropInset: CGFloat = 20
    private static let sampleBundleIDs = ["com.apple.finder", "com.apple.Safari", "com.apple.Notes"]

    private static let icons: [NSImage?] = sampleBundleIDs.map { id in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    private var barSize: CGSize {
        GroupIndicatorGeometry.badgeSize(windowCount: Self.icons.count, size: size, orientation: position.orientation)
    }

    private var barOrigin: CGPoint {
        let frame = GroupIndicatorGeometry.frame(
            forSlotCG: CGRect(origin: .zero, size: Self.windowSize),
            primaryScreenHeight: Self.windowSize.height,
            windowCount: Self.icons.count,
            size: size,
            position: position
        )
        // The frame is in AppKit coordinates (bottom-left origin); SwiftUI starts at the top left.
        return CGPoint(x: frame.minX, y: Self.windowSize.height - frame.maxY)
    }

    var body: some View {
        let items = Self.icons.enumerated().map { index, icon in
            GroupIndicatorItem(id: CGWindowID(index + 1), icon: icon, isNotResponding: false)
        }
        let model = GroupIndicatorModel(
            items: items,
            activeWindowID: 1,
            size: size,
            position: position,
            isScrollEnabled: false,
            onSelect: { _ in },
            onStep: { _ in }
        )
        ZStack(alignment: .topLeading) {
            backdrop
            sampleWindow
            StackBarGlassPreview(model: model, look: glass)
                .frame(width: barSize.width, height: barSize.height)
                .offset(x: barOrigin.x + Self.backdropInset, y: barOrigin.y + Self.backdropInset)
        }
        .frame(width: Self.windowSize.width + Self.backdropInset * 2, height: Self.windowSize.height + Self.backdropInset * 2)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }

    private var backdrop: some View {
        ZStack {
            LinearGradient(
                colors: [.indigo, .purple, .orange],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle().fill(Color.yellow.opacity(0.55)).frame(width: 90).offset(x: -110, y: 50)
            Circle().fill(Color.cyan.opacity(0.5)).frame(width: 110).offset(x: 120, y: -60)
        }
    }

    private var sampleWindow: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 120, height: 8)
                Capsule().fill(Color.primary.opacity(0.08)).frame(width: 200, height: 8)
                Capsule().fill(Color.primary.opacity(0.08)).frame(width: 160, height: 8)
            }
            .padding(.top, 78)
            .padding(.leading, 70)
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .padding(Self.backdropInset)
    }
}
