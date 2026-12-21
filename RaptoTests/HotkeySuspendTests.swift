import Testing
import Carbon.HIToolbox
@testable import Rapto

@MainActor
@Suite("Hotkeys while suspended for a passthrough app")
struct HotkeySuspendTests {
    /// F19 with every modifier: nothing else uses it, so registering it in tests is harmless.
    let preset = HotkeyPreset(
        type: .custom,
        bindings: [.focusLeft: HotkeyBinding(keyCode: UInt32(kVK_F19), modifiers: UInt32(cmdKey | optionKey | controlKey | shiftKey))]
    )

    @Test("Hotkeys registered while suspended wait until resume")
    func registerWhileSuspended() {
        let manager = HotkeyManager()
        manager.suspendHotkeys()
        manager.registerFromPreset(preset, handlers: [.focusLeft: {}])
        #expect(manager.registeredActions.isEmpty)

        manager.resumeHotkeys()
        #expect(manager.registeredActions == [.focusLeft])
        manager.unregisterAllActionHotkeys()
    }

    @Test("Suspend and resume keep one registration per action")
    func suspendResumeCycle() {
        let manager = HotkeyManager()
        manager.registerFromPreset(preset, handlers: [.focusLeft: {}])
        #expect(manager.registeredActions == [.focusLeft])

        manager.suspendHotkeys()
        #expect(manager.registeredActions.isEmpty)
        manager.resumeHotkeys()
        #expect(manager.registeredActions == [.focusLeft])
        manager.unregisterAllActionHotkeys()
    }

    @Test("Group cycling still reaches its handler after suspend and resume")
    func groupCyclingSurvivesResume() {
        let manager = HotkeyManager()
        // F18 with every modifier: free, and not the key of the other tests, which run in parallel
        manager.registerGroupCyclingHotkey(keyCode: UInt32(kVK_F18), modifiers: UInt32(cmdKey | optionKey | controlKey | shiftKey)) {}
        #expect(manager.hasGroupCyclingHotkey)

        manager.suspendHotkeys()
        #expect(!manager.hasGroupCyclingHotkey)
        manager.resumeHotkeys()
        #expect(manager.hasGroupCyclingHotkey)
        manager.unregisterGroupCyclingHotkeys()
    }

    @Test("Deallocating HotkeyManager unregisters all hotkeys so a new manager can register them")
    func deinitUnregistersAllHotkeys() {
        let modifiers = UInt32(cmdKey | optionKey | controlKey | shiftKey)
        // F17 and F16 with every modifier: free, and distinct from the other parallel tests
        let actionPreset = HotkeyPreset(
            type: .custom,
            bindings: [.focusLeft: HotkeyBinding(keyCode: UInt32(kVK_F17), modifiers: modifiers)]
        )

        do {
            let first = HotkeyManager()
            first.registerFromPreset(actionPreset, handlers: [.focusLeft: {}])
            first.registerGroupCyclingHotkey(keyCode: UInt32(kVK_F16), modifiers: modifiers) {}
            #expect(first.registeredActions == [.focusLeft])
            #expect(first.hasGroupCyclingHotkey)
        }

        let second = HotkeyManager()
        second.registerFromPreset(actionPreset, handlers: [.focusLeft: {}])
        second.registerGroupCyclingHotkey(keyCode: UInt32(kVK_F16), modifiers: modifiers) {}
        #expect(second.registeredActions == [.focusLeft])
        #expect(second.hasGroupCyclingHotkey)
        second.unregisterAllActionHotkeys()
        second.unregisterGroupCyclingHotkeys()
    }

    @Test("A cleared direction leaves the other three shortcuts")
    func clearedDirectionKeepsTheOthers() {
        var bindings = HotkeyPreset.preset(for: .rapto).bindings
        bindings[.swapUp] = nil
        let preset = HotkeyPreset(type: .custom, bindings: bindings)

        let directions = preset.directionBindings(left: .swapLeft, right: .swapRight, up: .swapUp, down: .swapDown).map(\.direction)
        #expect(directions == [.left, .right, .down])
    }

    @Test("Presets bind nothing to the template actions, which no code registers")
    func presetsLeaveTemplateActionsUnbound() {
        let unregistered: [HotkeyAction] = [
            .applyTemplate1, .applyTemplate2, .applyTemplate3, .applyTemplate4, .applyTemplate5,
            .applyTemplate6, .applyTemplate7, .applyTemplate8, .applyTemplate9
        ]
        for type in [HotkeyPresetType.rapto, .vimStyle] {
            let bindings = HotkeyPreset.preset(for: type).bindings
            #expect(unregistered.allSatisfy { bindings[$0] == nil })
        }
    }
}

@MainActor
@Suite("Pause shortcut")
struct PauseShortcutTests {
    /// F12 with every modifier: no other test in this target uses it.
    private let modifiers = UInt32(cmdKey | optionKey | controlKey | shiftKey)
    private var key: UInt32 { UInt32(kVK_F12) }

    @Test("Pause stays registered while hotkeys are suspended for Pause, and other hotkeys stay off")
    func keptWhilePaused() {
        let manager = HotkeyManager()
        manager.registerPauseToggleHotkey(keyCode: key, modifiers: modifiers) {}
        manager.suspendHotkeys(keepingPauseToggle: true)
        #expect(manager.hasPauseToggleHotkey)
        #expect(manager.registeredActions.isEmpty)

        manager.resumeHotkeys()
        #expect(manager.hasPauseToggleHotkey)
        manager.unregisterPauseToggleHotkey()
        #expect(!manager.hasPauseToggleHotkey)
    }

    @Test("Suspending for a passthrough app releases Pause, and resume registers it again")
    func releasedForPassthrough() {
        let manager = HotkeyManager()
        manager.registerPauseToggleHotkey(keyCode: key, modifiers: modifiers) {}
        manager.suspendHotkeys()
        #expect(!manager.hasPauseToggleHotkey)

        manager.resumeHotkeys()
        #expect(manager.hasPauseToggleHotkey)
        manager.unregisterPauseToggleHotkey()
    }

    @Test("Registering Pause again while paused keeps it working, as a preset change does")
    func reregisteredWhilePaused() {
        let manager = HotkeyManager()
        manager.registerPauseToggleHotkey(keyCode: key, modifiers: modifiers) {}
        manager.suspendHotkeys(keepingPauseToggle: true)
        manager.registerPauseToggleHotkey(keyCode: key, modifiers: modifiers) {}
        #expect(manager.hasPauseToggleHotkey)

        manager.resumeHotkeys()
        manager.unregisterPauseToggleHotkey()
        #expect(!manager.hasPauseToggleHotkey)
    }

    @Test("Recording a shortcut releases Pause while suspended, and pausing again keeps it")
    func keepFlagFollowsRecording() {
        let manager = HotkeyManager()
        manager.registerPauseToggleHotkey(keyCode: key, modifiers: modifiers) {}
        manager.suspendHotkeys(keepingPauseToggle: true)
        manager.setPauseToggleKept(false)
        #expect(!manager.hasPauseToggleHotkey)

        manager.setPauseToggleKept(true)
        #expect(manager.hasPauseToggleHotkey)
        manager.resumeHotkeys()
        manager.unregisterPauseToggleHotkey()
    }

    @Test("Shortcut labels for the new actions and the layout toggle come from the Super Space preset")
    func labels() {
        let preset = HotkeyPreset.superSpace
        #expect(preset.displayString(for: .togglePause) == "⌥⇧P")
        #expect(preset.displayString(for: .cycleSuperLayout) == "⌥⇧F")
        #expect(preset.displayString(for: .toggleLayout) == "⌥F")
        #expect(preset.displayString(for: .cycleGroupForward) == "⌥Tab")
        #expect(preset.displayString(for: .cycleGroupBackward) == "⌥⇧Tab")
        #expect(preset.displayString(for: .openWindowSwitcher) == nil)
    }
}
