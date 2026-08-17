# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

`SchoolTimetable` — a Korean high-school class-timetable iOS app (SwiftUI, Swift 6 language mode, iOS 27 deployment target, Xcode 27 beta). All UI strings and doc comments are Korean and hardcoded (no localization catalog). `Docs/` holds Korean phase reports describing what was built; `Docs/PhaseFinal.md` is the fullest overview.

## Commands

`xcode-select` on this machine points at Command Line Tools, so `xcodebuild` needs an explicit developer dir:

```sh
# Build the app (or use -scheme SchoolTimetableWidgetExtension)
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  xcodebuild -project SchoolTimetable.xcodeproj -scheme SchoolTimetable \
  -destination 'generic/platform=iOS Simulator' build

# Fast syntax/type-shape check without Xcode (seconds, not minutes)
swiftc -parse $(find SchoolTimetable -name "*.swift")

# Validate the project file after any manual pbxproj edit
plutil -lint SchoolTimetable.xcodeproj/project.pbxproj
# plutil is not sufficient on its own — also confirm Xcode can parse it:
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  xcodebuild -list -project SchoolTimetable.xcodeproj

# UI tests (needs a booted iOS 27 simulator)
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  xcodebuild test -project SchoolTimetable.xcodeproj -scheme SchoolTimetable \
  -destination 'id=<simulator-udid>'
# single test:
#   -only-testing:SchoolTimetableUITests/SchoolTimetableUITests/testAllTabsOpen
```

`SchoolTimetableUITests` is the only test target — UI tests, no unit tests.

## Architecture

### One calculation engine, four surfaces

`TimetableCalculationEngine` is a stateless `struct` and the single source of truth for "what class is happening now." `calculateState(for:at:)` returns a `TimetableCurrentState` covering current/next period, second-precision progress, remaining time, and the mutually exclusive day states (`isBeforeFirstClass`, `isBreakTime`, `isAllClassesFinished`, weekend, holiday).

Four independent surfaces load data from `StorageService.shared` and run that same engine — the app (`AppViewModel`), the widget (`TimetableTimelineProvider`), the Live Activity (via `AppViewModel`), and Siri shortcuts (`TimetableAppIntents`). Never recompute schedule state in a view or provider; extend the engine and let all four inherit it.

### Storage is the cross-process boundary

`StorageService` persists `Timetable` and `AppSettings` as JSON into the App Group suite `group.com.thisiskakao.SchoolTimetable`. If that suite is unavailable it silently falls back to `UserDefaults.standard`, which makes the app and the widget read *different* databases — the symptom is a widget that never reflects edits. No `.entitlements` file is checked in, so the App Group capability has to be configured in Xcode for both targets.

### Two targets share source files, not a framework

`SchoolTimetable` (app) and `SchoolTimetableWidgetExtension` share code by listing the same `.swift` files in both `PBXSourcesBuildPhase` blocks. Shared: all of `Models/`, `StorageService`, `TimetableCalculationEngine`, `SubjectColorHelper`, `TimetableActivityAttributes`. Widget-only: `SchoolTimetableWidgets.swift`, `LiveActivityViews.swift` (the widget bundle is `@main` and hosts both the home/lock-screen widget and the Live Activity widget). App-only: everything in `ViewModels/`, `Views/`, `Intents/`, plus `NotificationService` and `LiveActivityManager`.

Consequences: the widget target cannot reference view models or those two services; and adding a file means hand-editing `project.pbxproj` (a `PBXFileReference`, a group entry, and one `PBXBuildFile` **per target** it belongs to). If a symbol resolves in the app but not the widget, check target membership first.

### State ownership and the mutation sequence

`AppViewModel` (`@Observable @MainActor`) is the only stateful owner. It runs a 1-second `Task` loop that calls `refreshCurrentState()` and then pushes the result into the Live Activity. It is created once in `ContentView` and passed explicitly to each tab (`TodayView(appViewModel:)`) *and* injected via `.environment`.

Every mutation follows the same four steps — keep this order when adding one:

```swift
timetable.upsert(period)                     // 1. mutate the model
storage.saveTimetable(timetable)             // 2. persist to the App Group
refreshCurrentState()                        // 3. recompute derived state
WidgetCenter.shared.reloadAllTimelines()     // 4a. wake the widget
Task { await syncNotificationsAndLiveActivity() }  // 4b. reschedule notifications + Live Activity
```

Skipping step 4 is the usual cause of "the widget/notification is stale after an edit."

### Time representation

`ClassPeriod` stores `startTime`/`endTime` as `DateComponents` holding only hour and minute (built via `DateComponents.periodTime(hour:minute:)`). Comparisons run on minutes/seconds-from-midnight, never on `Date`; `startDate(on:)`/`endDate(on:)` materialize real dates only when ActivityKit or `UNCalendarNotificationTrigger` needs them. `dayOfWeek` uses Calendar's convention (1 = Sunday … 7 = Saturday) via `SchoolWeekday.rawValue`, consistently in models, engine, and views.

### Live Activity

`LiveActivityManager` is an `@Observable @MainActor` singleton owning the whole lifecycle; it publishes failures to `lastErrorMessage`, which `TodayView` surfaces as an alert. `TimetableActivityAttributes.ContentState` is the wire format between app and widget process — changing it means updating `LiveActivityManager`'s three construction sites and `LiveActivityViews` together. `ContentState.safeInterval` exists because `Text(timerInterval:)` and `ProgressView` crash on an inverted range; use it rather than `startDate...endDate` directly.

The widget timeline precomputes entries every 15 minutes for 6 hours ahead, so widget content advances between refreshes without a process wake.

## Gotchas

- `Timetable.sample` is seeded on first launch and by "reset," and only populates Monday.
- `SubjectColorHelper` falls back to a **stable** FNV-1a hash (not `hashValue`, whose seed changes per process) so app and widget agree on a color for unrecognized subjects. Don't swap it back to `hashValue`.
- The 1-second refresh loop is owned by `ContentView`'s `scenePhase` handler, not by `AppViewModel.init`. It slows to 5s when no class is in progress. Live Activity pushes are throttled by `ContentState.displaySignature` plus a 60s heartbeat, because the Lock Screen view self-updates via `Text(timerInterval:)`/`ProgressView(timerInterval:)` — pushing every tick just burns ActivityKit's update budget.
- iOS keeps at most 64 pending local notifications; `NotificationService` caps at 60 and orders by weekday/time so the cut falls on late-week classes.
- This Xcode has **no `Simulator.app`** and `simctl` has no tap command, so there is no way to drive the UI by hand. Screen-level checks go in `SchoolTimetableUITests`; runtime behaviour that has no on-screen text (Live Activity rendering, App Group wiring) is verified from `xcrun simctl spawn <udid> log stream` and `~/Library/Logs/DiagnosticReports/`.
- `LabeledContent` merges its label and value into one accessibility element ("저장소, App Group 공유 중"), so UI tests must match by substring, not equality.
- Never put `.fixedSize()` on `Text(timerInterval:)` — its ideal width is undefined, which crashes `WidgetRenderer_Activities` during layout and silently leaves the Live Activity blank while `Activity.activities` still reports it active.
