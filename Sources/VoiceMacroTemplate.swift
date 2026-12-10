import Foundation

/// Expands placeholders in Voice Macro text at insertion time.
///
/// Expansion happens only on the text that is about to be pasted. Pipeline
/// history keeps the unexpanded macro text, so clipboard contents are never
/// persisted, logged, or sent to a transcription or post-processing model.
enum VoiceMacroTemplate {
    static let clipboardPlaceholder = "{{clipboard}}"

    static func containsClipboardPlaceholder(_ payload: String) -> Bool {
        payload.range(of: clipboardPlaceholder, options: .caseInsensitive) != nil
    }

    /// Replaces every `{{clipboard}}` (case-insensitive) with the clipboard
    /// text. The clipboard is read only when the payload contains the
    /// placeholder; a missing or non-text clipboard expands to an empty string.
    static func expand(_ payload: String, clipboardText: () -> String?) -> String {
        guard containsClipboardPlaceholder(payload) else { return payload }
        return payload.replacingOccurrences(
            of: clipboardPlaceholder,
            with: clipboardText() ?? "",
            options: .caseInsensitive
        )
    }

    /// Expands the macro for insertion. Clipboard text keeps its own leading
    /// and trailing whitespace (indented code, trailing newlines). A result that
    /// is only whitespace is returned as "", so the caller inserts nothing.
    static func expandForInsertion(_ payload: String, clipboardText: () -> String?) -> String {
        let expanded = expand(payload, clipboardText: clipboardText)
        return expanded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : expanded
    }
}
