import Foundation

struct ClassPeriod: Identifiable, Codable, Hashable {
    var id: UUID
    var dayOfWeek: Int
    var period: Int
    var subject: String
    var teacher: String?
    var classroom: String?
    var startTime: DateComponents
    var endTime: DateComponents

    init(
        id: UUID = UUID(),
        dayOfWeek: Int,
        period: Int,
        subject: String,
        teacher: String? = nil,
        classroom: String? = nil,
        startTime: DateComponents,
        endTime: DateComponents
    ) {
        self.id = id
        self.dayOfWeek = dayOfWeek
        self.period = period
        self.subject = subject
        self.teacher = teacher
        self.classroom = classroom
        self.startTime = startTime
        self.endTime = endTime
    }
}

extension ClassPeriod {
    var startMinutesFromMidnight: Int {
        Self.minutesFromMidnight(startTime)
    }

    var endMinutesFromMidnight: Int {
        Self.minutesFromMidnight(endTime)
    }

    var durationMinutes: Int {
        max(endMinutesFromMidnight - startMinutesFromMidnight, 0)
    }

    var timeRangeText: String {
        "\(Self.timeText(startTime)) - \(Self.timeText(endTime))"
    }

    func occurs(on date: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        calendar.component(.weekday, from: date) == dayOfWeek
    }

    func startDate(on date: Date, calendar: Calendar = .autoupdatingCurrent) -> Date? {
        Self.date(on: date, components: startTime, calendar: calendar)
    }

    func endDate(on date: Date, calendar: Calendar = .autoupdatingCurrent) -> Date? {
        Self.date(on: date, components: endTime, calendar: calendar)
    }

    private static func minutesFromMidnight(_ components: DateComponents) -> Int {
        ((components.hour ?? 0) * 60) + (components.minute ?? 0)
    }

    private static func timeText(_ components: DateComponents) -> String {
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return String(format: "%02d:%02d", hour, minute)
    }

    private static func date(
        on date: Date,
        components: DateComponents,
        calendar: Calendar
    ) -> Date? {
        var dateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        dateComponents.hour = components.hour
        dateComponents.minute = components.minute
        dateComponents.second = 0
        dateComponents.nanosecond = 0
        return calendar.date(from: dateComponents)
    }
}
