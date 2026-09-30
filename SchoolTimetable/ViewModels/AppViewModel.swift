import Foundation
import SwiftUI
import WidgetKit

/// 앱 전체의 상태 및 실시간 시간표 계산을 총괄하는 메인 뷰모델
@Observable
@MainActor
final class AppViewModel {
    var timetable: Timetable
    var settings: AppSettings
    var currentState: TimetableCurrentState

    private let storage = StorageService.shared
    private let calculationEngine = TimetableCalculationEngine()
    private let notificationService = NotificationService.shared
    private let liveActivityManager = LiveActivityManager.shared
    private let watchSync = WatchSyncService.shared

    private var timerTask: Task<Void, Never>?

    /// 수업 중에는 진행률을 소수점 2자리까지 보여주므로 1초 간격이 필요하지만,
    /// 그 외 상태(등교 전/쉬는 시간/하교 후/휴일)에서 바뀌는 값은 "분" 단위뿐이다.
    private static let activeTickInterval: Duration = .seconds(1)
    private static let idleTickInterval: Duration = .seconds(5)

    init() {
        let loadedTimetable = storage.loadTimetable()
        var loadedSettings = storage.loadSettings()
        // 기본적으로 Live Activity 자동 시작 활성화 보장
        if !loadedSettings.liveActivity.automaticallyStartsCurrentClass {
            loadedSettings.liveActivity.automaticallyStartsCurrentClass = true
            storage.saveSettings(loadedSettings)
        }

        self.timetable = loadedTimetable
        self.settings = loadedSettings
        self.currentState = calculationEngine.calculateState(for: loadedTimetable, at: Date())

        // 워치 세션은 앱이 켜져 있는 동안 계속 살아 있어야 워치의 요청에 답할 수 있다.
        watchSync.activate()
        watchSync.pushIfNeeded(timetable: loadedTimetable, settings: loadedSettings)
    }

    // MARK: - Timer & State Update

    /// 화면이 활성 상태일 때만 호출한다. (ContentView의 scenePhase에서 관리)
    func startTimer() {
        guard timerTask == nil else { return }

        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let interval = self.currentState.currentPeriod == nil
                    ? Self.idleTickInterval
                    : Self.activeTickInterval

                try? await Task.sleep(for: interval)
                if Task.isCancelled { break }

                self.refreshCurrentState()
                await self.syncLiveActivity()
            }
        }
    }

    func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }

    func refreshCurrentState(at date: Date = Date()) {
        currentState = calculationEngine.calculateState(for: timetable, at: date)
    }

    // MARK: - CRUD Operations

    func upsertPeriod(_ period: ClassPeriod) {
        timetable.upsert(period)
        commitTimetableChange()
    }

    func deletePeriod(id: ClassPeriod.ID) {
        timetable.removePeriod(id: id)
        commitTimetableChange()
    }

    /// JSON 복원처럼 시간표 전체를 갈아끼우는 경우
    func replaceTimetable(_ newTimetable: Timetable) {
        timetable = newTimetable
        commitTimetableChange()
    }

    /// 사진에서 읽어 온 수업처럼 여러 개를 한 번에 넣는 경우.
    ///
    /// `replacingAll`이면 기존 수업을 모두 지우고 새 목록으로 바꾼다. 아니면 같은 요일·교시에 있던
    /// 수업만 제자리에서 바꾸는데, 이때 기존 수업의 id를 이어받아야 한다. (id를 새로 만들면
    /// `upsert`가 같은 교시에 수업을 두 개 남긴다.)
    func importPeriods(_ newPeriods: [ClassPeriod], replacingAll: Bool) {
        if replacingAll {
            timetable = Timetable(
                id: timetable.id,
                name: timetable.name,
                periods: newPeriods,
                holidays: timetable.holidays,
                createdAt: timetable.createdAt
            )
        } else {
            for period in newPeriods {
                var merged = period
                if let existing = timetable.periods.first(where: {
                    $0.dayOfWeek == period.dayOfWeek && $0.period == period.period
                }) {
                    merged.id = existing.id
                }
                timetable.upsert(merged)
            }
        }
        commitTimetableChange()
    }

    /// 모든 수업을 지우고 빈 시간표로 만든다.
    func clearAllPeriods() {
        timetable = Timetable(name: timetable.name, periods: [], holidays: timetable.holidays)
        commitTimetableChange()

        // 표시할 수업이 사라졌으므로 진행 중인 Live Activity도 정리한다.
        Task {
            await liveActivityManager.endAllActivities()
        }
    }

    func updateSettings(_ newSettings: AppSettings) {
        settings = newSettings
        storage.saveSettings(newSettings)
        refreshCurrentState()
        WidgetCenter.shared.reloadAllTimelines()
        watchSync.pushIfNeeded(timetable: timetable, settings: settings)

        Task {
            await syncNotificationsAndLiveActivity()
        }
    }

    // MARK: - 디데이

    /// 앱 화면 한켠과 위젯에 보여 줄 디데이. 매 틱 갱신되는 `currentState.date`를 쓰므로
    /// 자정을 넘겨도 화면을 다시 열지 않고 남은 일수가 바뀐다.
    var displayedDDay: DDayEvent? {
        settings.displayedDDay(on: currentState.date)
    }

    func upsertDDay(_ event: DDayEvent, isPinned: Bool) {
        var newSettings = settings
        newSettings.upsertDDay(event)

        if isPinned {
            newSettings.pinnedDDayID = event.id
        } else if newSettings.pinnedDDayID == event.id {
            newSettings.pinnedDDayID = nil
        }

        updateSettings(newSettings)
    }

    func deleteDDay(id: DDayEvent.ID) {
        var newSettings = settings
        newSettings.removeDDay(id: id)
        updateSettings(newSettings)
    }

    func resetToSample() {
        let (sampleTimetable, defaultSettings) = storage.resetToSample()
        timetable = sampleTimetable
        settings = defaultSettings
        refreshCurrentState()
        WidgetCenter.shared.reloadAllTimelines()
        watchSync.pushIfNeeded(timetable: timetable, settings: settings)

        Task {
            await syncNotificationsAndLiveActivity()
        }
    }

    /// 시간표를 바꾼 뒤 반드시 거쳐야 하는 순서: 저장 → 재계산 → 위젯 → 워치 → 알림/Live Activity
    private func commitTimetableChange() {
        storage.saveTimetable(timetable)
        refreshCurrentState()
        WidgetCenter.shared.reloadAllTimelines()
        watchSync.pushIfNeeded(timetable: timetable, settings: settings)

        Task {
            await syncNotificationsAndLiveActivity()
        }
    }

    // MARK: - 애플워치

    var watchSyncService: WatchSyncService {
        watchSync
    }

    /// 설정 화면의 "지금 동기화" 버튼
    func syncWatchNow() {
        watchSync.syncNow(timetable: timetable, settings: settings)
    }

    // MARK: - Live Activity Quick Toggle

    func toggleLiveActivity() async {
        if liveActivityManager.isActivityRunning {
            await liveActivityManager.endAllActivities()
        } else {
            // 지금 상태를 그대로 반영한다. 켤 때마다 같은 내용이 나와야 한다.
            await liveActivityManager.startActivity(
                for: currentState,
                dayTitle: "\(weekdayTitle) 시간표"
            )
        }
    }

    // MARK: - Background Sync

    private var weekdayTitle: String {
        currentState.date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "ko_KR")))
    }

    private func syncLiveActivity() async {
        await liveActivityManager.sync(
            with: currentState,
            dayTitle: "\(weekdayTitle) 시간표",
            settings: settings.liveActivity
        )
    }

    private func syncNotificationsAndLiveActivity() async {
        await notificationService.updateNotifications(for: timetable, settings: settings)
        await syncLiveActivity()
    }
}
