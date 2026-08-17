import Foundation
import ActivityKit

/// 실시간 수업 진행 상황을 잠금 화면 및 Dynamic Island에 표시하기 위한 ActivityAttributes
struct TimetableActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var subject: String
        public var periodText: String
        public var period: Int
        public var classroom: String
        public var teacher: String?
        public var timeRangeText: String
        public var startDate: Date
        public var endDate: Date
        public var isBreakTime: Bool
        public var isLunchTime: Bool
        public var progress: Double
        public var remainingMinutes: Int
        public var nextSubject: String?
        public var nextPeriod: Int?
        public var nextStartTimeText: String?

        /// `timerInterval`/`ProgressView`에 안전하게 넘길 수 있도록 startDate <= endDate를 보장하는 구간
        public var safeInterval: ClosedRange<Date> {
            startDate <= endDate ? startDate...endDate : endDate...startDate
        }

        /// 잠금 화면/Dynamic Island 뷰가 실제로 그리는 값만 모은 비교 키.
        ///
        /// 카운트다운과 진행률 게이지는 `Text(timerInterval:)`, `ProgressView(timerInterval:)`가
        /// 시스템에서 스스로 갱신하므로 `progress`·`remainingMinutes`가 바뀌었다는 이유로
        /// Activity를 update할 필요가 없다. (ActivityKit 업데이트는 예산이 제한되어 있어
        /// 매초 push하면 시스템이 갱신을 버린다.)
        public var displaySignature: String {
            [
                subject,
                periodText,
                classroom,
                teacher ?? "",
                timeRangeText,
                String(startDate.timeIntervalSince1970),
                String(endDate.timeIntervalSince1970),
                String(isBreakTime),
                String(isLunchTime),
                nextSubject ?? "",
                nextPeriod.map(String.init) ?? "",
                nextStartTimeText ?? ""
            ].joined(separator: "|")
        }

        public init(
            subject: String,
            periodText: String,
            period: Int,
            classroom: String,
            teacher: String? = nil,
            timeRangeText: String,
            startDate: Date,
            endDate: Date,
            isBreakTime: Bool = false,
            isLunchTime: Bool = false,
            progress: Double = 0.0,
            remainingMinutes: Int = 0,
            nextSubject: String? = nil,
            nextPeriod: Int? = nil,
            nextStartTimeText: String? = nil
        ) {
            self.subject = subject
            self.periodText = periodText
            self.period = period
            self.classroom = classroom
            self.teacher = teacher
            self.timeRangeText = timeRangeText
            self.startDate = startDate
            self.endDate = endDate
            self.isBreakTime = isBreakTime
            self.isLunchTime = isLunchTime
            self.progress = progress
            self.remainingMinutes = remainingMinutes
            self.nextSubject = nextSubject
            self.nextPeriod = nextPeriod
            self.nextStartTimeText = nextStartTimeText
        }
    }

    public var dayTitle: String

    public init(dayTitle: String = "오늘 수업") {
        self.dayTitle = dayTitle
    }
}
