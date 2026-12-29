import AVFoundation
import Combine
import Foundation

/// All HAL operations are serialized off the recording path. Route changes,
/// permission revocations and Bluetooth handoffs can happen without an
/// AVCaptureDevice disconnect, so recheck while enabled, even between sessions.
final class BluetoothMicWarmup: @unchecked Sendable {
    static let preferenceKey = "keep_bluetooth_mic_ready"
    let status = CurrentValueSubject<BluetoothMicSession.Status, Never>(.inactive)
    private let queue = DispatchQueue(label: "com.zachlatta.freeflow.bluetooth-warmup", qos: .utility)
    private let session = BluetoothMicSession(hardware: CoreAudioBluetoothMic())
    private var timer: DispatchSourceTimer?
    private var selection: String?
    private var recording = false

    func update(selection: String?, recording: Bool) {
        // Publish capture intent before AVFoundation can start on its separate
        // queue. A pending release must finish or see the new recording flag.
        queue.sync {
            self.selection = selection
            self.recording = recording
            queue.async { self.refresh() }
        }
    }

    private func refresh() {
        let authorized = selection != nil && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let delay = session.update(selection: authorized ? selection : nil, recording: recording)
        let current = selection != nil && !authorized ? .needsPermission : session.status
        status.send(session.isReleasing ? .releasing : current)
        guard selection != nil || session.isReleasing else {
            timer?.cancel()
            timer = nil
            return
        }
        if timer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.setEventHandler { [weak self] in self?.refresh() }
            timer.resume()
            self.timer = timer
        }
        timer?.schedule(deadline: .now() + delay, leeway: .milliseconds(30))
    }

    /// Sleep and termination cannot rely on a future timer tick.
    func shutdown() {
        queue.sync {
            selection = nil
            timer?.cancel()
            timer = nil
            session.shutdown()
            status.send(session.isReleasing ? .releasing : .inactive)
        }
    }
}

/// The only route we may restore is one we successfully switched ourselves.
/// Time is injected so tests can cover asynchronous profile changes without audio.
final class BluetoothMicSession {
    enum Status: Equatable {
        case inactive, needsPermission, unavailable, busy, preparing, ready, failed, releasing
    }

    private(set) var status: Status = .inactive
    private let hardware: BluetoothMicHardware
    private var owned: BluetoothMicRoute?
    private var pending: BluetoothMicRoute?
    private var deadline: ContinuousClock.Instant?
    private var verifyReleaseAfter: ContinuousClock.Instant?
    private var retryAfter: ContinuousClock.Instant?
    private(set) var isReleasing = false

    init(hardware: BluetoothMicHardware) {
        self.hardware = hardware
    }

    @discardableResult
    func update(selection: String?, recording: Bool, now: ContinuousClock.Instant = .now) -> TimeInterval {
        if selection == nil {
            retryAfter = nil
            status = .inactive
        }
        // Recording is marked active before AVFoundation starts the device.
        if isReleasing { return recording ? 2 : finishRelease(now: now) }
        let route = selection.flatMap { hardware.route(for: $0) }
        if let owned {
            guard owned == route else {
                status = .inactive
                return beginRelease()
            }
            // Never renegotiate the profile underneath a live recording.
            if recording { return 2 }
            if let deadline {
                if hardware.stereoReady(owned) {
                    // The HAL can still be draining after stopRunning returns.
                    guard hardware.inputIsIdle(owned) else {
                        status = .busy
                        return 0.2
                    }
                    self.deadline = nil
                    if hardware.startIdleInput(owned) {
                        status = .ready
                        return 2
                    }
                } else if now < deadline {
                    return 0.1
                }
            } else if hardware.stereoReady(owned) {
                return 2
            }
            // A failed handoff or downgrade must not repeatedly interrupt playback.
            status = .failed
            retryAfter = now.advanced(by: .seconds(30))
            return beginRelease()
        }

        guard let route else {
            pending = nil
            status = selection == nil ? .inactive : .unavailable
            return 2
        }
        if let retryAfter, now < retryAfter { return 2 }
        guard !recording, hardware.canBegin(route) else {
            status = .busy
            pending = nil
            return 2
        }
        // Confirm the same idle route twice before switching. The output may
        // still be negotiating its initial Bluetooth connection.
        status = .preparing
        guard pending == route else {
            pending = route
            return 0.2
        }
        pending = nil
        guard hardware.requestStereo(route) else {
            status = .failed
            retryAfter = now.advanced(by: .seconds(30))
            return 2
        }
        owned = route
        deadline = now.advanced(by: .seconds(2))
        return 0.1
    }

    private func beginRelease() -> TimeInterval {
        hardware.stopIdleInput()
        isReleasing = true
        // The HAL can ignore a profile reset until the input has drained.
        return 0.1
    }

    private func finishRelease(now: ContinuousClock.Instant = .now) -> TimeInterval {
        if let verifyReleaseAfter, now < verifyReleaseAfter { return 0.2 }
        guard let owned, hardware.releaseStereo(owned, cancelPending: deadline != nil) else { return 2 }
        // A reset can be accepted while the original request is still in flight.
        // Keep ownership until the negotiation window closes, then verify again.
        verifyReleaseAfter = deadline
        deadline = nil
        if let verifyReleaseAfter, now < verifyReleaseAfter { return 0.2 }
        verifyReleaseAfter = nil
        self.owned = nil
        isReleasing = false
        return 0.5
    }

    func shutdown() {
        pending = nil
        status = .inactive
        guard owned != nil else { return }
        if !isReleasing { _ = beginRelease() }
        // Bound the system notification delay. A busy route stays pending on
        // wake. Never force a reset over another client just to finish quitting.
        for _ in 0..<3 where isReleasing {
            Thread.sleep(forTimeInterval: 0.1)
            _ = finishRelease()
        }
    }
}
