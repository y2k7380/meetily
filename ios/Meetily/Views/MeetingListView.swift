import SwiftUI

struct MeetingListView: View {
    @EnvironmentObject private var model: AppModel
    var onRecord: () -> Void
    var onImport: () -> Void
    var onSettings: () -> Void
    @State private var query = ""
    @State private var pane: HomePane = .meetings
    @State private var libraryQuestion = ""
    @State private var libraryAnswer = ""
    @State private var isAsking = false

    private var visibleMeetings: [Meeting] {
        model.store.meetings.filter { $0.matches(query) }
    }

    private var openFollowUps: [(Meeting, FollowUp)] {
        model.store.meetings.flatMap { meeting in
            meeting.followUps.filter { !$0.isDone && (query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) || meeting.title.localizedCaseInsensitiveContains(query)) }
                .map { (meeting, $0) }
        }
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    intelligenceBanner
                    TextField("회의, 결정, 할 일 찾기", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("회의, 결정, 할 일 찾기")
                    Picker("보기", selection: $pane) {
                        Text("회의").tag(HomePane.meetings)
                        Text("할 일").tag(HomePane.actions)
                        Text("질문").tag(HomePane.ask)
                    }
                    .pickerStyle(.segmented)

                    switch pane {
                    case .meetings:
                        meetingSection
                    case .actions:
                        actionSection
                    case .ask:
                        askSection
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Meetily")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("설정")
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Button(action: onImport) {
                    Label("가져오기", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())

                Button(action: onRecord) {
                    Label("녹음", systemImage: "mic.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("회의록과 할 일을 기기 안에서")
                .font(.title2.weight(.semibold))
            Text("API 키나 컴퓨터 연결 없이 결정, 할 일, 후속 메시지를 만듭니다. 받아쓰기 앱이 아니라 회의 뒤에 할 일을 끝내는 앱입니다.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var intelligenceBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "apple.intelligence")
                .foregroundStyle(Theme.accent)
            Text(model.intelligence.availability.label)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.cardStroke)
        )
    }

    @ViewBuilder
    private var meetingSection: some View {
        if model.store.meetings.isEmpty {
            emptyState
        } else if visibleMeetings.isEmpty {
            Text("찾는 회의가 없습니다.")
                .foregroundStyle(Theme.secondaryText)
        } else {
            ForEach(visibleMeetings) { meeting in
                Button {
                    model.selectedMeetingID = meeting.id
                } label: {
                    MeetingRow(meeting: meeting)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("삭제", role: .destructive) {
                        model.store.delete(meeting)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        if openFollowUps.isEmpty {
            Text("남은 할 일이 없습니다. 회의를 요약하면 할 일이 여기에 모입니다.")
                .foregroundStyle(Theme.secondaryText)
        } else {
            ForEach(openFollowUps, id: \.1.id) { meeting, item in
                Button {
                    model.toggleFollowUp(meetingID: meeting.id, followUpID: item.id)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "circle")
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.text)
                                .foregroundStyle(.white)
                            Text(meeting.title)
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var askSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("저장된 회의 기록만 근거로 답합니다.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
            TextField("예: 지난 회의에서 무엇을 결정했나요?", text: $libraryQuestion, axis: .vertical)
                .textFieldStyle(.roundedBorder)
            Button {
                Task { await askLibrary() }
            } label: {
                Label(isAsking ? "답하는 중" : "모든 회의에 질문", systemImage: "text.bubble")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isAsking || libraryQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Text(libraryAnswer.isEmpty ? "답이 여기에 표시됩니다." : libraryAnswer)
                .foregroundStyle(libraryAnswer.isEmpty ? Theme.secondaryText : Color.white)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("아직 회의가 없습니다")
                .font(.headline)
            Text("녹음을 시작하거나 오디오 파일을 가져오세요. 회의록, 할 일, 검색 흐름은 샘플 회의로 볼 수 있습니다.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Button("샘플 회의 보기") {
                model.store.addSampleIfNeeded()
                model.selectedMeetingID = model.store.meetings.first(where: \.isSample)?.id
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func askLibrary() async {
        isAsking = true
        libraryAnswer = await model.intelligence.answerAcross(
            question: libraryQuestion,
            meetings: model.store.meetings,
            allowPrivateCloudCompute: model.settings.usePrivateCloudCompute
        )
        isAsking = false
    }
}

private enum HomePane: String {
    case meetings, actions, ask
}

struct MeetingRow: View {
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(meeting.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                if meeting.isSample {
                    Text("샘플")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.accent.opacity(0.18), in: Capsule())
                        .foregroundStyle(Theme.accent)
                }
            }
            Text(meeting.previewText)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(2)
            HStack {
                Text(meeting.createdAt.formatted(date: .abbreviated, time: .shortened))
                Text("·")
                Text(TranscriptFormatting.duration(meeting.duration))
                let openCount = meeting.followUps.filter { !$0.isDone }.count
                if openCount > 0 {
                    Text("· 할 일 \(openCount)")
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.secondaryText)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.cardStroke)
        )
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 14)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(Color.black)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 14)
            .background(Color.white.opacity(configuration.isPressed ? 0.08 : 0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(.white)
    }
}
