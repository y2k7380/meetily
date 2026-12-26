import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var router = AppRouter.shared
    @State private var showImporter = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            MeetingListView(
                onRecord: { model.startRecording() },
                onImport: { showImporter = true },
                onSettings: { showSettings = true }
            )
            .navigationDestination(item: $model.selectedMeetingID) { id in
                MeetingDetailView(meetingID: id)
            }
        }
        .fullScreenCover(isPresented: $model.isRecordingPresented) {
            RecordingView()
                .environmentObject(model)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(model)
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.audio, .mpeg4Audio, .wav, .aiff, .mp3],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await model.importAudio(from: url) }
            case .failure(let error):
                model.importError = error.localizedDescription
            }
        }
        .overlay {
            if model.isImporting {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(model.importStatus)
                            .font(.subheadline)
                    }
                    .padding(24)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
        }
        .alert("가져오지 못했습니다", isPresented: Binding(
            get: { model.importError != nil },
            set: { if !$0 { model.importError = nil } }
        )) {
            Button("확인", role: .cancel) { model.importError = nil }
        } message: {
            Text(model.importError ?? "")
        }
        .onAppear {
            model.intelligence.refreshAvailability()
            consumeRouter()
        }
        .onChange(of: router.pendingStartRecording) { _, pending in
            if pending { consumeRouter() }
        }
        .onChange(of: router.pendingMeetingID) { _, _ in
            consumeRouter()
        }
    }

    private func consumeRouter() {
        if router.pendingStartRecording {
            router.pendingStartRecording = false
            model.startRecording()
        }
        if let id = router.pendingMeetingID {
            router.pendingMeetingID = nil
            model.selectedMeetingID = id
        }
    }
}

extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}
