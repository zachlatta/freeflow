import Foundation

enum PipelineHistoryRetryTests {
    static func run() {
        let store = PipelineHistoryStore(inMemory: true)
        let id = UUID()
        func item(_ text: String, status: String = "Done") -> PipelineHistoryItem {
            PipelineHistoryItem(
                id: id, timestamp: Date(timeIntervalSince1970: 1),
                rawTranscript: text, postProcessedTranscript: text, postProcessingPrompt: nil,
                contextSummary: "", contextScreenshotDataURL: nil, contextScreenshotStatus: "",
                postProcessingStatus: status, debugStatus: "", customVocabulary: "",
                audioFileName: "synthetic.wav"
            )
        }

        do {
            let original = item("", status: "Error: unavailable")
            _ = try store.append(original, maxCount: 1)
            for empty in ["", "  \n"] {
                let result = try store.commitRetry(item(empty))
                TestSupport.expectEqual(result, .noText)
                let row = store.loadAllHistory().first
                TestSupport.expectEqual(row?.postProcessingStatus, original.postProcessingStatus)
                TestSupport.expectEqual(row?.audioFileName, original.audioFileName)
            }
            let saved = try store.commitRetry(item("Synthetic result"))
            TestSupport.expectEqual(saved, .saved("Synthetic result"))
            TestSupport.expectEqual(store.loadAllHistory().first?.postProcessingStatus, "Done")

            _ = try store.delete(id: id)
            let late = try store.commitRetry(item("Late result"))
            TestSupport.expectEqual(late, .removed)
            TestSupport.expect(store.loadAllHistory().isEmpty, "A late retry must not recreate its run")
        } catch {
            TestSupport.expect(false, "Synthetic history retry failed")
        }
    }
}
