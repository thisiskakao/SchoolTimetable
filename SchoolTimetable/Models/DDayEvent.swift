import Foundation

/// 사용자가 직접 등록하는 디데이 항목.
///
/// `AppSettings`에 함께 저장되므로 App Group을 통해 앱과 위젯이 같은 값을 본다.
/// 시:분은 쓰지 않고 자정(startOfDay) 기준 날짜 차이만 계산한다.
struct DDayEvent: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var targetDate: Date

    init(id: UUID = UUID(), title: String, targetDate: Date) {
        self.id = id
        self.title = title
        self.targetDate = targetDate
    }
}

extension DDayEvent {
    /// 남은 일수. 오늘이면 0, 이미 지났으면 음수.
    func daysRemaining(from date: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> Int {
        let today = calendar.startOfDay(for: date)
        let target = calendar.startOfDay(for: targetDate)
        return calendar.dateComponents([.day], from: today, to: target).day ?? 0
    }

    /// "D-12" / "D-DAY" / "D+3"
    func badgeText(from date: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> String {
        Self.badgeText(forDaysRemaining: daysRemaining(from: date, calendar: calendar))
    }

    static func badgeText(forDaysRemaining days: Int) -> String {
        if days == 0 { return "D-DAY" }
        return days > 0 ? "D-\(days)" : "D+\(-days)"
    }

    /// "2026년 11월 19일" 형태의 목표 날짜 표기
    var targetDateText: String {
        targetDate.formatted(
            .dateTime.year().month().day().weekday(.short)
            .locale(Locale(identifier: "ko_KR"))
        )
    }

    /// 위젯 갤러리 미리보기용 (실제 저장 데이터가 아니다)
    static var sample: DDayEvent {
        let target = Calendar.autoupdatingCurrent.date(byAdding: .day, value: 100, to: Date()) ?? Date()
        return DDayEvent(title: "수능", targetDate: target)
    }
}

extension Array where Element == DDayEvent {
    /// 다가오는 일정을 가까운 순으로 앞에, 이미 지난 일정은 최근 것부터 뒤에 놓는다.
    func sortedForDisplay(from date: Date = Date()) -> [DDayEvent] {
        sorted { lhs, rhs in
            let left = lhs.daysRemaining(from: date)
            let right = rhs.daysRemaining(from: date)

            if left == right {
                // `sorted(by:)`는 안정 정렬이 아니므로 같은 날짜끼리 순서가 흔들리지 않도록 고정한다.
                return (lhs.title, lhs.id.uuidString) < (rhs.title, rhs.id.uuidString)
            }

            switch (left >= 0, right >= 0) {
            case (true, true): return left < right
            case (false, false): return left > right
            case (true, false): return true
            case (false, true): return false
            }
        }
    }
}

extension AppSettings {
    /// 앱 화면 한켠과 위젯에 실제로 보이는 디데이 하나.
    /// 사용자가 고정한 항목이 있으면 그것, 없으면 가장 가까운 일정이다.
    func displayedDDay(on date: Date = Date()) -> DDayEvent? {
        if let pinnedID = pinnedDDayID, let pinned = dDays.first(where: { $0.id == pinnedID }) {
            return pinned
        }
        return dDays.sortedForDisplay(from: date).first
    }

    func isPinnedDDay(_ event: DDayEvent) -> Bool {
        pinnedDDayID == event.id
    }

    mutating func upsertDDay(_ event: DDayEvent) {
        if let index = dDays.firstIndex(where: { $0.id == event.id }) {
            dDays[index] = event
        } else {
            dDays.append(event)
        }
    }

    mutating func removeDDay(id: DDayEvent.ID) {
        dDays.removeAll { $0.id == id }
        if pinnedDDayID == id {
            pinnedDDayID = nil
        }
    }
}
