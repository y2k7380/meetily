import XCTest
@testable import Meetily

final class MeetingLogicTests: XCTestCase {
    func testTimestampFormatting() {
        XCTAssertEqual(TranscriptFormatting.timestamp(0), "0:00")
        XCTAssertEqual(TranscriptFormatting.timestamp(75), "1:15")
        XCTAssertEqual(TranscriptFormatting.duration(3723), "1:02:03")
    }

    func testExtractiveSummaryFindsDecisionsAndActions() {
        let transcript = "오늘은 배포 범위를 정합니다. 금요일까지 권한 문구를 다듬기로 결정했습니다. 다음 회의 전에 받아쓰기 모델을 확인해 주세요."
        let summary = ExtractiveSummary.make(title: "점검", transcript: transcript)
        XCTAssertFalse(summary.overview.isEmpty)
        XCTAssertFalse(summary.keyPoints.isEmpty)
        XCTAssertTrue(summary.decisions.contains { $0.contains("결정") })
        XCTAssertTrue(summary.actionItems.contains { $0.contains("까지") || $0.contains("주세요") })
        XCTAssertEqual(summary.source, .extractiveFallback)
    }

    func testMarkdownExportIncludesTranscriptAndSampleMark() {
        let meeting = SampleMeeting.make()
        let markdown = MeetingMarkdown.export(meeting)
        XCTAssertTrue(markdown.contains("# \(meeting.title)"))
        XCTAssertTrue(markdown.contains("샘플 회의"))
        XCTAssertTrue(markdown.contains("Private Cloud Compute"))
        XCTAssertTrue(markdown.contains("## 받아쓰기"))
    }

    func testQuestionFallbackUsesTranscriptSentences() {
        let answer = ExtractiveSummary.answer(
            question: "무엇을 결정했나요?",
            transcript: "일정은 그대로 둡니다. 클라우드 모델은 사용자가 켰을 때만 쓰기로 결정했습니다."
        )
        XCTAssertTrue(answer.contains("결정"))
    }
}
