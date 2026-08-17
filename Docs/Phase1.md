# Phase 1 - 프로젝트 생성 및 기본 SwiftUI 화면

## 구현 내용

- Xcode 27.0 beta / iOS 27.0 SDK 기준의 SwiftUI iOS 앱 프로젝트를 생성했다.
- 앱 첫 화면은 오늘 시간표 중심의 `TabView` 구조로 구성했다.
- 오늘, 주간, 설정 탭을 만들고 이후 Phase에서 실제 데이터와 편집 기능을 붙일 수 있도록 화면을 분리했다.
- 오늘 화면에는 샘플 현재 수업, 다음 수업, 오늘 시간표 목록, 진행률 UI를 배치했다.

## Xcode 설정

- Main App Target: `SchoolTimetable`
- Bundle Identifier: `com.thisiskakao.SchoolTimetable`
- Deployment Target: `iOS 27.0`
- Swift Language Version: `Swift 6`
- UI Framework: `SwiftUI`
- Info.plist: Xcode generated plist 사용
- Signing: Automatic signing, Team은 Xcode에서 실제 Apple Developer Team 선택 필요
- App Groups: Phase 7에서 Widget Extension과 함께 추가 예정
- Widget Extension: Phase 6에서 추가 예정
- Live Activity: Phase 8에서 ActivityKit capability와 함께 추가 예정

## 생성한 파일

- `SchoolTimetable.xcodeproj/project.pbxproj`
- `SchoolTimetable/SchoolTimetableApp.swift`
- `SchoolTimetable/Views/ContentView.swift`
- `SchoolTimetable/Views/TodayView.swift`
- `SchoolTimetable/Assets.xcassets/Contents.json`
- `SchoolTimetable/Assets.xcassets/AccentColor.colorset/Contents.json`
- `SchoolTimetable/Assets.xcassets/AppIcon.appiconset/Contents.json`

## 코드 역할

- `SchoolTimetableApp.swift`: SwiftUI 앱 진입점이다.
- `ContentView.swift`: 오늘, 주간, 설정 탭과 각 탭의 `NavigationStack`을 제공한다.
- `TodayView.swift`: Phase 1용 샘플 데이터를 사용해 최종 앱의 메인 화면 방향을 먼저 구현한다.
- `Assets.xcassets`: 앱 아이콘과 accent color catalog 자리다.

## 빌드 및 테스트

현재 시스템의 `xcode-select`가 Command Line Tools를 가리키므로, 터미널 빌드는 `DEVELOPER_DIR`를 지정해서 실행한다.

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
xcodebuild -project SchoolTimetable.xcodeproj \
  -scheme SchoolTimetable \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

검증 결과:

- `SchoolTimetable.xcodeproj` 파싱 성공
- iOS Simulator SDK 27.0 Debug 빌드 성공

## 발생 가능한 오류

- `xcodebuild requires Xcode`: `xcode-select`가 Command Line Tools를 바라볼 때 발생한다. 위 빌드 명령처럼 `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer`를 붙인다.
- Signing 오류: Xcode에서 프로젝트를 열고 `SchoolTimetable` target의 Signing Team을 선택한다.
- AppIcon 경고: Phase 1에서는 아이콘 파일을 아직 넣지 않았다. 실제 배포 전 1024x1024 앱 아이콘을 추가한다.

## 다음 단계

Phase 2에서는 `Models/`를 만들고 `Timetable`, `ClassPeriod`, `SchoolDay`, `AppSettings`를 `Codable`, `Identifiable`, Swift Concurrency 친화 구조로 구현한다.
