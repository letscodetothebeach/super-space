//
//  AppIdentityTests.swift
//  RaptoTests
//
//  Which app a process really is: web apps and embedded engines run from another app's bundle.
//  Synthetic processes and bundle paths only; nothing is read from the disk.
//

import Testing
import Foundation
@testable import Rapto

@Suite("App identity")
struct AppIdentityTests {

    private let home = "/Users/x"
    private var runtime: URL {
        URL(fileURLWithPath: home + "/Library/Application Support/firefoxpwa/runtime/Firefox.app")
    }

    private func app(_ name: String, _ bundleID: String, _ path: String) -> AppIdentityCandidate {
        AppIdentityCandidate(name: name, bundleID: bundleID, url: URL(fileURLWithPath: path))
    }

    private func own(
        _ process: String, bundle: String, id: String? = nil,
        candidates: [AppIdentityCandidate], running: Set<String> = []
    ) -> AppIdentityCandidate? {
        AppIdentityRules.ownApp(
            processName: process, bundleURL: URL(fileURLWithPath: bundle), bundleID: id,
            candidates: candidates, runningPaths: { running }
        )
    }

    @Test("A firefoxpwa web app resolves to its own installed app")
    func firefoxPWARuntime() {
        let chatgpt = app("ChatGPT", "si.filips.firefoxpwa.site.01ABC", home + "/Applications/ChatGPT.app")
        let result = own("ChatGPT", bundle: runtime.path, id: "si.filips.firefoxpwa.runtime", candidates: [chatgpt])
        #expect(result == chatgpt)
    }

    @Test("Two web apps on one runtime resolve to different apps")
    func twoWebAppsStaySeparate() {
        let mail = app("Mail Web", "si.filips.firefoxpwa.site.01A", home + "/Applications/Mail Web.app")
        let chat = app("Chat Web", "si.filips.firefoxpwa.site.01B", home + "/Applications/Chat Web.app")
        let byName = AppIdentityRules.appsByName([mail, chat], home: home)
        let first = own("Mail Web", bundle: runtime.path, id: "si.filips.firefoxpwa.runtime", candidates: byName["Mail Web"] ?? [])
        let second = own("Chat Web", bundle: runtime.path, id: "si.filips.firefoxpwa.runtime", candidates: byName["Chat Web"] ?? [])
        #expect(first == mail)
        #expect(second == chat)
    }

    @Test("A web app wins a name clash with an app in /Applications, running or not")
    func nameClash() {
        let openAI = app("ChatGPT", "com.openai.codex", "/Applications/ChatGPT.app")
        let pwa = app("ChatGPT", "si.filips.firefoxpwa.site.01ABC", home + "/Applications/ChatGPT.app")
        // The index lists the app outside the home folder first.
        let byName = AppIdentityRules.appsByName([pwa, openAI], home: home)
        #expect(byName["ChatGPT"]?.map(\.url) == [openAI.url, pwa.url])
        for running: Set<String> in [[], [openAI.url.path], [pwa.url.path]] {
            let result = own("ChatGPT", bundle: runtime.path, id: "si.filips.firefoxpwa.runtime",
                             candidates: byName["ChatGPT"]!, running: running)
            #expect(result == pwa)
        }
        // Without a bundle ID hint, an app already running as itself is not this process.
        let wrapper = app("ChatGPT", "com.example.wrapper", pwa.url.path)
        #expect(own("ChatGPT", bundle: runtime.path, id: "org.example.engine",
                    candidates: [openAI, wrapper], running: [openAI.url.path]) == wrapper)
        // Nothing tells them apart: index order.
        #expect(own("ChatGPT", bundle: runtime.path, id: nil, candidates: [openAI, wrapper]) == openAI)
    }

    @Test("An app with a private engine in its support folder resolves to the installed app")
    func embeddedEngine() {
        let notes = app("Notes Pro", "com.example.notespro", "/Applications/Notes Pro.app")
        let engine = home + "/Library/Application Support/Notes Pro/engine/Chromium.app"
        #expect(own("Notes Pro", bundle: engine, id: "org.chromium.Chromium", candidates: [notes]) == notes)
    }

    @Test("A Chromium app shim is its own app: its bundle is in no support folder")
    func chromiumAppShim() {
        let shim = home + "/Applications/Chrome Apps.localized/Gmail.app"
        let installed = app("Gmail", "com.google.Chrome.app.abc", shim)
        #expect(own("Gmail", bundle: shim, id: "com.google.Chrome.app.abc", candidates: [installed]) == nil)
    }

    @Test("A plain app keeps its own bundle")
    func plainApp() {
        let firefox = app("Firefox", "org.mozilla.firefox", "/Applications/Firefox.app")
        #expect(own("Firefox", bundle: "/Applications/Firefox.app", candidates: [firefox]) == nil)
        // Xcode-beta runs as "Xcode" from /Applications: renamed, but not a stand-in
        let xcode = app("Xcode", "com.apple.dt.Xcode", "/Applications/Xcode.app")
        #expect(own("Xcode", bundle: "/Applications/Xcode-beta.app", candidates: [xcode]) == nil)
    }

    @Test("A process with no installed app of its name keeps its bundle")
    func unknown() {
        #expect(own("Mystery", bundle: runtime.path, id: "si.filips.firefoxpwa.runtime", candidates: []) == nil)
        // The only candidate is the bundle itself
        let itself = app("Mystery", "x.y.z", runtime.path)
        #expect(own("Mystery", bundle: runtime.path, candidates: [itself]) == nil)
    }

    @Test("Bundle IDs share a product when their first three components match")
    func productPrefix() {
        #expect(AppIdentityRules.sharesProductPrefix("SI.Filips.FirefoxPWA.site.X", "si.filips.firefoxpwa.runtime"))
        #expect(!AppIdentityRules.sharesProductPrefix("com.openai.codex", "com.openai"))
        #expect(!AppIdentityRules.sharesProductPrefix("com.openai.codex", nil))
    }

    @Test("Apps in the home folder come after same-named apps elsewhere")
    func homeAppsLast() {
        let mine = app("Safari", "x.fake.safari", home + "/Applications/Safari.app")
        let system = app("Safari", "com.apple.Safari", "/Applications/Safari.app")
        let byName = AppIdentityRules.appsByName([mine, system], home: home)
        #expect(byName["Safari"] == [system, mine])
    }
}
