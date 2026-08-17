import Foundation

struct Timetable: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var periods: [ClassPeriod]
    var holidays: [SchoolHoliday]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String = "내 시간표",
        periods: [ClassPeriod] = [],
        holidays: [SchoolHoliday] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.periods = periods.sortedForDisplay()
        self.holidays = holidays
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

extension Timetable {
    var isEmpty: Bool {
        periods.isEmpty
    }

    func periods(on weekday: SchoolWeekday) -> [ClassPeriod] {
        periods
            .filter { $0.dayOfWeek == weekday.rawValue }
            .sortedForDisplay()
    }

    func periods(on date: Date, calendar: Calendar = .autoupdatingCurrent) -> [ClassPeriod] {
        let weekday = calendar.component(.weekday, from: date)
        return periods
            .filter { $0.dayOfWeek == weekday }
            .sortedForDisplay()
    }

    func isHoliday(on date: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        holidays.contains { holiday in
            calendar.isDate(holiday.date, inSameDayAs: date)
        }
    }

    mutating func upsert(_ period: ClassPeriod) {
        if let index = periods.firstIndex(where: { $0.id == period.id }) {
            periods[index] = period
        } else {
            periods.append(period)
        }

        periods = periods.sortedForDisplay()
        updatedAt = Date()
    }

    mutating func removePeriod(id: ClassPeriod.ID) {
        periods.removeAll { $0.id == id }
        updatedAt = Date()
    }
}

struct SchoolHoliday: Identifiable, Codable, Hashable {
    var id: UUID
    var date: Date
    var title: String

    init(id: UUID = UUID(), date: Date, title: String) {
        self.id = id
        self.date = date
        self.title = title
    }
}

extension Timetable {
    static let sample = Timetable(periods: [
        ClassPeriod(dayOfWeek: SchoolWeekday.monday.rawValue, period: 1, subject: "수학", classroom: "2-3 교실", startTime: .periodTime(hour: 8, minute: 30), endTime: .periodTime(hour: 9, minute: 20)),
        ClassPeriod(dayOfWeek: SchoolWeekday.monday.rawValue, period: 2, subject: "영어", classroom: "영어실", startTime: .periodTime(hour: 9, minute: 30), endTime: .periodTime(hour: 10, minute: 20)),
        ClassPeriod(dayOfWeek: SchoolWeekday.monday.rawValue, period: 3, subject: "물리학", classroom: "과학실", startTime: .periodTime(hour: 10, minute: 30), endTime: .periodTime(hour: 11, minute: 20)),
        ClassPeriod(dayOfWeek: SchoolWeekday.monday.rawValue, period: 4, subject: "국어", classroom: "2-3 교실", startTime: .periodTime(hour: 11, minute: 30), endTime: .periodTime(hour: 12, minute: 20)),
        ClassPeriod(dayOfWeek: SchoolWeekday.monday.rawValue, period: 5, subject: "화학", classroom: "과학실", startTime: .periodTime(hour: 13, minute: 20), endTime: .periodTime(hour: 14, minute: 10)),
        ClassPeriod(dayOfWeek: SchoolWeekday.monday.rawValue, period: 6, subject: "체육", classroom: "체육관", startTime: .periodTime(hour: 14, minute: 20), endTime: .periodTime(hour: 15, minute: 10))
    ])
}

extension DateComponents {
    static func periodTime(hour: Int, minute: Int) -> DateComponents {
        DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .autoupdatingCurrent, hour: hour, minute: minute)
    }
}
