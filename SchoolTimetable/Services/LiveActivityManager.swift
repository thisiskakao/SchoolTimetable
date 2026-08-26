import Foundation
import Observation

#if !targetEnvironment(macCatalyst)  // Live Activity(ActivityKit)는 Mac에 없다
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

    /// 계산된 실시간 상태를 그대로 받아 Live Activity에 반영한다.
    func sync(
        with state: TimetableCurrentState,
        dayTitle: String,
        settings: LiveActivitySettings
    ) async {
        guard areActivitiesEnabled else { return }

        let isRunning = Self.hasActiveActivity(matching: currentActivityID)

        guard let contentState = Self.makeContentState(from: state) else {
            // 오늘 표시할 수업이 아예 없다 (주말·공휴일·미등록)
            if isRunning && !isManualActive && settings.automaticallyEndsCurrentClass {
                await endAllActivities()
            }
            return
        }

        if isRunning {
            await pushIfNeeded(contentState)
        } else if settings.automaticallyStartsCurrentClass && state.currentPeriod != nil {
            // 자동 시작은 실제 수업 중일 때만. 쉬는 시간에 저절로 뜨면 성가시다.
            await beginActivity(with: contentState, dayTitle: dayTitle)
        }
    }

    /// 사용자가 버튼으로 직접 켰을 때. 지금 상태를 그대로 반영한다.
    @discardableResult
    func startActivity(for state: TimetableCurrentState, dayTitle: String) async -> Bool {
        guard areActivitiesEnabled else {
            lastErrorMessage = "설정 > 학교 시간표에서 실시간 액티비티를 켜주세요."
            return false
        }

        guard let contentState = Self.makeContentState(from: state) else {
            lastErrorMessage = state.isWeekend || state.isHoliday
                ? "오늘은 수업이 없는 날이라 표시할 수업이 없습니다."
                : "오늘 등록된 수업이 없어 Live Activity를 시작할 수 없습니다."
            return false
        }

        isManualActive = true

        if Self.hasActiveActivity(matching: currentActivityID) {
            return await pushIfNeeded(contentState, force: true)
        }

        await beginActivity(with: contentState, dayTitle: dayTitle)
        return Self.hasActiveActivity(matching: currentActivityID)
    }

    // MARK: - Content

    /// 실시간 상태를 Live Activity 콘텐츠로 변환한다. 오늘 수업이 없으면 nil.
    ///
    /// `sync`와 수동 시작이 **반드시 같은 로직**을 써야 한다. 예전에는 수동 시작이
    /// 별도 경로로 시간대를 지어냈고(현재 시각 -20분 ~ +30분), 그래서 쉬는 시간에
    /// 껐다 켜면 아직 시작하지도 않은 다음 수업이 "진행 중"으로 표시됐다.
    private static func makeContentState(
        from state: TimetableCurrentState,
        now: Date = Date()
    ) -> TimetableActivityAttributes.ContentState? {
        let calendar = Calendar.autoupdatingCurrent
        let total = state.todayPeriods.count

        // 진행 중인 수업
        if let current = state.currentPeriod {
            let start = current.startDate(on: now, calendar: calendar) ?? now
            let end = current.endDate(on: now, calendar: calendar) ?? now.addingTimeInterval(3000)

            return .init(
                phase: .inClass,
                subject: current.subject,
                periodText: "\(current.period)교시",
                period: current.period,
                classroom: current.classroom ?? "교실 미지정",
                teacher: current.teacher,
                timeRangeText: current.timeRangeText,
                startDate: start,
                endDate: max(end, start.addingTimeInterval(60)),
                totalPeriods: total,
                progress: state.currentProgress,
                remainingMinutes: state.remainingMinutesInCurrentPeriod,
                nextSubject: state.nextPeriod?.subject,
                nextPeriod: state.nextPeriod?.period,
                nextStartTimeText: state.nextPeriod.map { ClassPeriodTimeHelper.timeText($0.startTime) }
            )
        }

        // 오늘 수업을 모두 마침
        if state.isAllClassesFinished, total > 0 {
            let lastEnd = state.todayPeriods
                .compactMap { $0.period.endDate(on: now, calendar: calendar) }
                .max() ?? now

            return .init(
                phase: .finished,
                subject: "오늘 수업 완료",
                periodText: "완료",
                period: total,
                classroom: "오늘 하루도 고생 많으셨습니다",
                timeRangeText: "총 \(total)교시",
                startDate: lastEnd,
                endDate: lastEnd.addingTimeInterval(60),
                totalPeriods: total,
                progress: 1.0,
                remainingMinutes: 0
            )
        }

        // 쉬는 시간 또는 등교 전 — 다음 수업까지 카운트다운
        guard let next = state.nextPeriod else { return nil }

        let end = next.startDate(on: now, calendar: calendar) ?? now.addingTimeInterval(600)
        let hour = calendar.component(.hour, from: now)
        let isLunch = state.isBreakTime && hour >= 12 && hour < 14

        let title: String
        if state.isBeforeFirstClass {
            title = "수업 시작 전 🌅"
        } else if isLunch {
            title = "점심 시간 🍱"
        } else {
            title = "쉬는 시간 ☕️"
        }

        return .init(
            phase: isLunch ? .lunch : .breakTime,
            subject: title,
            periodText: state.isBeforeFirstClass ? "등교 전" : "쉬는 시간",
            period: next.period,
            classroom: "다음: \(next.period)교시 \(next.subject)",
            teacher: next.teacher,
            timeRangeText: "\(ClassPeriodTimeHelper.timeText(next.startTime)) 시작",
            startDate: now,
            endDate: max(end, now.addingTimeInterval(60)),
            totalPeriods: total,
            progress: 0,
            remainingMinutes: state.remainingMinutesUntilNextPeriod ?? 0,
            nextSubject: next.subject,
            nextPeriod: next.period,
            nextStartTimeText: ClassPeriodTimeHelper.timeText(next.startTime)
        )
    }

    private func beginActivity(with contentState: TimetableActivityAttributes.ContentState, dayTitle: String) async {
        do {
            currentActivityID = try Self.startActivity(
                attributes: TimetableActivityAttributes(dayTitle: dayTitle),
                state: contentState
            )
            markPushed(contentState)
        } catch {
            lastErrorMessage = "Live Activity를 시작하지 못했습니다: \(error.localizedDescription)"
        }
    }

    // MARK: - Preview (설정의 "테스트 시작")

    /// 설정 화면의 미리보기 전용. 실제 시간표와 무관하게 지금부터 50분짜리 수업을 꾸며 띄운다.
    ///
    /// 실제 상태를 반영해야 하는 경우에는 반드시 `startActivity(for:dayTitle:)`를 쓴다.
    @discardableResult
    func startPreviewActivity(
        period: ClassPeriod,
        dayTitle: String = "미리보기"
    ) async -> Bool {
        guard areActivitiesEnabled else {
            lastErrorMessage = "설정 > 학교 시간표에서 실시간 액티비티를 켜주세요."
            return false
        }

        isManualActive = true
        let now = Date()
        let start = now.addingTimeInterval(-20 * 60)
        let end = now.addingTimeInterval(30 * 60)

        let contentState = TimetableActivityAttributes.ContentState(
            phase: .inClass,
            subject: period.subject,
            periodText: "\(period.period)교시",
            period: period.period,
            classroom: period.classroom ?? "교실 미지정",
            teacher: period.teacher,
            timeRangeText: period.timeRangeText,
            startDate: start,
            endDate: end,
            totalPeriods: 0,
            progress: 0.4,
            remainingMinutes: 30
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

#else

/// Mac Catalyst에는 ActivityKit이 없다. 호출부를 그대로 두려고 같은 이름의 무동작 대역을 둔다.
@Observable
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    var lastErrorMessage: String?
    private init() {}

    var areActivitiesEnabled: Bool { false }
    var isActivityRunning: Bool { false }

    func reportUnavailable(_ message: String) { lastErrorMessage = message }
    func sync(with state: TimetableCurrentState, dayTitle: String, settings: LiveActivitySettings) async {}
    @discardableResult
    func startActivity(for state: TimetableCurrentState, dayTitle: String) async -> Bool { false }
    func startPreviewActivity(period: ClassPeriod, dayTitle: String = "미리보기") async -> Bool { false }
    func endAllActivities() async {}
}

#endif
