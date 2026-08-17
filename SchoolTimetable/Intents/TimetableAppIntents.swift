import Foundation
import AppIntents

/// 현재 진행 중인 수업을 확인하는 App Intent
struct GetCurrentClassIntent: AppIntent {
    static let title: LocalizedStringResource = "현재 수업 확인"
    static let description = IntentDescription("현재 진행 중인 수업과 잔여 시간을 확인합니다.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let timetable = StorageService.shared.loadTimetable()
        let engine = TimetableCalculationEngine()
        let state = engine.calculateState(for: timetable, at: Date())

        if state.isHoliday {
            return .result(dialog: "오늘은 공휴일(\(state.holidayTitle ?? ""))로 수업이 없습니다.")
        }

        if state.isWeekend {
            return .result(dialog: "오늘은 주말 휴일로 수업이 없습니다.")
        }

        if let current = state.currentPeriod {
            var message = "현재 \(current.period)교시 \(current.subject) 수업 중입니다."
            if let room = current.classroom, !room.isEmpty {
                message += " (\(room))"
            }
            message += " 남은 시간은 약 \(state.remainingMinutesInCurrentPeriod)분입니다."
            return .result(dialog: IntentDialog(stringLiteral: message))
        } else if state.isBreakTime {
            if let next = state.nextPeriod {
                let startsIn = state.remainingMinutesUntilNextPeriod ?? 0
                return .result(dialog: "현재 쉬는 시간입니다. 다음 수업은 \(next.period)교시 \(next.subject)이며 \(startsIn)분 후 시작합니다.")
            } else {
                return .result(dialog: "현재 쉬는 시간입니다.")
            }
        } else if state.isBeforeFirstClass {
            if let first = state.todayPeriods.first?.period {
                let startsIn = state.remainingMinutesUntilNextPeriod ?? 0
                return .result(dialog: "수업 시작 전입니다. \(first.period)교시 \(first.subject) 시작까지 \(startsIn)분 남았습니다.")
            } else {
                return .result(dialog: "수업 시작 전입니다.")
            }
        } else if state.isAllClassesFinished {
            return .result(dialog: "오늘 모든 수업이 완료되었습니다. 수고하셨습니다!")
        } else {
            return .result(dialog: "오늘 등록된 수업이 없습니다.")
        }
    }
}

/// 다음 수업을 확인하는 App Intent
struct GetNextClassIntent: AppIntent {
    static let title: LocalizedStringResource = "다음 수업 확인"
    static let description = IntentDescription("다음 예정된 수업과 시작 시각을 확인합니다.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let timetable = StorageService.shared.loadTimetable()
        let engine = TimetableCalculationEngine()
        let state = engine.calculateState(for: timetable, at: Date())

        if state.isHoliday || state.isWeekend {
            return .result(dialog: "오늘은 수업이 없는 날입니다.")
        }

        if let next = state.nextPeriod {
            var message = "다음 수업은 \(next.period)교시 \(next.subject)입니다."
            if let room = next.classroom, !room.isEmpty {
                message += " 교실은 \(room)입니다."
            }
            if let startsIn = state.remainingMinutesUntilNextPeriod {
                message += " (\(startsIn)분 후 시작)"
            }
            return .result(dialog: IntentDialog(stringLiteral: message))
        } else if state.isAllClassesFinished {
            return .result(dialog: "오늘 모든 수업이 끝났습니다. 다음 수업이 없습니다.")
        } else {
            return .result(dialog: "예정된 다음 수업을 찾을 수 없습니다.")
        }
    }
}

/// 오늘 전체 시간표 일정을 확인하는 App Intent
struct GetTodayTimetableIntent: AppIntent {
    static let title: LocalizedStringResource = "오늘 시간표 확인"
    static let description = IntentDescription("오늘 예정된 전체 교시 목록을 확인합니다.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let timetable = StorageService.shared.loadTimetable()
        let engine = TimetableCalculationEngine()
        let state = engine.calculateState(for: timetable, at: Date())

        if state.isHoliday {
            return .result(dialog: "오늘은 공휴일(\(state.holidayTitle ?? ""))로 시간표 일정이 없습니다.")
        }

        if state.isWeekend {
            return .result(dialog: "오늘은 주말입니다. 편안한 휴일 보내세요.")
        }

        let periods = state.todayPeriods
        if periods.isEmpty {
            return .result(dialog: "오늘 등록된 수업이 없습니다.")
        }

        let summaryList = periods.map { "\($0.period.period)교시 \($0.period.subject)" }.joined(separator: ", ")
        let message = "오늘 총 \(periods.count)개의 수업이 있습니다: \(summaryList)"
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

/// 단축어(Shortcuts) 앱 및 Siri 추천을 제공하는 AppShortcutsProvider
struct SchoolTimetableShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetCurrentClassIntent(),
            phrases: [
                "\(.applicationName)에서 현재 수업 확인",
                "\(.applicationName) 지금 무슨 수업이야",
                "\(.applicationName) 현재 교시"
            ],
            shortTitle: "현재 수업 확인",
            systemImageName: "play.circle.fill"
        )

        AppShortcut(
            intent: GetNextClassIntent(),
            phrases: [
                "\(.applicationName)에서 다음 수업 확인",
                "\(.applicationName) 다음 수업 뭐야",
                "\(.applicationName) 다음 교시"
            ],
            shortTitle: "다음 수업 확인",
            systemImageName: "forward.fill"
        )

        AppShortcut(
            intent: GetTodayTimetableIntent(),
            phrases: [
                "\(.applicationName)에서 오늘 시간표 확인",
                "\(.applicationName) 오늘 무슨 요일 시간표야",
                "\(.applicationName) 오늘 수업 전체 보기"
            ],
            shortTitle: "오늘 시간표 확인",
            systemImageName: "calendar"
        )
    }
}
