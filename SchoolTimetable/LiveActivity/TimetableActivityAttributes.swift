#if !targetEnvironment(macCatalyst)  // Live Activity(ActivityKit)는 Mac에 없다
import Foundation
import ActivityKit

/// 실시간 수업 진행 상황을 잠금 화면 및 Dynamic Island에 표시하기 위한 ActivityAttributes
struct TimetableActivityAttributes: ActivityAttributes {
    /// 지금 무엇을 보여줄지 결정하는 상태.
    ///
    /// 불리언 두 개(isBreakTime/isLunchTime)로는 "오늘 수업 다 끝남"을 표현할 수 없어
    /// 마지막 수업이 끝나도 직전 수업 내용이 그대로 남아 있었다.
    public enum Phase: String, Codable, Hashable, Sendable {
        case inClass    // 수업 진행 중
        case breakTime  // 쉬는 시간
        case lunch      // 점심 시간
        case finished   // 오늘 모든 수업 완료
    }

    public struct ContentState: Codable, Hashable {
        public var phase: Phase
        public var subject: String
        public var periodText: String
        public var period: Int
        public var classroom: String
        public var teacher: String?
        public var timeRangeText: String
        public var startDate: Date
        public var endDate: Date
        /// 오늘 총 교시 수 (완료 화면에서 "총 N교시를 마쳤습니다"에 쓴다)
        public var totalPeriods: Int
        public var progress: Double
        public var remainingMinutes: Int
        public var nextSubject: String?
        public var nextPeriod: Int?
        public var nextStartTimeText: String?

        public var isBreakTime: Bool { phase == .breakTime || phase == .lunch }
        public var isLunchTime: Bool { phase == .lunch }
        public var isFinished: Bool { phase == .finished }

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
                phase.rawValue,
                String(totalPeriods),
                nextSubject ?? "",
                nextPeriod.map(String.init) ?? "",
                nextStartTimeText ?? ""
            ].joined(separator: "|")
        }

        public init(
            phase: Phase,
            subject: String,
            periodText: String,
            period: Int,
            classroom: String,
            teacher: String? = nil,
            timeRangeText: String,
            startDate: Date,
            endDate: Date,
            totalPeriods: Int = 0,
            progress: Double = 0.0,
            remainingMinutes: Int = 0,
            nextSubject: String? = nil,
            nextPeriod: Int? = nil,
            nextStartTimeText: String? = nil
        ) {
            self.phase = phase
            self.subject = subject
            self.periodText = periodText
            self.period = period
            self.classroom = classroom
            self.teacher = teacher
            self.timeRangeText = timeRangeText
            self.startDate = startDate
            self.endDate = endDate
            self.totalPeriods = totalPeriods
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
#endif
