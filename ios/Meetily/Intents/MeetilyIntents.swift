import AppIntents
import Foundation

struct StartRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "회의 녹음 시작"
    static var description = IntentDescription("Meetily에서 회의 녹음과 받아쓰기를 시작합니다.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            AppRouter.shared.pendingStartRecording = true
        }
        return .result()
    }
}

struct OpenLatestMeetingIntent: AppIntent {
    static var title: LocalizedStringResource = "최근 회의 열기"
    static var description = IntentDescription("가장 최근 회의의 받아쓰기와 요약을 엽니다.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let store = MeetingStore()
            AppRouter.shared.pendingMeetingID = store.meetings.first?.id
        }
        return .result()
    }
}

struct MeetilyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRecordingIntent(),
            phrases: [
                "\(.applicationName)에서 회의 녹음 시작",
                "Start a meeting recording in \(.applicationName)"
            ],
            shortTitle: "회의 녹음",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: OpenLatestMeetingIntent(),
            phrases: [
                "\(.applicationName) 최근 회의 열기",
                "Open the latest meeting in \(.applicationName)"
            ],
            shortTitle: "최근 회의",
            systemImageName: "text.alignleft"
        )
    }
}
