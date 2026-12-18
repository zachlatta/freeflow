import CoreAudio
import Foundation

// The Bluetooth format selectors and zero-stream technique are documented by
// Airband (https://tangled.org/kaeden.codes/airband). See ThirdPartyNotices.md.
struct BluetoothMicRoute: Equatable {
    let input: AudioDeviceID
    let output: AudioDeviceID
    let inputUID: String
    let outputUID: String

    func matches(selection: String, defaultInput: AudioDeviceID?) -> Bool {
        guard inputUID.hasSuffix(":input"),
              String(inputUID.dropLast(":input".count)) + ":output" == outputUID else { return false }
        if selection.isEmpty || selection == "default" { return input == defaultInput }
        return selection == inputUID
    }
}

protocol BluetoothMicHardware: AnyObject {
    func route(for selection: String) -> BluetoothMicRoute?
    func canBegin(_ route: BluetoothMicRoute) -> Bool
    func requestStereo(_ route: BluetoothMicRoute) -> Bool
    func stereoReady(_ route: BluetoothMicRoute) -> Bool
    func inputIsIdle(_ route: BluetoothMicRoute) -> Bool
    func startIdleInput(_ route: BluetoothMicRoute) -> Bool
    func stopIdleInput()
    func releaseStereo(_ route: BluetoothMicRoute, cancelPending: Bool) -> Bool
}

/// Only called on the warmup queue. Never changes the default input, output or volume.
final class CoreAudioBluetoothMic: BluetoothMicHardware {
    // Optional, undocumented Apple Bluetooth HAL properties. No ordinary HFP
    // fallback: holding a narrowband mic open would degrade music continuously.
    private static let stereoSupported: UInt32 = 0x73687370 // shsp
    private static let stereoAllowed: UInt32 = 0x7368616c // shal
    private static let profile: UInt32 = 0x61766370 // avcp
    private static let format: UInt32 = 0x6274666f // btfo
    private static let a2dp: UInt32 = 0x7461636c // tacl
    private static let sco: UInt32 = 0x7473636f // tsco
    private var idleInput: (AudioDeviceID, AudioDeviceIOProcID)?

    private func address(_ selector: UInt32, scope: UInt32 = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func read<T>(_ device: AudioObjectID, _ selector: UInt32, into value: inout T) -> Bool {
        var key = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(device, &key, 0, nil, &size, $0) == noErr
                && size == MemoryLayout<T>.size
        }
    }

    private func number(_ device: AudioObjectID, _ selector: UInt32) -> UInt32? {
        var value: UInt32 = 0
        return read(device, selector, into: &value) ? value : nil
    }

    private func uid(_ device: AudioDeviceID) -> String? {
        var value: Unmanaged<CFString>?
        guard read(device, kAudioDevicePropertyDeviceUID, into: &value) else { return nil }
        return value?.takeRetainedValue() as String?
    }

    // A successful translation to kAudioObjectUnknown confirms a disconnect.
    // A failed lookup is inconclusive and must not discard a pending reset.
    private func deviceID(for uid: String) -> AudioDeviceID? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var device: AudioDeviceID = 0
        var key = address(kAudioHardwarePropertyTranslateUIDToDevice)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let result = withExtendedLifetime(uid as CFString) { value in
            var ref = Unmanaged.passUnretained(value)
            return AudioObjectGetPropertyData(system, &key, UInt32(MemoryLayout.size(ofValue: ref)),
                                              &ref, &size, &device)
        }
        return result == noErr && size == MemoryLayout<AudioDeviceID>.size ? device : nil
    }

    func route(for selection: String) -> BluetoothMicRoute? {
        guard #available(macOS 26, *) else { return nil }
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let output = number(system, kAudioHardwarePropertyDefaultOutputDevice),
              number(output, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBluetooth,
              number(output, Self.stereoSupported) == 1, number(output, Self.stereoAllowed) == 1,
              let outputUID = uid(output), outputUID.hasSuffix(":output") else { return nil }

        // AirPods expose separate input and output devices. Resolve the paired
        // input even if the user explicitly picked it over the system default.
        let inputUID = String(outputUID.dropLast(":output".count)) + ":input"
        guard let input = deviceID(for: inputUID), input != kAudioObjectUnknown, uid(input) == inputUID,
              number(input, kAudioDevicePropertyDeviceIsAlive) == 1,
              number(input, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBluetooth else { return nil }
        let route = BluetoothMicRoute(input: input, output: output, inputUID: inputUID, outputUID: outputUID)
        return route.matches(selection: selection, defaultInput: number(system, kAudioHardwarePropertyDefaultInputDevice))
            ? route : nil
    }

    func canBegin(_ route: BluetoothMicRoute) -> Bool {
        number(route.output, Self.profile) == Self.a2dp
            && number(route.input, kAudioDevicePropertyDeviceIsRunningSomewhere) == 0
            && number(route.output, kAudioDevicePropertyDeviceIsRunningSomewhere) == 0
    }

    func requestStereo(_ route: BluetoothMicRoute) -> Bool {
        canBegin(route) && setFormat(route.output, enabled: true)
    }

    private func setFormat(_ output: AudioDeviceID, enabled: Bool) -> Bool {
        var key = address(Self.format)
        var writable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(output, &key, &writable) == noErr, writable.boolValue else { return false }
        let format = ["kBluetoothAudioDevicePropertyFormat": NSNumber(value: enabled ? 1 : 0)] as CFDictionary
        return withExtendedLifetime(format) {
            var ref = Unmanaged.passUnretained(format)
            return AudioObjectSetPropertyData(output, &key, 0, nil, UInt32(MemoryLayout.size(ofValue: ref)), &ref) == noErr
        }
    }

    func stereoReady(_ route: BluetoothMicRoute) -> Bool {
        var rate: Float64 = 0
        return number(route.output, Self.profile) == Self.sco
            && read(route.output, kAudioDevicePropertyNominalSampleRate, into: &rate) && rate == 48_000
    }

    private func streamCount(_ input: AudioDeviceID, scope: UInt32) -> Int? {
        var key = address(kAudioDevicePropertyStreams, scope: scope)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(input, &key, 0, nil, &bytes) == noErr else { return nil }
        return Int(bytes) / MemoryLayout<AudioStreamID>.size
    }

    func inputIsIdle(_ route: BluetoothMicRoute) -> Bool {
        number(route.input, kAudioDevicePropertyDeviceIsRunningSomewhere) == 0
    }

    func startIdleInput(_ route: BluetoothMicRoute) -> Bool {
        let input = route.input
        // Restrict this to the split, single-stream layout. The fixed-size
        // CoreAudio usage struct has room for exactly one stream flag.
        guard idleInput == nil, stereoReady(route),
              streamCount(input, scope: kAudioDevicePropertyScopeInput) == 1,
              streamCount(input, scope: kAudioDevicePropertyScopeOutput) == 0 else { return false }
        var id: AudioDeviceIOProcID?
        guard AudioDeviceCreateIOProcIDWithBlock(&id, input, nil, { _, _, _, _, _ in }) == noErr,
              let id else { return false }
        var usage = AudioHardwareIOProcStreamUsage(
            mIOProc: unsafeBitCast(id, to: UnsafeMutableRawPointer.self), mNumberStreams: 1, mStreamIsOn: 0
        )
        var key = address(kAudioDevicePropertyIOProcStreamUsage, scope: kAudioDevicePropertyScopeInput)
        guard AudioObjectSetPropertyData(input, &key, 0, nil, UInt32(MemoryLayout.size(ofValue: usage)), &usage) == noErr,
              AudioDeviceStart(input, id) == noErr else {
            AudioDeviceDestroyIOProcID(input, id)
            return false
        }
        idleInput = (input, id)
        return true
    }

    func stopIdleInput() {
        guard let (device, id) = idleInput else { return }
        idleInput = nil
        AudioDeviceStop(device, id)
        AudioDeviceDestroyIOProcID(device, id)
    }

    func releaseStereo(_ route: BluetoothMicRoute, cancelPending: Bool) -> Bool {
        guard let output = deviceID(for: route.outputUID) else { return false }
        guard output == route.output else { return true }
        guard let profile = number(output, Self.profile) else { return false }
        // A pending enable may still show the previous A2DP profile. Send an
        // explicit reset in that case, but never write to a handed-off route.
        guard profile == Self.sco || (cancelPending && profile == Self.a2dp) else { return true }

        // Wait for calls and playback. The output can outlive its paired input.
        guard let input = deviceID(for: route.inputUID),
              input == kAudioObjectUnknown || number(input, kAudioDevicePropertyDeviceIsRunningSomewhere) == 0,
              number(output, kAudioDevicePropertyDeviceIsRunningSomewhere) == 0,
              setFormat(output, enabled: false) else { return false }
        // The HAL accepts a request before the profile necessarily changes.
        return number(output, Self.profile) == Self.a2dp
    }
}
