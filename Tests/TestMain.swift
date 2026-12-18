import Foundation

@main
struct FreeFlowTests {
    static func main() async {
        await AppContextServiceTests.run()
        await ContextCaptureTests.run()
        KeychainMigrationTests.run()
        await LLMAPITransportTests.run()
        TemperatureCapabilityCacheTests.run()
        ModelConfigurationTests.run()
        ConfiguredTimeoutTests.run()
        BluetoothMicWarmupTests.run()
        RecordingCaptureTimingTests.run()
        RecordingTimerPreferenceTests.run()
        PipelineHistoryRetryTests.run()
        SetupWindowLayoutTests.run()
        ShortcutCleanupPreferenceTests.run()
        OriginalFieldInsertionPreferenceTests.run()
        ShortcutCoreTests.run()
        SemanticVersionTests.run()
        LLMCooldownManagerTests.run()
        PostProcessingServiceTests.run()
        RealtimeFinalizationAwaiterTests.run()
        await RealtimeTranscriptFallbackTests.run()
        TranscriptionErrorPresentationCoreTests.run()
        TranscriptTextCoreTests.run()
        RecordingOverlayPlacementTests.run()
        CaretAnchorReaderTests.run()
        AppTextInsertionCoreTests.run()
        AppTextInsertionDispatchTests.run()
        LazyAccessibilityActivationCoreTests.run()
        await TranscriptionServiceTests.run()
        await APIConfigurationDraftTests.run()
        WaveformAmplitudeTests.run()
        print("FreeFlowTests passed")
    }
}
