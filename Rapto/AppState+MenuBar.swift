//
//  AppState+MenuBar.swift
//  Rapto
//
//  Reads AppState into a MenuBarSnapshot. MenuBarModel keeps the latest snapshot and publishes
//  it only when it differs, so the menu bar item and menu redraw when what they show changes,
//  not on every AppState change.
//

import AppKit
import Combine

extension AppState {
    /// What the menu bar item and menu show now. Call after a burst of changes has settled,
    /// never from a view body.
    func menuBarSnapshot() -> MenuBarSnapshot {
        let action = screenForAction()
        let actionDisplayID = screenManager.displayIdentifier(for: action)
        let label = MenuBarLabelContent.make(
            hasAccessibility: hasAccessibilityPermission,
            isPaused: isPaused,
            layout: superLayout(for: action),
            desktopNumber: spaceBarController.desktopSummary(forDisplayID: actionDisplayID)?.currentNumber
        )

        let isMultiMonitor = screenManager.isMultiMonitor
        let screens = screenManager.allScreenInfo().map { info -> MenuBarSnapshot.ScreenRow in
            let displayID = screenManager.displayIdentifier(for: info.screen)
            let desktop = spaceBarController.desktopSummary(forDisplayID: displayID)
                .map { "Desktop \($0.currentNumber)" } ?? menuSpaceName(forDisplayID: displayID)
            return MenuBarSnapshot.ScreenRow(
                screenID: info.id,
                title: isMultiMonitor ? "\(info.name) · \(desktop)" : desktop,
                layout: superLayout(for: info.screen)
            )
        }

        var frontApp: MenuBarSnapshot.FrontApp?
        if let app = NSWorkspace.shared.frontmostApplication,
           let bundleID = app.bundleIdentifier,
           AppState.canManageAppRules(forBundleIdentifier: bundleID) {
            frontApp = MenuBarSnapshot.FrontApp(
                name: AppIdentity.shared.displayName(for: app),
                bundleID: bundleID,
                isIgnored: ignoredApps.contains(bundleID)
            )
        }

        return MenuBarSnapshot(
            label: label,
            accessWarningTitle: windowAccessScope != .full ? windowAccessScope.settingsMenuTitle : nil,
            isPaused: isPaused,
            screens: screens,
            frontApp: frontApp,
            showsSpaceDock: showsSpaceBar,
            toggleLayoutKey: shortcutBinding(for: .toggleLayout),
            cycleLayoutKey: shortcutBinding(for: .cycleSuperLayout),
            pauseKey: shortcutBinding(for: .togglePause)
        )
    }

    /// The key of `action` in the active preset; nil when unbound.
    func shortcutBinding(for action: HotkeyAction) -> HotkeyBinding? {
        guard startsServices else { return nil }
        return currentHotkeyPreset().bindings[action]
    }

    private func menuSpaceName(forDisplayID displayID: String) -> String {
        guard let spaceID = spaceManager.currentSpaceID(forDisplayID: displayID) else { return "Desktop" }
        return spaceManager.displayName(forSpaceID: spaceID, onDisplay: displayID)
    }
}

/// Holds the menu bar snapshot. AppState changes are collapsed into one refresh after they settle,
/// and the snapshot is published only when it differs from the last one.
@MainActor
final class MenuBarModel: ObservableObject {
    @Published private(set) var snapshot: MenuBarSnapshot

    private let appState: AppState
    private var cancellables = Set<AnyCancellable>()

    init(appState: AppState) {
        self.appState = appState
        snapshot = appState.menuBarSnapshot()

        let workspace = NSWorkspace.shared.notificationCenter
        Publishers.Merge3(
            appState.objectWillChange.map { _ in () },
            workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification).map { _ in () },
            workspace.publisher(for: NSWorkspace.didActivateApplicationNotification).map { _ in () }
        )
        // The desktop list settles a moment after macOS reports a change, so wait for quiet first
        .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
        .sink { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        .store(in: &cancellables)
    }

    /// Re-reads AppState. Publishes only when something the menu shows has changed.
    func refresh() {
        let next = appState.menuBarSnapshot()
        if next != snapshot {
            snapshot = next
        }
    }
}
