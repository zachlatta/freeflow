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
    }

    private static func testInsertionPreservesClipboardWhitespace() {
        TestSupport.expectEqual(
            VoiceMacroTemplate.expandForInsertion("{{clipboard}}") { "    indented();\n" },
            "    indented();\n"
        )
        TestSupport.expectEqual(
            VoiceMacroTemplate.expandForInsertion("Synthetic static text") { "unused" },
            "Synthetic static text"
        )
    }

    private static func testInsertionOfClipboardOnlyMacroWithNoTextIsEmpty() {
        TestSupport.expectEqual(VoiceMacroTemplate.expandForInsertion("{{clipboard}}") { nil }, "")
        TestSupport.expectEqual(VoiceMacroTemplate.expandForInsertion("{{clipboard}}") { "" }, "")
        TestSupport.expectEqual(VoiceMacroTemplate.expandForInsertion(" {{clipboard}} ") { " \n\t" }, "")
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
