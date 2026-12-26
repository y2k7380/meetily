import SwiftUI

struct MeetingListView: View {
    @EnvironmentObject private var model: AppModel
    var onRecord: () -> Void
    var onImport: () -> Void
    var onSettings: () -> Void

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    intelligenceBanner
                    if model.store.meetings.isEmpty {
                        emptyState
                    } else {
                        ForEach(model.store.meetings) { meeting in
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
            Text("회의는 기기 안에 남습니다")
                .font(.title2.weight(.semibold))
            Text("녹음, 받아쓰기, 요약을 iPhone에서 처리합니다. 회의 봇은 들어오지 않습니다.")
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

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("아직 회의가 없습니다")
                .font(.headline)
            Text("녹음을 시작하거나 오디오 파일을 가져오세요. 화면 흐름을 보려면 샘플 회의를 열 수 있습니다.")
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
                if meeting.summary != nil {
                    Text("· 요약 있음")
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
