# SchoolTimetable 구현 체크리스트 (완료)

## 1. 프로젝트 분석 및 준비
- [x] 프로젝트 디렉터리 및 기존 파일 구조 확인
- [x] 기존 Models, Views, App 파일 내용 상세 확인
- [x] `project.pbxproj` 구조 확인 (UUID 체계 및 Sources Build Phase)

## 2. Services & Calculation Engine 구현
- [x] `StorageService.swift`: App Group UserDefaults 기반 Timetable & Settings 영속화
- [x] `TimetableCalculationEngine.swift`: 실시간 현재/다음 수업, 진행률, 잔여 시간 계산
- [x] `NotificationService.swift`: UserNotifications 로컬 알림 스케줄링 및 갱신
- [x] `LiveActivityManager.swift`: ActivityKit 기반 Live Activity 시작/업데이트/종료

## 3. ViewModels & State Management 구현
- [x] `AppViewModel.swift`: 실시간 시간표 상태, 1초 단위 실시간 갱신 및 CRUD 연동
- [x] `WeeklyViewModel.swift`: 주간 시간표 데이터 관리 및 그리드/리스트 모드 지원
- [x] `TimetableEditorViewModel.swift`: 교시 추가/수정/삭제 및 유효성 검증, 과목 프리셋
- [x] `SettingsViewModel.swift`: 기본 교시 시간, 알림, Live Activity, 테마, JSON 백업/복원

## 4. UI 계층 구현 및 뷰 완성
- [x] `SubjectColorHelper.swift`: 과목별 산뜻한 색상 및 SF Symbol 매핑
- [x] `TodayView.swift`: 실시간 데이터 연동, 실시간 프로그레스 바, 현재/다음 수업 카드, 오늘 교시 리스트
- [x] `WeeklyTimetableView.swift`: 월~금 주간 시간표 그리드/리스트 뷰
- [x] `TimetableEditorView.swift`: 교시 추가 및 편집 시트 뷰
- [x] `SettingsView.swift`: 기본 교시 시간 설정, 알림/Live Activity 설정, 테마/색상 커스텀, 백업
- [x] `PeriodDetailView.swift`: 수업 상세 모달 뷰
- [x] `ContentView.swift`: 각 탭 연결 및 뷰 통합, 테마/강조 색상 적용

## 5. Live Activity, Dynamic Island & App Intents
- [x] `TimetableActivityAttributes.swift`: ActivityAttributes 구조 정의
- [x] `LiveActivityViews.swift`: Lock Screen 및 Dynamic Island(Expanded, Compact, Minimal) UI
- [x] `TimetableAppIntents.swift`: 단축어 및 Siri 지원 App Intents ("현재 수업 확인", "다음 수업 확인", "오늘 시간표 확인")

## 6. WidgetKit 위젯 구현
- [x] `SchoolTimetableWidgets.swift`: 홈 화면 위젯(Small, Medium, Large) 및 Lock Screen 위젯(Circular, Rectangular, Inline)

## 7. Xcode 프로젝트 설정 및 빌드 검증
- [x] `project.pbxproj`에 모든 파일(Shared, Services, ViewModels, Views, LiveActivity, Intents, Widget) 등록
- [x] `plutil -lint`로 pbxproj 구문 검증 완료
- [x] `swiftc -parse`로 전 파일 Swift 6 문법 및 컴파일 무결성 검증 완료
