import Foundation

enum BluetoothMicWarmupTests {
    private static let headset = BluetoothMicRoute(
        input: 1, output: 2, inputUID: "headset:input", outputUID: "headset:output"
    )

    private final class Hardware: BluetoothMicHardware {
        var connected: BluetoothMicRoute? = headset
        var idle = true
        var requestSucceeds = true
        var ready = false
        var startSucceeds = true
        var releaseSucceeds = true
        var events: [String] = []

        func route(for selection: String) -> BluetoothMicRoute? {
            guard let connected, connected.matches(selection: selection, defaultInput: 1) else { return nil }
            return connected
        }

        func canBegin(_ route: BluetoothMicRoute) -> Bool { idle }
        func requestStereo(_ route: BluetoothMicRoute) -> Bool {
            events.append("request")
            return requestSucceeds
        }
        func stereoReady(_ route: BluetoothMicRoute) -> Bool { ready }
        func inputIsIdle(_ route: BluetoothMicRoute) -> Bool { idle }
        func startIdleInput(_ route: BluetoothMicRoute) -> Bool {
            events.append("start")
            return startSucceeds
        }
        func stopIdleInput() { events.append("stop") }
        func releaseStereo(_ route: BluetoothMicRoute, cancelPending: Bool) -> Bool {
            TestSupport.expectEqual(route, headset)
            events.append(cancelPending ? "cancel" : "release")
            return releaseSucceeds
        }
    }

    static func run() {
        TestSupport.expect(headset.matches(selection: "default", defaultInput: 1), "Follow system input")
        TestSupport.expect(!headset.matches(selection: "", defaultInput: 3), "Respect a different default")
        TestSupport.expect(headset.matches(selection: "headset:input", defaultInput: 3), "Explicit mic wins")
        let mismatch = BluetoothMicRoute(input: 1, output: 2, inputUID: "other:input", outputUID: "headset:output")
        TestSupport.expect(!mismatch.matches(selection: "default", defaultInput: 1), "Do not pair unrelated devices")

        testIdleAndOwnership()
        testActiveCaptureAndRelease()
        testRecordingDuringPreparation()
        testDisableDuringNegotiation()
        testFailures()
        testDisconnect()
    }

    private static func testIdleAndOwnership() {
        let hw = Hardware()
        let session = BluetoothMicSession(hardware: hw)
        for selection in [nil, "built-in", "default"] {
            hw.idle = selection != "default"
            for _ in 0..<3 { session.update(selection: selection, recording: false) }
        }
        hw.idle = true
        session.update(selection: "default", recording: false)
        hw.idle = false // Another app takes the mic during the idle check.
        session.update(selection: "default", recording: false)
        session.shutdown()
        TestSupport.expectEqual(hw.events, [])

        hw.idle = true
        hw.requestSucceeds = false
        for _ in 0..<3 { session.update(selection: "default", recording: false) }
        session.shutdown()
        TestSupport.expectEqual(hw.events, ["request"])
    }

    private static func testActiveCaptureAndRelease() {
        let hw = Hardware()
        let session = BluetoothMicSession(hardware: hw)
        for _ in 0..<3 { session.update(selection: "default", recording: true) }
        TestSupport.expectEqual(hw.events, [])
        for _ in 0..<3 { session.update(selection: "default", recording: false) }
        TestSupport.expectEqual(hw.events, ["request"])
        hw.ready = true
        for _ in 0..<3 { session.update(selection: "default", recording: false) }
        TestSupport.expectEqual(session.status, .ready)
        session.update(selection: "default", recording: true)
        TestSupport.expectEqual(hw.events, ["request", "start"])

        // Disabling the preference or revoking permission stops the no-stream
        // client. Wait for another mic user to finish before restoring stereo.
        session.update(selection: nil, recording: false)
        session.update(selection: nil, recording: true)
        TestSupport.expectEqual(hw.events, ["request", "start", "stop"])
        hw.releaseSucceeds = false
        session.update(selection: nil, recording: false)
        TestSupport.expect(session.isReleasing, "Retry when the input is still draining")
        hw.releaseSucceeds = true
        session.update(selection: nil, recording: false)
        session.update(selection: nil, recording: false)
        TestSupport.expectEqual(hw.events, ["request", "start", "stop", "release", "release"])
        TestSupport.expect(!session.isReleasing, "Release must finish")
        TestSupport.expectEqual(session.status, .inactive)
    }

    private static func testRecordingDuringPreparation() {
        let hw = Hardware()
        let session = BluetoothMicSession(hardware: hw)
        let now = ContinuousClock.now
        for _ in 0..<2 { session.update(selection: "default", recording: false, now: now) }
        hw.ready = true
        hw.idle = false
        session.update(selection: "default", recording: true, now: now)
        let stopped = now.advanced(by: .seconds(5))
        session.update(selection: "default", recording: false, now: stopped)
        TestSupport.expectEqual(session.status, .busy)
        TestSupport.expectEqual(hw.events, ["request"])
        hw.idle = true
        session.update(selection: "default", recording: false, now: stopped.advanced(by: .milliseconds(200)))
        TestSupport.expectEqual(session.status, .ready)
        TestSupport.expectEqual(hw.events, ["request", "start"])

        hw.releaseSucceeds = false
        session.shutdown()
        TestSupport.expect(session.isReleasing, "Keep unresolved cleanup across sleep")
        hw.releaseSucceeds = true
        session.update(selection: nil, recording: false)
        TestSupport.expect(!session.isReleasing, "Confirm cleanup on wake even if disabled")
    }

    private static func testDisableDuringNegotiation() {
        let hw = Hardware()
        let session = BluetoothMicSession(hardware: hw)
        let now = ContinuousClock.now
        for _ in 0..<2 { session.update(selection: "default", recording: false, now: now) }
        for _ in 0..<3 { session.update(selection: nil, recording: false, now: now) }
        TestSupport.expectEqual(hw.events, ["request", "stop", "cancel"])
        TestSupport.expect(session.isReleasing, "An early reset cannot confirm a pending switch")
        hw.ready = true // A late switch still needs a reset.
        session.update(selection: nil, recording: false, now: now.advanced(by: .seconds(3)))
        TestSupport.expectEqual(hw.events, ["request", "stop", "cancel", "release"])
        TestSupport.expect(!session.isReleasing, "Recheck the profile after negotiation")
    }

    private static func testFailures() {
        for stereoReady in [true, false] {
            let hw = Hardware()
            let session = BluetoothMicSession(hardware: hw)
            let now = ContinuousClock.now
            hw.startSucceeds = false
            hw.ready = stereoReady
            for seconds in [0, 1, 4, 5, 6, 7] {
                session.update(selection: "default", recording: false, now: now.advanced(by: .seconds(seconds)))
            }
            TestSupport.expectEqual(session.status, .failed)
            let attempt = stereoReady ? ["request", "start"] : ["request"]
            TestSupport.expectEqual(hw.events, attempt + ["stop", stereoReady ? "release" : "cancel"])
        }
    }

    private static func testDisconnect() {
        let hw = Hardware()
        let session = BluetoothMicSession(hardware: hw)
        hw.ready = true
        for _ in 0..<3 { session.update(selection: "default", recording: false) }
        hw.connected = nil
        for _ in 0..<3 { session.update(selection: "default", recording: false) }
        TestSupport.expectEqual(hw.events, ["request", "start", "stop", "release"])
        hw.connected = headset
        for _ in 0..<3 { session.update(selection: "default", recording: false) }
        session.shutdown()
        session.shutdown()
        TestSupport.expectEqual(hw.events, Array(repeating: ["request", "start", "stop", "release"], count: 2).flatMap { $0 })
    }
}
