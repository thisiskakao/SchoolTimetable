import Foundation
import UserNotifications

/// 로컬 푸시 알림 관리 서비스
final class NotificationService: @unchecked Sendable {
    static let shared = NotificationService()

    private let center = UNUserNotificationCenter.current()

    private init() {}

    // MARK: - Authorization

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            return granted
        } catch {
            print("Notification authorization request failed: \(error)")
            return false
        }
    }

    func checkAuthorizationStatus() async -> UNAuthorizationStatus {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus
    }

    // MARK: - Schedule Notifications

    /// iOS는 앱당 대기 중인 로컬 알림을 64개까지만 유지하고 나머지는 조용히 버린다.
    /// 5일 × 8교시 × (시작+종료) = 최대 80개가 나올 수 있으므로 여유를 두고 직접 자른다.
    private static let maxPendingNotifications = 60

    func updateNotifications(for timetable: Timetable, settings: AppSettings) async {
        center.removeAllPendingNotificationRequests()

        guard settings.notifications.isStartReminderEnabled || settings.notifications.isEndReminderEnabled else {
            return
        }

        let status = await checkAuthorizationStatus()
        guard status == .authorized || status == .provisional else {
            return
        }

        // 요일·시각 순으로 만들어 앞에서부터 채운다. 잘리더라도 주 초반 수업이 남도록.
        let orderedPeriods = timetable.periods.sorted {
            if $0.dayOfWeek == $1.dayOfWeek {
                return $0.startMinutesFromMidnight < $1.startMinutesFromMidnight
            }
            return $0.dayOfWeek < $1.dayOfWeek
        }

        // 요일별 마지막 수업 종료 시각. 그 수업의 종료 알림은 "다음 시간 준비"가 아니라
        // "오늘 모든 수업 완료"여야 한다.
        var lastEndByWeekday: [Int: Int] = [:]
        for period in timetable.periods {
            let end = period.endMinutesFromMidnight
            if end > (lastEndByWeekday[period.dayOfWeek] ?? Int.min) {
                lastEndByWeekday[period.dayOfWeek] = end
            }
        }

        var requests: [UNNotificationRequest] = []

        for period in orderedPeriods {
            if settings.notifications.isStartReminderEnabled,
               let request = makeStartReminder(for: period, minutesBefore: settings.notifications.minutesBeforeClass) {
                requests.append(request)
            }

            if settings.notifications.isEndReminderEnabled {
                let isLastOfDay = period.endMinutesFromMidnight == lastEndByWeekday[period.dayOfWeek]
                if let request = makeEndReminder(for: period, isLastOfDay: isLastOfDay) {
                    requests.append(request)
                }
            }
        }

        for request in requests.prefix(Self.maxPendingNotifications) {
            do {
                try await center.add(request)
            } catch {
                print("Failed to schedule notification \(request.identifier): \(error)")
            }
        }
    }

    private func makeStartReminder(for period: ClassPeriod, minutesBefore: Int) -> UNNotificationRequest? {
        let content = UNMutableNotificationContent()
        content.title = "\(period.period)교시 \(period.subject) 시작 \(minutesBefore)분 전"
        var bodyText = "\(period.timeRangeText)"
        if let classroom = period.classroom, !classroom.isEmpty {
            bodyText += " · \(classroom)"
        }
        if let teacher = period.teacher, !teacher.isEmpty {
            bodyText += " (\(teacher) 선생님)"
        }
        content.body = bodyText
        content.sound = .default

        let totalMinutes = period.startMinutesFromMidnight - minutesBefore

        // 자정을 넘겨 전날로 밀리는 경우엔 0시에 울리게 하는 대신 알림을 만들지 않는다.
        guard totalMinutes >= 0 else { return nil }

        var dateComponents = DateComponents()
        dateComponents.weekday = period.dayOfWeek
        dateComponents.hour = totalMinutes / 60
        dateComponents.minute = totalMinutes % 60
        dateComponents.second = 0

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let identifier = "start_reminder_\(period.id.uuidString)"
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    private func makeEndReminder(for period: ClassPeriod, isLastOfDay: Bool) -> UNNotificationRequest? {
        let content = UNMutableNotificationContent()
        if isLastOfDay {
            content.title = "오늘 모든 수업 완료 👏"
            content.body = "\(period.period)교시 \(period.subject)까지 모두 마쳤습니다. 오늘 하루도 고생 많으셨습니다!"
        } else {
            content.title = "\(period.period)교시 \(period.subject) 종료"
            content.body = "수업이 끝났습니다. 다음 시간을 준비하세요!"
        }
        content.sound = .default

        var dateComponents = DateComponents()
        dateComponents.weekday = period.dayOfWeek
        dateComponents.hour = period.endTime.hour ?? 0
        dateComponents.minute = period.endTime.minute ?? 0
        dateComponents.second = 0

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let identifier = "end_reminder_\(period.id.uuidString)"
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    func cancelAllNotifications() {
        center.removeAllPendingNotificationRequests()
    }
}
