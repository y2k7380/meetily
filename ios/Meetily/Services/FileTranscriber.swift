import AVFoundation
import Foundation
import Speech

enum FileTranscriber {
    static func transcribe(url: URL, localeIdentifier: String) async throws -> (segments: [TranscriptSegment], duration: TimeInterval, locale: String) {
        guard SpeechTranscriber.isAvailable else {
            throw TranscribeError.unavailable
        }
        guard let locale = await SpeechSupport.resolvedLocale(preferred: localeIdentifier) else {
            throw TranscribeError.unsupportedLocale
        }
        let transcriber = SpeechSupport.makeTranscriber(locale: locale)
        try await SpeechSupport.installAssets(for: [transcriber])

        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let provider = try await AssetInputSequenceProvider.provider(from: asset, compatibleWith: [transcriber])
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        let collector = SegmentCollector()
        let resultsTask = Task {
            for try await result in transcriber.results {
                await collector.apply(result)
            }
        }

        let lastSample = try await analyzer.analyzeSequence(provider.analyzerInputs)
        if let lastSample {
            try await analyzer.finalizeAndFinish(through: lastSample)
        } else {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        }
        try await resultsTask.value
        let segments = await collector.finalSegments()
        return (segments, duration.isFinite ? duration : (segments.last?.end ?? 0), locale.identifier)
    }

    enum TranscribeError: LocalizedError {
        case unavailable
        case unsupportedLocale

        var errorDescription: String? {
            switch self {
            case .unavailable:
                return "이 기기에서는 온디바이스 받아쓰기를 사용할 수 없습니다."
            case .unsupportedLocale:
                return "선택한 언어의 받아쓰기 모델을 찾지 못했습니다."
            }
        }
    }
}

private actor SegmentCollector {
    private var segments: [TranscriptSegment] = []

    func apply(_ result: SpeechTranscriber.Result) {
        let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let start = result.range.start.seconds.isFinite ? result.range.start.seconds : 0
        let end = result.range.end.seconds.isFinite ? result.range.end.seconds : start
        if segments.last?.isFinal == false {
            segments.removeLast()
        }
        segments.append(TranscriptSegment(start: start, end: max(end, start), text: text, isFinal: result.isFinal))
    }

    func finalSegments() -> [TranscriptSegment] {
        segments.filter(\.isFinal)
    }
}
