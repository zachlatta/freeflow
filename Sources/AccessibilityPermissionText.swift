import Foundation

/// Names the System Settings page that holds the Accessibility permission.
/// macOS 27.0 renamed the page, and 27.3 renamed it again and replaced the
/// per-app switch with a list. The `Privacy_Accessibility` link still opens it.
struct AccessibilityPermissionText {
    static let current = AccessibilityPermissionText(
        osVersion: ProcessInfo.processInfo.operatingSystemVersion
    )

    let pageName: String
    /// For the menu bar and status text, where the newer page names do not fit.
    let shortName: String
    private let usesAppList: Bool

    init(osVersion: OperatingSystemVersion) {
        let version = (osVersion.majorVersion, osVersion.minorVersion)
        usesAppList = version >= (27, 3)
        if usesAppList {
            pageName = "System & App Protection Override"
        } else if version >= (27, 0) {
            pageName = "Device Control and Data Access"
        } else {
            pageName = "Accessibility"
        }
        shortName = version >= (27, 0) ? "Permission" : pageName
    }

    /// Steps for the page's app list, or nil when the page only needs a switch turned on.
    func listSteps(appName: String) -> String? {
        guard usesAppList else { return nil }
        return "Click +, pick \(appName), then choose Override System Protections. "
            + "With Choose Apps, keyboard shortcuts may not work."
    }

    func instructions(appName: String) -> String {
        let page = "Go to System Settings > Privacy & Security > \(pageName)"
        guard let steps = listSteps(appName: appName) else { return "\(page) and enable \(appName)." }
        return "\(page). \(steps)"
    }
}
