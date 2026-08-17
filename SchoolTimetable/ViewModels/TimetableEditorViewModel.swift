import Foundation
import SwiftUI

/// 시간표 교시 추가 및 편집을 위한 뷰모델
@Observable
@MainActor
final class TimetableEditorViewModel {
    var isEditing: Bool = false
    var editingPeriodId: UUID?

    var selectedWeekday: SchoolWeekday = .monday
    var periodNumber: Int = 1
    var subject: String = ""
    var teacher: String = ""
    var classroom: String = ""
    var startTime: Date = Date()
    var endTime: Date = Date()

    var validationErrorMessage: String?
    var showConflictWarning: Bool = false

    let presetSubjects: [String] = [
        "국어", "수학", "영어", "한국사", "통합사회",
        "통합과학", "물리학", "화학", "생명과학", "지구과학",
        "체육", "음악", "미술", "정보", "기술가정",
        "제2외국어", "한문", "진로", "자율/동아리"
    ]

    init(weekday: SchoolWeekday = .monday, period: Int = 1, settings: AppSettings = AppSettings()) {
        self.selectedWeekday = weekday
        self.periodNumber = period
        self.isEditing = false
        self.editingPeriodId = nil
        applyDefaultTime(from: settings)
    }

    init(editing period: ClassPeriod) {
        self.isEditing = true
        self.editingPeriodId = period.id
        if let weekday = SchoolWeekday(rawValue: period.dayOfWeek) {
            self.selectedWeekday = weekday
        }
        self.periodNumber = period.period
        self.subject = period.subject
        self.teacher = period.teacher ?? ""
        self.classroom = period.classroom ?? ""

        let calendar = Calendar.autoupdatingCurrent
        let now = Date()
        self.startTime = period.startDate(on: now, calendar: calendar) ?? now
        self.endTime = period.endDate(on: now, calendar: calendar) ?? now
    }

    // MARK: - Time Helper

    func applyDefaultTime(from settings: AppSettings) {
        let calendar = Calendar.autoupdatingCurrent
        let now = Date()

        if let defaultTime = settings.defaultPeriodTimes.first(where: { $0.period == periodNumber }) {
            var startComp = calendar.dateComponents([.year, .month, .day], from: now)
            startComp.hour = defaultTime.startTime.hour
            startComp.minute = defaultTime.startTime.minute
            startComp.second = 0
            self.startTime = calendar.date(from: startComp) ?? now

            var endComp = calendar.dateComponents([.year, .month, .day], from: now)
            endComp.hour = defaultTime.endTime.hour
            endComp.minute = defaultTime.endTime.minute
            endComp.second = 0
            self.endTime = calendar.date(from: endComp) ?? now
        } else {
            // 기본 50분 수업 설정 (08:30 + (period-1)*60)
            let baseStartMinutes = (8 * 60 + 30) + ((periodNumber - 1) * 60)
            let startHour = baseStartMinutes / 60
            let startMin = baseStartMinutes % 60
            let endHour = (baseStartMinutes + 50) / 60
            let endMin = (baseStartMinutes + 50) % 60

            var startComp = calendar.dateComponents([.year, .month, .day], from: now)
            startComp.hour = startHour
            startComp.minute = startMin
            startComp.second = 0
            self.startTime = calendar.date(from: startComp) ?? now

            var endComp = calendar.dateComponents([.year, .month, .day], from: now)
            endComp.hour = endHour
            endComp.minute = endMin
            endComp.second = 0
            self.endTime = calendar.date(from: endComp) ?? now
        }
    }

    // MARK: - Validation & Build

    func validate() -> Bool {
        let trimmedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSubject.isEmpty else {
            validationErrorMessage = "과목명을 입력해 주세요."
            return false
        }

        let calendar = Calendar.autoupdatingCurrent
        let startComp = calendar.dateComponents([.hour, .minute], from: startTime)
        let endComp = calendar.dateComponents([.hour, .minute], from: endTime)
        let startMinutes = (startComp.hour ?? 0) * 60 + (startComp.minute ?? 0)
        let endMinutes = (endComp.hour ?? 0) * 60 + (endComp.minute ?? 0)

        guard endMinutes > startMinutes else {
            validationErrorMessage = "종료 시간은 시작 시간보다 늦어야 합니다."
            return false
        }

        validationErrorMessage = nil
        return true
    }

    /// 같은 요일·교시에 이미 등록된 다른 수업 (편집 중인 수업 자신은 제외)
    func conflictingPeriod(in timetable: Timetable) -> ClassPeriod? {
        timetable.periods(on: selectedWeekday).first { p in
            p.period == periodNumber && p.id != editingPeriodId
        }
    }

    /// `overwriting`이 주어지면 기존 수업의 id를 그대로 써서 새로 추가하는 대신 제자리에서 교체한다.
    /// (id를 새로 만들면 upsert가 같은 교시에 수업 두 개를 남긴다.)
    func buildPeriod(overwriting existing: ClassPeriod? = nil) -> ClassPeriod {
        let calendar = Calendar.autoupdatingCurrent
        let startComp = calendar.dateComponents([.hour, .minute], from: startTime)
        let endComp = calendar.dateComponents([.hour, .minute], from: endTime)

        let trimmedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTeacher = teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedClassroom = classroom.trimmingCharacters(in: .whitespacesAndNewlines)

        return ClassPeriod(
            id: existing?.id ?? editingPeriodId ?? UUID(),
            dayOfWeek: selectedWeekday.rawValue,
            period: periodNumber,
            subject: trimmedSubject,
            teacher: trimmedTeacher.isEmpty ? nil : trimmedTeacher,
            classroom: trimmedClassroom.isEmpty ? nil : trimmedClassroom,
            startTime: .periodTime(hour: startComp.hour ?? 8, minute: startComp.minute ?? 30),
            endTime: .periodTime(hour: endComp.hour ?? 9, minute: endComp.minute ?? 20)
        )
    }
}
