import Foundation

/// Recovers modifier key changes that the global shortcut event tap never saw.
///
/// On macOS 27.3, an app limited with "Choose Apps" under System & App
/// Protection Override still reports Accessibility access and can create its
/// event tap, but the tap may receive no keyboard events. A flagsChanged event
/// monitor still sees modifier changes. Its events carry no left/right device
/// flags, so the side-specific state is tracked here.
///
/// An active event tap handles an event before the event reaches any app, so
/// the tap has already recorded every event it saw when the monitored copy
/// arrives. Monitored copies of recorded events are dropped, which keeps the
/// tap as the only source while it works.
struct MissedModifierEventRecovery {
    private struct SeenEvent: Equatable {
        let timestamp: UInt64
        let keyCode: UInt16
    }

    private static let seenEventCapacity = 64

    private var tapSeenEvents: [SeenEvent] = []
    private(set) var pressedModifierKeyCodes: Set<UInt16> = []

    mutating func recordTapModifierChange(timestamp: UInt64, keyCode: UInt16, isDown: Bool) {
        guard ShortcutBinding.modifierKeyCodes.contains(keyCode) else { return }
        tapSeenEvents.append(SeenEvent(timestamp: timestamp, keyCode: keyCode))
        if tapSeenEvents.count > Self.seenEventCapacity {
            tapSeenEvents.removeFirst(tapSeenEvents.count - Self.seenEventCapacity)
        }
        updatePressedState(keyCode: keyCode, isDown: isDown)
    }

    /// Returns the modifier change for a monitored flagsChanged event, or nil
    /// when the event tap already handled the same event.
    ///
    /// - Parameter activeModifiers: The device-independent modifiers active
    ///   after the event, as reported by the monitored event.
    mutating func modifierChangeForMonitoredEvent(
        timestamp: UInt64,
        keyCode: UInt16,
        activeModifiers: ShortcutModifiers
    ) -> ShortcutInputEvent? {
        guard ShortcutBinding.modifierKeyCodes.contains(keyCode),
              let modifier = ShortcutBinding.modifier(forKeyCode: keyCode) else {
            return nil
        }

        let event = SeenEvent(timestamp: timestamp, keyCode: keyCode)
        if let index = tapSeenEvents.firstIndex(of: event) {
            tapSeenEvents.remove(at: index)
            return nil
        }

        // Without device flags, a set family flag means this key went down,
        // unless this key was already down and the other side is still held.
        let isDown = activeModifiers.contains(modifier)
            && !pressedModifierKeyCodes.contains(keyCode)
        updatePressedState(keyCode: keyCode, isDown: isDown)
        return .modifierChanged(keyCode: keyCode, isDown: isDown)
    }

    mutating func reset() {
        tapSeenEvents.removeAll()
        pressedModifierKeyCodes.removeAll()
    }

    private mutating func updatePressedState(keyCode: UInt16, isDown: Bool) {
        if isDown {
            pressedModifierKeyCodes.insert(keyCode)
        } else {
            pressedModifierKeyCodes.remove(keyCode)
        }
    }
}
