import Foundation

enum SampleMeeting {
    static func make() -> Meeting {
        let segments = [
            TranscriptSegment(start: 0, end: 6, text: "오늘은 iOS 회의록 앱의 첫 빌드를 점검합니다.", speaker: "진행"),
            TranscriptSegment(start: 6, end: 14, text: "녹음과 받아쓰기는 기기 안에서 처리하고, 요약도 기본적으로 온디바이스 모델을 씁니다.", speaker: "진행"),
            TranscriptSegment(start: 14, end: 22, text: "민수 씨가 금요일까지 마이크 권한 문구를 다듬기로 했습니다.", speaker: "민수"),
            TranscriptSegment(start: 22, end: 30, text: "긴 회의는 사용자가 직접 켰을 때만 Private Cloud Compute를 사용하기로 결정했습니다.", speaker: "진행"),
            TranscriptSegment(start: 30, end: 38, text: "다음 회의 전에 한국어와 영어 받아쓰기 모델을 각각 확인해 주세요.", speaker: "진행")
        ]
        let summary = MeetingSummary(
            title: "iOS 빌드 점검",
            overview: "회의록 앱은 녹음, 받아쓰기, 요약을 기기 안에서 처리하고, 긴 회의용 클라우드 모델은 사용자가 켰을 때만 쓰기로 했습니다.",
            keyPoints: [
                "녹음과 받아쓰기는 기기 안에서 처리합니다.",
                "기본 요약은 온디바이스 모델을 사용합니다."
            ],
            decisions: [
                "Private Cloud Compute는 사용자가 직접 켰을 때만 사용합니다."
            ],
            actionItems: [
                "민수: 금요일까지 마이크 권한 문구 다듬기",
                "다음 회의 전 한국어·영어 받아쓰기 모델 확인"
            ],
            openQuestions: ["권한 문구는 누가 최종 확인할까요?"],
            topics: ["온디바이스 처리", "권한 문구", "요약 모델"],
            source: .extractiveFallback,
            generatedAt: Date()
        )
        return Meeting(
            title: "샘플 · iOS 빌드 점검",
            createdAt: Date().addingTimeInterval(-3600),
            duration: 38,
            localeIdentifier: "ko-KR",
            segments: segments,
            summary: summary,
            notes: "샘플 회의입니다. 실제 녹음이 아닙니다.",
            followUps: summary.actionItems.map { FollowUp(text: $0) },
            isSample: true
        )
    }
}
