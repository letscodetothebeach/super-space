//
//  RaptoApp.swift
//  Rapto
//
//  The app's entry point, its menu bar item and its windows.
//

import SwiftUI
import Combine
import Carbon

@main
enum RaptoMain {
    static func main() {
        // Unit tests run inside the app; a full Rapto there would arrange real windows and register shortcuts
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            TestHostApp.main()
        } else {
            RaptoApp.main()
        }
    }
}

struct TestHostApp: App {
    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class RaptoAppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: RaptoAppDelegate?

    private weak var appState: AppState?
    private var pendingURLs: [URL] = []

    override init() {
        SuperSpaceDefaults.register()
        super.init()
        Self.shared = self
    }

    func attach(appState: AppState) {
        self.appState = appState
        guard !pendingURLs.isEmpty else { return }
        let queued = pendingURLs
        pendingURLs.removeAll()
        for url in queued {
            RaptoCommandExecutor.handleURL(url, appState: appState)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let appState else {
            pendingURLs.append(contentsOf: urls)
            return
        }
        for url in urls {
            RaptoCommandExecutor.handleURL(url, appState: appState)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.controlServer?.stop()
    }
}

struct RaptoApp: App {
    @NSApplicationDelegateAdaptor(RaptoAppDelegate.self) private var appDelegate
    // Deliberately not @StateObject: the scene body must not re-run on every AppState change.
    // What the menu shows is observed through MenuBarModel, which publishes only real changes.
    private let appState: AppState
    @StateObject private var menuBar: MenuBarModel
    @StateObject private var overlayCoordinator: OverlayCoordinator

    init() {
        SuperSpaceDefaults.register()
        // Created early so Sparkle's scheduled update checks start at launch
        _ = UpdaterManager.shared
        let appState = AppState()
        self.appState = appState
        _menuBar = StateObject(wrappedValue: MenuBarModel(appState: appState))
        let coordinator = OverlayCoordinator()
        coordinator.observe(appState)
        _overlayCoordinator = StateObject(wrappedValue: coordinator)
    }

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(
            get: { appState.isMenuBarIconVisible },
            set: { appState.menuBarIconInsertionChanged($0) }
        )) {
            MenuBarView(appState: appState, menuBar: menuBar)
                .onAppear {
                    // After the menu has opened: these can touch Accessibility and may show onboarding
                    Task { @MainActor in
                        appState.refreshAccessibilityPermission()
                        appState.checkAndShowOnboardingIfNeeded()
                        menuBar.refresh()
                    }
                }
        } label: {
            MenuBarStatusLabel(menuBar: menuBar)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
class OverlayCoordinator: ObservableObject {
    private var overlayController: OverlayWindowController?
    private var cancellable: AnyCancellable?

    /// Shows and hides the overlay as AppState's flag changes.
    func observe(_ appState: AppState) {
        cancellable = appState.$isOverlayVisible
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self, weak appState] isVisible in
                guard let self, let appState else { return }
                if isVisible {
                    self.showOverlay(appState: appState)
                } else {
                    self.hideOverlay()
                }
            }
    }

    func showOverlay(appState: AppState) {
        guard let screen = appState.overlayScreen else {
            appState.dismissOverlay()
            return
        }
        let overlayView = OverlayView(screen: screen)
            .environmentObject(appState)

        overlayController?.hide()
        overlayController = OverlayWindowController(contentView: overlayView)
        overlayController?.onEscape = { [weak appState] in
            appState?.dismissOverlay()
        }
        overlayController?.show(on: screen)
    }

    func hideOverlay() {
        overlayController?.hide()
        overlayController = nil
    }
}

/// The menu bar menu. Its content comes from `MenuBarModel.snapshot`, so it redraws only when
/// something it shows changes; actions read AppState at the moment they run.
struct MenuBarView: View {
    let appState: AppState
    @ObservedObject var menuBar: MenuBarModel

    var body: some View {
        let snapshot = menuBar.snapshot

        if let warning = snapshot.accessWarningTitle {
            Button {
                AccessibilityService.openAccessibilitySettings()
            } label: {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
            }
            Divider()
        }

        ForEach(snapshot.screens) { row in
            Section(row.title) {
                Picker(selection: layoutBinding(screenID: row.screenID, current: row.layout)) {
                    Text("Tile").tag(SuperLayout.tile.rawValue)
                    Text("Full").tag(SuperLayout.full.rawValue)
                    Text("Off").tag("off")
                } label: {
                    Text("Layout: \(row.layout?.displayName ?? "Off")")
                }
                .disabled(snapshot.isPaused)
            }
        }

        Divider()

        if let app = snapshot.frontApp {
            Toggle("Never Tile \(app.name)", isOn: Binding(
                get: { app.isIgnored },
                set: { shouldIgnore in
                    if shouldIgnore {
                        appState.addIgnoredApp(app.bundleID)
                    } else {
                        appState.removeIgnoredApp(app.bundleID)
                    }
                }
            ))
        }

        Divider()

        Button("Toggle Full / Tile") { appState.toggleSuperLayout() }
            .menuShortcut(snapshot.toggleLayoutKey)
            .disabled(snapshot.isPaused)
        Button("Cycle Layout") { appState.cycleSuperLayout() }
            .menuShortcut(snapshot.cycleLayoutKey)
            .disabled(snapshot.isPaused)

        Divider()

        Button(snapshot.isPaused ? "Resume Super Space" : "Pause Super Space") {
            appState.isPaused.toggle()
        }
        .menuShortcut(snapshot.pauseKey)

        Toggle("Space Dock", isOn: Binding(
            get: { snapshot.showsSpaceDock },
            set: { appState.showsSpaceBar = $0 }
        ))

        // ⌘, is not a global hotkey, so the menu's own key equivalent (shown natively) is its only handler
        Button("Settings...") {
            SettingsWindowController.shared.showSettings(appState: appState)
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Button("Quit Super Space") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    /// Picks the layout of the desktop on one screen; "Off" turns tiling off there.
    private func layoutBinding(screenID: String, current: SuperLayout?) -> Binding<String> {
        Binding(
            get: { current?.rawValue ?? "off" },
            set: { value in
                guard let screen = appState.screenManager.screen(for: screenID) else { return }
                if let next = SuperLayout(rawValue: value) {
                    appState.setSuperLayout(next, for: screen)
                } else {
                    appState.turnOffTiling(for: screen)
                }
            }
        )
    }
}

private extension View {
    // MARK: - Workaround: menu shortcuts
    // Cause: SwiftUI shows a menu item's key only through `.keyboardShortcut`.
    // Context: The global hotkey handles these keys before the menu sees them, so the menu
    //          shows the key and acts only on a click.
    @ViewBuilder
    func menuShortcut(_ binding: HotkeyBinding?) -> some View {
        if let shortcut = binding?.menuShortcut {
            keyboardShortcut(shortcut)
        } else {
            self
        }
    }
}

/// The menu bar item: the layout of the desktop being worked on and its number, e.g. a split
/// icon and "2" for Tile on Desktop 2. Its content comes from `MenuBarModel.snapshot`.
struct MenuBarStatusLabel: View {
    @ObservedObject var menuBar: MenuBarModel

    var body: some View {
        let label = menuBar.snapshot.label
        HStack(spacing: 3) {
            Image(systemName: label.symbol)
            if !label.text.isEmpty {
                Text(label.text)
                    .monospacedDigit()
            }
        }
    }
}
