import Foundation

struct AppSettings: Codable, Hashable {
    var defaultPeriodTimes: [PeriodTime]
    var liveActivity: LiveActivitySettings
    var notifications: NotificationSettings
    var theme: AppTheme
    var accentColorName: String?
    /// 사용자가 등록한 디데이 목록. 앱과 위젯이 App Group으로 같은 값을 읽는다.
    var dDays: [DDayEvent]
    /// 앱·위젯 한켠에 고정해 둘 디데이. nil이면 가장 가까운 일정이 표시된다.
    var pinnedDDayID: DDayEvent.ID?

    init(
        defaultPeriodTimes: [PeriodTime] = .defaultHighSchoolTimes,
        liveActivity: LiveActivitySettings = LiveActivitySettings(),
        notifications: NotificationSettings = NotificationSettings(),
        theme: AppTheme = .system,
        accentColorName: String? = nil,
        dDays: [DDayEvent] = [],
        pinnedDDayID: DDayEvent.ID? = nil
    ) {
        self.defaultPeriodTimes = defaultPeriodTimes
        self.liveActivity = liveActivity
        self.notifications = notifications
        self.theme = theme
        self.accentColorName = accentColorName
        self.dDays = dDays
        self.pinnedDDayID = pinnedDDayID
    }

    enum CodingKeys: String, CodingKey {
        case defaultPeriodTimes
        case liveActivity
        case notifications
        case theme
        case accentColorName
        case dDays
        case pinnedDDayID
    }

    /// 설정에 필드를 추가해도 예전에 저장해 둔 JSON을 계속 읽을 수 있어야 한다.
    /// 합성 디코더는 키가 하나만 없어도 통째로 실패해서, 그때마다 사용자의 설정이
    /// 전부 기본값으로 되돌아간다. (`StorageService`가 실패 시 `AppSettings()`로 대체한다.)
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            defaultPeriodTimes: try container.decodeIfPresent([PeriodTime].self, forKey: .defaultPeriodTimes) ?? .defaultHighSchoolTimes,
            liveActivity: try container.decodeIfPresent(LiveActivitySettings.self, forKey: .liveActivity) ?? LiveActivitySettings(),
            notifications: try container.decodeIfPresent(NotificationSettings.self, forKey: .notifications) ?? NotificationSettings(),
            theme: try container.decodeIfPresent(AppTheme.self, forKey: .theme) ?? .system,
            accentColorName: try container.decodeIfPresent(String.self, forKey: .accentColorName),
            dDays: try container.decodeIfPresent([DDayEvent].self, forKey: .dDays) ?? [],
            pinnedDDayID: try container.decodeIfPresent(DDayEvent.ID.self, forKey: .pinnedDDayID)
        )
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
            PeriodTime(period: 1, startTime: .periodTime(hour: 8, minute: 40), endTime: .periodTime(hour: 9, minute: 30)),
            PeriodTime(period: 2, startTime: .periodTime(hour: 9, minute: 40), endTime: .periodTime(hour: 10, minute: 30)),
            PeriodTime(period: 3, startTime: .periodTime(hour: 10, minute: 40), endTime: .periodTime(hour: 11, minute: 30)),
            PeriodTime(period: 4, startTime: .periodTime(hour: 11, minute: 40), endTime: .periodTime(hour: 12, minute: 30)),
            PeriodTime(period: 5, startTime: .periodTime(hour: 13, minute: 30), endTime: .periodTime(hour: 14, minute: 20)),
            PeriodTime(period: 6, startTime: .periodTime(hour: 14, minute: 30), endTime: .periodTime(hour: 15, minute: 20)),
            PeriodTime(period: 7, startTime: .periodTime(hour: 15, minute: 30), endTime: .periodTime(hour: 16, minute: 20))
        ]
    }
}
