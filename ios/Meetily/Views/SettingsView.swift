import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("받아쓰기") {
                    Picker("언어", selection: $model.settings.transcriptionLocaleIdentifier) {
                        Text("한국어").tag("ko-KR")
                        Text("English").tag("en-US")
                        Text("日本語").tag("ja-JP")
                    }
                    Text("SpeechAnalyzer가 고른 언어의 온디바이스 모델을 내려받아 사용합니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("요약") {
                    Toggle("녹음이 끝나면 자동으로 요약", isOn: $model.settings.autoSummarize)
                    Toggle("긴 회의에 Private Cloud Compute 사용", isOn: $model.settings.usePrivateCloudCompute)
                    Text("기본값은 꺼짐입니다. 켜면 받아쓰기 텍스트가 Apple Private Cloud Compute로 전달될 수 있습니다. 이 기능은 Apple의 관리형 권한이 있는 빌드에서만 동작하고, 권한이 없으면 온디바이스 모델로 돌아갑니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(model.intelligence.availability.label)
                        .font(.footnote)
                }

                Section("개인정보") {
                    Text("녹음 파일, 받아쓰기, 메모는 이 기기의 앱 저장소에만 둡니다. 회의 봇이나 외부 계정은 사용하지 않습니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("설정")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
            .onAppear {
                model.intelligence.refreshAvailability()
            }
        }
    }
}
