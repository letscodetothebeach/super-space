//
//  AppIdentity.swift
//  Rapto
//
//  Which app a running process really is, for the icons and names Super Space shows.
//

import AppKit

// MARK: - Workaround: Web apps and embedded engines run from another app's bundle
// Cause: firefoxpwa runs every installed web app from one shared runtime
//        (~/Library/Application Support/firefoxpwa/runtime, bundle ID si.filips.firefoxpwa.runtime),
//        and some apps run a private copy of a browser engine kept in their support folder. macOS
//        reports that bundle's ID, name and icon, so every such app showed the Firefox icon.
// Context: The process name is still the app's own ("ChatGPT"), and the app the person
//          installed is a bundle of that name in an Applications folder. Such a process counts
//          as that app for its icon and name. Windows still belong to the process, so everything
//          that groups windows by app goes by process ID, not by bundle ID.
// Limits: Only a bundle inside an "Application Support" folder stands in for another app, so
//         Xcode-beta and other renamed apps in /Applications keep their own icon. Chrome, Edge
//         and Brave web apps open their windows in the browser process itself; those windows
//         carry the browser's process ID and cannot be told apart from its other windows here.

/// An installed app found on disk.
nonisolated struct AppIdentityCandidate: Sendable, Hashable {
    let name: String
    let bundleID: String
    let url: URL
}

/// The rules, free of AppKit state so they can be tested with made-up processes.
nonisolated enum AppIdentityRules {

    /// The installed app a process stands for, when it runs from somebody else's bundle: the
    /// bundle lies in a support folder, its name differs from the process name and an installed
    /// app carries the process name.
    ///
    /// `candidates` are the installed apps called `processName`, in index order. When several
    /// share the name (a firefoxpwa "ChatGPT" in ~/Applications and OpenAI's ChatGPT in
    /// /Applications), the one whose bundle ID shares the stand-in's vendor and product
    /// (si.filips.firefoxpwa.site.* for si.filips.firefoxpwa.runtime) wins, then one that is not
    /// running as itself; ties keep index order. `runningPaths` is read only for such a tie.
    static func ownApp(
        processName: String, bundleURL: URL, bundleID: String?,
        candidates: [AppIdentityCandidate],
        runningPaths: () -> Set<String>
    ) -> AppIdentityCandidate? {
        guard bundleURL.path.contains("/Library/Application Support/") else { return nil }
        let bundleName = bundleURL.deletingPathExtension().lastPathComponent
        guard bundleName.compare(processName, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame else {
            return nil
        }
        let ownPath = bundleURL.standardizedFileURL.path
        let others = candidates.filter { $0.url.standardizedFileURL.path != ownPath }
        guard let first = others.first else { return nil }
        if others.count == 1 { return first }
        let running = runningPaths()
        func score(_ app: AppIdentityCandidate) -> Int {
            (sharesProductPrefix(app.bundleID, bundleID) ? 2 : 0)
                + (running.contains(app.url.standardizedFileURL.path) ? 0 : 1)
        }
        var best = first
        for app in others.dropFirst() where score(app) > score(best) { best = app }
        return best
    }

    /// Whether two bundle IDs share their first three components (vendor and product), case folded.
    static func sharesProductPrefix(_ a: String, _ b: String?) -> Bool {
        guard let b else { return false }
        let pa = a.lowercased().split(separator: ".").prefix(3)
        let pb = b.lowercased().split(separator: ".").prefix(3)
        return pa.count == 3 && pa.elementsEqual(pb)
    }

    /// Display name → every installed app with that name. Apps outside `home` come first: a
    /// bundle in the user-writable ~/Applications could pose as a system app.
    static func appsByName(_ apps: [AppIdentityCandidate], home: String) -> [String: [AppIdentityCandidate]] {
        let homePrefix = home + "/"
        var result: [String: [AppIdentityCandidate]] = [:]
        for app in apps { result[app.name, default: []].append(app) }
        return result.mapValues { group in
            group.filter { !$0.url.path.hasPrefix(homePrefix) } + group.filter { $0.url.path.hasPrefix(homePrefix) }
        }
    }

    /// The `.app` bundles in the standard Applications folders and one level of their
    /// subfolders (vendor folders, "Chrome Apps.localized"). Reads the disk: call off the main thread.
    static func scanInstalledApps(home: String = NSHomeDirectory()) -> [AppIdentityCandidate] {
        let fm = FileManager.default
        var directories = ["/Applications", "/Applications/Utilities", "/System/Applications",
                           "/System/Applications/Utilities", home + "/Applications"]
        for top in ["/Applications", home + "/Applications"] {
            for entry in (try? fm.contentsOfDirectory(atPath: top)) ?? []
            where !entry.hasSuffix(".app") && !entry.hasPrefix(".") {
                var isDirectory: ObjCBool = false
                let path = top + "/" + entry
                if fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue,
                   !directories.contains(path) {
                    directories.append(path)
                }
            }
        }
        var result: [AppIdentityCandidate] = []
        var seenBundleIDs = Set<String>()
        for directory in directories {
            autoreleasepool {
                for entry in (try? fm.contentsOfDirectory(atPath: directory)) ?? [] where entry.hasSuffix(".app") {
                    let url = URL(fileURLWithPath: directory).appendingPathComponent(entry)
                    guard let bundleID = Bundle(url: url)?.bundleIdentifier,
                          seenBundleIDs.insert(bundleID).inserted else { continue }
                    var name = fm.displayName(atPath: url.path)
                    if name.hasSuffix(".app") { name.removeLast(4) }
                    // /Applications/Safari.app links into the Cryptex; the link's icon has an alias arrow
                    result.append(AppIdentityCandidate(name: name, bundleID: bundleID, url: url.resolvingSymlinksInPath()))
                }
            }
        }
        return result
    }
}

/// Resolves running processes to the app the person knows, with the installed apps index built
/// off the main thread and the answer kept per process.
final class AppIdentity {
    static let shared = AppIdentity()

    /// Posted on the main thread when answers given earlier may have changed (the index of
    /// installed apps was built or changed), so icons resolved before can be read again.
    static let didChangeNotification = Notification.Name("RaptoAppIdentityDidChange")

    struct Resolved {
        /// The app the process stands for; nil when the process is its own app.
        let ownApp: AppIdentityCandidate?
        let launchDate: Date?
    }

    private var appsByName: [String: [AppIdentityCandidate]] = [:]
    private var building = false
    private var builtAt: Date?
    /// Picks up newly installed web apps without rescanning on every lookup.
    private let staleness: TimeInterval = 120
    private var byPID: [pid_t: Resolved] = [:]
    private var terminationObserver: NSObjectProtocol?

    private init() {}

    /// The installed app this process stands for, or nil when it is its own app.
    func ownApp(of app: NSRunningApplication) -> AppIdentityCandidate? {
        ensureIndex()
        let pid = app.processIdentifier
        // A reused process ID belongs to another launch
        if let cached = byPID[pid], cached.launchDate == app.launchDate { return cached.ownApp }
        var resolved: AppIdentityCandidate?
        if let name = app.localizedName, let bundleURL = app.bundleURL {
            resolved = AppIdentityRules.ownApp(
                processName: name, bundleURL: bundleURL, bundleID: app.bundleIdentifier,
                candidates: appsByName[name] ?? [],
                runningPaths: Self.runningBundlePaths
            )
        }
        if byPID.count > 500 { byPID.removeAll() }
        byPID[pid] = Resolved(ownApp: resolved, launchDate: app.launchDate)
        return resolved
    }

    func ownApp(pid: pid_t) -> AppIdentityCandidate? {
        NSRunningApplication(processIdentifier: pid).flatMap { ownApp(of: $0) }
    }

    /// The name to show for the process: its own app's, the enclosing app's for a Wine helper,
    /// or its own.
    func displayName(for app: NSRunningApplication) -> String {
        ownApp(of: app)?.name ?? AppBundleLookup.displayName(for: app)
    }

    /// The icon to show for the process: its own app's, falling back to the process's.
    func icon(for app: NSRunningApplication) -> NSImage? {
        if let own = ownApp(of: app) {
            return NSWorkspace.shared.icon(forFile: own.url.path)
        }
        return app.icon
    }

    /// The display name for a process ID, or nil when the process is gone.
    func name(pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid).map { displayName(for: $0) }
    }

    func icon(pid: pid_t) -> NSImage? {
        NSRunningApplication(processIdentifier: pid).flatMap { icon(for: $0) }
    }

    /// Bundle paths of every running regular app: an installed app at one of these is running.
    nonisolated private static func runningBundlePaths() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let url = app.bundleURL else { return nil }
            return url.standardizedFileURL.path
        })
    }

    /// Starts a background scan when the index is missing or stale. Cheap to call often.
    private func ensureIndex() {
        if terminationObserver == nil {
            terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
            ) { [weak self] notification in
                let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                MainActor.assumeIsolated {
                    if let pid { self?.byPID.removeValue(forKey: pid) }
                }
            }
        }
        if building { return }
        if let builtAt, Date().timeIntervalSince(builtAt) < staleness { return }
        building = true
        let home = NSHomeDirectory()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let byName = AppIdentityRules.appsByName(AppIdentityRules.scanInstalledApps(home: home), home: home)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let changed = self.appsByName != byName
                    self.appsByName = byName
                    self.building = false
                    self.builtAt = Date()
                    if changed {
                        self.byPID.removeAll()
                        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
                    }
                }
            }
        }
    }
}
