import Foundation

struct AppSettings: Codable, Hashable {
    var defaultPeriodTimes: [PeriodTime]
    var liveActivity: LiveActivitySettings
    var notifications: NotificationSettings
    var theme: AppTheme
    var accentColorName: String?

    init(
        defaultPeriodTimes: [PeriodTime] = .defaultHighSchoolTimes,
        liveActivity: LiveActivitySettings = LiveActivitySettings(),
        notifications: NotificationSettings = NotificationSettings(),
        theme: AppTheme = .system,
        accentColorName: String? = nil
    ) {
        self.defaultPeriodTimes = defaultPeriodTimes
        self.liveActivity = liveActivity
        self.notifications = notifications
        self.theme = theme
        self.accentColorName = accentColorName
    }
}

struct PeriodTime: Identifiable, Codable, Hashable {
    var period: Int
    var startTime: DateComponents
    var endTime: DateComponents

    var id: Int {
        period
    }

    var timeRangeText: String {
        "\(Self.timeText(startTime)) - \(Self.timeText(endTime))"
    }

    init(period: Int, startTime: DateComponents, endTime: DateComponents) {
        self.period = period
        self.startTime = startTime
        self.endTime = endTime
    }

    private static func timeText(_ components: DateComponents) -> String {
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return String(format: "%02d:%02d", hour, minute)
    }
}

struct LiveActivitySettings: Codable, Hashable {
    var automaticallyStartsCurrentClass: Bool
    var automaticallyEndsCurrentClass: Bool

    init(
        automaticallyStartsCurrentClass: Bool = true,
        automaticallyEndsCurrentClass: Bool = true
    ) {
        self.automaticallyStartsCurrentClass = automaticallyStartsCurrentClass
        self.automaticallyEndsCurrentClass = automaticallyEndsCurrentClass
    }
}

struct NotificationSettings: Codable, Hashable {
    var isStartReminderEnabled: Bool
    var minutesBeforeClass: Int
    var isEndReminderEnabled: Bool

    init(
        isStartReminderEnabled: Bool = false,
        minutesBeforeClass: Int = 5,
        isEndReminderEnabled: Bool = false
    ) {
        self.isStartReminderEnabled = isStartReminderEnabled
        self.minutesBeforeClass = minutesBeforeClass
        self.isEndReminderEnabled = isEndReminderEnabled
    }
}

enum AppTheme: String, CaseIterable, Codable, Hashable, Identifiable {
    case system
    case light
    case dark

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .system: "시스템 설정"
        case .light: "라이트 모드"
        case .dark: "다크 모드"
        }
    }
}

extension Array where Element == PeriodTime {
    static var defaultHighSchoolTimes: [PeriodTime] {
        [
            PeriodTime(period: 1, startTime: .periodTime(hour: 8, minute: 30), endTime: .periodTime(hour: 9, minute: 20)),
            PeriodTime(period: 2, startTime: .periodTime(hour: 9, minute: 30), endTime: .periodTime(hour: 10, minute: 20)),
            PeriodTime(period: 3, startTime: .periodTime(hour: 10, minute: 30), endTime: .periodTime(hour: 11, minute: 20)),
            PeriodTime(period: 4, startTime: .periodTime(hour: 11, minute: 30), endTime: .periodTime(hour: 12, minute: 20)),
            PeriodTime(period: 5, startTime: .periodTime(hour: 13, minute: 30), endTime: .periodTime(hour: 14, minute: 20)),
            PeriodTime(period: 6, startTime: .periodTime(hour: 14, minute: 30), endTime: .periodTime(hour: 15, minute: 20)),
            PeriodTime(period: 7, startTime: .periodTime(hour: 15, minute: 30), endTime: .periodTime(hour: 16, minute: 20))
        ]
    }
}
