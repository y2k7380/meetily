import AVFoundation
import Foundation
import Speech

enum PreparedTranscriber {
    case speech(SpeechTranscriber)
    case dictation(DictationTranscriber)

    var module: any SpeechModule {
        switch self {
        case .speech(let transcriber):
            return transcriber
        case .dictation(let transcriber):
            return transcriber
        }
    }

    var localeIdentifier: String {
        switch self {
        case .speech(let transcriber):
            return transcriber.selectedLocales.first?.identifier ?? Locale.current.identifier
        case .dictation(let transcriber):
            return transcriber.selectedLocales.first?.identifier ?? Locale.current.identifier
        }
    }
}

struct RecognizedPhrase {
    var text: String
    var start: TimeInterval
    var end: TimeInterval
    var isFinal: Bool
}

enum SpeechSupport {
    static func requestMicrophonePermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    static func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    static func requestPermissions() async -> Bool {
        let mic = await requestMicrophonePermission()
        let speech = await requestSpeechPermission()
        return mic && speech
    }

    static func prepareTranscriber(preferred identifier: String) async throws -> PreparedTranscriber? {
        let preferred = Locale(identifier: identifier)
        var speechLocale = await SpeechTranscriber.supportedLocale(equivalentTo: preferred)
        if speechLocale == nil {
            speechLocale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current)
        }
        if SpeechTranscriber.isAvailable, let locale = speechLocale {
            _ = try? await AssetInventory.reserve(locale: locale)
            let transcriber = SpeechTranscriber(
                locale: locale,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults, .fastResults],
                attributeOptions: [.audioTimeRange]
            )
            try await installAssets(for: [transcriber])
            if await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) != nil {
                return .speech(transcriber)
            }
        }

        var dictationLocale = await DictationTranscriber.supportedLocale(equivalentTo: preferred)
        if dictationLocale == nil {
            dictationLocale = await DictationTranscriber.supportedLocale(equivalentTo: Locale.current)
        }
        if let locale = dictationLocale {
            _ = try? await AssetInventory.reserve(locale: locale)
            let transcriber = DictationTranscriber(
                locale: locale,
                contentHints: [.farField],
                transcriptionOptions: [.punctuation],
                reportingOptions: [.volatileResults],
                attributeOptions: [.audioTimeRange]
            )
            try await installAssets(for: [transcriber])
            if await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) != nil {
                return .dictation(transcriber)
            }
        }

        return nil
    }

    static func installAssets(for modules: [any SpeechModule]) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
    }

    static func phrases(from transcriber: PreparedTranscriber) -> AsyncThrowingStream<RecognizedPhrase, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    switch transcriber {
                    case .speech(let speech):
                        for try await result in speech.results {
                            continuation.yield(phrase(text: result.text, range: result.range, isFinal: result.isFinal))
                        }
                    case .dictation(let dictation):
                        for try await result in dictation.results {
                            continuation.yield(phrase(text: result.text, range: result.range, isFinal: result.isFinal))
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func phrase(text: AttributedString, range: CMTimeRange, isFinal: Bool) -> RecognizedPhrase {
        let start = range.start.seconds.isFinite ? range.start.seconds : 0
        let end = range.end.seconds.isFinite ? range.end.seconds : start
        return RecognizedPhrase(
            text: String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines),
            start: start,
            end: max(end, start),
            isFinal: isFinal
        )
    }
}
