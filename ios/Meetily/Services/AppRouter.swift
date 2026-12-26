import Foundation

@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var pendingStartRecording = false
    @Published var pendingMeetingID: UUID?
}
