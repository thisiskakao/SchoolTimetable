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

# Build the Mac app (Mac Catalyst) and run it
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  xcodebuild -project SchoolTimetable.xcodeproj -scheme SchoolTimetable \
  -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath build/mac \
  -allowProvisioningUpdates build
open build/mac/Build/Products/Debug-maccatalyst/SchoolTimetable.app

# Build the watchOS app (the iOS app target embeds it, so a plain app build covers it too)
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  xcodebuild -project SchoolTimetable.xcodeproj -scheme SchoolTimetableWatch \
  -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO

# UI tests (needs a booted iOS 27 simulator)
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  xcodebuild test -project SchoolTimetable.xcodeproj -scheme SchoolTimetable \
  -destination 'id=<simulator-udid>'
# single test:
#   -only-testing:SchoolTimetableUITests/SchoolTimetableUITests/testAllTabsOpen
```

`SchoolTimetableUITests` is the only test target — UI tests, no unit tests.

## Architecture

### One calculation engine, five surfaces

`TimetableCalculationEngine` is a stateless `struct` and the single source of truth for "what class is happening now." `calculateState(for:at:)` returns a `TimetableCurrentState` covering current/next period, second-precision progress, remaining time, and the mutually exclusive day states (`isBeforeFirstClass`, `isBreakTime`, `isAllClassesFinished`, weekend, holiday).

Five independent surfaces load data from `StorageService.shared` and run that same engine — the app (`AppViewModel`), the widget (`TimetableTimelineProvider`), the Live Activity (via `AppViewModel`), Siri shortcuts (`TimetableAppIntents`), and the watchOS app (`WatchAppModel`). Never recompute schedule state in a view or provider; extend the engine and let all five inherit it.

### Storage is the cross-process boundary

`StorageService` persists `Timetable` and `AppSettings` as JSON into the App Group suite `group.com.thisiskakao.SchoolTimetable`. If that suite is unavailable it silently falls back to `UserDefaults.standard`, which makes the app and the widget read *different* databases — the symptom is a widget that never reflects edits. `SchoolTimetable.entitlements` and `Widget/SchoolTimetableWidgetExtension.entitlements` both declare the group.

The App Group only spans processes on the *same device*. The Apple Watch has its own separate `StorageService` store, filled over WatchConnectivity — see below.

### Three targets share source files, not a framework

`SchoolTimetable` (app), `SchoolTimetableWidgetExtension`, and `SchoolTimetableWatch` (watchOS app) share code by listing the same `.swift` files in each target's `PBXSourcesBuildPhase` block. Shared by all three: all of `Models/`, `StorageService`, `TimetableCalculationEngine`, `SubjectColorHelper`. App + widget: `TimetableActivityAttributes`. App + watch: `TimetableSyncPayload`. Widget-only: `SchoolTimetableWidgets.swift`, `LiveActivityViews.swift` (the widget bundle is `@main` and hosts both the home/lock-screen widget and the Live Activity widget). App-only: everything in `ViewModels/`, `Views/`, `Intents/`, plus `NotificationService`, `LiveActivityManager`, `WatchSyncService`, and `TimetableImageImporter`. Watch-only: everything in `SchoolTimetableWatch/`.

Consequences: the widget target cannot reference view models or those services; and adding a file means hand-editing `project.pbxproj` (a `PBXFileReference`, a group entry, and one `PBXBuildFile` **per target** it belongs to). If a symbol resolves in the app but not the widget or the watch, check target membership first.

### The Mac app is the same target, built for Mac Catalyst

`SUPPORTS_MACCATALYST = YES` on the app and widget targets; no separate target, no separate sources. Two things had to give way:

- **ActivityKit does not exist on Mac Catalyst.** `TimetableActivityAttributes.swift` and `LiveActivityViews.swift` are wrapped whole in `#if !targetEnvironment(macCatalyst)`, and `LiveActivityManager.swift` keeps the real class in that branch with a no-op stub of the same name in `#else` — so every call site (`AppViewModel`, `TodayView`, `SettingsViewModel`) compiles untouched. Its `import Foundation` / `import Observation` sit *outside* the `#if`, because the stub needs `@Observable` too. The Live Activity controls in `TodayView` and `SettingsView` are guarded the same way, so Mac gets no dead buttons.
- **A macOS product cannot embed watchOS content.** The "Embed Watch Content" build file and the `SchoolTimetableWatch` target dependency both carry `platformFilters = (ios, );`, which excludes them from the Catalyst variant. Drop that filter and the Catalyst build fails with *"contains embedded content built for watchOS"*.

WatchConnectivity compiles on Catalyst but `WCSession.isSupported()` is false there, which `WatchSyncService` already handles the same way it handles iPad. The App Group resolves on Mac, so the widget still shares storage with the app.

### The watch app: data comes from the phone, computation stays local

`SchoolTimetableWatch` is a single-target watchOS app (`WKApplication`, bundle id `…SchoolTimetable.watchkitapp`) embedded in the iOS app through an "Embed Watch Content" copy-files phase. It never touches the network and never runs a ticking timer.

Sync is `WatchConnectivity`, one payload type in both directions — `TimetableSyncPayload` (timetable + settings + a deterministic FNV-1a `signature`), carried as one JSON `Data` blob inside the WC dictionary:

- **Automatic**: `AppViewModel`'s mutation sequence calls `WatchSyncService.pushIfNeeded(...)`, which skips unchanged content by signature and otherwise calls `updateApplicationContext`. That channel keeps only the newest value and the system delivers it opportunistically — no wake-ups, so it is the battery-cheap path. The watch also reads `session.receivedApplicationContext` at launch, which holds whatever arrived while the watch app was closed.
- **Manual**: the watch's "지금 동기화" sends a request message; if the phone is unreachable it falls back to `transferUserInfo`, which wakes the iPhone app in the background. `WatchSyncService`'s delegate answers straight from `StorageService`, not from the view model, precisely so it works with no UI on screen. The phone's Settings screen has the mirror-image "워치로 지금 보내기".
- The watch persists what it receives, so the last synced timetable is fully usable offline.

`[String: Any]` from WatchConnectivity is **not** `Sendable` and neither is `WCSession`. Both delegates must copy what they need on the callback thread — `TimetableSyncPayload.Envelope` for dictionaries, plain `Bool`s for session state — before hopping to `@MainActor`. Passing either object into a `Task { @MainActor in … }` is a Swift 6 hard error.

The watch UI has no refresh loop at all. `WatchAppModel.timelineDates` collects the next two days of period boundaries and feeds `TimelineView(.explicit:)`, so SwiftUI redraws only when a period actually changes; the seconds in between are drawn by `Text(timerInterval:)` / `ProgressView(timerInterval:)` without waking the app.

### State ownership and the mutation sequence

`AppViewModel` (`@Observable @MainActor`) is the only stateful owner. It runs a 1-second `Task` loop that calls `refreshCurrentState()` and then pushes the result into the Live Activity. It is created once in `ContentView` and passed explicitly to each tab (`TodayView(appViewModel:)`) *and* injected via `.environment`.

Every mutation follows the same steps — keep this order when adding one:

```swift
timetable.upsert(period)                     // 1. mutate the model
storage.saveTimetable(timetable)             // 2. persist to the App Group
refreshCurrentState()                        // 3. recompute derived state
WidgetCenter.shared.reloadAllTimelines()     // 4a. wake the widget
watchSync.pushIfNeeded(timetable: timetable, settings: settings)  // 4b. hand it to the watch
Task { await syncNotificationsAndLiveActivity() }  // 4c. reschedule notifications + Live Activity
```

Skipping step 4 is the usual cause of "the widget/notification/watch is stale after an edit."

### Photo import (사진으로 시간표 등록)

`TimetableImageImporter` (app-only) turns a timetable photo into `ClassPeriod`s entirely on device: flatten a photographed page (`VNDetectDocumentSegmentationRequest` + `CIPerspectiveCorrection`, skipped when the quad touches the image edge, i.e. screenshots) → `VNRecognizeTextRequest` → split each observation into words with `boundingBox(for:)` (Vision merges neighbouring cells into one line) → deskew token centres (best-aligning angle within ±6°) → weekday header tokens become columns, period labels left of the first column (read per text line) become rows → nearest-cell assignment → subject/classroom split. The flow is owned by `TimetableImageImportViewModel` and attached to a screen with the `timetableImageImportFlow` modifier; the `PhotosPicker` itself can sit anywhere (Settings row, Weekly toolbar) but the review sheet must hang off the screen root, not a toolbar item. Nothing is written until the user confirms in the review sheet, which then calls `AppViewModel.importPeriods(_:replacingAll:)` — the one place that runs the mutation sequence for a batch. Details and known limits: `Docs/PhotoImport.md`.

After changing any recognition rule or tolerance, run `Tools/PhotoImportCheck/run.sh` (and `run.sh <sim-udid>`): it renders test timetables from `내시간표.json`, compiles the real importer against them and scores every cell. Simulator Vision reads noticeably less than macOS Vision, so compare like with like. The system photo picker *can* be driven from UI tests by coordinate taps (`testPhotoImportEndToEnd`, opt-in via `TEST_RUNNER_PHOTO_IMPORT_E2E=1`).

### Look (리디자인)

The palette lives in the shared `Shared/SubjectColorHelper.swift` (`Color.paper` / `card` / `hairline` / `softFill`, `Color.adaptive(light:dark:)`, toned subject colors, `CapsuleProgressBar`) so the app, widget and watch agree; the watch always takes the dark half. Screen chrome shared by the three tabs (`ScreenHeader`, `.card()`, `.circleIcon()`, `.pill(_:)`, `.statusBarScrim()`) sits at the bottom of `Views/ContentView.swift`. The root tabs hide the navigation bar and draw their own header, so **UI tests find a tab by its header text** (`staticTexts["오늘 시간표"]`, `["주간 시간표"]`, `["내 시간표"]`), not by `navigationBars[...]`. Text on a filled accent/subject color uses `Color.card`, not `.white` (dark-mode tones are light). Buttons inside a `Form`/`List` tint their label with the accent even over `.foregroundStyle(.primary)`; rows that should read as plain text get `.tint(.primary)`. Design notes and deviations: `Docs/Design/README.md`.

### Time representation

`ClassPeriod` stores `startTime`/`endTime` as `DateComponents` holding only hour and minute (built via `DateComponents.periodTime(hour:minute:)`). Comparisons run on minutes/seconds-from-midnight, never on `Date`; `startDate(on:)`/`endDate(on:)` materialize real dates only when ActivityKit or `UNCalendarNotificationTrigger` needs them. `dayOfWeek` uses Calendar's convention (1 = Sunday … 7 = Saturday) via `SchoolWeekday.rawValue`, consistently in models, engine, and views.

### Live Activity

`LiveActivityManager` is an `@Observable @MainActor` singleton owning the whole lifecycle; it publishes failures to `lastErrorMessage`, which `TodayView` surfaces as an alert. `TimetableActivityAttributes.ContentState` is the wire format between app and widget process — changing it means updating `LiveActivityManager`'s three construction sites and `LiveActivityViews` together. `ContentState.safeInterval` exists because `Text(timerInterval:)` and `ProgressView` crash on an inverted range; use it rather than `startDate...endDate` directly.

The widget timeline precomputes entries every 15 minutes for 6 hours ahead, so widget content advances between refreshes without a process wake.

## Gotchas

- `Timetable.sample` is seeded on first launch and by "reset," and only populates Monday. The watch deliberately does *not* seed it — it uses `loadTimetableIfPresent()` so "not synced yet" stays visible instead of hiding behind a fake Monday.
- `AppSettings` carries user data now (`dDays` / `pinnedDDayID`, read by the app *and* the widget provider), so it has a hand-written `init(from:)` that `decodeIfPresent`s every key. Keep new fields going through it — the synthesized decoder fails on one missing key, and `StorageService` then silently replaces the whole settings blob with defaults. For the same reason `SettingsViewModel.buildUpdatedSettings(basedOn:)` takes the live settings as its base instead of the copy the screen was built with.
- `SubjectColorHelper` falls back to a **stable** FNV-1a hash (not `hashValue`, whose seed changes per process) so app and widget agree on a color for unrecognized subjects. Don't swap it back to `hashValue`.
- The 1-second refresh loop is owned by `ContentView`'s `scenePhase` handler, not by `AppViewModel.init`. It slows to 5s when no class is in progress. Live Activity pushes are throttled by `ContentState.displaySignature` plus a 60s heartbeat, because the Lock Screen view self-updates via `Text(timerInterval:)`/`ProgressView(timerInterval:)` — pushing every tick just burns ActivityKit's update budget.
- iOS keeps at most 64 pending local notifications; `NotificationService` caps at 60 and orders by weekday/time so the cut falls on late-week classes.
- This Xcode has **no `Simulator.app`** and `simctl` has no tap command, so there is no way to drive the UI by hand. Screen-level checks go in `SchoolTimetableUITests`; runtime behaviour that has no on-screen text (Live Activity rendering, App Group wiring) is verified from `xcrun simctl spawn <udid> log stream` and `~/Library/Logs/DiagnosticReports/`.
- `LabeledContent` merges its label and value into one accessibility element ("저장소, App Group 공유 중"), so UI tests must match by substring, not equality.
- This machine has the watchOS 27 **SDK** but no watchOS simulator **runtime** (`xcrun simctl list runtimes` shows only iOS), so the watch app can be compiled but not launched here. Watch-side behaviour has to be checked on a real paired device; the iPhone half of the sync UI is covered by `testSettingsShowsWatchSyncControls`.
- Never put `.fixedSize()` on `Text(timerInterval:)` — its ideal width is undefined, which crashes `WidgetRenderer_Activities` during layout and silently leaves the Live Activity blank while `Activity.activities` still reports it active.
