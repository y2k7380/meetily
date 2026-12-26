import Foundation

@MainActor
final class MeetingStore: ObservableObject {
    @Published private(set) var meetings: [Meeting] = []

    private let fileManager = FileManager.default
    private let rootURL: URL

    init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
        } else {
            let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.rootURL = base.appendingPathComponent("Meetily", isDirectory: true)
        }
        try? fileManager.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
        load()
    }

    func meeting(id: UUID) -> Meeting? {
        meetings.first { $0.id == id }
    }

    func audioURL(for meeting: Meeting) -> URL? {
        guard let name = meeting.audioFileName else { return nil }
        let url = folder(for: meeting.id).appendingPathComponent(name)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func folder(for id: UUID) -> URL {
        let url = rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func upsert(_ meeting: Meeting) {
        if let index = meetings.firstIndex(where: { $0.id == meeting.id }) {
            meetings[index] = meeting
        } else {
            meetings.insert(meeting, at: 0)
        }
        meetings.sort { $0.createdAt > $1.createdAt }
        save(meeting)
    }

    func delete(_ meeting: Meeting) {
        meetings.removeAll { $0.id == meeting.id }
        try? fileManager.removeItem(at: folder(for: meeting.id))
    }

    func addSampleIfNeeded() {
        guard !meetings.contains(where: \.isSample) else { return }
        upsert(SampleMeeting.make())
    }

    private func load() {
        guard let folders = try? fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: nil
        ) else { return }

        var loaded: [Meeting] = []
        for folder in folders {
            let file = folder.appendingPathComponent("meeting.json")
            guard let data = try? Data(contentsOf: file) else { continue }
            if let meeting = try? JSONDecoder.meetily.decode(Meeting.self, from: data) {
                loaded.append(meeting)
            }
        }
        meetings = loaded.sorted { $0.createdAt > $1.createdAt }
        refreshSampleIfNeeded()
    }

    private func refreshSampleIfNeeded() {
        guard let index = meetings.firstIndex(where: \.isSample) else { return }
        let overview = meetings[index].summary?.overview ?? ""
        let missingFollowUps = meetings[index].followUps.isEmpty
        let missingSpeakers = meetings[index].segments.allSatisfy { $0.speaker.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let missingOpenQuestions = meetings[index].summary?.openQuestions.isEmpty ?? true
        guard overview.contains("ModelManagerError") || overview.contains("요약에 실패") || missingFollowUps || missingSpeakers || missingOpenQuestions else { return }
        var sample = meetings[index]
        let fresh = SampleMeeting.make()
        sample.summary = fresh.summary
        sample.segments = fresh.segments
        sample.notes = fresh.notes
        sample.followUps = fresh.followUps
        meetings[index] = sample
        save(sample)
    }

    private func save(_ meeting: Meeting) {
        let file = folder(for: meeting.id).appendingPathComponent("meeting.json")
        guard let data = try? JSONEncoder.meetily.encode(meeting) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

private extension JSONEncoder {
    static let meetily: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}

private extension JSONDecoder {
    static let meetily: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
