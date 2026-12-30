import Foundation

/// A retry may finish after its run was removed. Publish only after the store
/// confirms the update, and leave unrelated menu errors alone.
enum PipelineHistoryRetry {
    static let emptyMessage = "No text was recovered. You can retry this recording again."
    static let emptyClipboardMessage = "Clipboard has no text. Copy some text, then retry this recording again."
    static let saveFailureMessage = "Unable to save the retry result. You can retry this recording again."

    static func finish(
        commit: () throws -> PipelineHistoryStore.RetryResult,
        errorMessage: inout String?,
        publish: (String) -> Void
    ) {
        do {
            switch try commit() {
            case .noText:
                errorMessage = emptyMessage
            case .emptyClipboard:
                errorMessage = emptyClipboardMessage
            case .removed:
                break
            case .saved(let text):
                if [emptyMessage, emptyClipboardMessage, saveFailureMessage].contains(errorMessage) {
                    errorMessage = nil
                }
                publish(text)
            }
        } catch {
            errorMessage = saveFailureMessage
        }
    }
}
