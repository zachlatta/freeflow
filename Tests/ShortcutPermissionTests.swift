import Foundation

final class TestHotkeyManager {
    struct NotTrusted: Error {}
    var isTrusted = false
    private(set) var isListening = false
    private(set) var startCount = 0

    func start(configuration: String) throws {
        stop()
        startCount += 1
        guard isTrusted else { throw NotTrusted() }
        isListening = true
    }

    func stop() { isListening = false }
}

enum ShortcutPermissionTests {
    static func run() {
        testGrantingAccessStartsShortcutsWithoutRelaunch()
        testRepeatedPermissionChecksDoNotRestartShortcuts()
        testGrantingAccessRespectsPausedShortcuts()
    }

    private static func testGrantingAccessStartsShortcutsWithoutRelaunch() {
        let state = launchedWithoutAccess()
        TestSupport.expectEqual(state.hotkeyManager.isListening, false)
        TestSupport.expect(state.hotkeyMonitoringErrorMessage != nil, "Launching without access should report an error")

        grantAccess(to: state)
        TestSupport.expect(state.hotkeyManager.isListening, "Granting access should start shortcuts without a relaunch")
        TestSupport.expectEqual(state.hotkeyMonitoringErrorMessage, nil)
    }

    private static func testRepeatedPermissionChecksDoNotRestartShortcuts() {
        let state = launchedWithoutAccess()
        grantAccess(to: state)
        let startCount = state.hotkeyManager.startCount
        // Restarting drops keys that are held down, so only the change may restart.
        state.hasAccessibility = true
        TestSupport.expectEqual(state.hotkeyManager.startCount, startCount)
    }

    private static func testGrantingAccessRespectsPausedShortcuts() {
        let duringSetup = launchedWithoutAccess()
        duringSetup.shouldMonitorHotkeys = false
        grantAccess(to: duringSetup)
        TestSupport.expectEqual(duringSetup.hotkeyManager.isListening, false)

        let whileRecordingShortcut = launchedWithoutAccess()
        whileRecordingShortcut.isCapturingShortcut = true
        grantAccess(to: whileRecordingShortcut)
        TestSupport.expectEqual(whileRecordingShortcut.hotkeyManager.isListening, false)
    }

    private static func launchedWithoutAccess() -> TestShortcutPermissionState {
        let state = TestShortcutPermissionState()
        state.restartHotkeyMonitoring()
        return state
    }

    private static func grantAccess(to state: TestShortcutPermissionState) {
        state.hotkeyManager.isTrusted = true
        state.hasAccessibility = true
    }
}
