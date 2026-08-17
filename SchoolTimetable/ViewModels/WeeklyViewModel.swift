import Foundation
import SwiftUI

/// 주간 시간표 표시 및 필터링을 담당하는 뷰모델
@Observable
@MainActor
final class WeeklyViewModel {
    var selectedWeekday: SchoolWeekday
    var displayMode: WeeklyDisplayMode = .grid

    enum WeeklyDisplayMode: String, CaseIterable, Identifiable {
        case grid = "그리드"
        case list = "리스트"

        var id: String { rawValue }
    }

    init() {
        let currentWeekdayNum = Calendar.autoupdatingCurrent.component(.weekday, from: Date())
        if let current = SchoolWeekday(rawValue: currentWeekdayNum) {
            self.selectedWeekday = current
        } else {
            self.selectedWeekday = .monday
        }
    }

    func periods(in timetable: Timetable, for weekday: SchoolWeekday) -> [ClassPeriod] {
        timetable.periods(on: weekday)
    }

    func period(in timetable: Timetable, on weekday: SchoolWeekday, at periodNumber: Int) -> ClassPeriod? {
        timetable.periods(on: weekday).first { $0.period == periodNumber }
    }

    var allWeekdays: [SchoolWeekday] {
        SchoolWeekday.allCases
    }

    var availablePeriodNumbers: [Int] {
        Array(1...7)
    }
}
