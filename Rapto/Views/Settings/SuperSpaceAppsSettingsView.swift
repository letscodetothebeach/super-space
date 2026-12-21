//
//  SuperSpaceAppsSettingsView.swift
//  Rapto
//
//  The Super Space Apps page: Never Tile (windows Super Space leaves alone) and Shortcuts Off
//  (apps where Super Space's keys pass through), with a copy of Rapto's lists.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SuperSpaceAppsSettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var raptoLists = SuperSpaceAppLists.Lists.empty
    @State private var copyResult: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Apps")
                .font(.largeTitle)
                .fontWeight(.bold)
                .padding(.bottom, 24)

            AppIdentifierListSection(
                title: "Never Tile",
                icon: "xmark.app",
                explanation: "Super Space never tiles or moves the windows of these apps. They stay where they are.",
                identifiers: appState.ignoredApps,
                onAdd: { appState.addIgnoredApp($0) },
                onRemove: { appState.removeIgnoredApp($0) }
            )

            AppIdentifierListSection(
                title: "Shortcuts Off",
                icon: "keyboard.badge.ellipsis",
                explanation: "Super Space's keys pass through to these apps while they are in front. Use it for terminals, Vim, VMs and games.",
                identifiers: appState.passthroughApps,
                onAdd: { appState.addPassthroughApp($0) },
                onRemove: { appState.removePassthroughApp($0) }
            )

            SettingsSection("Copy from Rapto", icon: "arrow.down.doc") {
                Text("Adds the Never Tile and Shortcuts Off apps you set up in Rapto. Apps already listed are skipped. Rapto's settings are only read.")
                    .font(.callout)
                    .foregroundStyle(.neuTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    Button("Copy from Rapto") {
                        copyFromRapto()
                    }
                    .buttonStyle(.neu)
                    .disabled(raptoLists.isEmpty)

                    if raptoLists.isEmpty {
                        Text("Rapto has no Never Tile or Shortcuts Off apps to copy.")
                            .font(.caption)
                            .foregroundStyle(.neuTextSecondary)
                    } else if let copyResult {
                        Text(copyResult)
                            .font(.caption)
                            .foregroundStyle(.neuTextSecondary)
                    }
                }
            }
        }
        .onAppear {
            raptoLists = SuperSpaceAppLists.raptoLists()
        }
    }

    private func copyFromRapto() {
        let neverTile = SuperSpaceAppLists.additions(raptoLists.neverTile, to: appState.ignoredApps)
        let shortcutsOff = SuperSpaceAppLists.additions(raptoLists.shortcutsOff, to: appState.passthroughApps)
        neverTile.forEach { appState.addIgnoredApp($0) }
        shortcutsOff.forEach { appState.addPassthroughApp($0) }

        let count = neverTile.count + shortcutsOff.count
        copyResult = count == 0 ? "Nothing new to add." : "Added \(count) from Rapto."
    }
}

// MARK: - One list

private struct AppIdentifierListSection: View {
    let title: String
    let icon: String
    let explanation: String
    let identifiers: Set<String>
    let onAdd: (String) -> Void
    let onRemove: (String) -> Void

    var body: some View {
        SettingsSection(title, icon: icon) {
            Text(explanation)
                .font(.callout)
                .foregroundStyle(.neuTextSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if entries.isEmpty {
                Text("No apps")
                    .foregroundStyle(.neuTextSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .neuInset(cornerRadius: AppRadius.md)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 {
                            Divider()
                        }
                        AppEntryRow(entry: entry) {
                            onRemove(entry.id)
                        }
                    }
                }
                .neuInset(cornerRadius: AppRadius.md)
            }

            HStack {
                Button {
                    chooseApp()
                } label: {
                    Label("Add App…", systemImage: "plus")
                }
                .buttonStyle(.neu)
                Spacer()
            }
            .padding(.top, 8)
        }
    }

    /// Listed apps, by name. An app that is not installed any more is shown by its identifier.
    @MainActor private var entries: [AppEntry] {
        identifiers
            .map(AppEntry.init(bundleIdentifier:))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Asks for an .app and adds its bundle identifier. Adding an app that is already listed changes nothing.
    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url,
              let bundleIdentifier = Bundle(url: url)?.bundleIdentifier else { return }
        onAdd(bundleIdentifier)
    }
}

private struct AppEntry: Identifiable {
    let id: String
    let name: String
    let icon: NSImage

    init(bundleIdentifier: String) {
        id = bundleIdentifier
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            name = FileManager.default.displayName(atPath: url.path)
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            name = bundleIdentifier
            icon = NSWorkspace.shared.icon(for: .application)
        }
    }
}

private struct AppEntryRow: View {
    let entry: AppEntry
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: entry.icon)
                .resizable()
                .frame(width: 24, height: 24)
            Text(entry.name)
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove \(entry.name)")
            .accessibilityLabel("Remove \(entry.name)")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
    }
}
