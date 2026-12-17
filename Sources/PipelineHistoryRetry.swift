import Foundation

/// A retry may finish after its run was removed. Publish only after the store
/// confirms the update, and leave unrelated menu errors alone.
enum PipelineHistoryRetry {
    static let emptyMessage = "No text was recovered. You can retry this recording again."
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
            case .removed:
                break
            case .saved(let text):
                if errorMessage == emptyMessage || errorMessage == saveFailureMessage {
                    errorMessage = nil
                }
                publish(text)
            }
        } catch {
            errorMessage = saveFailureMessage
        }
    }
}
