import Foundation
import ActivityKit

/// Live Activity 생명주기 관리 서비스
@Observable
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    /// 마지막으로 발생한 오류 또는 권한 안내 메시지 (뷰에서 알림으로 표시)
    var lastErrorMessage: String?

    /// `Activity`는 Sendable이 아니므로 @MainActor에 보관하지 않고 식별자만 들고 있는다.
    /// 실제 객체는 nonisolated 헬퍼 안에서 조회해 그 안에서만 사용한다.
    private var currentActivityID: String?
    private var isManualActive: Bool = false

    /// 마지막으로 push한 표시 내용과 시각 (불필요한 ActivityKit 갱신을 막기 위한 스로틀)
    private var lastPushedSignature: String?
    private var lastPushedAt: Date?

    /// 표시 내용이 그대로여도 이 간격마다 한 번은 갱신해 Activity가 stale로 빠지지 않게 한다.
    private static let heartbeatInterval: TimeInterval = 60

    private init() {}

    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    var isActivityRunning: Bool {
        Self.hasActiveActivity(matching: currentActivityID)
    }

    /// 시작할 수 없는 이유를 사용자에게 알린다. (뷰가 `lastErrorMessage`를 알림으로 띄운다)
    func reportUnavailable(_ message: String) {
        lastErrorMessage = message
    }

    // MARK: - Start or Update from Timer Sync

    func syncWithCurrentState(
        currentPeriod: ClassPeriod?,
        nextPeriod: ClassPeriod?,
        progress: Double,
        remainingMinutes: Int,
        dayTitle: String,
        settings: LiveActivitySettings
    ) async {
        guard areActivitiesEnabled else { return }

        let now = Date()
        let calendar = Calendar.autoupdatingCurrent

        if let current = currentPeriod {
            let start = current.startDate(on: now, calendar: calendar) ?? now
            let end = current.endDate(on: now, calendar: calendar) ?? now.addingTimeInterval(3000)
            let safeEnd = max(end, start.addingTimeInterval(60))

            let contentState = TimetableActivityAttributes.ContentState(
                subject: current.subject,
                periodText: "\(current.period)교시",
                period: current.period,
                classroom: current.classroom ?? "교실 미지정",
                teacher: current.teacher,
                timeRangeText: current.timeRangeText,
                startDate: start,
                endDate: safeEnd,
                isBreakTime: false,
                isLunchTime: false,
                progress: progress,
                remainingMinutes: remainingMinutes,
                nextSubject: nextPeriod?.subject,
                nextPeriod: nextPeriod?.period,
                nextStartTimeText: nextPeriod.map { ClassPeriodTimeHelper.timeText($0.startTime) }
            )

            if Self.hasActiveActivity(matching: currentActivityID) {
                await pushIfNeeded(contentState)
            } else if settings.automaticallyStartsCurrentClass {
                let attributes = TimetableActivityAttributes(dayTitle: dayTitle)
                do {
                    currentActivityID = try Self.startActivity(attributes: attributes, state: contentState)
                    markPushed(contentState)
                } catch {
                    lastErrorMessage = "Live Activity를 시작하지 못했습니다: \(error.localizedDescription)"
                }
            }
        } else {
            // 현재 수업이 없는 경우 (쉬는 시간, 방과 후 등)
            if Self.hasActiveActivity(matching: currentActivityID) {
                if let next = nextPeriod {
                    let start = now
                    let end = next.startDate(on: now, calendar: calendar) ?? now.addingTimeInterval(600)
                    let safeEnd = max(end, start.addingTimeInterval(60))

                    let isLunchTime = calendar.component(.hour, from: now) >= 12
                        && calendar.component(.hour, from: now) < 14

                    let contentState = TimetableActivityAttributes.ContentState(
                        subject: isLunchTime ? "점심 시간 🍱" : "쉬는 시간 ☕️",
                        periodText: "쉬는 시간",
                        period: next.period,
                        classroom: "다음: \(next.period)교시 \(next.subject)",
                        teacher: next.teacher,
                        timeRangeText: "\(ClassPeriodTimeHelper.timeText(next.startTime)) 시작",
                        startDate: start,
                        endDate: safeEnd,
                        isBreakTime: true,
                        isLunchTime: isLunchTime,
                        progress: progress,
                        remainingMinutes: remainingMinutes,
                        nextSubject: next.subject,
                        nextPeriod: next.period,
                        nextStartTimeText: ClassPeriodTimeHelper.timeText(next.startTime)
                    )

                    await pushIfNeeded(contentState)
                }
            } else if !isManualActive && settings.automaticallyEndsCurrentClass {
                await endAllActivities()
            }
        }
    }

    // MARK: - Manual Start / Test

    @discardableResult
    func startManualActivity(
        period: ClassPeriod,
        nextPeriod: ClassPeriod? = nil,
        progress: Double = 0.5,
        remainingMinutes: Int = 25,
        dayTitle: String = "실시간 수업"
    ) async -> Bool {
        guard areActivitiesEnabled else {
            lastErrorMessage = "설정 > SchoolTimetable에서 실시간 액티비티를 켜주세요."
            return false
        }

        isManualActive = true
        let now = Date()
        let calendar = Calendar.autoupdatingCurrent

        let actualStart = period.startDate(on: now, calendar: calendar)
        let actualEnd = period.endDate(on: now, calendar: calendar)

        let start: Date
        let end: Date
        if let aStart = actualStart, let aEnd = actualEnd, now >= aStart && now < aEnd {
            start = aStart
            end = aEnd
        } else {
            start = now.addingTimeInterval(-1200) // 20분 전 시작
            end = now.addingTimeInterval(1800)   // 30분 후 종료
        }
        let safeEnd = max(end, start.addingTimeInterval(60))

        let contentState = TimetableActivityAttributes.ContentState(
            subject: period.subject,
            periodText: "\(period.period)교시",
            period: period.period,
            classroom: period.classroom ?? "교실 미지정",
            teacher: period.teacher,
            timeRangeText: period.timeRangeText,
            startDate: start,
            endDate: safeEnd,
            isBreakTime: false,
            isLunchTime: false,
            progress: progress,
            remainingMinutes: remainingMinutes,
            nextSubject: nextPeriod?.subject,
            nextPeriod: nextPeriod?.period,
            nextStartTimeText: nextPeriod.map { ClassPeriodTimeHelper.timeText($0.startTime) }
        )

        // 사용자가 직접 누른 동작이므로 스로틀을 건너뛰고 즉시 반영한다.
        if await pushIfNeeded(contentState, force: true) {
            return true
        }

        let attributes = TimetableActivityAttributes(dayTitle: dayTitle)
        do {
            currentActivityID = try Self.startActivity(attributes: attributes, state: contentState)
            markPushed(contentState)
            return true
        } catch {
            lastErrorMessage = "Live Activity를 시작하지 못했습니다: \(error.localizedDescription)"
            return false
        }
    }

    func endAllActivities() async {
        isManualActive = false
        await Self.endAll()
        currentActivityID = nil
        lastPushedSignature = nil
        lastPushedAt = nil
    }

    // MARK: - Update Throttling

    /// 표시 내용이 바뀌었거나 heartbeat 간격이 지났을 때만 실제로 Activity를 갱신한다.
    /// 진행 중인 Activity가 없으면 아무것도 하지 않고 false를 돌려준다.
    @discardableResult
    private func pushIfNeeded(
        _ state: TimetableActivityAttributes.ContentState,
        force: Bool = false
    ) async -> Bool {
        let signature = state.displaySignature
        let isStale = lastPushedAt.map { Date().timeIntervalSince($0) >= Self.heartbeatInterval } ?? true

        guard force || signature != lastPushedSignature || isStale else {
            // 갱신은 건너뛰되, Activity가 살아있는지는 알려줘야 한다.
            return Self.hasActiveActivity(matching: currentActivityID)
        }

        guard let updatedID = await Self.updateActiveActivity(matching: currentActivityID, state: state) else {
            return false
        }

        currentActivityID = updatedID
        markPushed(state)
        return true
    }

    private func markPushed(_ state: TimetableActivityAttributes.ContentState) {
        lastPushedSignature = state.displaySignature
        lastPushedAt = Date()
    }

    // MARK: - ActivityKit Bridge (nonisolated)
    //
    // `Activity`와 `ActivityContent`는 Sendable이 아니다. @MainActor에서 이 객체들을
    // nonisolated async 메서드(update/end)로 넘기면 Swift 6에서 sending 오류가 나므로,
    // 조회부터 갱신까지 한 nonisolated 함수 안에서 끝낸다.

    private nonisolated static func activeActivity(
        matching id: String?
    ) -> Activity<TimetableActivityAttributes>? {
        let active = Activity<TimetableActivityAttributes>.activities.filter { $0.activityState == .active }
        if let id, let matched = active.first(where: { $0.id == id }) {
            return matched
        }
        return active.first
    }

    private nonisolated static func hasActiveActivity(matching id: String?) -> Bool {
        activeActivity(matching: id) != nil
    }

    /// 진행 중인 Activity를 갱신하고 그 식별자를 반환한다. 진행 중인 Activity가 없으면 nil.
    private nonisolated static func updateActiveActivity(
        matching id: String?,
        state: TimetableActivityAttributes.ContentState
    ) async -> String? {
        guard let activity = activeActivity(matching: id) else { return nil }
        await activity.update(ActivityContent(state: state, staleDate: nil))
        return activity.id
    }

    /// 새 Activity를 요청하고 그 식별자를 반환한다.
    private nonisolated static func startActivity(
        attributes: TimetableActivityAttributes,
        state: TimetableActivityAttributes.ContentState
    ) throws -> String {
        let activity = try Activity.request(
            attributes: attributes,
            content: ActivityContent(state: state, staleDate: nil),
            pushType: nil
        )
        return activity.id
    }

    private nonisolated static func endAll() async {
        for activity in Activity<TimetableActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

private enum ClassPeriodTimeHelper {
    static func timeText(_ components: DateComponents) -> String {
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return String(format: "%02d:%02d", hour, minute)
    }
}
