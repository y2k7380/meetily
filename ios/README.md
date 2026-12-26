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

시뮬레이터에서는 Apple Intelligence와 음성 모델이 기기와 다르게 동작할 수 있습니다. 이 작업 환경의 iOS 27.2 시뮬레이터를 다시 확인한 결과는 다음과 같습니다.

- `SpeechTranscriber.isAvailable`는 false였고, 지원 locale 수는 0이었습니다.
- `DictationTranscriber`는 locale을 54개 보고했지만 `availableCompatibleAudioFormats`가 비어 있었고, 로그는 `Failed to fetch the GeneralASR asset`였습니다.
- `SFSpeechRecognizer`의 온디바이스 한국어 인식은 recognizer 초기화에 실패했고, 네트워크 인식도 `SiriSpeechErrorDomain` 501로 실패했습니다.
- `SystemLanguageModel`은 available이라고 보고했지만 생성은 `ModelManagerError` 1019로 실패했습니다.
- 녹음을 시작하면 마이크 엔진 초기화에서 Core Audio가 `Initialize: RPC timeout. Apparently deadlocked`로 앱을 중단했습니다. 호스트의 기본 입출력 장치는 BlackHole 2ch뿐이었습니다.

`SpeechTranscriber`를 쓸 수 없을 때는 `DictationTranscriber`로 넘어가도록 해 두었습니다. 모델 실행이 실패하면 문장 추출 요약으로 이어집니다. 실제 받아쓰기와 온디바이스 요약은 음성 자산과 마이크를 쓸 수 있는 환경에서 확인해야 합니다.

## 성능과 최신 API

- 받아쓰기 전에 locale을 예약하고, 실제로 쓸 수 있는 오디오 포맷이 있을 때만 해당 전사기를 선택합니다.
- `SpeechAnalyzer`는 사용자 시작 우선순위와 모델 유지 옵션으로 만들고, 시작 전에 `prepareToAnalyze`로 예열합니다.
- `SpeechDetector`로 말하는 구간을 표시하고, 회의 용어를 `AnalysisContext`에 넣습니다.
- 오디오 탭에서는 레벨 표시를 약 12Hz로 제한해 화면 갱신을 줄입니다.
- 요약은 `tokenCount`와 모델 `contextSize`에 맞춰 나눕니다. 문자 수 기준 분할은 토큰 계산이 실패할 때만 사용합니다.
- 온디바이스 모델은 앱에서 한 번 만들고 `prewarm`으로 첫 요약 지연을 줄입니다. Private Cloud Compute 모델도 켠 경우에만 한 번 만들어 재사용합니다.

## 테스트

```sh
cd ios
xcodebuild -scheme Meetily -destination 'platform=iOS Simulator,name=iPhone 27.2' -derivedDataPath DerivedData test
```
