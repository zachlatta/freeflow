import Foundation

enum ShortcutCoreTests {
    static func run() {
        testBareFnHoldLifecycle()
        testDefaultShortcutSpecificityOrdering()
        testRightOptionPresetIsSideSpecific()
        testExactModifierMatching()
        testReducerHonorsExactModifierMatching()
        testRepeatedKeyDownDoesNotReactivate()
        testPasteAgainFiresOnLeadingEdgeOnly()
        testBackendResetClearsActiveBindings()
        testBindingMigrationAndIdentity()
        testConflictDetection()
        testHoldSessionControllerLifecycle()
        testToggleSessionControllerLifecycle()
        testManualToggleStartStopsOnFirstShortcutPress()
        testHoldToToggleSessionControllerLifecycle()
        testDoubleTapIsOffByDefault()
        testDoubleTapLatchesAndHoldShortcutStops()
        testDoubleTapLatchedSessionStopsOnFirstToggleShortcutPress()
        testSingleTapStopsWhenDoubleTapWindowExpires()
        testLongHoldStopsImmediatelyWithDoubleTapEnabled()
        testToggleStartedSessionIgnoresHoldShortcut()
        testDoubleTapModifierChordThroughMatcher()
        testMissedModifierRecoveryIgnoresEventsTheTapSaw()
        testMissedModifierRecoveryTracksSidesWithoutDeviceFlags()
        testMissedModifierRecoveryTogglesModifierChord()
        testMissedModifierRecoverySyncsFamilyHeldAtStart()
        testMissedModifierRecoveryReleasesTapSeenSideOfUnsyncedFamily()
        testMissedModifierRecoverySyncsFamilyFromTapSeenRelease()
        testMissedModifierRecoveryIgnoresFunctionFlagAtStart()
    }

    private static func testBareFnHoldLifecycle() {
        let configuration = ShortcutConfiguration(hold: .defaultHold, toggle: .disabled)
        let down = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .modifierChanged(keyCode: 63, isDown: true),
            configuration: configuration
        )
        let up = ShortcutMatcher.reduce(
            state: down.state,
            event: .modifierChanged(keyCode: 63, isDown: false),
            configuration: configuration
        )

        TestSupport.expectEqual(down.emittedEvents, [.holdActivated])
        TestSupport.expectEqual(down.consumeDecision, .consume)
        TestSupport.expectEqual(up.emittedEvents, [.holdDeactivated])
        TestSupport.expectEqual(up.consumeDecision, .consume)
    }

    private static func testDefaultShortcutSpecificityOrdering() {
        let configuration = ShortcutConfiguration(
            hold: .defaultHold,
            toggle: .defaultToggle
        )
        let commandDown = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .modifierChanged(keyCode: 55, isDown: true),
            configuration: configuration
        )
        let fnDown = ShortcutMatcher.reduce(
            state: commandDown.state,
            event: .modifierChanged(keyCode: 63, isDown: true),
            configuration: configuration
        )
        let fnUp = ShortcutMatcher.reduce(
            state: fnDown.state,
            event: .modifierChanged(keyCode: 63, isDown: false),
            configuration: configuration
        )

        TestSupport.expectEqual(fnDown.emittedEvents, [.toggleActivated, .holdActivated])
        TestSupport.expectEqual(fnUp.emittedEvents, [.holdDeactivated, .toggleDeactivated])
    }

    private static func testRightOptionPresetIsSideSpecific() {
        let configuration = ShortcutConfiguration(
            hold: ShortcutPreset.rightOption.binding,
            toggle: .disabled
        )
        let leftOption = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .modifierChanged(keyCode: 58, isDown: true),
            configuration: configuration
        )
        let rightOption = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .modifierChanged(keyCode: 61, isDown: true),
            configuration: configuration
        )

        TestSupport.expectEqual(leftOption.emittedEvents, [])
        TestSupport.expectEqual(rightOption.emittedEvents, [.holdActivated])
    }

    private static func testExactModifierMatching() {
        TestSupport.expect(
            ShortcutBinding.exactModifierKeyCodesMatch([54], exactModifierKeyCodes: [54, 55]),
            "A generic Command binding should accept Right Command"
        )
        TestSupport.expect(
            ShortcutBinding.exactModifierKeyCodesMatch([55], exactModifierKeyCodes: [54, 55]),
            "A generic Command binding should accept Left Command"
        )
        TestSupport.expect(
            !ShortcutBinding.exactModifierKeyCodesMatch([55, 56], exactModifierKeyCodes: [55]),
            "Unexpected Shift should invalidate an exact Command binding"
        )
        TestSupport.expect(
            ShortcutBinding.exactModifierKeyCodesMatch(
                [55, 56],
                exactModifierKeyCodes: [55],
                permittedAdditionalExactMatchModifiers: [.shift]
            ),
            "Explicitly permitted Shift should not invalidate an exact Command binding"
        )
    }

    private static func testReducerHonorsExactModifierMatching() {
        let binding = ShortcutBinding(
            keyCode: 96,
            keyDisplay: "F5",
            modifiers: [.command],
            kind: .key,
            preset: nil,
            exactModifierKeyCodes: [55]
        )

        let rightCommandState = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .modifierChanged(keyCode: 54, isDown: true),
            configuration: ShortcutConfiguration(hold: binding, toggle: .disabled)
        ).state
        let rightCommandKey = ShortcutMatcher.reduce(
            state: rightCommandState,
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: false),
            configuration: ShortcutConfiguration(hold: binding, toggle: .disabled)
        )
        TestSupport.expectEqual(rightCommandKey.emittedEvents, [])

        let leftCommandState = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .modifierChanged(keyCode: 55, isDown: true),
            configuration: ShortcutConfiguration(hold: binding, toggle: .disabled)
        ).state
        let leftCommandKey = ShortcutMatcher.reduce(
            state: leftCommandState,
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: false),
            configuration: ShortcutConfiguration(hold: binding, toggle: .disabled)
        )
        TestSupport.expectEqual(leftCommandKey.emittedEvents, [.holdActivated])

        let shiftedState = ShortcutMatcher.reduce(
            state: leftCommandState,
            event: .modifierChanged(keyCode: 56, isDown: true),
            configuration: ShortcutConfiguration(hold: binding, toggle: .disabled)
        ).state
        let shiftedKey = ShortcutMatcher.reduce(
            state: shiftedState,
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: false),
            configuration: ShortcutConfiguration(hold: binding, toggle: .disabled)
        )
        TestSupport.expectEqual(shiftedKey.emittedEvents, [])

        let permittedConfiguration = ShortcutConfiguration(
            hold: binding,
            toggle: .disabled,
            permittedAdditionalExactMatchModifiers: [.shift]
        )
        let permittedKey = ShortcutMatcher.reduce(
            state: shiftedState,
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: false),
            configuration: permittedConfiguration
        )
        TestSupport.expectEqual(permittedKey.emittedEvents, [.holdActivated])
    }

    private static func testRepeatedKeyDownDoesNotReactivate() {
        let binding = ShortcutBinding(
            keyCode: 96,
            keyDisplay: "F5",
            modifiers: [],
            kind: .key,
            preset: nil
        )
        let configuration = ShortcutConfiguration(hold: binding, toggle: .disabled)
        let first = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: false),
            configuration: configuration
        )
        let repeated = ShortcutMatcher.reduce(
            state: first.state,
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: true),
            configuration: configuration
        )

        TestSupport.expectEqual(first.emittedEvents, [.holdActivated])
        TestSupport.expectEqual(repeated.emittedEvents, [])
        TestSupport.expectEqual(repeated.state, first.state)
        TestSupport.expectEqual(repeated.consumeDecision, .consume)
    }

    private static func testPasteAgainFiresOnLeadingEdgeOnly() {
        let binding = ShortcutBinding(
            keyCode: 96,
            keyDisplay: "F5",
            modifiers: [],
            kind: .key,
            preset: nil
        )
        let configuration = ShortcutConfiguration(hold: .disabled, toggle: .disabled, copyAgain: binding)
        let firstDown = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: false),
            configuration: configuration
        )
        let repeated = ShortcutMatcher.reduce(
            state: firstDown.state,
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: true),
            configuration: configuration
        )
        let up = ShortcutMatcher.reduce(
            state: repeated.state,
            event: .keyChanged(keyCode: 96, isDown: false, isRepeat: false),
            configuration: configuration
        )
        let secondDown = ShortcutMatcher.reduce(
            state: up.state,
            event: .keyChanged(keyCode: 96, isDown: true, isRepeat: false),
            configuration: configuration
        )

        TestSupport.expectEqual(firstDown.emittedEvents, [.copyAgainTriggered])
        TestSupport.expectEqual(repeated.emittedEvents, [])
        TestSupport.expectEqual(up.emittedEvents, [])
        TestSupport.expectEqual(secondDown.emittedEvents, [.copyAgainTriggered])
    }

    private static func testBackendResetClearsActiveBindings() {
        let configuration = ShortcutConfiguration(hold: .defaultHold, toggle: .defaultToggle)
        let commandDown = ShortcutMatcher.reduce(
            state: ShortcutInputState(),
            event: .modifierChanged(keyCode: 55, isDown: true),
            configuration: configuration
        )
        let fnDown = ShortcutMatcher.reduce(
            state: commandDown.state,
            event: .modifierChanged(keyCode: 63, isDown: true),
            configuration: configuration
        )
        let reset = ShortcutMatcher.reduce(
            state: fnDown.state,
            event: .backendReset,
            configuration: configuration
        )

        TestSupport.expectEqual(reset.emittedEvents, [.holdDeactivated, .toggleDeactivated])
        TestSupport.expectEqual(reset.consumeDecision, .passthrough)
        TestSupport.expect(reset.state.pressedKeyCodes.isEmpty, "Backend reset should clear pressed keys")
        TestSupport.expect(reset.state.pressedModifierKeyCodes.isEmpty, "Backend reset should clear modifiers")
        TestSupport.expect(!reset.state.holdIsActive && !reset.state.toggleIsActive, "Backend reset should clear active bindings")
    }

    private static func testBindingMigrationAndIdentity() {
        let stored = ShortcutBinding(
            keyCode: 96,
            keyDisplay: "F5",
            modifiers: [],
            kind: .key,
            preset: nil,
            exactModifierKeyCodes: [999, 61]
        )
        let normalized = stored.normalizedForStorageMigration()
        TestSupport.expectEqual(normalized.exactModifierKeyCodes, [61])
        TestSupport.expectEqual(normalized.modifiers, [.option])

        let first = ShortcutBinding(
            keyCode: 96,
            keyDisplay: "F5",
            modifiers: [.command, .option],
            kind: .key,
            preset: nil,
            exactModifierKeyCodes: [55, 58]
        )
        let second = ShortcutBinding(
            keyCode: 96,
            keyDisplay: "F5",
            modifiers: [.option, .command],
            kind: .key,
            preset: nil,
            exactModifierKeyCodes: [58, 55]
        )
        TestSupport.expectEqual(first.id, second.id)
    }

    private static func testConflictDetection() {
        let first = ShortcutBinding(
            keyCode: 96,
            keyDisplay: "F5",
            modifiers: [.command],
            kind: .key,
            preset: nil
        )
        let same = ShortcutBinding(
            keyCode: 96,
            keyDisplay: "F5",
            modifiers: [.command],
            kind: .key,
            preset: nil
        )
        let different = ShortcutBinding(
            keyCode: 97,
            keyDisplay: "F6",
            modifiers: [.command],
            kind: .key,
            preset: nil
        )

        TestSupport.expect(first.conflicts(with: same), "Equivalent bindings should conflict")
        TestSupport.expect(same.conflicts(with: first), "Conflict detection should be symmetric")
        TestSupport.expect(!first.conflicts(with: different), "Different primary keys should not conflict")
        TestSupport.expect(!first.conflicts(with: .disabled), "Disabled bindings should not conflict")
    }

    private static func testHoldSessionControllerLifecycle() {
        let controller = DictationShortcutSessionController()
        TestSupport.expectEqual(controller.handle(event: .holdActivated, isTranscribing: true), nil)
        TestSupport.expectEqual(controller.handle(event: .holdActivated, isTranscribing: false), .start(.hold))
        TestSupport.expectEqual(controller.handle(event: .holdDeactivated, isTranscribing: false), .stop)
        TestSupport.expectEqual(controller.activeMode, nil)
    }

    private static func testToggleSessionControllerLifecycle() {
        let controller = DictationShortcutSessionController()
        TestSupport.expectEqual(controller.handle(event: .toggleActivated, isTranscribing: false), .start(.toggle))
        TestSupport.expectEqual(controller.handle(event: .toggleActivated, isTranscribing: false), nil)
        TestSupport.expectEqual(controller.handle(event: .toggleDeactivated, isTranscribing: false), nil)
        TestSupport.expectEqual(controller.toggleStopArmed, true)
        TestSupport.expectEqual(controller.handle(event: .toggleActivated, isTranscribing: false), .stop)
        TestSupport.expectEqual(controller.activeMode, nil)
    }

    private static func testManualToggleStartStopsOnFirstShortcutPress() {
        // Regression for #314: a menu-bar start never saw a toggle press and
        // release, so the first toggle shortcut press must stop recording.
        let controller = DictationShortcutSessionController()
        controller.beginManual(mode: .toggle)
        TestSupport.expectEqual(controller.activeMode, .toggle)
        TestSupport.expectEqual(controller.handle(event: .toggleActivated, isTranscribing: false), .stop)
        TestSupport.expectEqual(controller.activeMode, nil)

        // A hold-shortcut press must still not stop a manually started toggle session.
        controller.beginManual(mode: .toggle)
        TestSupport.expectEqual(controller.handle(event: .holdActivated, isTranscribing: false), nil)
        TestSupport.expectEqual(controller.handle(event: .holdDeactivated, isTranscribing: false), nil)
        TestSupport.expectEqual(controller.activeMode, .toggle)

        // Manual hold sessions keep toggle stop disarmed.
        controller.beginManual(mode: .hold)
        TestSupport.expectEqual(controller.toggleStopArmed, false)
        controller.reset()
    }

    private static func testHoldToToggleSessionControllerLifecycle() {
        let controller = DictationShortcutSessionController()
        TestSupport.expectEqual(controller.handle(event: .holdActivated, isTranscribing: false), .start(.hold))
        TestSupport.expectEqual(controller.handle(event: .toggleActivated, isTranscribing: false), .switchedToToggle)
        TestSupport.expectEqual(controller.handle(event: .holdDeactivated, isTranscribing: false), nil)
        TestSupport.expectEqual(controller.activeMode, .toggle)
        TestSupport.expectEqual(controller.handle(event: .copyAgainTriggered, isTranscribing: false), nil)
        controller.beginManual(mode: .hold)
        TestSupport.expectEqual(controller.activeMode, .hold)
        controller.forceToggleMode()
        TestSupport.expectEqual(controller.activeMode, .toggle)
        controller.reset()
        TestSupport.expectEqual(controller.activeMode, nil)
        TestSupport.expectEqual(controller.toggleStopArmed, false)
    }

    private static func doubleTapHandle(
        _ controller: DictationShortcutSessionController,
        _ event: ShortcutEvent,
        at now: TimeInterval
    ) -> DictationShortcutAction? {
        controller.handle(event: event, isTranscribing: false, doubleTapToToggleEnabled: true, now: now)
    }

    private static func testDoubleTapIsOffByDefault() {
        let controller = DictationShortcutSessionController()
        TestSupport.expectEqual(controller.handle(event: .holdActivated, isTranscribing: false, now: 0), .start(.hold))
        TestSupport.expectEqual(controller.handle(event: .holdDeactivated, isTranscribing: false, now: 0.1), .stop)
        TestSupport.expectEqual(controller.handle(event: .holdActivated, isTranscribing: false, now: 0.2), .start(.hold))
    }

    private static func testDoubleTapLatchesAndHoldShortcutStops() {
        let controller = DictationShortcutSessionController()
        TestSupport.expectEqual(doubleTapHandle(controller, .holdActivated, at: 0), .start(.hold))
        TestSupport.expectEqual(
            doubleTapHandle(controller, .holdDeactivated, at: 0.1),
            .awaitDoubleTap(DictationShortcutSessionController.doubleTapWindow)
        )
        TestSupport.expectEqual(controller.activeMode, .hold)
        TestSupport.expectEqual(doubleTapHandle(controller, .holdActivated, at: 0.2), .switchedToToggle)
        TestSupport.expectEqual(controller.activeMode, .toggle)
        TestSupport.expectEqual(controller.handleDoubleTapTimeout(), nil)
        TestSupport.expectEqual(doubleTapHandle(controller, .holdDeactivated, at: 0.3), nil)
        TestSupport.expectEqual(controller.activeMode, .toggle)
        TestSupport.expectEqual(doubleTapHandle(controller, .holdActivated, at: 5), .stop)
        TestSupport.expectEqual(controller.activeMode, nil)
        TestSupport.expectEqual(doubleTapHandle(controller, .holdDeactivated, at: 5.1), nil)
    }

    private static func testDoubleTapLatchedSessionStopsOnFirstToggleShortcutPress() {
        let controller = DictationShortcutSessionController()
        _ = doubleTapHandle(controller, .holdActivated, at: 0)
        _ = doubleTapHandle(controller, .holdDeactivated, at: 0.1)
        _ = doubleTapHandle(controller, .holdActivated, at: 0.2)
        _ = doubleTapHandle(controller, .holdDeactivated, at: 0.3)
        TestSupport.expectEqual(doubleTapHandle(controller, .toggleActivated, at: 5), .stop)
    }

    private static func testSingleTapStopsWhenDoubleTapWindowExpires() {
        let controller = DictationShortcutSessionController()
        _ = doubleTapHandle(controller, .holdActivated, at: 0)
        _ = doubleTapHandle(controller, .holdDeactivated, at: 0.1)
        TestSupport.expectEqual(controller.handleDoubleTapTimeout(), .stop)
        TestSupport.expectEqual(controller.activeMode, nil)
        TestSupport.expectEqual(controller.handleDoubleTapTimeout(), nil)
    }

    private static func testLongHoldStopsImmediatelyWithDoubleTapEnabled() {
        let controller = DictationShortcutSessionController()
        _ = doubleTapHandle(controller, .holdActivated, at: 0)
        TestSupport.expectEqual(doubleTapHandle(controller, .holdDeactivated, at: 1), .stop)
    }

    private static func testToggleStartedSessionIgnoresHoldShortcut() {
        let controller = DictationShortcutSessionController()
        _ = doubleTapHandle(controller, .toggleActivated, at: 0)
        TestSupport.expectEqual(doubleTapHandle(controller, .holdActivated, at: 1), nil)
        TestSupport.expectEqual(doubleTapHandle(controller, .holdDeactivated, at: 1.1), nil)
        TestSupport.expectEqual(doubleTapHandle(controller, .holdActivated, at: 2), nil)
        TestSupport.expectEqual(controller.activeMode, .toggle)
    }

    /// Option stays down while only the grave key is tapped twice.
    private static func testDoubleTapModifierChordThroughMatcher() {
        let optionKeyCode: UInt16 = 58
        let graveKeyCode: UInt16 = 50
        let configuration = ShortcutConfiguration(
            hold: ShortcutBinding(keyCode: graveKeyCode, keyDisplay: "`", modifiers: [.option], kind: .key, preset: nil),
            toggle: .disabled
        )
        let controller = DictationShortcutSessionController()
        var state = ShortcutInputState()
        var actions: [DictationShortcutAction] = []
        var now: TimeInterval = 0

        let inputs: [ShortcutInputEvent] = [
            .modifierChanged(keyCode: optionKeyCode, isDown: true),
            .keyChanged(keyCode: graveKeyCode, isDown: true, isRepeat: false),
            .keyChanged(keyCode: graveKeyCode, isDown: false, isRepeat: false),
            .keyChanged(keyCode: graveKeyCode, isDown: true, isRepeat: false),
            .keyChanged(keyCode: graveKeyCode, isDown: false, isRepeat: false),
            .modifierChanged(keyCode: optionKeyCode, isDown: false),
        ]
        for input in inputs {
            let result = ShortcutMatcher.reduce(state: state, event: input, configuration: configuration)
            state = result.state
            for event in result.emittedEvents {
                if let action = doubleTapHandle(controller, event, at: now) {
                    actions.append(action)
                }
            }
            now += 0.1
        }

        TestSupport.expectEqual(actions, [
            .start(.hold),
            .awaitDoubleTap(DictationShortcutSessionController.doubleTapWindow),
            .switchedToToggle,
        ])
        TestSupport.expectEqual(controller.activeMode, .toggle)
    }

    private static func testMissedModifierRecoveryIgnoresEventsTheTapSaw() {
        var recovery = MissedModifierEventRecovery()
        recovery.recordTapModifierChange(timestamp: 100, keyCode: 59, isDown: true)

        TestSupport.expectEqual(
            recovery.modifierChangeForMonitoredEvent(timestamp: 100, keyCode: 59, activeModifiers: [.control]),
            nil
        )
        TestSupport.expectEqual(
            recovery.modifierChangeForMonitoredEvent(timestamp: 200, keyCode: 59, activeModifiers: []),
            .modifierChanged(keyCode: 59, isDown: false)
        )
        TestSupport.expectEqual(
            recovery.modifierChangeForMonitoredEvent(timestamp: 300, keyCode: 12, activeModifiers: [.control]),
            nil
        )
    }

    private static func testMissedModifierRecoveryTracksSidesWithoutDeviceFlags() {
        var recovery = MissedModifierEventRecovery()
        let changes = [
            recovery.modifierChangeForMonitoredEvent(timestamp: 1, keyCode: 55, activeModifiers: [.command]),
            recovery.modifierChangeForMonitoredEvent(timestamp: 2, keyCode: 54, activeModifiers: [.command]),
            recovery.modifierChangeForMonitoredEvent(timestamp: 3, keyCode: 55, activeModifiers: [.command]),
            recovery.modifierChangeForMonitoredEvent(timestamp: 4, keyCode: 54, activeModifiers: []),
            recovery.modifierChangeForMonitoredEvent(timestamp: 5, keyCode: 63, activeModifiers: [.function]),
            recovery.modifierChangeForMonitoredEvent(timestamp: 6, keyCode: 63, activeModifiers: []),
        ]

        TestSupport.expectEqual(changes, [
            .modifierChanged(keyCode: 55, isDown: true),
            .modifierChanged(keyCode: 54, isDown: true),
            .modifierChanged(keyCode: 55, isDown: false),
            .modifierChanged(keyCode: 54, isDown: false),
            .modifierChanged(keyCode: 63, isDown: true),
            .modifierChanged(keyCode: 63, isDown: false),
        ])
        TestSupport.expectEqual(recovery.pressedModifierKeyCodes, [])
    }

    private static func testMissedModifierRecoverySyncsFamilyHeldAtStart() {
        // Both Option keys held when monitoring starts, sides unknown.
        var recovery = MissedModifierEventRecovery()
        recovery.seed(pressedKeyCodes: [], activeModifiers: [.option])
        let startupChanges = [
            recovery.modifierChangeForMonitoredEvent(timestamp: 1, keyCode: 61, activeModifiers: [.option]),
            recovery.modifierChangeForMonitoredEvent(timestamp: 2, keyCode: 58, activeModifiers: []),
        ]
        TestSupport.expectEqual(startupChanges, [
            nil,
            .modifierChanged(keyCode: 58, isDown: false),
        ])
        TestSupport.expectEqual(recovery.pressedModifierKeyCodes, [])

        // Once the family is released, a normal Right Option press works.
        let normalChanges = [
            recovery.modifierChangeForMonitoredEvent(timestamp: 3, keyCode: 61, activeModifiers: [.option]),
            recovery.modifierChangeForMonitoredEvent(timestamp: 4, keyCode: 61, activeModifiers: []),
        ]
        TestSupport.expectEqual(normalChanges, [
            .modifierChanged(keyCode: 61, isDown: true),
            .modifierChanged(keyCode: 61, isDown: false),
        ])

        // With known sides, releasing Right Option first is a release.
        var seeded = MissedModifierEventRecovery()
        seeded.seed(pressedKeyCodes: [58, 61], activeModifiers: [.option])
        let seededChanges = [
            seeded.modifierChangeForMonitoredEvent(timestamp: 1, keyCode: 61, activeModifiers: [.option]),
            seeded.modifierChangeForMonitoredEvent(timestamp: 2, keyCode: 58, activeModifiers: []),
        ]
        TestSupport.expectEqual(seededChanges, [
            .modifierChanged(keyCode: 61, isDown: false),
            .modifierChanged(keyCode: 58, isDown: false),
        ])
        TestSupport.expectEqual(seeded.pressedModifierKeyCodes, [])
    }

    private static func testMissedModifierRecoveryReleasesTapSeenSideOfUnsyncedFamily() {
        // Left Option held when monitoring starts, side unknown. The tap sees
        // Right Option go down but misses its release.
        let configuration = ShortcutConfiguration(
            hold: ShortcutPreset.rightOption.binding,
            toggle: .disabled
        )
        var recovery = MissedModifierEventRecovery()
        recovery.seed(pressedKeyCodes: [], activeModifiers: [.option])
        var state = ShortcutInputState()
        var emitted: [ShortcutEvent] = []

        recovery.recordTapModifierChange(timestamp: 1, keyCode: 61, isDown: true, activeModifiers: [.option])
        let tapResult = ShortcutMatcher.reduce(
            state: state,
            event: .modifierChanged(keyCode: 61, isDown: true),
            configuration: configuration
        )
        state = tapResult.state
        emitted.append(contentsOf: tapResult.emittedEvents)

        let monitoredEvents: [(UInt64, UInt16, ShortcutModifiers)] = [
            (1, 61, [.option]),
            (2, 61, [.option]),
            (3, 58, []),
        ]
        var changes: [ShortcutInputEvent?] = []
        for monitored in monitoredEvents {
            let change = recovery.modifierChangeForMonitoredEvent(
                timestamp: monitored.0,
                keyCode: monitored.1,
                activeModifiers: monitored.2
            )
            changes.append(change)
            guard let input = change else { continue }
            let result = ShortcutMatcher.reduce(state: state, event: input, configuration: configuration)
            state = result.state
            emitted.append(contentsOf: result.emittedEvents)
        }

        TestSupport.expectEqual(changes, [
            nil,
            .modifierChanged(keyCode: 61, isDown: false),
            .modifierChanged(keyCode: 58, isDown: false),
        ])
        TestSupport.expectEqual(emitted, [.holdActivated, .holdDeactivated])
        TestSupport.expectEqual(state.holdIsActive, false)
        TestSupport.expectEqual(state.pressedModifierKeyCodes, [])
        TestSupport.expectEqual(recovery.pressedModifierKeyCodes, [])
        TestSupport.expectEqual(recovery.unsyncedModifiers, [])
    }

    private static func testMissedModifierRecoverySyncsFamilyFromTapSeenRelease() {
        // Option held when monitoring starts, side unknown. The tap sees the
        // final Option release, then misses the next Right Option press.
        var deduplicated = MissedModifierEventRecovery()
        deduplicated.seed(pressedKeyCodes: [], activeModifiers: [.option])
        deduplicated.recordTapModifierChange(timestamp: 1, keyCode: 58, isDown: false)
        let deduplicatedChanges = [
            deduplicated.modifierChangeForMonitoredEvent(timestamp: 1, keyCode: 58, activeModifiers: []),
            deduplicated.modifierChangeForMonitoredEvent(timestamp: 2, keyCode: 61, activeModifiers: [.option]),
            deduplicated.modifierChangeForMonitoredEvent(timestamp: 3, keyCode: 61, activeModifiers: []),
        ]
        TestSupport.expectEqual(deduplicatedChanges, [
            nil,
            .modifierChanged(keyCode: 61, isDown: true),
            .modifierChanged(keyCode: 61, isDown: false),
        ])
        TestSupport.expectEqual(deduplicated.unsyncedModifiers, [])

        // The tap's own flags end the unsynced state, even before the
        // monitored copy arrives.
        var tapSynced = MissedModifierEventRecovery()
        tapSynced.seed(pressedKeyCodes: [], activeModifiers: [.option])
        tapSynced.recordTapModifierChange(timestamp: 1, keyCode: 58, isDown: false, activeModifiers: [])
        TestSupport.expectEqual(tapSynced.unsyncedModifiers, [])
        TestSupport.expectEqual(
            tapSynced.modifierChangeForMonitoredEvent(timestamp: 2, keyCode: 61, activeModifiers: [.option]),
            .modifierChanged(keyCode: 61, isDown: true)
        )
    }

    private static func testMissedModifierRecoveryIgnoresFunctionFlagAtStart() {
        // An arrow key is held when monitoring starts, so the function flag
        // is set without Fn being down. The tap then misses an Fn press.
        let configuration = ShortcutConfiguration(hold: .defaultHold, toggle: .disabled)
        var recovery = MissedModifierEventRecovery()
        recovery.seed(pressedKeyCodes: [63], activeModifiers: [.function])
        TestSupport.expectEqual(recovery.pressedModifierKeyCodes, [])
        TestSupport.expectEqual(recovery.unsyncedModifiers, [])

        var state = ShortcutInputState()
        var emitted: [ShortcutEvent] = []
        let monitoredEvents: [(UInt64, ShortcutModifiers)] = [
            (1, [.function]),
            (2, []),
        ]
        var changes: [ShortcutInputEvent?] = []
        for monitored in monitoredEvents {
            let change = recovery.modifierChangeForMonitoredEvent(
                timestamp: monitored.0,
                keyCode: 63,
                activeModifiers: monitored.1
            )
            changes.append(change)
            guard let input = change else { continue }
            let result = ShortcutMatcher.reduce(state: state, event: input, configuration: configuration)
            state = result.state
            emitted.append(contentsOf: result.emittedEvents)
        }

        TestSupport.expectEqual(changes, [
            .modifierChanged(keyCode: 63, isDown: true),
            .modifierChanged(keyCode: 63, isDown: false),
        ])
        TestSupport.expectEqual(emitted, [.holdActivated, .holdDeactivated])
        TestSupport.expectEqual(state.holdIsActive, false)
        TestSupport.expectEqual(recovery.pressedModifierKeyCodes, [])
    }

    private static func testMissedModifierRecoveryTogglesModifierChord() {
        // Left Ctrl + left Cmd as Tap to Toggle, with an event tap that
        // receives nothing (macOS 27.3 "Choose Apps" access).
        let configuration = ShortcutConfiguration(
            hold: .disabled,
            toggle: ShortcutBinding(
                keyCode: 55,
                keyDisplay: "Cmd",
                modifiers: [.control],
                kind: .modifierKey,
                preset: nil,
                exactModifierKeyCodes: [55, 59]
            )
        )
        var recovery = MissedModifierEventRecovery()
        var state = ShortcutInputState()
        var emitted: [ShortcutEvent] = []
        let monitoredEvents: [(UInt16, ShortcutModifiers)] = [
            (59, [.control]),
            (55, [.control, .command]),
            (55, [.control]),
            (59, []),
        ]
        for (index, monitored) in monitoredEvents.enumerated() {
            guard let input = recovery.modifierChangeForMonitoredEvent(
                timestamp: UInt64(index + 1),
                keyCode: monitored.0,
                activeModifiers: monitored.1
            ) else {
                continue
            }
            let result = ShortcutMatcher.reduce(state: state, event: input, configuration: configuration)
            state = result.state
            emitted.append(contentsOf: result.emittedEvents)
        }

        TestSupport.expect(emitted.contains(.toggleActivated), "Recovered modifier chord should activate toggle")
        TestSupport.expectEqual(state.pressedModifierKeyCodes, [])
    }
}
