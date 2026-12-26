import AVFoundation
import SwiftUI
import Translation

struct MeetingDetailView: View {
    @EnvironmentObject private var model: AppModel
    let meetingID: UUID

    @State private var tab: DetailTab = .transcript
    @State private var question = ""
    @State private var answer = ""
    @State private var isAnswering = false
    @State private var isSummarizing = false
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var translatedText = ""
    @State private var player = MeetingPlayer()

    private var meeting: Meeting? {
        model.store.meeting(id: meetingID)
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if let meeting {
                VStack(spacing: 0) {
                    Picker("보기", selection: $tab) {
                        ForEach(DetailTab.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding()

                    switch tab {
                    case .transcript:
                        transcriptTab(meeting)
                    case .summary:
                        summaryTab(meeting)
                    case .ask:
                        askTab(meeting)
                    case .notes:
                        notesTab(meeting)
                    }
                }
            } else {
                Text("회의를 찾을 수 없습니다.")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .navigationTitle(meeting?.title ?? "회의")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let meeting {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: MeetingMarkdown.export(meeting)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .translationTask(translationConfig) { session in
            guard let meeting else { return }
            do {
                let response = try await session.translate(meeting.transcriptText)
                translatedText = response.targetText
            } catch {
                translatedText = "번역하지 못했습니다. \(error.localizedDescription)"
            }
        }
        .onDisappear {
            player.stop()
        }
    }

    private func transcriptTab(_ meeting: Meeting) -> some View {
        VStack(spacing: 12) {
            if let url = model.store.audioURL(for: meeting) {
                PlayerBar(player: player, url: url, duration: meeting.duration)
                    .padding(.horizontal)
            }
            HStack {
                Button("영어로 번역") {
                    translationConfig = TranslationSession.Configuration(
                        source: Locale.Language(identifier: "ko"),
                        target: Locale.Language(identifier: "en")
                    )
                }
                Button("한국어로 번역") {
                    translationConfig = TranslationSession.Configuration(
                        source: Locale.Language(identifier: "en"),
                        target: Locale.Language(identifier: "ko")
                    )
                }
                Spacer()
            }
            .font(.subheadline)
            .padding(.horizontal)

            if !translatedText.isEmpty {
                Text(translatedText)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if meeting.segments.isEmpty {
                        Text("받아쓴 내용이 없습니다.")
                            .foregroundStyle(Theme.secondaryText)
                    }
                    ForEach(meeting.segments) { segment in
                        TranscriptLine(
                            segment: segment,
                            highlighted: player.currentTime >= segment.start && player.currentTime < max(segment.end, segment.start + 0.4)
                        )
                    }
                }
                .padding()
            }
        }
    }

    private func summaryTab(_ meeting: Meeting) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button {
                    Task {
                        isSummarizing = true
                        await model.summarize(meeting)
                        isSummarizing = false
                    }
                } label: {
                    Label(isSummarizing ? "요약 중" : "요약 만들기", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isSummarizing || meeting.transcriptText.isEmpty)

                if let summary = meeting.summary {
                    Text(sourceLabel(summary.source))
                        .font(.caption)
                        .foregroundStyle(Theme.accent)
                    Text(summary.overview)
                        .font(.body)
                    summarySection("핵심", summary.keyPoints)
                    summarySection("결정", summary.decisions)
                    summarySection("할 일", summary.actionItems)
                    summarySection("주제", summary.topics)
                } else {
                    Text("아직 요약이 없습니다. 온디바이스 모델이 없으면 문장 추출로 정리합니다.")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .padding()
        }
    }

    private func askTab(_ meeting: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("이 회의 내용만 근거로 답합니다.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
            TextField("예: 무엇을 결정했나요?", text: $question, axis: .vertical)
                .textFieldStyle(.roundedBorder)
            Button {
                Task { await ask(meeting) }
            } label: {
                Label(isAnswering ? "답하는 중" : "질문하기", systemImage: "text.bubble")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isAnswering || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            ScrollView {
                Text(answer.isEmpty ? "질문을 입력하면 답이 여기에 표시됩니다." : answer)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(answer.isEmpty ? Theme.secondaryText : Color.white)
            }
            Spacer()
        }
        .padding()
    }

    private func notesTab(_ meeting: Meeting) -> some View {
        TextEditor(text: Binding(
            get: { model.store.meeting(id: meeting.id)?.notes ?? "" },
            set: { newValue in
                guard var updated = model.store.meeting(id: meeting.id) else { return }
                updated.notes = newValue
                model.store.upsert(updated)
            }
        ))
        .writingToolsBehavior(.complete)
        .scrollContentBackground(.hidden)
        .padding()
        .background(Theme.card)
    }

    private func summarySection(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            if items.isEmpty {
                Text("없음")
                    .foregroundStyle(Theme.secondaryText)
            } else {
                ForEach(items, id: \.self) { item in
                    Text("• \(item)")
                }
            }
        }
    }

    private func sourceLabel(_ source: SummarySource) -> String {
        switch source {
        case .onDeviceModel:
            return "온디바이스 Apple Intelligence"
        case .privateCloudCompute:
            return "Private Cloud Compute"
        case .extractiveFallback:
            return "기기 안 문장 추출"
        }
    }

    private func ask(_ meeting: Meeting) async {
        isAnswering = true
        answer = await model.intelligence.answer(
            question: question,
            meeting: meeting,
            allowPrivateCloudCompute: model.settings.usePrivateCloudCompute
        )
        isAnswering = false
    }
}

private enum DetailTab: String, CaseIterable, Identifiable {
    case transcript, summary, ask, notes
    var id: String { rawValue }
    var title: String {
        switch self {
        case .transcript: return "받아쓰기"
        case .summary: return "요약"
        case .ask: return "질문"
        case .notes: return "메모"
        }
    }
}

@MainActor
final class MeetingPlayer: ObservableObject {
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?

    func toggle(url: URL) {
        if isPlaying {
            pause()
        } else {
            play(url: url)
        }
    }

    func stop() {
        player?.stop()
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    private func play(url: URL) {
        do {
            if player == nil || player?.url != url {
                player = try AVAudioPlayer(contentsOf: url)
                player?.prepareToPlay()
            }
            player?.play()
            isPlaying = true
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.currentTime = self.player?.currentTime ?? 0
                    if self.player?.isPlaying == false {
                        self.isPlaying = false
                    }
                }
            }
        } catch {
            isPlaying = false
        }
    }

    private func pause() {
        player?.pause()
        isPlaying = false
    }
}

struct PlayerBar: View {
    @ObservedObject var player: MeetingPlayer
    let url: URL
    let duration: TimeInterval

    var body: some View {
        HStack {
            Button {
                player.toggle(url: url)
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 36, height: 36)
                    .background(Theme.accent, in: Circle())
                    .foregroundStyle(.black)
            }
            Text("\(TranscriptFormatting.timestamp(player.currentTime)) / \(TranscriptFormatting.duration(duration))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
            Spacer()
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
