import SwiftUI
import Translation

struct RecordingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var didStart = false
    @State private var liveTranslation = ""
    @State private var translationConfig: TranslationSession.Configuration?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 20) {
                HStack {
                    Button("닫기") {
                        Task { await cancelIfNeeded() }
                    }
                    .disabled(model.recorder.phase == .finishing)
                    Spacer()
                    Text(TranscriptFormatting.duration(model.recorder.elapsed))
                        .font(.title3.monospacedDigit().weight(.semibold))
                }

                TextField("회의 제목", text: $model.recordingTitle)
                    .textFieldStyle(.roundedBorder)

                Text(model.recorder.speechDetected ? "말하는 중 · \(model.recorder.statusText)" : model.recorder.statusText)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                LevelMeter(level: model.recorder.level)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if model.recorder.segments.isEmpty {
                                Text(model.recorder.phase == .preparing ? "받아쓰기를 준비하고 있습니다." : "말이 시작되면 여기에 받아쓰기가 나타납니다.")
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            ForEach(model.recorder.segments) { segment in
                                TranscriptLine(segment: segment, highlighted: false)
                                    .id(segment.id)
                            }
                            if !liveTranslation.isEmpty {
                                Text(liveTranslation)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.accent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.bottom, 12)
                    }
                    .onChange(of: model.recorder.segments.count) { _, _ in
                        if let last = model.recorder.segments.last {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }

                if let error = model.recorder.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Theme.record)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 12) {
                    Button(model.recorder.phase == .paused ? "계속" : "일시정지") {
                        model.recorder.togglePause()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(model.recorder.phase != .recording && model.recorder.phase != .paused)

                    Button {
                        Task { await model.finishRecording() }
                    } label: {
                        Label(model.recorder.phase == .finishing ? "저장 중" : "녹음 종료", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.recorder.phase != .recording && model.recorder.phase != .paused)
                }
            }
            .padding(20)
        }
        .onChange(of: model.recorder.segments.last?.id) { _, _ in
            guard let last = model.recorder.segments.last, last.isFinal else { return }
            translationConfig = TranslationSession.Configuration(
                source: Locale.Language(identifier: model.settings.transcriptionLocaleIdentifier.hasPrefix("ko") ? "ko" : "en"),
                target: Locale.Language(identifier: model.settings.transcriptionLocaleIdentifier.hasPrefix("ko") ? "en" : "ko")
            )
        }
        .translationTask(translationConfig) { session in
            guard let last = model.recorder.segments.last, last.isFinal else { return }
            do {
                let response = try await session.translate(last.text)
                liveTranslation = response.targetText
            } catch {
                liveTranslation = ""
            }
        }
        .task {
            guard !didStart else { return }
            didStart = true
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("meetily-\(UUID().uuidString).caf")
            await model.recorder.start(
                localeIdentifier: model.settings.transcriptionLocaleIdentifier,
                audioURL: url
            )
        }
    }

    private func cancelIfNeeded() async {
        if model.recorder.phase == .recording || model.recorder.phase == .paused || model.recorder.phase == .preparing {
            _ = await model.recorder.stop()
        }
        model.isRecordingPresented = false
    }
}

struct LevelMeter: View {
    var level: Float

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: max(8, proxy.size.width * CGFloat(level)))
            }
        }
        .frame(height: 10)
        .accessibilityLabel("입력 레벨")
    }
}

struct TranscriptLine: View {
    let segment: TranscriptSegment
    var highlighted: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(TranscriptFormatting.timestamp(segment.start))
                .font(.caption.monospacedDigit())
                .foregroundStyle(highlighted ? Theme.accent : Theme.secondaryText)
                .frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                if !segment.speaker.isEmpty {
                    Text(segment.speaker)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                Text(segment.text)
                    .font(.body)
                    .foregroundStyle(segment.isFinal ? Color.white : Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(
            (highlighted ? Theme.accent.opacity(0.12) : Theme.card),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }
}
