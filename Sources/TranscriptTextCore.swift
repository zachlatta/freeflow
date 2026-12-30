import Foundation

enum TranscriptionResponseParsingError: Error, Equatable {
    case invalidResponse
}

enum TranscriptionResponseParser {
    // Whisper can emit these stock phrases for silence or background noise.
    // Suppress only whole responses with no-speech evidence in every segment.
    private static let hallucinationPhrases: Set<String> = [
        "thank you",
        "thank you for watching",
        "thank you very much",
        "thank you so much",
        "thanks for watching",
        "please subscribe",
        "like and subscribe",
        "subtitles by",
        "subtitles by the amara.org community",
        "you"
    ]

    // Tuned conservatively against roughly 500 quiet, noisy, and real-speech
    // samples to minimize the chance of filtering genuine short dictations.
    private static let hallucinationNoSpeechThreshold = 0.1

    static func parse(_ data: Data) throws -> String {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw TranscriptionResponseParsingError.invalidResponse
        }

        if let json = object as? [String: Any],
           let text = json["text"] as? String {
            if isHallucination(text: text, json: json) {
                return ""
            }
            // Segment boundaries can split a sentence. Keep mixed speech intact.
            return text
        }

        let plainText = String(data: data, encoding: .utf8) ?? ""
        let text = plainText
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw TranscriptionResponseParsingError.invalidResponse
        }

        return text
    }

    private static func isHallucination(text: String, json: [String: Any]) -> Bool {
        let normalized = text
            .lowercased()
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        guard hallucinationPhrases.contains(normalized)
            || SubtitleCreditMatcher.isSubtitleCredit(text) else {
            return false
        }

        guard let segments = json["segments"] as? [[String: Any]], !segments.isEmpty else {
            return false
        }
        return segments.allSatisfy { segment in
            // JSON booleans also bridge to NSNumber, so reject them explicitly.
            guard let value = segment["no_speech_prob"] as? NSNumber,
                  CFGetTypeID(value) != CFBooleanGetTypeID() else {
                return false
            }
            return (hallucinationNoSpeechThreshold...1.0).contains(value.doubleValue)
        }
    }
}

// Whisper is trained on subtitled video, so on silence it can emit the
// subtitle-credit line of whatever language it guessed. Matching is
// deliberately exact: after normalization the *entire* text must equal one of
// these curated credit lines (optionally followed by a year). Merely
// mentioning subtitles, captions, or Amara never matches.
enum SubtitleCreditMatcher {
    private static let knownCredits: [String] = [
        // English
        "Subtitles by the Amara.org community",
        "Subtitles made by the community of Amara.org",
        "Subtitles created by the Amara.org community",
        // German
        "Untertitel im Auftrag des ZDF",
        "Untertitel im Auftrag des ZDF für funk",
        "Untertitelung im Auftrag des ZDF",
        "Untertitelung im Auftrag des ZDF für funk",
        "Untertitelung des ZDF",
        "Untertitelung des ZDF für funk",
        "Untertitel der Amara.org-Community",
        "Untertitelung aufgrund der Amara.org-Community",
        // French
        "Sous-titres réalisés par la communauté d'Amara.org",
        "Sous-titres réalisés para la communauté d'Amara.org",
        "Sous-titrage Société Radio-Canada",
        "Sous-titrage ST' 501",
        // Spanish
        "Subtítulos realizados por la comunidad de Amara.org",
        "Subtítulos por la comunidad de Amara.org",
        "Subtitulado por la comunidad de Amara.org",
        // Italian
        "Sottotitoli creati dalla comunità Amara.org",
        "Sottotitoli e revisione a cura di QTSS",
        "Sottotitoli a cura di QTSS",
        // Portuguese
        "Legendas pela comunidade Amara.org",
        "Legendas pela comunidade de Amara.org",
        // Dutch
        "Ondertitels ingediend door de Amara.org gemeenschap",
        "Ondertiteld door de Amara.org gemeenschap",
        "Ondertiteling door de Amara.org gemeenschap",
        // Polish
        "Napisy stworzone przez społeczność Amara.org",
        "Napisy wykonane przez społeczność Amara.org",
        // Norwegian / Danish
        "Undertekster av Ai-Media",
        "Undertekster af Ai-Media",
        // Turkish
        "Altyazı M.K.",
        // Russian
        "Субтитры сделал DimaTorzok",
        "Субтитры создавал DimaTorzok",
        "Субтитры подготовлены сообществом Amara.org",
        "Редактор субтитров А.Синецкая Корректор А.Егорова",
        // Chinese
        "字幕by索兰娅",
        "字幕由Amara.org社区提供",
        "字幕志愿者 杨茜茜",
        // Arabic
        "ترجمة نانسي قنقر"
    ]

    private static let normalizedCredits: Set<String> = Set(knownCredits.map(normalize))

    static func isSubtitleCredit(_ text: String) -> Bool {
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return false }
        if normalizedCredits.contains(normalized) {
            return true
        }
        // Allow a single trailing year, e.g. "Untertitel im Auftrag des ZDF, 2017".
        guard let lastSpace = normalized.lastIndex(of: " ") else { return false }
        let tail = normalized[normalized.index(after: lastSpace)...]
        guard tail.count == 4,
              tail.allSatisfy({ $0.isASCII && $0.isNumber }),
              tail.hasPrefix("19") || tail.hasPrefix("20") else {
            return false
        }
        return normalizedCredits.contains(String(normalized[..<lastSpace]))
    }

    // Case-, diacritic-, and width-insensitive; every run of punctuation,
    // symbols, or whitespace collapses to a single space.
    static func normalize(_ text: String) -> String {
        let folded = text
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .precomposedStringWithCanonicalMapping
        var result = ""
        var pendingSpace = false
        for character in folded {
            if character.isLetter || character.isNumber {
                if pendingSpace && !result.isEmpty {
                    result.append(" ")
                }
                pendingSpace = false
                result.append(character)
            } else {
                pendingSpace = true
            }
        }
        return result
    }
}

enum TranscriptOutputSanitizer {
    /// Conservative copied-passage guard, not a detector for paraphrased context leaks.
    /// Ignore passages also present in the dictation: users may dictate prompt-like prose.
    static func echoesPrompt(output: String, rawTranscript: String, promptParts: [String]) -> Bool {
        func words(_ value: String) -> [String] {
            value.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        }
        func passages(_ value: String) -> Set<String> {
            let tokens = words(value)
            let width = 12
            guard tokens.count >= width else { return [] }
            return Set((0...(tokens.count - width)).map { tokens[$0..<($0 + width)].joined(separator: " ") })
        }
        let unspoken = passages(output).subtracting(passages(rawTranscript))
        guard !unspoken.isEmpty else { return false }
        return promptParts.contains { !unspoken.isDisjoint(with: passages($0)) }
    }

    // Verbatim translation deliberately preserves the cleanup prompt's EMPTY
    // sentinel because "empty" can be legitimate translated speech here.
    static func verbatimTranslation(_ value: String) -> String {
        var result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { return "" }
        if result.hasPrefix("\"") && result.hasSuffix("\"") && result.count > 1 {
            result.removeFirst()
            result.removeLast()
            result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    static func postProcessedTranscript(_ value: String) -> String {
        var result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { return "" }

        if result.hasPrefix("\"") && result.hasSuffix("\"") && result.count > 1 {
            result.removeFirst()
            result.removeLast()
            result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if result == "EMPTY" {
            return ""
        }

        return result
    }

    // EMPTY is meant for silence, filler, or a lone ASR hallucination. Models can
    // still return it for long, real dictations, which would silently discard the
    // whole transcript, so an EMPTY reply to this much speech is not trusted.
    static let minimumCharactersToDistrustEmptyCleanup = 60

    static func shouldDistrustEmptyCleanup(rawTranscript: String) -> Bool {
        rawTranscript.filter { $0.isLetter || $0.isNumber }.count >= minimumCharactersToDistrustEmptyCleanup
    }

    // Cleanup deletes filler and short self-corrections, never whole passages. Models can
    // still return only the last part of a long dictation, which would silently lose the rest.
    static let minimumWordsInDroppedPassage = 20

    /// True when a long run of consecutive spoken words is missing from the cleaned text.
    /// A word counts as kept when any three-word sequence containing it survives, so the
    /// check does not depend on where the passage was. Only meaningful for same-language
    /// cleanup that is expected to preserve wording.
    static func dropsSpokenPassage(rawTranscript: String, cleanedTranscript: String) -> Bool {
        let raw = spokenWords(in: rawTranscript)
        guard raw.count >= minimumWordsInDroppedPassage else { return false }
        let cleaned = spokenWords(in: cleanedTranscript)
        let cleanedWords = Set(cleaned)

        let width = 3
        func sequences(_ words: [String]) -> [[String]] {
            guard words.count >= width else { return [] }
            return (0...(words.count - width)).map { Array(words[$0..<($0 + width)]) }
        }
        let cleanedSequences = Set(sequences(cleaned))
        var isKept = [Bool](repeating: false, count: raw.count)
        for (start, sequence) in sequences(raw).enumerated() where cleanedSequences.contains(sequence) {
            for index in start..<(start + width) { isKept[index] = true }
        }

        // Heavy filler removal or respelling can break up every sequence while the words
        // themselves survive, so most of the run's distinct words must be gone as well.
        return isKept.indices.split(whereSeparator: { isKept[$0] }).contains { run in
            guard run.count >= minimumWordsInDroppedPassage else { return false }
            let words = Set(run.map { raw[$0] })
            return words.subtracting(cleanedWords).count * 2 >= words.count
        }
    }

    /// Case- and diacritic-insensitive words. Uses the system word breaker so languages
    /// written without spaces are split as well.
    private static func spokenWords(in text: String) -> [String] {
        let folded = text
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .replacingOccurrences(of: "\u{2019}", with: "'")
        var words: [String] = []
        folded.enumerateSubstrings(in: folded.startIndex..., options: .byWords) { word, _, _, _ in
            if let word { words.append(word) }
        }
        return words
    }

    static func commandModeTranscript(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func appearsToHaveExecutedInstruction(
        rawTranscript: String,
        cleanedTranscript: String,
        outputLanguage: String
    ) -> Bool {
        guard outputLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }

        let rawTokens = significantTokens(in: rawTranscript)
        let cleanedTokens = significantTokens(in: cleanedTranscript)
        guard !rawTokens.isEmpty, !cleanedTokens.isEmpty else { return false }

        let instructionMarkers: Set<String> = [
            "ask", "answer", "compose", "create", "draft", "email", "generate", "make",
            "message", "prompt", "reply", "respond", "response", "summarize", "tell",
            "translate", "write", "claude", "chatgpt", "ai", "llm"
        ]
        let rawMarkers = rawTokens.intersection(instructionMarkers)
        guard !rawMarkers.isEmpty else { return false }

        let preservedMarkers = rawMarkers.intersection(cleanedTokens)
        let overlap = rawTokens.intersection(cleanedTokens)
        let overlapRatio = Double(overlap.count) / Double(max(rawTokens.count, 1))
        let assistantPreamblePattern = #"(?i)^\s*(sure|certainly|absolutely|here(?:'s| is)|i(?:'d| would) be happy to|i can)\b"#
        let cleanedHasAssistantPreamble = cleanedTranscript.range(
            of: assistantPreamblePattern,
            options: .regularExpression
        ) != nil
        let rawHasSamePreamble = rawTranscript.range(
            of: assistantPreamblePattern,
            options: .regularExpression
        ) != nil

        return (cleanedHasAssistantPreamble && !rawHasSamePreamble)
            || (preservedMarkers.isEmpty && overlapRatio < 0.35)
    }

    private static func significantTokens(in text: String) -> Set<String> {
        let stopWords: Set<String> = [
            "a", "an", "and", "are", "as", "at", "be", "but", "by", "can", "could",
            "for", "from", "had", "has", "have", "he", "her", "him", "his", "i", "if",
            "in", "into", "is", "it", "its", "just", "me", "my", "of", "on", "or", "our",
            "please", "she", "so", "that", "the", "their", "them", "then", "there", "this",
            "to", "um", "uh", "was", "we", "were", "what", "when", "where", "who", "with",
            "would", "you", "your"
        ]

        let normalized = text.lowercased()
        let parts = normalized.split { character in
            !character.isLetter && !character.isNumber
        }

        return Set(parts.map(String.init).filter { token in
            token.count > 1 && !stopWords.contains(token)
        })
    }
}
