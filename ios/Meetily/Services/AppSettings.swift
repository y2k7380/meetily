import Foundation

@MainActor
final class AppSettings: ObservableObject {
    @Published var autoSummarize: Bool {
        didSet { defaults.set(autoSummarize, forKey: Keys.autoSummarize) }
    }

    @Published var usePrivateCloudCompute: Bool {
        didSet { defaults.set(usePrivateCloudCompute, forKey: Keys.usePrivateCloudCompute) }
    }

    @Published var transcriptionLocaleIdentifier: String {
        didSet { defaults.set(transcriptionLocaleIdentifier, forKey: Keys.locale) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        autoSummarize = defaults.object(forKey: Keys.autoSummarize) as? Bool ?? true
        usePrivateCloudCompute = defaults.bool(forKey: Keys.usePrivateCloudCompute)
        if let saved = defaults.string(forKey: Keys.locale), !saved.isEmpty {
            transcriptionLocaleIdentifier = saved
        } else if Locale.current.language.languageCode?.identifier == "ko" {
            transcriptionLocaleIdentifier = "ko-KR"
        } else {
            transcriptionLocaleIdentifier = "en-US"
        }
    }

    private enum Keys {
        static let autoSummarize = "meetily.autoSummarize"
        static let usePrivateCloudCompute = "meetily.usePrivateCloudCompute"
        static let locale = "meetily.transcriptionLocale"
    }
}
