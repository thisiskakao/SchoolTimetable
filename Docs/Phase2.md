# Phase 2 - 시간표 데이터 모델

## 구현 내용

- 시간표 저장의 중심 모델인 `Timetable`을 추가했다.
- 개별 수업 모델인 `ClassPeriod`를 요구사항 필드에 맞춰 구현했다.
- 월요일부터 금요일까지의 학교 요일 타입 `SchoolWeekday`와 일자별 묶음 `SchoolDay`를 추가했다.
- 설정 저장 모델 `AppSettings`를 추가해 교시 시간, Live Activity, 알림, 테마 설정을 확장 가능하게 만들었다.
- 모든 핵심 모델은 로컬 저장과 App Group 공유를 고려해 `Codable`을 지원한다.

## Xcode 설정

- Main App Target `SchoolTimetable`의 Sources에 다음 파일을 추가했다.
- Widget Extension은 아직 만들지 않았으므로 target membership은 Main App만 갖는다.
- App Group, WidgetKit, ActivityKit capability는 각각 Phase 7, Phase 6, Phase 8에서 추가한다.

## 생성한 파일

- `SchoolTimetable/Models/ClassPeriod.swift`
- `SchoolTimetable/Models/SchoolDay.swift`
- `SchoolTimetable/Models/Timetable.swift`
- `SchoolTimetable/Models/AppSettings.swift`

## 코드 역할

- `ClassPeriod.swift`: 과목, 교시, 교사, 교실, 시작/종료 시간을 담고 시간 비교에 필요한 분 단위 계산을 제공한다.
- `SchoolDay.swift`: 월-금 요일 표현과 화면 표시용 정렬 규칙을 제공한다.
- `Timetable.swift`: 수업 목록, 휴일, 생성/수정 시각을 관리하고 수업 추가, 수정, 삭제 API를 제공한다.
- `AppSettings.swift`: 기본 교시 시간, Live Activity 자동 시작/종료, 알림, 테마 설정을 저장한다.

## 빌드 직전 상태

요청에 따라 실제 빌드 명령은 실행하지 않았다. 다음 명령을 실행하면 Phase 2 빌드 검증을 진행할 수 있다.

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

## 다음 단계

Phase 3에서는 `TimetableStore`를 추가해 `UserDefaults` 또는 App Group 저장소로 `Timetable`과 `AppSettings`를 읽고 쓰도록 만든다.
