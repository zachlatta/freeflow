import Foundation

enum AccessibilityPermissionTextTests {
    static func run() {
        testPageNameFollowsTheSystemVersion()
        testSwitchInstructionsBeforeMacOS27Point3()
        testListInstructionsFromMacOS27Point3()
        testShortLabelsNameThePageOnlyWhenItFits()
    }

    private static func testPageNameFollowsTheSystemVersion() {
        for (major, minor, expected) in [
            (13, 0, "Accessibility"), (26, 5, "Accessibility"),
            (27, 0, "Device Control and Data Access"), (27, 2, "Device Control and Data Access"),
            (27, 3, "System & App Protection Override"), (28, 0, "System & App Protection Override")
        ] {
            TestSupport.expectEqual(text(major, minor).pageName, expected)
        }
    }

    private static func testSwitchInstructionsBeforeMacOS27Point3() {
        TestSupport.expectEqual(
            text(26, 0).instructions(appName: "Synthetic"),
            "Go to System Settings > Privacy & Security > Accessibility and enable Synthetic."
        )
        TestSupport.expectEqual(
            text(27, 2).instructions(appName: "Synthetic"),
            "Go to System Settings > Privacy & Security > Device Control and Data Access and enable Synthetic."
        )
        TestSupport.expectEqual(text(27, 2).listSteps(appName: "Synthetic"), nil)
    }

    private static func testListInstructionsFromMacOS27Point3() {
        let steps = "Click +, pick Synthetic, then choose Override System Protections. "
            + "With Choose Apps, keyboard shortcuts may not work."
        TestSupport.expectEqual(text(27, 3).listSteps(appName: "Synthetic"), steps)
        TestSupport.expectEqual(
            text(27, 3).instructions(appName: "Synthetic"),
            "Go to System Settings > Privacy & Security > System & App Protection Override. \(steps)"
        )
    }

    private static func testShortLabelsNameThePageOnlyWhenItFits() {
        TestSupport.expectEqual(text(26, 0).shortName, "Accessibility")
        TestSupport.expectEqual(text(27, 0).shortName, "Permission")
        TestSupport.expectEqual(text(27, 3).shortName, "Permission")
    }

    private static func text(_ major: Int, _ minor: Int) -> AccessibilityPermissionText {
        AccessibilityPermissionText(
            osVersion: OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
        )
    }
}
