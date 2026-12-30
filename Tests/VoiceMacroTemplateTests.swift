import Foundation

enum VoiceMacroTemplateTests {
    static func run() {
        testPayloadWithoutPlaceholderIsUnchangedAndClipboardIsNotRead()
        testPlaceholderIsReplacedWithClipboardText()
        testEveryPlaceholderIsReplacedCaseInsensitively()
        testMissingClipboardTextExpandsToEmpty()
        testClipboardTextIsInsertedLiterally()
        testInsertionPreservesClipboardWhitespace()
        testInsertionOfClipboardOnlyMacroWithNoTextIsEmpty()
        testInsertionWithTextAroundAnEmptyClipboardIsEmpty()
        testMacroWithoutPlaceholderIsNotAClipboardExpansion()
    }

    private static func testInsertionWithTextAroundAnEmptyClipboardIsEmpty() {
        // Half a prompt with nothing to act on must not be pasted or submitted.
        for clipboard in [nil, "", " \n\t"] as [String?] {
            var clipboardReads = 0
            let insertion = VoiceMacroTemplate.insertion(for: "Please debug: {{clipboard}} Thanks.") {
                clipboardReads += 1
                return clipboard
            }
            TestSupport.expectEqual(insertion.text, "")
            TestSupport.expectEqual(insertion.isEmptyClipboardExpansion, true)
            TestSupport.expectEqual(clipboardReads, 1)
        }
    }

    private static func testInsertionPreservesClipboardWhitespace() {
        let insertion = VoiceMacroTemplate.insertion(for: "{{clipboard}}") { "    indented();\n" }
        TestSupport.expectEqual(insertion.text, "    indented();\n")
        TestSupport.expectEqual(insertion.isClipboardExpansion, true)
        TestSupport.expectEqual(insertion.isEmptyClipboardExpansion, false)
    }

    private static func testInsertionOfClipboardOnlyMacroWithNoTextIsEmpty() {
        for clipboard in [nil, "", " \n\t"] as [String?] {
            let insertion = VoiceMacroTemplate.insertion(for: "{{clipboard}}") { clipboard }
            TestSupport.expectEqual(insertion.text, "")
            TestSupport.expectEqual(insertion.isEmptyClipboardExpansion, true)
        }
    }

    private static func testMacroWithoutPlaceholderIsNotAClipboardExpansion() {
        // Includes a blank macro, which must keep the Enter-only behavior.
        for payload in ["Synthetic static text", ""] {
            let insertion = VoiceMacroTemplate.insertion(for: payload) { "unused" }
            TestSupport.expectEqual(insertion.text, payload)
            TestSupport.expectEqual(insertion.isClipboardExpansion, false)
            TestSupport.expectEqual(insertion.isEmptyClipboardExpansion, false)
        }
    }

    private static func testPayloadWithoutPlaceholderIsUnchangedAndClipboardIsNotRead() {
        var clipboardReads = 0
        let expanded = VoiceMacroTemplate.expand("Synthetic static macro {{clip}}") {
            clipboardReads += 1
            return "unused"
        }
        TestSupport.expectEqual(expanded, "Synthetic static macro {{clip}}")
        TestSupport.expectEqual(clipboardReads, 0)
    }

    private static func testPlaceholderIsReplacedWithClipboardText() {
        let expanded = VoiceMacroTemplate.expand(
            "Please debug the following:\n\n{{clipboard}}"
        ) { "Synthetic error message" }
        TestSupport.expectEqual(expanded, "Please debug the following:\n\nSynthetic error message")
    }

    private static func testEveryPlaceholderIsReplacedCaseInsensitively() {
        var clipboardReads = 0
        let expanded = VoiceMacroTemplate.expand("A {{clipboard}} B {{Clipboard}} C {{CLIPBOARD}}") {
            clipboardReads += 1
            return "x"
        }
        TestSupport.expectEqual(expanded, "A x B x C x")
        TestSupport.expectEqual(clipboardReads, 1)
    }

    private static func testMissingClipboardTextExpandsToEmpty() {
        TestSupport.expectEqual(
            VoiceMacroTemplate.expand("Before {{clipboard}} after") { nil },
            "Before  after"
        )
    }

    private static func testClipboardTextIsInsertedLiterally() {
        // Clipboard text that looks like a placeholder or a regex template
        // must not be expanded again.
        TestSupport.expectEqual(
            VoiceMacroTemplate.expand("[{{clipboard}}]") { "{{clipboard}} $0 \\1" },
            "[{{clipboard}} $0 \\1]"
        )
    }
}
