# Meetily for iOS

Meetily의 회의 녹음, 받아쓰기, 요약을 iPhone과 iPad에서 네이티브로 실행하는 앱입니다. 데스크톱 앱의 Tauri/Rust 파이프라인을 그대로 옮기지 않고, iOS 27의 온디바이스 음성·언어 모델로 같은 개인정보 원칙을 지킵니다.

## 기능

- 마이크 녹음과 실시간 받아쓰기. `SpeechAnalyzer`와 `SpeechTranscriber`를 사용합니다.
- 오디오 파일 가져오기와 다시 받아쓰기. iOS 27 `AssetInputSequenceProvider`를 사용합니다.
- 회의 요약: 핵심, 결정, 할 일, 주제. 기본은 온디바이스 `SystemLanguageModel`입니다.
- 회의 내용에 질문하기.
- Apple Intelligence를 쓸 수 없으면 Natural Language 문장 추출로 요약과 질문을 처리합니다.
- 받아쓰기 번역(`Translation`), 메모의 Writing Tools, 단축어용 App Intents.
- 녹음 파일, 받아쓰기, 메모는 앱 저장소에만 둡니다.

Private Cloud Compute는 설정에서 직접 켰을 때만 사용합니다. 이 모델은 `com.apple.developer.private-cloud-compute` 관리형 권한이 필요하고, 권한이 없으면 온디바이스 모델로 돌아갑니다. 기본값은 꺼짐이라 받아쓰기 텍스트가 기기 밖으로 나가지 않습니다.

iPhone은 다른 앱의 시스템 오디오를 데스크톱처럼 함께 섞어 녹음하지 않습니다. 이 앱은 마이크 입력과 가져온 오디오 파일을 처리합니다.

## 빌드

Xcode 27과 iOS 27 SDK가 필요합니다.

```sh
cd ios
xcodegen generate
xcodebuild -scheme Meetily -destination 'platform=iOS Simulator,name=iPhone 27.2' -derivedDataPath DerivedData build
```

시뮬레이터에서는 Apple Intelligence와 음성 모델이 기기와 다르게 동작할 수 있습니다. 이 작업 환경의 iOS 27.2 시뮬레이터는 `SystemLanguageModel`을 사용 가능하다고 보고했지만 요약 생성은 `ModelManagerError`로 실패했고, `SpeechTranscriber.isAvailable`도 꺼져 있었습니다. 호스트 오디오 입력이 BlackHole 가상 장치라 마이크 엔진을 열면 Core Audio가 시뮬레이터 앱을 중단했습니다. 실제 받아쓰기와 온디바이스 요약은 Apple Intelligence와 마이크를 쓸 수 있는 iPhone에서 확인하세요. 모델 실행이 실패하면 앱은 문장 추출 요약으로 이어지고, 받아쓰기를 쓸 수 없으면 녹음 파일만 저장합니다.

## 테스트

```sh
cd ios
xcodebuild -scheme Meetily -destination 'platform=iOS Simulator,name=iPhone 27.2' -derivedDataPath DerivedData test
```
