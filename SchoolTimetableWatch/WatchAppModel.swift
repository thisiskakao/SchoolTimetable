import Foundation
import Observation

/// 워치 화면 전체가 참조하는 상태.
///
/// 아이폰의 `AppViewModel`과 달리 1초 타이머를 돌리지 않는다.
/// - 남은 시간/진행률은 `Text(timerInterval:)`, `ProgressView(timerInterval:)`가
///   시스템 레벨에서 스스로 갱신하므로 앱이 깨어 있을 필요가 없다.
/// - 화면 자체가 다시 그려져야 하는 시점은 "교시가 바뀌는 순간"뿐이라, 그 시각들만
///   `timelineDates`로 뽑아 `TimelineView(.explicit:)`에 넘긴다.
///
/// 계산은 전부 이 기기 안에서 끝난다. 네트워크는 쓰지 않는다.
@MainActor
@Observable
final class WatchAppModel {
    /// `nil`이면 아이폰에서 아직 한 번도 받아 오지 못한 상태다.
    /// (아이폰과 달리 워치에서는 샘플 시간표를 심지 않는다. 진짜 데이터인 척하면 곤란하다.)
    private(set) var timetable: Timetable?
    private(set) var settings: AppSettings
    /// `TimelineView(.explicit:)`에 넘길 화면 갱신 시각들
    private(set) var timelineDates: [Date]

    private let storage = StorageService.shared
    private let engine = TimetableCalculationEngine()
    private let calendar = Calendar.autoupdatingCurrent
    let sync = WatchSyncCoordinator.shared

    init() {
        let loadedTimetable = storage.loadTimetableIfPresent()
        timetable = loadedTimetable
        settings = storage.loadSettingsIfPresent() ?? AppSettings()
        timelineDates = Self.timelineDates(for: loadedTimetable, from: Date(), calendar: calendar)

        sync.onPayloadApplied = { [weak self] payload in
            self?.applySyncedData(payload)
        }
        sync.activate()
    }

    // MARK: - 상태 계산

    var hasSyncedData: Bool {
        timetable != nil
    }

    /// 계산은 언제나 공용 엔진이 한다. 워치가 따로 규칙을 갖지 않는다.
    func state(at date: Date) -> TimetableCurrentState? {
        guard let timetable else { return nil }
        return engine.calculateState(for: timetable, at: date)
    }

    func displayedDDay(on date: Date) -> DDayEvent? {
        settings.displayedDDay(on: date)
    }

    /// 화면이 다시 보일 때 호출한다. 저장된 값과 갱신 시각표를 다시 맞춘다.
    func refresh(at date: Date = Date()) {
        timetable = storage.loadTimetableIfPresent()
        settings = storage.loadSettingsIfPresent() ?? AppSettings()
        timelineDates = Self.timelineDates(for: timetable, from: date, calendar: calendar)
        sync.consumeReceivedContext()
    }

    private func applySyncedData(_ payload: TimetableSyncPayload) {
        timetable = payload.timetable
        settings = payload.settings
        timelineDates = Self.timelineDates(for: payload.timetable, from: Date(), calendar: calendar)
    }

    func requestManualSync() {
        sync.requestSyncFromPhone()
    }

    // MARK: - 갱신 시각표

    /// 앞으로 이틀치 교시 경계와 자정을 모아 둔다.
    ///
    /// 이만큼 앞서 잡아 두면 하룻밤을 넘겨도 타이머 없이 화면이 알아서 다음 상태로 넘어간다.
    /// (`.explicit` 스케줄은 마지막 시각 이후로 더 갱신하지 않으므로 여유가 필요하다.)
    static func timelineDates(
        for timetable: Timetable?,
        from date: Date,
        calendar: Calendar
    ) -> [Date] {
        guard let timetable else { return [date] }

        var dates: Set<Date> = [date]

        for dayOffset in 0...2 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: date) else { continue }

            if dayOffset > 0 {
                dates.insert(calendar.startOfDay(for: day))
            }

            for period in timetable.periods(on: day, calendar: calendar) {
                if let start = period.startDate(on: day, calendar: calendar) {
                    dates.insert(start)
                }
                if let end = period.endDate(on: day, calendar: calendar) {
                    dates.insert(end)
                }
            }
        }

        let sorted = dates.filter { $0 >= date }.sorted()
        return sorted.isEmpty ? [date] : sorted
    }
}
