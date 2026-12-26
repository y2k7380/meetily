import Foundation
import FoundationModels

@Generable
struct GeneratedMeetingSummary {
    @Guide(description: "회의를 짧게 부르는 제목")
    var title: String

    @Guide(description: "회의 전체를 두세 문장으로 설명")
    var overview: String

    @Guide(description: "핵심 내용. 최대 6개")
    var keyPoints: [String]

    @Guide(description: "회의에서 내려진 결정. 없으면 빈 배열")
    var decisions: [String]

    @Guide(description: "담당자가 있으면 이름과 함께 적은 할 일. 없으면 빈 배열")
    var actionItems: [String]

    @Guide(description: "회의에서 답이 나오지 않은 질문. 없으면 빈 배열")
    var openQuestions: [String]

    @Guide(description: "주요 주제. 최대 5개")
    var topics: [String]
}

enum IntelligenceAvailability: Equatable {
    case onDevice
    case unavailable(String)

    var label: String {
        switch self {
        case .onDevice:
            return "온디바이스 Apple Intelligence를 사용할 수 있습니다. 실행에 실패하면 문장 추출로 정리합니다."
        case .unavailable(let reason):
            return reason
        }
    }
}

@MainActor
final class MeetingIntelligence: ObservableObject {
    @Published private(set) var availability: IntelligenceAvailability = .unavailable("모델 상태를 확인하는 중")
    private let systemModel = SystemLanguageModel.default
    private var cloudModel: PrivateCloudComputeLanguageModel?
    private var warmedSession: LanguageModelSession?

    func refreshAvailability() {
        let model = systemModel
        switch model.availability {
        case .available:
            availability = .onDevice
            warmUp()
        case .unavailable(.deviceNotEligible):
            availability = .unavailable("이 기기는 Apple Intelligence를 지원하지 않습니다. 요약은 기기 안 문장 추출로 만듭니다.")
        case .unavailable(.appleIntelligenceNotEnabled):
            availability = .unavailable("설정에서 Apple Intelligence를 켜면 온디바이스 요약을 사용할 수 있습니다.")
        case .unavailable(.modelNotReady):
            availability = .unavailable("온디바이스 모델을 준비하는 중입니다. 그동안은 문장 추출 요약을 사용합니다.")
        @unknown default:
            availability = .unavailable("온디바이스 모델을 아직 사용할 수 없습니다.")
        }
    }

    private func warmUp() {
        guard warmedSession == nil else { return }
        let session = LanguageModelSession(model: systemModel, instructions: summaryInstructions)
        session.prewarm()
        warmedSession = session
    }

    func summarize(meeting: Meeting, allowPrivateCloudCompute: Bool) async -> MeetingSummary {
        refreshAvailability()
        let transcript = meeting.minutesSourceText
        guard !transcript.isEmpty else {
            return ExtractiveSummary.make(title: meeting.title, transcript: "")
        }

        if allowPrivateCloudCompute, let cloud = await summarizeWithPrivateCloud(meeting: meeting, transcript: transcript) {
            return cloud
        }

        if case .onDevice = availability {
            do {
                return try await summarizeOnDevice(meeting: meeting, transcript: transcript)
            } catch {
                var fallback = ExtractiveSummary.make(title: meeting.title, transcript: transcript)
                fallback.overview = "온디바이스 모델을 실행하지 못해 문장 추출로 정리했습니다. \(fallback.overview)"
                return fallback
            }
        }

        return ExtractiveSummary.make(title: meeting.title, transcript: transcript)
    }

    func answer(question: String, meeting: Meeting, allowPrivateCloudCompute: Bool) async -> String {
        refreshAvailability()
        let transcript = clipped(meeting.minutesSourceText, limit: 6000)
        guard !transcript.isEmpty else {
            return "이 회의에는 아직 받아쓰기나 메모가 없습니다."
        }

        let prompt = """
        아래 회의 받아쓰기만 근거로 질문에 답하세요. 받아쓰기에 없는 내용은 모른다고 말하세요.
        질문: \(question)

        받아쓰기:
        \(transcript)
        """

        if allowPrivateCloudCompute {
            let model = PrivateCloudComputeLanguageModel()
            if model.isAvailable {
                do {
                    let session = LanguageModelSession(
                        model: model,
                        instructions: "당신은 회의 기록을 바탕으로만 답하는 도우미입니다. 한국어로 짧고 정확하게 답하세요."
                    )
                    let response = try await session.respond(
                        to: prompt,
                        contextOptions: ContextOptions(reasoningLevel: .moderate)
                    )
                    return response.content
                } catch {
                    // Fall through to the on-device model.
                }
            }
        }

        if case .onDevice = availability {
            do {
                let session = LanguageModelSession(
                    instructions: "당신은 회의 기록을 바탕으로만 답하는 도우미입니다. 한국어로 짧고 정확하게 답하세요."
                )
                let response = try await session.respond(to: prompt)
                return response.content
            } catch {
                return ExtractiveSummary.answer(question: question, transcript: meeting.minutesSourceText)
            }
        }

        return ExtractiveSummary.answer(question: question, transcript: meeting.minutesSourceText)
    }

    func answerAcross(question: String, meetings: [Meeting], allowPrivateCloudCompute: Bool) async -> String {
        let corpus = meetings.prefix(8).map { meeting in
            "회의: \(meeting.title)\n\(clipped(meeting.minutesSourceText, limit: 900))"
        }
        .joined(separator: "\n\n")
        guard !corpus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "질문할 회의 기록이 없습니다."
        }
        if allowPrivateCloudCompute || availability == .onDevice {
            let combined = Meeting(
                title: "여러 회의",
                segments: [TranscriptSegment(start: 0, end: 0, text: corpus)]
            )
            return await answer(
                question: question,
                meeting: combined,
                allowPrivateCloudCompute: allowPrivateCloudCompute
            )
        }
        return ExtractiveSummary.answer(question: question, transcript: corpus)
    }

    func followUpDraft(for meeting: Meeting, allowPrivateCloudCompute: Bool) async -> String {
        let fallback = FollowUpDraft.make(meeting)
        refreshAvailability()
        guard case .onDevice = availability else { return fallback }
        let prompt = """
        아래 회의록을 바탕으로 참석자에게 보낼 짧은 후속 메시지를 한국어로 작성하세요.
        결정과 할 일만 넣고, 기록에 없는 약속은 만들지 마세요.

        \(MeetingMarkdown.export(meeting))
        """
        do {
            let session = LanguageModelSession(model: systemModel, instructions: "회의 후속 메시지를 짧고 분명하게 씁니다.")
            let response = try await session.respond(to: prompt)
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? fallback : text
        } catch {
            return fallback
        }
    }

    private func summarizeOnDevice(meeting: Meeting, transcript: String) async throws -> MeetingSummary {
        let model = systemModel
        let chunks = await tokenChunks(transcript)
        if chunks.count == 1 {
            return try await generateSummary(
                model: model,
                title: meeting.title,
                transcript: chunks[0],
                source: .onDeviceModel
            )
        }

        var partials: [String] = []
        for (index, piece) in chunks.enumerated() {
            let session = LanguageModelSession(
                model: model,
                instructions: "회의 받아쓰기 일부를 한국어로 짧게 요약하세요. 결정과 할 일이 있으면 포함하세요."
            )
            let response = try await session.respond(to: "부분 \(index + 1):\n\(piece)")
            partials.append(response.content)
        }
        return try await generateSummary(
            model: model,
            title: meeting.title,
            transcript: partials.joined(separator: "\n"),
            source: .onDeviceModel
        )
    }

    private func summarizeWithPrivateCloud(meeting: Meeting, transcript: String) async -> MeetingSummary? {
        let model = cloudModel ?? PrivateCloudComputeLanguageModel()
        cloudModel = model
        guard model.isAvailable else { return nil }
        do {
            let session = LanguageModelSession(
                model: model,
                instructions: summaryInstructions
            )
            let response = try await session.respond(
                to: "회의 제목: \(meeting.title)\n\n받아쓰기:\n\(clipped(transcript, limit: 24000))",
                generating: GeneratedMeetingSummary.self,
                contextOptions: ContextOptions(reasoningLevel: .moderate)
            )
            return map(response.content, source: .privateCloudCompute, fallbackTitle: meeting.title)
        } catch {
            return nil
        }
    }

    private func generateSummary(
        model: SystemLanguageModel,
        title: String,
        transcript: String,
        source: SummarySource
    ) async throws -> MeetingSummary {
        let session = LanguageModelSession(model: model, instructions: summaryInstructions)
        let response = try await session.respond(
            to: "회의 제목: \(title)\n\n받아쓰기:\n\(transcript)",
            generating: GeneratedMeetingSummary.self
        )
        return map(response.content, source: source, fallbackTitle: title)
    }

    private var summaryInstructions: String {
        """
        회의 받아쓰기를 읽고 한국어로 정리하세요.
        받아쓰기에 없는 결정, 이름, 날짜를 만들지 마세요.
        핵심, 결정, 할 일, 남은 질문, 주제를 구분하세요.
        """
    }

    private func map(_ generated: GeneratedMeetingSummary, source: SummarySource, fallbackTitle: String) -> MeetingSummary {
        MeetingSummary(
            title: generated.title.isEmpty ? fallbackTitle : generated.title,
            overview: generated.overview,
            keyPoints: generated.keyPoints,
            decisions: generated.decisions,
            actionItems: generated.actionItems,
            openQuestions: generated.openQuestions,
            topics: generated.topics,
            source: source,
            generatedAt: Date()
        )
    }

    private func tokenChunks(_ text: String) async -> [String] {
        let budget = max(400, systemModel.contextSize - 900)
        do {
            let total = try await systemModel.tokenCount(for: text)
            if total <= budget {
                return [text]
            }
        } catch {
            return chunk(text, limit: 2800)
        }

        var chunks: [String] = []
        var current = ""
        for sentence in ExtractiveSummary.splitSentences(text) {
            let candidate = current.isEmpty ? sentence : current + " " + sentence
            let tokens = (try? await systemModel.tokenCount(for: candidate)) ?? candidate.count
            if tokens > budget, !current.isEmpty {
                chunks.append(current)
                current = sentence
            } else {
                current = candidate
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks.isEmpty ? chunk(text, limit: 2800) : chunks
    }

    private func chunk(_ text: String, limit: Int) -> [String] {
        guard text.count > limit else { return [text] }
        var chunks: [String] = []
        var current = ""
        for sentence in ExtractiveSummary.splitSentences(text) {
            if current.count + sentence.count + 1 > limit, !current.isEmpty {
                chunks.append(current)
                current = sentence
            } else {
                current = current.isEmpty ? sentence : current + " " + sentence
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks.isEmpty ? [String(text.prefix(limit))] : chunks
    }

    private func clipped(_ text: String, limit: Int) -> String {
        if text.count <= limit { return text }
        return String(text.prefix(limit))
    }
}
