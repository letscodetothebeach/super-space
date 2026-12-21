//
//  SuperSpaceAppLists.swift
//  Rapto
//
//  Rules for the Apps page: which bundle identifiers a list gains, and what Rapto saved in its
//  own preferences for "Copy from Rapto". Pure, so the rules run without the app.
//

import Foundation

nonisolated enum SuperSpaceAppLists {
    /// Never Tile: the preference key Super Space and Rapto share (`ignoredApps`).
    static let neverTileKey = "ignoredApps"
    /// Shortcuts Off: the preference key Super Space and Rapto share (`passthroughApps`).
    static let shortcutsOffKey = "passthroughApps"
    /// Rapto's preferences domain. Only read, never written.
    static let raptoDomain = "app.rapto.mac"

    /// The identifiers in `incoming` that `existing` does not have yet. Each is kept once, in
    /// order; surrounding spaces are removed and blank entries are dropped.
    static func additions(_ incoming: [String], to existing: Set<String>) -> [String] {
        var known = existing
        var result: [String] = []
        for raw in incoming {
            let identifier = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !identifier.isEmpty, known.insert(identifier).inserted else { continue }
            result.append(identifier)
        }
        return result
    }

    /// Both lists as Rapto saved them. A missing key, or no Rapto preferences at all, is an empty list.
    struct Lists: Equatable {
        var neverTile: [String]
        var shortcutsOff: [String]

        static let empty = Lists(neverTile: [], shortcutsOff: [])

        var isEmpty: Bool { neverTile.isEmpty && shortcutsOff.isEmpty }
    }

    static func lists(in defaults: UserDefaults?) -> Lists {
        Lists(
            neverTile: defaults?.stringArray(forKey: neverTileKey) ?? [],
            shortcutsOff: defaults?.stringArray(forKey: shortcutsOffKey) ?? []
        )
    }

    /// Rapto's saved lists, read from its preferences domain.
    static func raptoLists() -> Lists {
        lists(in: UserDefaults(suiteName: raptoDomain))
    }
}
