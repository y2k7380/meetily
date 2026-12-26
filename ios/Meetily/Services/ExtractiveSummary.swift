import Foundation
import NaturalLanguage

enum ExtractiveSummary {
    static func make(title: String, transcript: String) -> MeetingSummary {
        let sentences = splitSentences(transcript)
        let keyPoints = Array(sentences.prefix(4))
        let decisions = sentences.filter { containsDecision($0) }
        let actions = sentences.filter { containsAction($0) }
        let questions = sentences.filter { $0.contains("?") || $0.contains("까요") || $0.contains("나요") }
        let topics = keywords(in: transcript)

        let overview: String
        if sentences.isEmpty {
            overview = "요약할 받아쓰기가 없습니다."
        } else {
            overview = sentences.prefix(2).joined(separator: " ")
        }

        return MeetingSummary(
            title: title,
            overview: overview,
            keyPoints: keyPoints.isEmpty ? ["받아쓴 문장이 부족합니다."] : keyPoints,
            decisions: decisions,
            actionItems: actions,
            openQuestions: questions,
            topics: topics,
            source: .extractiveFallback,
            generatedAt: Date()
        )
    }

    static func answer(question: String, transcript: String) -> String {
        let terms = question
            .lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 2 }
        let sentences = splitSentences(transcript)
        let hits = sentences.filter { sentence in
            let lower = sentence.lowercased()
            return terms.contains { term in
                if lower.contains(term) { return true }
                // Korean questions often keep the stem and change the ending.
                guard term.count >= 3 else { return false }
                let stem = String(term.prefix(2))
                return lower.contains(stem)
            }
        }
        if hits.isEmpty {
            return "받아쓰기에서 질문과 바로 맞는 문장을 찾지 못했습니다. Apple Intelligence를 켜면 회의 내용을 바탕으로 답할 수 있습니다."
        }
        return hits.prefix(3).joined(separator: "\n")
    }

    static func splitSentences(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = trimmed
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: trimmed.startIndex..<trimmed.endIndex) { range, _ in
            let sentence = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty {
                sentences.append(sentence)
            }
            return true
        }
        return sentences
    }

    private static func containsDecision(_ sentence: String) -> Bool {
        let needles = ["결정", "합의", "하기로", "decided", "agree", "agreed", "decision"]
        let lower = sentence.lowercased()
        return needles.contains { lower.contains($0) }
    }

    private static func containsAction(_ sentence: String) -> Bool {
        let needles = ["까지", "해주세요", "맡", "할 일", "todo", "action", "follow up", "owner"]
        let lower = sentence.lowercased()
        return needles.contains { lower.contains($0) }
    }

    private static func keywords(in text: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        var counts: [String: Int] = [:]
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex,
            unit: .word,
            scheme: .lexicalClass,
            options: [.omitWhitespace, .omitPunctuation]
        ) { tag, range in
            guard tag == .noun else { return true }
            let word = String(text[range])
            guard word.count >= 2 else { return true }
            counts[word, default: 0] += 1
            return true
        }
        return counts.sorted { lhs, rhs in
            if lhs.value == rhs.value { return lhs.key < rhs.key }
            return lhs.value > rhs.value
        }
        .prefix(5)
        .map(\.key)
    }
}
