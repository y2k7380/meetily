import AVFoundation
import Foundation
import Speech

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

    static func resolvedLocale(preferred identifier: String) async -> Locale? {
        let preferred = Locale(identifier: identifier)
        if let match = await SpeechTranscriber.supportedLocale(equivalentTo: preferred) {
            return match
        }
        return await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current)
    }

    static func installAssets(for modules: [any SpeechModule]) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
    }

    static func makeTranscriber(locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: [.audioTimeRange]
        )
    }
}
