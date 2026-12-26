import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    var store = MeetingStore()
    var settings = AppSettings()
    var recorder = MeetingRecorder()
    var intelligence = MeetingIntelligence()

    @Published var selectedMeetingID: UUID?
    @Published var recordingTitle = ""
    @Published var isRecordingPresented = false
    @Published var importError: String?
    @Published var isImporting = false
    @Published var importStatus = ""

    private var cancellables = Set<AnyCancellable>()

    init() {
        store.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        settings.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        recorder.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        intelligence.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
    }

    func startRecording() {
        recordingTitle = ""
        isRecordingPresented = true
    }

    func finishRecording() async {
        let result = await recorder.stop()
        let typed = recordingTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = typed.isEmpty ? defaultTitle(for: Date()) : typed
        var meeting = Meeting(
            title: title,
            duration: result.duration,
            localeIdentifier: result.locale,
            segments: result.segments,
            audioFileName: result.audioURL == nil ? nil : "recording.caf"
        )
        if let audioURL = result.audioURL {
            let destination = store.folder(for: meeting.id).appendingPathComponent("recording.caf")
            if audioURL != destination {
                try? FileManager.default.removeItem(at: destination)
                try? FileManager.default.moveItem(at: audioURL, to: destination)
            }
        }
        store.upsert(meeting)
        selectedMeetingID = meeting.id
        isRecordingPresented = false

        if settings.autoSummarize, !meeting.transcriptText.isEmpty {
            meeting.summary = await intelligence.summarize(
                meeting: meeting,
                allowPrivateCloudCompute: settings.usePrivateCloudCompute
            )
            if let generated = meeting.summary?.title, !generated.isEmpty, meeting.title.hasPrefix("회의 ") {
                meeting.title = generated
            }
            meeting.syncFollowUps()
            store.upsert(meeting)
        }
    }

    func importAudio(from url: URL) async {
        isImporting = true
        importError = nil
        importStatus = "오디오를 가져오는 중"
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
            isImporting = false
            importStatus = ""
        }

        let meetingID = UUID()
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
        let destination = store.folder(for: meetingID).appendingPathComponent("import.\(ext)")
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: url, to: destination)
            importStatus = "기기 안에서 받아쓰는 중"
            let result = try await FileTranscriber.transcribe(
                url: destination,
                localeIdentifier: settings.transcriptionLocaleIdentifier
            )
            var meeting = Meeting(
                id: meetingID,
                title: url.deletingPathExtension().lastPathComponent,
                duration: result.duration,
                localeIdentifier: result.locale,
                segments: result.segments,
                audioFileName: destination.lastPathComponent
            )
            store.upsert(meeting)
            selectedMeetingID = meeting.id
            if settings.autoSummarize, !meeting.transcriptText.isEmpty {
                importStatus = "요약을 만드는 중"
                meeting.summary = await intelligence.summarize(
                    meeting: meeting,
                    allowPrivateCloudCompute: settings.usePrivateCloudCompute
                )
                meeting.syncFollowUps()
                store.upsert(meeting)
            }
        } catch {
            importError = error.localizedDescription
            try? FileManager.default.removeItem(at: store.folder(for: meetingID))
        }
    }

    func summarize(_ meeting: Meeting) async {
        var updated = meeting
        updated.summary = await intelligence.summarize(
            meeting: meeting,
            allowPrivateCloudCompute: settings.usePrivateCloudCompute
        )
        updated.syncFollowUps()
        store.upsert(updated)
    }

    func renameSpeaker(meetingID: UUID, segmentID: UUID, speaker: String) {
        guard var meeting = store.meeting(id: meetingID),
              let index = meeting.segments.firstIndex(where: { $0.id == segmentID }) else { return }
        meeting.segments[index].speaker = speaker.trimmingCharacters(in: .whitespacesAndNewlines)
        store.upsert(meeting)
    }

    func updateSegmentText(meetingID: UUID, segmentID: UUID, text: String) {
        guard var meeting = store.meeting(id: meetingID),
              let index = meeting.segments.firstIndex(where: { $0.id == segmentID }) else { return }
        meeting.segments[index].text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        store.upsert(meeting)
    }

    func toggleFollowUp(meetingID: UUID, followUpID: UUID) {
        guard var meeting = store.meeting(id: meetingID),
              let index = meeting.followUps.firstIndex(where: { $0.id == followUpID }) else { return }
        meeting.followUps[index].isDone.toggle()
        if !meeting.followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            meeting.followUpDraft = FollowUpDraft.make(meeting)
        }
        store.upsert(meeting)
    }

    func makeFollowUpDraft(for meeting: Meeting) async {
        var updated = meeting
        updated.followUpDraft = await intelligence.followUpDraft(
            for: meeting,
            allowPrivateCloudCompute: settings.usePrivateCloudCompute
        )
        store.upsert(updated)
    }

    private func defaultTitle(for date: Date) -> String {
        "회의 \(date.formatted(date: .abbreviated, time: .shortened))"
    }
}
