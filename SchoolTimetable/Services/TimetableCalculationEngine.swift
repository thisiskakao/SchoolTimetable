import Foundation

/// 교시 실행 상태
enum PeriodExecutionStatus: Equatable, Hashable {
    case completed
    case inProgress(progress: Double, remainingMinutes: Int, remainingSeconds: Int)
    case upcoming(startsInMinutes: Int)

    var title: String {
        switch self {
        case .completed: "수업 완료"
        case .inProgress: "수업 중"
        case .upcoming: "수업 예정"
        }
    }

    var formattedProgress: String {
        switch self {
        case .completed:
            return "100.00%"
        case .inProgress(let progress, _, _):
            return String(format: "%.2f%%", progress * 100.0)
        case .upcoming:
            return "0.00%"
        }
    }

    var isCurrent: Bool {
        if case .inProgress = self { return true }
        return false
    }

    var isUpcoming: Bool {
        if case .upcoming = self { return true }
        return false
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }
}

/// 교시와 계산된 상태를 함께 담는 구조체
struct PeriodWithStatus: Identifiable, Hashable {
    var period: ClassPeriod
    var status: PeriodExecutionStatus

    var id: UUID {
        period.id
    }
}

/// 시간표 실시간 상태 종합 결과
struct TimetableCurrentState {
    var date: Date
    var isHoliday: Bool
    var holidayTitle: String?
    var isWeekend: Bool
    var todayPeriods: [PeriodWithStatus]
    var currentPeriod: ClassPeriod?
    var nextPeriod: ClassPeriod?
    var currentProgress: Double
    var remainingMinutesInCurrentPeriod: Int
    var remainingSecondsInCurrentPeriod: Int
    var isBreakTime: Bool
    var remainingMinutesUntilNextPeriod: Int?
    var isAllClassesFinished: Bool
    var isBeforeFirstClass: Bool

    /// 소수점 2자리 형식의 진행률 문자열 (예: "46.25")
    var formattedProgress: String {
        String(format: "%.2f", currentProgress * 100.0)
    }

    /// 분 및 초 단위의 남은 시간 텍스트 (예: "27분 15초" 또는 "27분")
    var formattedRemainingTime: String {
        let mins = remainingMinutesInCurrentPeriod
        let secs = remainingSecondsInCurrentPeriod % 60
        if mins <= 1 && secs > 0 {
            return "\(secs)초"
        } else if secs > 0 {
            return "\(mins)분 \(secs)초"
        } else {
            return "\(mins)분"
        }
    }
}

/// 실시간 시간표 계산 엔진 (초 단위 정밀 진행률 계산 지원)
struct TimetableCalculationEngine {
    let calendar: Calendar

    init(calendar: Calendar = .autoupdatingCurrent) {
        self.calendar = calendar
    }

    // MARK: - Comprehensive State Calculation

    func calculateState(for timetable: Timetable, at date: Date = Date()) -> TimetableCurrentState {
        let weekdayNumber = calendar.component(.weekday, from: date)
        let isWeekend = (weekdayNumber == 1 || weekdayNumber == 7) // 일(1), 토(7)

        let holiday = timetable.holidays.first { holiday in
            calendar.isDate(holiday.date, inSameDayAs: date)
        }
        let isHoliday = holiday != nil

        let periodsToday = timetable.periods(on: date, calendar: calendar)

        if isWeekend || isHoliday || periodsToday.isEmpty {
            return TimetableCurrentState(
                date: date,
                isHoliday: isHoliday,
                holidayTitle: holiday?.title,
                isWeekend: isWeekend,
                todayPeriods: periodsToday.map { PeriodWithStatus(period: $0, status: .upcoming(startsInMinutes: 0)) },
                currentPeriod: nil,
                nextPeriod: nil,
                currentProgress: 0.0,
                remainingMinutesInCurrentPeriod: 0,
                remainingSecondsInCurrentPeriod: 0,
                isBreakTime: false,
                remainingMinutesUntilNextPeriod: nil,
                isAllClassesFinished: false,
                isBeforeFirstClass: false
            )
        }

        let currentSeconds = secondsFromMidnight(for: date)
        let currentMinutes = Int(currentSeconds / 60.0)

        var todayWithStatus: [PeriodWithStatus] = []
        var detectedCurrent: ClassPeriod?
        var detectedNext: ClassPeriod?
        var detectedProgress: Double = 0.0
        var detectedRemainingMinutes = 0
        var detectedRemainingSeconds = 0
        var detectedNextStartIn: Int?

        for classPeriod in periodsToday {
            let startSeconds = Double(classPeriod.startMinutesFromMidnight * 60)
            let endSeconds = Double(classPeriod.endMinutesFromMidnight * 60)
            let totalDurationSeconds = max(endSeconds - startSeconds, 1.0)

            if currentSeconds >= endSeconds {
                todayWithStatus.append(PeriodWithStatus(period: classPeriod, status: .completed))
            } else if currentSeconds >= startSeconds && currentSeconds < endSeconds {
                let elapsedSeconds = currentSeconds - startSeconds
                let progress = min(max(elapsedSeconds / totalDurationSeconds, 0.0), 1.0)
                let remainingSeconds = max(endSeconds - currentSeconds, 0.0)
                let remainingMinutes = Int(ceil(remainingSeconds / 60.0))

                detectedCurrent = classPeriod
                detectedProgress = progress
                detectedRemainingMinutes = remainingMinutes
                detectedRemainingSeconds = Int(remainingSeconds)

                todayWithStatus.append(PeriodWithStatus(
                    period: classPeriod,
                    status: .inProgress(
                        progress: progress,
                        remainingMinutes: remainingMinutes,
                        remainingSeconds: Int(remainingSeconds)
                    )
                ))
            } else {
                // 아직 시작하지 않은 수업 (upcoming)
                let startsInSeconds = startSeconds - currentSeconds
                let startsInMinutes = max(Int(ceil(startsInSeconds / 60.0)), 0)

                // "다음 수업"은 교시 번호가 아니라 실제로 가장 먼저 시작하는 수업이어야 한다.
                if detectedNext == nil || startSeconds < Double(detectedNext!.startMinutesFromMidnight * 60) {
                    detectedNext = classPeriod
                    detectedNextStartIn = startsInMinutes
                }

                todayWithStatus.append(PeriodWithStatus(
                    period: classPeriod,
                    status: .upcoming(startsInMinutes: startsInMinutes)
                ))
            }
        }

        // periodsToday는 "교시 번호" 순으로 정렬되어 있으므로 first/last가 곧 가장 이르거나
        // 가장 늦은 시각이라는 보장이 없다. (예: 7교시를 6교시보다 이른 시간으로 등록한 경우)
        let firstPeriodStartMinutes = periodsToday.map(\.startMinutesFromMidnight).min() ?? 0
        let lastPeriodEndMinutes = periodsToday.map(\.endMinutesFromMidnight).max() ?? 0

        let isBeforeFirstClass = currentMinutes < firstPeriodStartMinutes
        let isAllClassesFinished = currentMinutes >= lastPeriodEndMinutes
        let isBreakTime = (detectedCurrent == nil) && !isBeforeFirstClass && !isAllClassesFinished

        return TimetableCurrentState(
            date: date,
            isHoliday: false,
            holidayTitle: nil,
            isWeekend: false,
            todayPeriods: todayWithStatus,
            currentPeriod: detectedCurrent,
            nextPeriod: detectedNext,
            currentProgress: detectedProgress,
            remainingMinutesInCurrentPeriod: detectedRemainingMinutes,
            remainingSecondsInCurrentPeriod: detectedRemainingSeconds,
            isBreakTime: isBreakTime,
            remainingMinutesUntilNextPeriod: detectedNextStartIn,
            isAllClassesFinished: isAllClassesFinished,
            isBeforeFirstClass: isBeforeFirstClass
        )
    }

    // MARK: - Helper Functions

    func secondsFromMidnight(for date: Date) -> Double {
        let components = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let h = Double(components.hour ?? 0)
        let m = Double(components.minute ?? 0)
        let s = Double(components.second ?? 0)
        let ns = Double(components.nanosecond ?? 0)
        return (h * 3600.0) + (m * 60.0) + s + (ns / 1_000_000_000.0)
    }

    func minutesFromMidnight(for date: Date) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    func calculateProgress(for period: ClassPeriod, at date: Date = Date()) -> Double {
        let currentSeconds = secondsFromMidnight(for: date)
        let startSeconds = Double(period.startMinutesFromMidnight * 60)
        let endSeconds = Double(period.endMinutesFromMidnight * 60)

        if currentSeconds < startSeconds { return 0.0 }
        if currentSeconds >= endSeconds { return 1.0 }

        let duration = max(endSeconds - startSeconds, 1.0)
        let elapsed = currentSeconds - startSeconds
        return min(max(elapsed / duration, 0.0), 1.0)
    }

    func calculateRemainingMinutes(for period: ClassPeriod, at date: Date = Date()) -> Int {
        let currentSeconds = secondsFromMidnight(for: date)
        let endSeconds = Double(period.endMinutesFromMidnight * 60)
        let remaining = max(endSeconds - currentSeconds, 0.0)
        return Int(ceil(remaining / 60.0))
    }
}
