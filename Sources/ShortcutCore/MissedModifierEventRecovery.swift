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
    /// Families that were held when monitoring started without a known side.
    /// Their transitions are ambiguous until the whole family is released,
    /// except for keys of the family that are known to be down.
    private(set) var unsyncedModifiers: ShortcutModifiers = []

    /// Seeds the held state when monitoring starts, because flagsChanged
    /// events never report keys that were already down.
    ///
    /// Fn is never seeded. macOS also sets the function flag while an arrow,
    /// F-key, or navigation key is held, so the flag is no evidence that Fn
    /// is down. A false Fn seed would turn the next missed Fn press into a
    /// release. An Fn key that really was held reports only its release.
    ///
    /// - Parameters:
    ///   - pressedKeyCodes: Side-specific modifier keys known to be down.
    ///   - activeModifiers: The device-independent modifiers active now.
    mutating func seed(pressedKeyCodes: Set<UInt16>, activeModifiers: ShortcutModifiers) {
        reset()
        let activeModifiers = activeModifiers.subtracting(.function)
        var knownModifiers: ShortcutModifiers = []
        for keyCode in pressedKeyCodes {
            guard ShortcutBinding.modifierKeyCodes.contains(keyCode),
                  let modifier = ShortcutBinding.modifier(forKeyCode: keyCode),
                  activeModifiers.contains(modifier) else {
                continue
            }
            pressedModifierKeyCodes.insert(keyCode)
            knownModifiers.insert(modifier)
        }
        for keyCode in ShortcutBinding.modifierKeyCodes {
            guard let modifier = ShortcutBinding.modifier(forKeyCode: keyCode),
                  activeModifiers.contains(modifier),
                  !knownModifiers.contains(modifier) else {
                continue
            }
            unsyncedModifiers.insert(modifier)
        }
    }

    /// Records a modifier change the event tap handled.
    ///
    /// - Parameter activeModifiers: The device-independent modifiers active
    ///   after the event, when known. A released family ends its unsynced
    ///   state.
    mutating func recordTapModifierChange(
        timestamp: UInt64,
        keyCode: UInt16,
        isDown: Bool,
        activeModifiers: ShortcutModifiers? = nil
    ) {
        guard ShortcutBinding.modifierKeyCodes.contains(keyCode) else { return }
        tapSeenEvents.append(SeenEvent(timestamp: timestamp, keyCode: keyCode))
        if tapSeenEvents.count > Self.seenEventCapacity {
            tapSeenEvents.removeFirst(tapSeenEvents.count - Self.seenEventCapacity)
        }
        updatePressedState(keyCode: keyCode, isDown: isDown)

        if let activeModifiers = activeModifiers,
           let modifier = ShortcutBinding.modifier(forKeyCode: keyCode),
           unsyncedModifiers.contains(modifier),
           !activeModifiers.contains(modifier) {
            markFamilyReleased(modifier)
        }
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
            // The tap already reported this change. A released family still
            // ends the unsynced state, so later missed presses are reported.
            if unsyncedModifiers.contains(modifier), !activeModifiers.contains(modifier) {
                markFamilyReleased(modifier)
            }
            return nil
        }

        if unsyncedModifiers.contains(modifier) {
            // A key of this family was held before monitoring started and its
            // side is unknown, so a change could be a press or a release.
            if !activeModifiers.contains(modifier) {
                // The whole family is up, so report this key up.
                markFamilyReleased(modifier)
                return .modifierChanged(keyCode: keyCode, isDown: false)
            }
            // A key known to be down, for example one the tap saw go down,
            // can only be released, even while the key held at start keeps
            // the family flag set.
            if pressedModifierKeyCodes.contains(keyCode) {
                pressedModifierKeyCodes.remove(keyCode)
                return .modifierChanged(keyCode: keyCode, isDown: false)
            }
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
        unsyncedModifiers = []
    }

    private mutating func markFamilyReleased(_ modifier: ShortcutModifiers) {
        unsyncedModifiers.remove(modifier)
        pressedModifierKeyCodes = pressedModifierKeyCodes.filter {
            ShortcutBinding.modifier(forKeyCode: $0) != modifier
        }
    }

    private mutating func updatePressedState(keyCode: UInt16, isDown: Bool) {
        if isDown {
            pressedModifierKeyCodes.insert(keyCode)
        } else {
            pressedModifierKeyCodes.remove(keyCode)
        }
    }
}
