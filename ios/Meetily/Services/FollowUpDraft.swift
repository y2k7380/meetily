import Foundation

enum FollowUpDraft {
    static func make(_ meeting: Meeting) -> String {
        var lines = ["\(meeting.title) 회의 후속입니다.", ""]
        if let summary = meeting.summary {
            if !summary.decisions.isEmpty {
                lines.append("결정")
                lines.append(contentsOf: summary.decisions.map { "- \($0)" })
                lines.append("")
            }
            let open = meeting.followUps.filter { !$0.isDone }.map(\.text)
            let actions = open.isEmpty ? summary.actionItems : open
            if !actions.isEmpty {
                lines.append("할 일")
                lines.append(contentsOf: actions.map { "- \($0)" })
                lines.append("")
            }
            if !summary.openQuestions.isEmpty {
                lines.append("남은 질문")
                lines.append(contentsOf: summary.openQuestions.map { "- \($0)" })
                lines.append("")
            }
        }
        if lines.count == 2 {
            lines.append(meeting.minutesSourceText.isEmpty ? "아직 정리된 회의록이 없습니다." : meeting.previewText)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
