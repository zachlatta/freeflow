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

        var errorMessage: String?
        var lastTranscript = "Previous"
        var publications: [String] = []
        func finish(
            _ text: String = "Synthetic result", clipboard: String? = nil,
            _ commit: () throws -> PipelineHistoryStore.RetryResult
        ) {
            let insertion = VoiceMacroTemplate.insertion(for: text) { clipboard }
            PipelineHistoryRetry.finish(insertion, commit: commit, errorMessage: &errorMessage) { published in
                lastTranscript = published.text
                publications.append(published.text)
            }
        }

        do {
            let original = item("", status: "Error: unavailable")
            _ = try store.append(original, maxCount: 1)
            for empty in ["", "  \n"] {
                finish { try store.commitRetry(item(empty)) }
                TestSupport.expectEqual(errorMessage, PipelineHistoryRetry.emptyMessage)
                TestSupport.expectEqual(lastTranscript, "Previous")
                TestSupport.expect(publications.isEmpty, "Empty results must not publish")
                let row = store.loadAllHistory().first
                TestSupport.expectEqual(row?.postProcessingStatus, original.postProcessingStatus)
                TestSupport.expectEqual(row?.audioFileName, original.audioFileName)
            }
            let macro = "Please debug: {{clipboard}}"
            for clipboard in [nil, " \n"] as [String?] {
                finish(macro, clipboard: clipboard) { try store.commitRetry(item(macro)) }
                TestSupport.expectEqual(errorMessage, PipelineHistoryRetry.emptyClipboardMessage)
                TestSupport.expectEqual(lastTranscript, "Previous")
                TestSupport.expect(publications.isEmpty, "A macro with no clipboard text must not publish")
                TestSupport.expectEqual(
                    store.loadAllHistory().first?.postProcessingStatus, original.postProcessingStatus
                )
            }

            finish(macro, clipboard: "Synthetic error") { try store.commitRetry(item(macro)) }
            TestSupport.expect(errorMessage == nil, "Recovering a macro must clear the clipboard error")
            TestSupport.expectEqual(publications, ["Please debug: Synthetic error"])
            TestSupport.expectEqual(store.loadAllHistory().first?.postProcessedTranscript, macro)
            publications.removeAll()

            finish { try store.commitRetry(item("Synthetic result")) }
            TestSupport.expect(errorMessage == nil, "Successful recovery must clear the retry error")
            TestSupport.expectEqual(lastTranscript, "Synthetic result")
            TestSupport.expectEqual(publications, ["Synthetic result"])
            TestSupport.expectEqual(store.loadAllHistory().first?.postProcessingStatus, "Done")

            finish { throw CocoaError(.fileWriteUnknown) }
            TestSupport.expectEqual(errorMessage, PipelineHistoryRetry.saveFailureMessage)
            TestSupport.expectEqual(lastTranscript, "Synthetic result")
            TestSupport.expectEqual(publications, ["Synthetic result"])

            _ = try store.delete(id: id)
            finish { try store.commitRetry(item("Late result")) }
            TestSupport.expectEqual(lastTranscript, "Synthetic result")
            TestSupport.expectEqual(publications, ["Synthetic result"])
            TestSupport.expect(store.loadAllHistory().isEmpty, "A late retry must not recreate its run")

            errorMessage = "Other problem"
            finish("Another result") { .saved("Another result") }
            TestSupport.expectEqual(errorMessage, "Other problem")
            TestSupport.expectEqual(publications, ["Synthetic result", "Another result"])
        } catch {
            TestSupport.expect(false, "Synthetic history retry failed")
        }
    }
}
