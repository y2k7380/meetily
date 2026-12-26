import AVFoundation
import Foundation
import Speech

enum FileTranscriber {
    static func transcribe(url: URL, localeIdentifier: String) async throws -> (segments: [TranscriptSegment], duration: TimeInterval, locale: String) {
        guard let transcriber = try await SpeechSupport.prepareTranscriber(preferred: localeIdentifier) else {
            throw TranscribeError.unavailable
        }

        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let provider = try await AssetInputSequenceProvider.provider(from: asset, compatibleWith: [transcriber.module])
        let options = SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .lingering)
        let analyzer = SpeechAnalyzer(modules: [transcriber.module], options: options)
        let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber.module])
        try await analyzer.prepareToAnalyze(in: format)

        let collector = SegmentCollector()
        let resultsTask = Task {
            for try await phrase in SpeechSupport.phrases(from: transcriber) {
                await collector.apply(phrase)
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
        return (segments, duration.isFinite ? duration : (segments.last?.end ?? 0), transcriber.localeIdentifier)
    }

    enum TranscribeError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "이 기기에서는 온디바이스 받아쓰기를 사용할 수 없습니다."
        }
    }
}

actor SegmentCollector {
    private var segments: [TranscriptSegment] = []

    func apply(_ phrase: RecognizedPhrase) {
        guard !phrase.text.isEmpty else { return }
        if segments.last?.isFinal == false {
            segments.removeLast()
        }
        segments.append(
            TranscriptSegment(start: phrase.start, end: phrase.end, text: phrase.text, isFinal: phrase.isFinal)
        )
    }

    func snapshot() -> [TranscriptSegment] {
        segments
    }

    func finalSegments() -> [TranscriptSegment] {
        segments.filter(\.isFinal)
    }
}
