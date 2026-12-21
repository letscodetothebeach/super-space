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
    @StateObject private var appState = AppState()
    @StateObject private var overlayCoordinator = OverlayCoordinator()
    init() {
        SuperSpaceDefaults.register()
        // Created early so Sparkle's scheduled update checks start at launch
        _ = UpdaterManager.shared
    }
    
    var body: some Scene {
        MenuBarExtra(isInserted: Binding(
            get: { appState.isMenuBarIconVisible },
            set: { appState.menuBarIconInsertionChanged($0) }
        )) {
            MenuBarView()
                .environmentObject(appState)
                .onAppear {
                    appState.refreshAccessibilityPermission()
                    appState.checkAndShowOnboardingIfNeeded()
                }
        } label: {
            MenuBarStatusLabel()
                .environmentObject(appState)
        }
        .menuBarExtraStyle(.menu)
        .onChange(of: appState.isOverlayVisible) { _, isVisible in
            if isVisible {
                overlayCoordinator.showOverlay(appState: appState)
            } else {
                overlayCoordinator.hideOverlay()
            }
        }
    }
}

@MainActor
class OverlayCoordinator: ObservableObject {
    private var overlayController: OverlayWindowController?
    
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

struct MenuBarView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var updater = UpdaterManager.shared
    
    /// The active layout's template name, else the template configured for the current desktop
    private var currentTemplateName: String {
        let screen = appState.screenManager.activeScreen()
        let screenID = appState.screenManager.identifier(for: screen)
        return templateName(forScreenID: screenID, screen: screen)
    }
    
    /// The active layout's template name on a screen, else the template configured for that screen's desktop
    private func templateName(forScreenID screenID: String, screen: NSScreen) -> String {
        // Each screen has its own current desktop, so look up this screen's Space
        let screenSpaceID = appState.spaceID(for: screen)
        let layoutState = appState.layoutManager.state(forScreenID: screenID)
        if layoutState.belongsTo(spaceID: screenSpaceID), let template = layoutState.template {
            return template.name
        }
        let config = appState.configuration(
            forSpaceID: screenSpaceID,
            screenID: screenID
        )
        if let templateID = config.templateID,
           let template = appState.allTemplates.first(where: { $0.id == templateID }) {
            return template.name
        }
        // No template configured - return "None" so no checkmark appears in menu
        return "None"
    }
    
    private var isMultiMonitor: Bool {
        appState.screenManager.isMultiMonitor
    }
    
    private func spaceName(forDisplayID displayID: String) -> String {
        if let spaceID = appState.spaceManager.currentSpaceID(forDisplayID: displayID) {
            let name = appState.spaceManager.displayName(forSpaceID: spaceID, onDisplay: displayID)
            return name
        }
        return "Desktop"
    }
    
    var body: some View {
        if appState.windowAccessScope != .full {
            Button {
                AccessibilityService.openAccessibilitySettings()
            } label: {
                Label(appState.windowAccessScope.settingsMenuTitle, systemImage: "exclamationmark.triangle.fill")
            }
            Divider()
        }

        ForEach(appState.screenManager.allScreenInfo(), id: \.id) { screenInfo in
            let screen = screenInfo.screen
            let layout = appState.superLayout(for: screen)
            let displayID = appState.screenManager.displayIdentifier(for: screen)
            let desktop = appState.spaceBarController.desktopSummary(forDisplayID: displayID)
                .map { "Desktop \($0.currentNumber)" } ?? spaceName(forDisplayID: displayID)
            let title = isMultiMonitor ? "\(screenInfo.name) · \(desktop)" : desktop
            Section(title) {
                Picker(selection: Binding(
                    get: { layout?.rawValue ?? "off" },
                    set: { value in
                        if let next = SuperLayout(rawValue: value) {
                            appState.setSuperLayout(next, for: screen)
                        } else {
                            appState.turnOffTiling(for: screen)
                        }
                    }
                )) {
                    Text("Tile").tag(SuperLayout.tile.rawValue)
                    Text("Full").tag(SuperLayout.full.rawValue)
                    Text("Off").tag("off")
                } label: {
                    Text("Layout: \(layout?.displayName ?? "Off")")
                }
                .disabled(appState.isPaused)
            }
        }

        Divider()

        Button {
            appState.windowSwitcher.toggle()
        } label: {
            let shortcut = appState.shortcutDisplayString(for: .openWindowSwitcher)
            Text(shortcut.map { "Window Inspector (\($0))" } ?? "Window Inspector")
        }
        .disabled(appState.isPaused)

        if let frontApp = frontmostControllableApp {
            Toggle("Never Tile \(frontApp.name)", isOn: Binding(
                get: { appState.ignoredApps.contains(frontApp.bundleID) },
                set: { shouldIgnore in
                    if shouldIgnore {
                        appState.addIgnoredApp(frontApp.bundleID)
                    } else {
                        appState.removeIgnoredApp(frontApp.bundleID)
                    }
                }
            ))
        }

        Divider()

        Button(appState.isPaused ? "Resume Super Space" : "Pause Super Space") {
            appState.isPaused.toggle()
        }

        Toggle("Space Dock", isOn: Binding(
            get: { appState.showsSpaceBar },
            set: { appState.showsSpaceBar = $0 }
        ))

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

    private var frontmostControllableApp: (name: String, bundleID: String)? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier,
              AppState.canManageAppRules(forBundleIdentifier: bundleID) else {
            return nil
        }
        return (name: AppIdentity.shared.displayName(for: app), bundleID: bundleID)
    }
}

/// The menu bar item: the layout of the desktop being worked on and its number, e.g. a split
/// icon and "2" for Tile on Desktop 2. Redrawn when the desktop, display focus or layout changes.
struct MenuBarStatusLabel: View {
    @EnvironmentObject var appState: AppState
    @State private var refresh = 0

    private var status: (symbol: String, text: String) {
        _ = refresh
        if !appState.hasAccessibilityPermission {
            return ("exclamationmark.triangle.fill", "")
        }
        if appState.isPaused {
            return ("pause.rectangle", "")
        }
        let screen = appState.screenForAction()
        let displayID = appState.screenManager.displayIdentifier(for: screen)
        let number = appState.spaceBarController.desktopSummary(forDisplayID: displayID)?.currentNumber
        let symbol: String
        switch appState.superLayout(for: screen) {
        case .tile: symbol = "rectangle.split.1x2"
        case .full: symbol = "rectangle.inset.filled"
        case nil: symbol = "rectangle.dashed"
        }
        return (symbol, number.map(String.init) ?? "")
    }

    var body: some View {
        let status = status
        HStack(spacing: 3) {
            Image(systemName: status.symbol)
            if !status.text.isEmpty {
                Text(status.text)
                    .monospacedDigit()
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)) { _ in
            bumpSoon()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            bumpSoon()
        }
        .onReceive(appState.objectWillChange) { _ in
            bumpSoon()
        }
    }

    /// The desktop list settles a moment after macOS reports the change.
    private func bumpSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { refresh &+= 1 }
    }
}
