import AppKit
import ApplicationServices
import Foundation
import os

/// Invalidated on the main thread. Never hold the lock across an AX call.
final class LazyAccessibilityRequest: Sendable {
    private let cancelled = OSAllocatedUnfairLock(initialState: false)

    func cancel() { cancelled.withLock { $0 = true } }

    func allowsWrite(isTrusted: Bool, isCurrentTarget: Bool) -> Bool {
        isTrusted && isCurrentTarget && !cancelled.withLock { $0 }
    }
}

/// Chromium and Electron build their accessibility trees only after a client opts in. Until then,
/// AXSelectedText reads fail and Edit Mode falls back to dictation (issue #237).
enum LazyAccessibilityActivationCore {
    static let electronAttribute = "AXManualAccessibility"
    static let chromiumBrowserAttribute = "AXEnhancedUserInterface"

    /// AXEnhancedUserInterface can disturb window managers, so it is limited to these browsers.
    /// Each entry also matches its channel variants, such as `com.google.Chrome.canary`.
    static let chromiumBrowserBundleIdentifiers = [
        "com.google.Chrome",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "com.vivaldi.Vivaldi",
        "org.chromium.Chromium",
        "company.thebrowser.Browser",
        "com.operasoftware.Opera"
    ]

    static func isChromiumBrowser(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return chromiumBrowserBundleIdentifiers.contains { known in
            bundleIdentifier == known || bundleIdentifier.hasPrefix(known + ".")
        }
    }

    /// Returns the opt-in attributes to set, in order. `isElectronApp` is consulted only when needed.
    static func attributes(bundleIdentifier: String?, isElectronApp: () -> Bool) -> [String] {
        if isChromiumBrowser(bundleIdentifier: bundleIdentifier) {
            return [electronAttribute, chromiumBrowserAttribute]
        }
        return isElectronApp() ? [electronAttribute] : []
    }

    /// Sets each attribute independently so one failure cannot skip the other. Nothing is cached:
    /// re-applying on each activation is idempotent and avoids trusting a reused process ID.
    @discardableResult
    static func activate(
        bundleIdentifier: String?,
        isElectronApp: () -> Bool,
        canWrite: () -> Bool = { true },
        setTrue: (String) -> Bool
    ) -> [(attribute: String, succeeded: Bool)] {
        var results: [(attribute: String, succeeded: Bool)] = []
        for attribute in attributes(bundleIdentifier: bundleIdentifier, isElectronApp: isElectronApp) {
            guard canWrite() else { break }
            results.append((attribute, setTrue(attribute)))
        }
        return results
    }

    /// VS Code can acknowledge the first opt-in but still expose an empty selection.
    /// A second request after the editor has initialized lets subsequent selections through.
    static func prepare(
        bundleIdentifier: String?,
        activate: @escaping @Sendable () -> Void,
        schedule: (TimeInterval, @escaping @Sendable () -> Void) -> Void
    ) {
        activate()
        if bundleIdentifier == "com.microsoft.VSCode" {
            schedule(2.5, activate)
        }
    }

    static func isElectronBundle(at bundleURL: URL?, fileExists: (String) -> Bool) -> Bool {
        guard let bundleURL else { return false }
        let framework = bundleURL
            .appendingPathComponent("Contents/Frameworks/Electron Framework.framework", isDirectory: true)
        return fileExists(framework.path)
    }
}

enum LazyAccessibilityActivation {
    static func prepare(
        app: NSRunningApplication, processIdentifier: pid_t, request: LazyAccessibilityRequest, queue: DispatchQueue
    ) {
        queue.async {
            LazyAccessibilityActivationCore.prepare(
                bundleIdentifier: app.bundleIdentifier,
                activate: { activate(app: app, processIdentifier: processIdentifier, request: request) },
                schedule: { delay, work in queue.asyncAfter(deadline: .now() + delay, execute: work) }
            )
        }
    }

    /// Check trust, focus and cancellation again on every attempt, including the delayed one.
    private static func activate(app: NSRunningApplication, processIdentifier: pid_t, request: LazyAccessibilityRequest) {
        func canWrite() -> Bool {
            // Compare running applications, not just PIDs or bundle IDs, across relaunches.
            request.allowsWrite(
                isTrusted: AXIsProcessTrusted(),
                isCurrentTarget: app.isActive && !app.isTerminated
                    && NSRunningApplication(processIdentifier: processIdentifier) == app
            )
        }
        guard canWrite() else { return }
        let appElement = AXUIElementCreateApplication(processIdentifier)
        LazyAccessibilityActivationCore.activate(
            bundleIdentifier: app.bundleIdentifier,
            isElectronApp: {
                LazyAccessibilityActivationCore.isElectronBundle(at: app.bundleURL) {
                    FileManager.default.fileExists(atPath: $0)
                }
            },
            canWrite: canWrite,
            setTrue: { attribute in
                AXUIElementSetAttributeValue(appElement, attribute as CFString, kCFBooleanTrue) == .success
            }
        )
    }
}
