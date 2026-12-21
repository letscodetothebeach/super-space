//
//  SuperSpaceWelcomeWindow.swift
//  Rapto
//
//  Super Space's first-launch window: what it does, the Accessibility permission, the main
//  keys and Done. It replaces the Rapto onboarding, which is no longer shown.
//

import SwiftUI
import AppKit

struct SuperSpaceWelcomeView: View {
    @EnvironmentObject var appState: AppState
    let onDone: () -> Void

    /// The shortcut as the active preset writes it, so a changed key shows here too.
    private func key(_ action: HotkeyAction) -> String {
        appState.shortcutEditorState.bindings[action]?.displayString ?? "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Super Space")
                    .font(.title)
                    .fontWeight(.bold)
                Text("Tiles each desktop on its own, on every display. Two layouts, a few keys.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            accessibilityRow

            VStack(alignment: .leading, spacing: 10) {
                keyRow("Focus a window", [.focusUp, .focusLeft, .focusDown, .focusRight])
                keyRow("Swap windows", [.swapUp, .swapLeft, .swapDown, .swapRight])
                keyRow("Full or Tile", [.toggleLayout])
                keyRow("Change desktop", [.switchToPreviousDesktop, .switchToNextDesktop])
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(24)
        .frame(width: 460)
    }

    private var accessibilityRow: some View {
        let granted = appState.hasAccessibilityPermission
        return HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title3)
                .foregroundStyle(granted ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Accessibility")
                    .fontWeight(.semibold)
                Text(granted ? "Granted" : "Needed to move windows and switch desktops")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button("Grant Access", action: grantAccess)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private func keyRow(_ title: String, _ actions: [HotkeyAction]) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(actions.map { key($0) }.joined(separator: "  "))
                .font(.system(.body, design: .monospaced))
        }
    }

    /// Same steps as General in Settings: the system prompt, then the Accessibility pane.
    private func grantAccess() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        AccessibilityService.openAccessibilitySettings()
    }
}

/// Shows the welcome window at most once per launch: on the first launch, and on any launch
/// where Accessibility is missing. After Done it stays closed while Accessibility is granted.
@MainActor
final class SuperSpaceWelcomeWindowController: NSObject, NSWindowDelegate {

    static let shared = SuperSpaceWelcomeWindowController()

    /// Set by Done. Missing Accessibility still brings the window back on launch.
    static let doneKey = "superSpaceWelcomeDone"

    private var window: NSWindow?
    private var checkedThisLaunch = false

    private override init() { super.init() }

    /// Decides at launch whether to show the window. Later calls in the same launch do nothing.
    func showIfNeeded(appState: AppState) {
        guard !checkedThisLaunch else { return }
        checkedThisLaunch = true
        let isDone = UserDefaults.standard.bool(forKey: Self.doneKey)
        guard !isDone || !appState.hasAccessibilityPermission else { return }
        show(appState: appState)
    }

    /// Opens the window even when it was already done (About → Show Welcome).
    func show(appState: AppState) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let view = SuperSpaceWelcomeView(onDone: { [weak self] in self?.finish() })
            .environmentObject(appState)
        let controller = NSHostingController(rootView: view)
        let newWindow = NSWindow(contentViewController: controller)
        newWindow.title = "Super Space"
        newWindow.styleMask = [.titled, .closable]
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        // Closing with the red button, without Done, shows the window again on the next launch.
        window = nil
    }
}
