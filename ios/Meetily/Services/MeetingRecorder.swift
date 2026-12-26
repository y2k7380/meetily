@preconcurrency import AVFoundation
import Foundation
@preconcurrency import Speech

@MainActor
final class MeetingRecorder: ObservableObject {
    enum Phase: Equatable {
        case idle
        case preparing
        case recording
        case finishing
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var segments: [TranscriptSegment] = []
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var level: Float = 0
    @Published private(set) var statusText = "녹음 대기"
    @Published var errorMessage: String?

    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var analysisTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var audioFile: AVAudioFile?
    private var audioURL: URL?
    private var startedAt: Date?
    private var localeIdentifier = "ko-KR"

    var isRecording: Bool { phase == .recording }

    func start(localeIdentifier: String, audioURL: URL) async {
        guard phase == .idle else { return }
        phase = .preparing
        errorMessage = nil
        segments = []
        elapsed = 0
        level = 0
        statusText = "권한과 받아쓰기 모델을 확인하는 중"
        self.localeIdentifier = localeIdentifier
        self.audioURL = audioURL

        let micAllowed = await SpeechSupport.requestMicrophonePermission()
        guard micAllowed else {
            fail("마이크 권한이 필요합니다.")
            return
        }

        let speechAllowed = await SpeechSupport.requestSpeechPermission()
        let locale = speechAllowed ? await SpeechSupport.resolvedLocale(preferred: localeIdentifier) : nil
        let canTranscribe = speechAllowed && SpeechTranscriber.isAvailable && locale != nil
        if !canTranscribe {
            errorMessage = "이 환경에서는 온디바이스 받아쓰기를 쓸 수 없어 녹음만 저장합니다."
        }

        do {
            var transcriber: SpeechTranscriber?
            if canTranscribe, let locale {
                let prepared = SpeechSupport.makeTranscriber(locale: locale)
                statusText = "받아쓰기 모델을 준비하는 중"
                do {
                    try await SpeechSupport.installAssets(for: [prepared])
                    transcriber = prepared
                } catch {
                    errorMessage = "받아쓰기 모델을 준비하지 못해 녹음만 저장합니다."
                }
            }

            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let input = engine.inputNode
            let inputFormat = input.outputFormat(forBus: 0)
            guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
                fail("마이크 입력 형식을 읽지 못했습니다.")
                return
            }

            let file = try AVAudioFile(forWriting: audioURL, settings: inputFormat.settings)
            audioFile = file
            self.engine = engine

            var converter: AnalyzerInputConverter?
            var builder: AsyncStream<AnalyzerInput>.Continuation?
            if let transcriber {
                let preparedConverter = try await AnalyzerInputConverter.converter(compatibleWith: [transcriber])
                let analyzer = SpeechAnalyzer(modules: [transcriber])
                let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
                try await analyzer.prepareToAnalyze(in: analyzerFormat)
                let (sequence, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
                converter = preparedConverter
                builder = inputContinuation
                self.analyzer = analyzer
                self.inputBuilder = inputContinuation

                resultsTask = Task { [weak self] in
                    do {
                        for try await result in transcriber.results {
                            self?.apply(result)
                        }
                    } catch is CancellationError {
                        return
                    } catch {
                        await MainActor.run {
                            self?.errorMessage = error.localizedDescription
                        }
                    }
                }

                analysisTask = Task {
                    do {
                        _ = try await analyzer.analyzeSequence(sequence)
                    } catch is CancellationError {
                        return
                    } catch {
                        await MainActor.run { [weak self] in
                            self?.errorMessage = error.localizedDescription
                        }
                    }
                }
            }

            try input.installAudioTap(onBus: 0, bufferSize: 8192, format: inputFormat) { [weak self] buffer, time in
                guard let self else { return }
                let copied = AVAudioPCMBuffer(copying: buffer)
                let level = AudioBufferCopy.level(of: copied)
                do {
                    try file.write(from: copied)
                    if let converter, let builder {
                        let inputs = try converter.convert(copied, at: time)
                        for item in inputs {
                            builder.yield(item)
                        }
                    }
                } catch {
                    Task { @MainActor in
                        self.errorMessage = error.localizedDescription
                    }
                }
                Task { @MainActor in
                    self.level = level
                }
            }

            engine.prepare()
            try engine.start()
            startedAt = Date()
            phase = .recording
            statusText = transcriber == nil ? "녹음 중 · 받아쓰기 없이 저장" : "녹음 중 · 기기 안에서 받아쓰는 중"
            startTimer()
        } catch {
            await cleanupEngine()
            fail(error.localizedDescription)
        }
    }

    func stop() async -> (segments: [TranscriptSegment], duration: TimeInterval, audioURL: URL?, locale: String) {
        guard phase == .recording || phase == .preparing else {
            return (segments.filter(\.isFinal), elapsed, audioURL, localeIdentifier)
        }
        phase = .finishing
        statusText = "받아쓰기를 마무리하는 중"
        timerTask?.cancel()

        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        inputBuilder?.finish()
        inputBuilder = nil

        if let analyzer {
            do {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        await resultsTask?.value
        analysisTask?.cancel()

        let duration = startedAt.map { Date().timeIntervalSince($0) } ?? elapsed
        let finalSegments = segments.filter(\.isFinal)
        let url = audioURL
        let locale = localeIdentifier
        await cleanupEngine()
        phase = .idle
        statusText = "녹음 대기"
        elapsed = duration
        return (finalSegments, duration, url, locale)
    }

    private func apply(_ result: SpeechTranscriber.Result) {
        let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let start = result.range.start.seconds.isFinite ? result.range.start.seconds : elapsed
        let end = result.range.end.seconds.isFinite ? result.range.end.seconds : start
        if segments.last?.isFinal == false {
            segments.removeLast()
        }
        segments.append(
            TranscriptSegment(start: start, end: max(end, start), text: text, isFinal: result.isFinal)
        )
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, let startedAt = self.startedAt else { return }
                self.elapsed = Date().timeIntervalSince(startedAt)
            }
        }
    }

    private func fail(_ message: String) {
        errorMessage = message
        phase = .idle
        statusText = "녹음 대기"
    }

    private func cleanupEngine() async {
        timerTask?.cancel()
        timerTask = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        analyzer = nil
        audioFile = nil
        startedAt = nil
        level = 0
        resultsTask = nil
        analysisTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
