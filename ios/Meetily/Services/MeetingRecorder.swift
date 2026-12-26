@preconcurrency import AVFoundation
import Foundation
@preconcurrency import Speech

@MainActor
final class MeetingRecorder: ObservableObject {
    enum Phase: Equatable {
        case idle
        case preparing
        case recording
        case paused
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
    private var converter: AnalyzerInputConverter?
    private var detectorTask: Task<Void, Never>?
    private var transcriptionAvailable = false
    @Published private(set) var speechDetected = false

    var isRecording: Bool { phase == .recording || phase == .paused }

    func start(localeIdentifier: String, audioURL: URL) async {
        guard phase == .idle else { return }
        phase = .preparing
        errorMessage = nil
        segments = []
        elapsed = 0
        level = 0
        transcriptionAvailable = false
        statusText = "권한과 받아쓰기 모델을 확인하는 중"
        self.localeIdentifier = localeIdentifier
        self.audioURL = audioURL

        let micAllowed = await SpeechSupport.requestMicrophonePermission()
        guard micAllowed else {
            fail("마이크 권한이 필요합니다.")
            return
        }

        let speechAllowed = await SpeechSupport.requestSpeechPermission()
        if !speechAllowed {
            errorMessage = "음성 인식 권한이 없어 녹음만 저장합니다."
        }

        do {
            var transcriber: PreparedTranscriber?
            if speechAllowed {
                statusText = "받아쓰기 모델을 준비하는 중"
                do {
                    transcriber = try await SpeechSupport.prepareTranscriber(preferred: localeIdentifier)
                    if transcriber == nil {
                        errorMessage = "이 환경에서는 온디바이스 받아쓰기를 쓸 수 없어 녹음만 저장합니다."
                    }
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

            var builder: AsyncStream<AnalyzerInput>.Continuation?
            if let transcriber {
                let detector = SpeechDetector(
                    detectionOptions: .init(sensitivityLevel: .medium),
                    reportResults: true
                )
                let modules: [any SpeechModule] = [transcriber.module, detector]
                let preparedConverter = try await AnalyzerInputConverter.converter(compatibleWith: modules)
                let options = SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .lingering)
                let analyzer = SpeechAnalyzer(modules: modules, options: options)
                let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
                    compatibleWith: modules,
                    considering: inputFormat
                )
                try await analyzer.prepareToAnalyze(in: analyzerFormat)
                let context = AnalysisContext()
                context.contextualStrings[.general] = ["Meetily", "회의록", "할 일", "결정"]
                try await analyzer.setContext(context)
                let (sequence, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
                self.converter = preparedConverter
                builder = inputContinuation
                self.analyzer = analyzer
                self.inputBuilder = inputContinuation

                detectorTask = Task { [weak self] in
                    do {
                        for try await result in detector.results {
                            self?.speechDetected = result.speechDetected
                        }
                    } catch {
                        return
                    }
                }

                resultsTask = Task { [weak self] in
                    do {
                        for try await phrase in SpeechSupport.phrases(from: transcriber) {
                            self?.apply(phrase)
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

            let liveConverter = self.converter
            let liveBuilder = builder
            let levelGate = LevelPublishGate()
            try input.installAudioTap(onBus: 0, bufferSize: 8192, format: inputFormat) { [weak self] buffer, time in
                guard let self else { return }
                let copied = AVAudioPCMBuffer(copying: buffer)
                let level = AudioBufferCopy.level(of: copied)
                do {
                    try file.write(from: copied)
                    if let liveConverter, let liveBuilder {
                        let inputs = try liveConverter.convert(copied, at: time)
                        for item in inputs {
                            liveBuilder.yield(item)
                        }
                    }
                } catch {
                    Task { @MainActor in
                        self.errorMessage = error.localizedDescription
                    }
                }
                if levelGate.shouldPublish() {
                    Task { @MainActor in
                        self.level = level
                    }
                }
            }

            engine.prepare()
            try engine.start()
            startedAt = Date()
            transcriptionAvailable = transcriber != nil
            phase = .recording
            statusText = recordingStatus
            startTimer()
        } catch {
            await cleanupEngine()
            fail(error.localizedDescription)
        }
    }

    func togglePause() {
        guard phase == .recording || phase == .paused else { return }
        if phase == .recording {
            engine?.pause()
            if let startedAt {
                elapsed = Date().timeIntervalSince(startedAt)
            }
            phase = .paused
            statusText = "일시정지"
            level = 0
        } else {
            do {
                try engine?.start()
                startedAt = Date().addingTimeInterval(-elapsed)
                phase = .recording
                statusText = recordingStatus
                startTimer()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func stop() async -> (segments: [TranscriptSegment], duration: TimeInterval, audioURL: URL?, locale: String) {
        guard phase == .recording || phase == .paused || phase == .preparing else {
            return (segments.filter(\.isFinal), elapsed, audioURL, localeIdentifier)
        }
        let wasPaused = phase == .paused
        phase = .finishing
        statusText = "받아쓰기를 마무리하는 중"
        timerTask?.cancel()

        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        if let converter, let inputBuilder {
            if let flushed = try? converter.flush() {
                for item in flushed {
                    inputBuilder.yield(item)
                }
            }
        }
        inputBuilder?.finish()
        inputBuilder = nil
        converter = nil

        if let analyzer {
            do {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        await resultsTask?.value
        analysisTask?.cancel()

        let duration = wasPaused ? elapsed : (startedAt.map { Date().timeIntervalSince($0) } ?? elapsed)
        let finalSegments = segments.filter(\.isFinal)
        let url = audioURL
        let locale = localeIdentifier
        await cleanupEngine()
        phase = .idle
        statusText = "녹음 대기"
        transcriptionAvailable = false
        elapsed = duration
        return (finalSegments, duration, url, locale)
    }

    private func apply(_ phrase: RecognizedPhrase) {
        guard !phrase.text.isEmpty else { return }
        if segments.last?.isFinal == false {
            segments.removeLast()
        }
        segments.append(
            TranscriptSegment(start: phrase.start, end: phrase.end, text: phrase.text, isFinal: phrase.isFinal)
        )
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, let startedAt = self.startedAt else { return }
                if self.phase == .paused { return }
                self.elapsed = Date().timeIntervalSince(startedAt)
            }
        }
    }

    private var recordingStatus: String {
        transcriptionAvailable ? "녹음 중 · 기기 안에서 받아쓰는 중" : "녹음 중 · 받아쓰기 없이 저장"
    }

    private func fail(_ message: String) {
        errorMessage = message
        phase = .idle
        statusText = "녹음 대기"
        transcriptionAvailable = false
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
        detectorTask?.cancel()
        detectorTask = nil
        converter = nil
        speechDetected = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
