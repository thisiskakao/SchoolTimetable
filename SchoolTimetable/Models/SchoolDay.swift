import Foundation

enum SchoolWeekday: Int, CaseIterable, Codable, Hashable, Identifiable {
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6

    var id: Int {
        rawValue
    }

    var shortTitle: String {
        switch self {
        case .monday: "월"
        case .tuesday: "화"
        case .wednesday: "수"
        case .thursday: "목"
        case .friday: "금"
        }
    }

    var title: String {
        switch self {
        case .monday: "월요일"
        case .tuesday: "화요일"
        case .wednesday: "수요일"
        case .thursday: "목요일"
        case .friday: "금요일"
        }
    }
}

struct SchoolDay: Identifiable, Codable, Hashable {
    var weekday: SchoolWeekday
    var periods: [ClassPeriod]

    var id: Int {
        weekday.rawValue
    }

    init(weekday: SchoolWeekday, periods: [ClassPeriod] = []) {
        self.weekday = weekday
        self.periods = periods.sortedForDisplay()
    }
}

extension Array where Element == ClassPeriod {
    func sortedForDisplay() -> [ClassPeriod] {
        sorted {
            if $0.period == $1.period {
                $0.startMinutesFromMidnight < $1.startMinutesFromMidnight
            } else {
                $0.period < $1.period
            }
        }
    }
}
