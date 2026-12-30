import Foundation

enum TranscriptTextCoreTests {
    static func run() {
        testJSONTranscriptParsing()
        testNonTranscriptJSONFallsBackToUTF8()
        testInvalidTranscriptResponses()
        testHighConfidenceHallucinationsAreSuppressed()
        testPossibleRealSpeechIsPreserved()
        testSubtitleCreditMatcherRecognizesKnownCredits()
        testSubtitleCreditMatcherRejectsLegitimateDictation()
        testSubtitleCreditHallucinationsAreSuppressed()
        testSubtitleCreditsArePreservedWithoutNoSpeechEvidence()
        testMixedSpeechKeepsEntireTranscript()
        testEverySegmentNeedsValidNoSpeechEvidence()
        testPostProcessedTranscriptSanitization()
        testModeSpecificSanitization()
        testEmptyCleanupIsDistrustedForSubstantiveSpeech()
        testInstructionExecutionGuard()
        testDroppedPassageGuard()
        testPromptEchoGuard()
    }

    private static func testPromptEchoGuard() {
        let passage = "Synthetic context contains twelve distinct words about an invented terminal task today."
        TestSupport.expect(TranscriptOutputSanitizer.echoesPrompt(
            output: "Answer: " + passage.uppercased().replacingOccurrences(of: " ", with: "\n"),
            rawTranscript: "please check the build", promptParts: [passage]
        ), "Copied context with case and whitespace changes must be rejected")
        TestSupport.expect(!TranscriptOutputSanitizer.echoesPrompt(
            output: passage, rawTranscript: passage, promptParts: [passage]
        ), "Actually dictated prompt-like prose must be preserved")
        TestSupport.expect(!TranscriptOutputSanitizer.echoesPrompt(
            output: "Please check the build.", rawTranscript: "please check the build", promptParts: [passage]
        ), "Ordinary cleanup must remain allowed")
        TestSupport.expect(!TranscriptOutputSanitizer.echoesPrompt(
            output: "Synthetic context", rawTranscript: "synthetic context", promptParts: ["Synthetic context"]
        ), "Short shared vocabulary must not trigger rejection")
    }

    private static func testJSONTranscriptParsing() {
        let data = jsonData(["text": "Synthetic transcript."])
        TestSupport.expectEqual(
            try? TranscriptionResponseParser.parse(data),
            "Synthetic transcript."
        )

        let emptyData = jsonData(["text": ""])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(emptyData), "")
    }

    private static func testNonTranscriptJSONFallsBackToUTF8() {
        let data = Data("{\n  \"synthetic\": \"fallback\"\n}".utf8)
        TestSupport.expectEqual(
            try? TranscriptionResponseParser.parse(data),
            "{   \"synthetic\": \"fallback\" }"
        )
    }

    private static func testInvalidTranscriptResponses() {
        expectInvalidResponse(Data())
        expectInvalidResponse(Data(" \n\t ".utf8))
        expectInvalidResponse(Data("{malformed synthetic JSON".utf8))
        expectInvalidResponse(Data([0xFF, 0xFE]))
    }

    private static func testHighConfidenceHallucinationsAreSuppressed() {
        let atThreshold = jsonData([
            "text": "Thank you.",
            "segments": [["no_speech_prob": 0.1]]
        ])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(atThreshold), "")

        let normalizedPhrase = jsonData([
            "text": "  THANK YOU FOR WATCHING!!!  ",
            "segments": [["no_speech_prob": 0.9]]
        ])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(normalizedPhrase), "")
    }

    private static func testPossibleRealSpeechIsPreserved() {
        let lowProbability = jsonData([
            "text": "Thank you.",
            "segments": [["no_speech_prob": 0.099]]
        ])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(lowProbability), "Thank you.")

        let missingMetadata = jsonData(["text": "Thank you."])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(missingMetadata), "Thank you.")

        let missingProbability = jsonData([
            "text": "Thank you.",
            "segments": [["synthetic": true]]
        ])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(missingProbability), "Thank you.")

        let unrelatedSpeech = jsonData([
            "text": "Synthetic project update.",
            "segments": [["no_speech_prob": 0.95]]
        ])
        TestSupport.expectEqual(
            try? TranscriptionResponseParser.parse(unrelatedSpeech),
            "Synthetic project update."
        )
    }

    private static func testSubtitleCreditMatcherRecognizesKnownCredits() {
        let credits = [
            "Subtitles by the Amara.org community",
            "subtitles BY the amara.org Community!",
            "  Subtitles by the Amara.org community.  ",
            "Untertitel im Auftrag des ZDF, 2017",
            "Untertitel im Auftrag des ZDF für funk, 2017",
            "UNTERTITEL IM AUFTRAG DES ZDF FUR FUNK",
            "Untertitelung des ZDF, 2020",
            "Untertitel der Amara.org-Community",
            "Sous-titres réalisés par la communauté d'Amara.org",
            "Sous-titres realises para la communaute d’Amara.org",
            "Sous-titrage Société Radio-Canada",
            "Subtítulos realizados por la comunidad de Amara.org",
            "Subtitulos por la comunidad de Amara.org",
            "Sottotitoli creati dalla comunità Amara.org",
            "Sottotitoli e revisione a cura di QTSS",
            "Legendas pela comunidade Amara.org",
            "Ondertitels ingediend door de Amara.org gemeenschap",
            "Napisy stworzone przez społeczność Amara.org",
            "Undertekster av Ai-Media",
            "Altyazı M.K.",
            "Субтитры сделал DimaTorzok",
            "Субтитры создавал DimaTorzok.",
            "字幕by索兰娅",
            "字幕由Amara.org社区提供",
            "ترجمة نانسي قنقر"
        ]
        for credit in credits {
            TestSupport.expect(
                SubtitleCreditMatcher.isSubtitleCredit(credit),
                "Expected subtitle credit to match: \(credit)"
            )
        }
    }

    private static func testSubtitleCreditMatcherRejectsLegitimateDictation() {
        let dictation = [
            "",
            "   ",
            "Subtitles",
            "Add subtitles by tomorrow",
            "Subtitles by Friday",
            "Subtitles by the Amara.org community are great",
            "Can you add subtitles by the Amara.org community deadline?",
            "I volunteer with the Amara.org community",
            "Amara.org",
            "Check the subtitles on the synthetic launch video.",
            "Untertitel bitte bis morgen hinzufügen",
            "Untertitel im Auftrag des Kunden",
            "Untertitel im Auftrag des ZDF sind fertig",
            "Sous-titres pour la vidéo de demain",
            "Subtítulos para el video sintético",
            "Sottotitoli per la riunione",
            "Legendas para o vídeo",
            "Napisy do filmu",
            "Undertekster til videoen",
            "Субтитры для видео",
            "字幕",
            "Thanks to the credits team",
            "Untertitel im Auftrag des ZDF 17",
            "Untertitel im Auftrag des ZDF 3017",
            "Subtitles by the Amara.org community 2017 edition"
        ]
        for text in dictation {
            TestSupport.expect(
                !SubtitleCreditMatcher.isSubtitleCredit(text),
                "Expected legitimate dictation not to match: \(text)"
            )
        }
    }

    private static func testSubtitleCreditHallucinationsAreSuppressed() {
        for credit in [
            "Subtitles by the Amara.org community",
            "Untertitel im Auftrag des ZDF, 2021",
            "Sous-titres réalisés para la communauté d'Amara.org",
            "Субтитры сделал DimaTorzok"
        ] {
            let data = jsonData([
                "text": credit,
                "segments": [["text": credit, "no_speech_prob": 0.6]]
            ])
            TestSupport.expectEqual(try? TranscriptionResponseParser.parse(data), "")
        }

        let atThreshold = jsonData([
            "text": "Undertekster av Ai-Media",
            "segments": [["no_speech_prob": 0.1]]
        ])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(atThreshold), "")
    }

    private static func testSubtitleCreditsArePreservedWithoutNoSpeechEvidence() {
        let credit = "Subtitles by the Amara.org community"

        let lowProbability = jsonData([
            "text": credit,
            "segments": [["text": credit, "no_speech_prob": 0.099]]
        ])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(lowProbability), credit)

        let missingMetadata = jsonData(["text": credit])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(missingMetadata), credit)

        let missingProbability = jsonData([
            "text": credit,
            "segments": [["text": credit]]
        ])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(missingProbability), credit)

        let shortRequest = "Add subtitles by tomorrow."
        let shortRequestData = jsonData([
            "text": shortRequest,
            "segments": [["text": shortRequest, "no_speech_prob": 0.9]]
        ])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(shortRequestData), shortRequest)
    }

    private static func testMixedSpeechKeepsEntireTranscript() {
        let credit = "Subtitles by the Amara.org community"
        let examples: [[String]] = [
            [credit, " were great."],
            ["Please verify", " " + credit],
            [" Synthetic project update.", " " + credit + "  "],
            ["Untertitel im Auftrag des ZDF, 2017.", " Synthetischer Bericht."],
            ["Субтитры сделал DimaTorzok", " Синтетический текст.", " Субтитры создавал DimaTorzok"],
            ["Synthetic intro. ", credit, " Synthetic outro."]
        ]
        for parts in examples {
            let text = parts.joined()
            let segments: [[String: Any]] = parts.map { ["text": $0, "no_speech_prob": 0.9] }
            let data = jsonData(["text": text, "segments": segments])
            TestSupport.expectEqual(try? TranscriptionResponseParser.parse(data), text)
        }
    }

    private static func testEverySegmentNeedsValidNoSpeechEvidence() {
        let credit = "Untertitel im Auftrag des ZDF"
        let first: [String: Any] = ["text": "Untertitel", "no_speech_prob": 0.7]
        let rest = " im Auftrag des ZDF"
        let invalid: [Any] = [true, false, "0.8", NSNull(), -1, 0.099, 1.8]
        for value in invalid {
            let single: [String: Any] = ["text": credit, "no_speech_prob": value]
            let second: [String: Any] = ["text": rest, "no_speech_prob": value]
            for segments in [[single], [first, second]] {
                let data = jsonData(["text": credit, "segments": segments])
                TestSupport.expectEqual(try? TranscriptionResponseParser.parse(data), credit)
            }
        }

        let empty = jsonData(["text": credit, "segments": []])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(empty), credit)
        let missing = jsonData(["text": credit, "segments": [first, ["text": rest]]])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(missing), credit)

        // A numeric 1 is valid even though the JSON boolean true is not.
        let second: [String: Any] = ["text": rest, "no_speech_prob": 1]
        let valid = jsonData(["text": credit, "segments": [first, second]])
        TestSupport.expectEqual(try? TranscriptionResponseParser.parse(valid), "")
    }

    private static func testPostProcessedTranscriptSanitization() {
        TestSupport.expectEqual(
            TranscriptOutputSanitizer.postProcessedTranscript("  \"Synthetic output.\" \n"),
            "Synthetic output."
        )
        TestSupport.expectEqual(TranscriptOutputSanitizer.postProcessedTranscript("EMPTY"), "")
        TestSupport.expectEqual(TranscriptOutputSanitizer.postProcessedTranscript("\"EMPTY\""), "")
        TestSupport.expectEqual(TranscriptOutputSanitizer.postProcessedTranscript("empty"), "empty")
        TestSupport.expectEqual(TranscriptOutputSanitizer.postProcessedTranscript("  \n "), "")
    }

    private static func testEmptyCleanupIsDistrustedForSubstantiveSpeech() {
        for shortTranscript in ["", "Um, uh.", "Thanks for watching. Please subscribe.", "えーと，あのー"] {
            TestSupport.expect(
                !TranscriptOutputSanitizer.shouldDistrustEmptyCleanup(rawTranscript: shortTranscript),
                "EMPTY should stay trusted for short filler or hallucinations: \(shortTranscript)"
            )
        }
        let longEnglish = String(repeating: "Synthetic dictation sentence about a plan. ", count: 3)
        let longJapanese = String(repeating: "これは合成した長い口述のテキストです", count: 4)
        for longTranscript in [longEnglish, longJapanese] {
            TestSupport.expect(
                TranscriptOutputSanitizer.shouldDistrustEmptyCleanup(rawTranscript: longTranscript),
                "EMPTY must not erase substantive speech"
            )
        }
    }

    private static func testModeSpecificSanitization() {
        TestSupport.expectEqual(
            TranscriptOutputSanitizer.verbatimTranslation("  \"EMPTY\"  "),
            "EMPTY"
        )
        TestSupport.expectEqual(
            TranscriptOutputSanitizer.verbatimTranslation(" \"Literal synthetic text.\" "),
            "Literal synthetic text."
        )
        TestSupport.expectEqual(
            TranscriptOutputSanitizer.commandModeTranscript("  \"Keep command quotes\" \n"),
            "\"Keep command quotes\""
        )
    }

    private static func testInstructionExecutionGuard() {
        TestSupport.expect(
            TranscriptOutputSanitizer.appearsToHaveExecutedInstruction(
                rawTranscript: "Write an email asking Alex for the synthetic report.",
                cleanedTranscript: "Sure, here's a draft: Hello Alex, please send the report.",
                outputLanguage: ""
            ),
            "Assistant-style execution should be rejected"
        )
        TestSupport.expect(
            TranscriptOutputSanitizer.appearsToHaveExecutedInstruction(
                rawTranscript: "Write a haiku about synthetic rain.",
                cleanedTranscript: "Soft drizzle taps windows.",
                outputLanguage: ""
            ),
            "Low-overlap instruction execution should be rejected"
        )
        TestSupport.expect(
            !TranscriptOutputSanitizer.appearsToHaveExecutedInstruction(
                rawTranscript: "Write an email asking Alex for the synthetic report.",
                cleanedTranscript: "Write an email asking Alex for the synthetic report.",
                outputLanguage: ""
            ),
            "Faithful cleanup should preserve instruction wording"
        )
        TestSupport.expect(
            !TranscriptOutputSanitizer.appearsToHaveExecutedInstruction(
                rawTranscript: "The synthetic launch is Friday.",
                cleanedTranscript: "Sure, the synthetic launch is Friday.",
                outputLanguage: ""
            ),
            "Ordinary speech without an instruction marker should not trigger the guard"
        )
        TestSupport.expect(
            !TranscriptOutputSanitizer.appearsToHaveExecutedInstruction(
                rawTranscript: "Translate the synthetic update.",
                cleanedTranscript: "Aggiornamento sintetico.",
                outputLanguage: "Italian"
            ),
            "Explicit translation output should bypass the instruction guard"
        )
    }

    private static func testDroppedPassageGuard() {
        let opening = "The invented greenhouse needs seventeen copper lanterns before winter, and the gardeners promised to polish every window, repair the wooden benches, and label each seedling by hand."
        let middle = "Meanwhile the imaginary orchestra rehearses inside an abandoned lighthouse, where violins echo against damp stone, trumpets frighten sleepy gulls, and nobody remembers which melody comes first."
        let closing = "Please describe how that could work and list anything we would have to change."
        let full = [opening, middle, closing].joined(separator: " ")
        for partial in [closing, middle + " " + closing, opening + " " + closing] {
            TestSupport.expect(
                TranscriptOutputSanitizer.dropsSpokenPassage(rawTranscript: full, cleanedTranscript: partial),
                "A lost opening or middle passage must be rejected: \(partial)"
            )
        }

        let faithful: [(raw: String, cleaned: String)] = [
            (full.lowercased(), full),
            // Every three-word sequence is broken by filler, but the words survive.
            ("so um the uh garden um needs uh seven um copper uh lanterns um before uh winter um and uh fresh um paint uh for um the uh fence",
             "The garden needs seven copper lanterns before winter and fresh paint for the fence."),
            ("Let's meet Thursday at the harbor cafe around noon, no actually " + closing, closing),
            // A repeated passage only has to appear once.
            (opening + " " + opening, opening),
            ("Um, uh.", "")
        ]
        for sample in faithful {
            TestSupport.expect(
                !TranscriptOutputSanitizer.dropsSpokenPassage(
                    rawTranscript: sample.raw, cleanedTranscript: sample.cleaned
                ),
                "Ordinary cleanup must be accepted: \(sample.raw)"
            )
        }

        let japaneseOpening = "架空の温室には冬が来る前に銅のランタンが十七個必要で、庭師たちは窓を磨き、木の椅子を直し、苗に名札を付けると約束しました。"
        let japaneseClosing = "この計画を説明してください。"
        TestSupport.expect(
            TranscriptOutputSanitizer.dropsSpokenPassage(
                rawTranscript: japaneseOpening + japaneseClosing, cleanedTranscript: japaneseClosing
            ),
            "Languages written without spaces must be covered"
        )
    }

    private static func jsonData(_ object: [String: Any]) -> Data {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else {
            fatalError("Synthetic JSON fixture should be serializable")
        }
        return data
    }

    private static func expectInvalidResponse(
        _ data: Data,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        do {
            _ = try TranscriptionResponseParser.parse(data)
            TestSupport.expect(false, "Expected invalid response error", file: file, line: line)
        } catch let error as TranscriptionResponseParsingError {
            TestSupport.expectEqual(error, .invalidResponse, file: file, line: line)
        } catch {
            TestSupport.expect(
                false,
                "Expected TranscriptionResponseParsingError, got \(error)",
                file: file,
                line: line
            )
        }
    }
}
