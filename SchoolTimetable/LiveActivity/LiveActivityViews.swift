import SwiftUI
import WidgetKit
import ActivityKit

/// Live Activity 및 Dynamic Island UI 뷰 (safeInterval 및 실시간 상태 완벽 지원)
struct TimetableLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimetableActivityAttributes.self) { context in
            // MARK: - Lock Screen / Banner UI
            LockScreenLiveActivityView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.88))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                // MARK: - Expanded UI
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        Image(systemName: PhaseStyle.symbol(for: context.state))
                            .font(.title3.weight(.bold))
                            .foregroundStyle(PhaseStyle.color(for: context.state))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(PhaseStyle.title(for: context.state))
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            Text(context.state.classroom)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 8)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        if context.state.isFinished {
                            Text("\(context.state.totalPeriods)교시")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.purple)
                                .lineLimit(1)

                            Text("모두 완료")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        } else {
                            CountdownText(
                                interval: context.state.safeInterval,
                                font: .subheadline.weight(.bold),
                                color: context.state.isBreakTime ? Color.green : SubjectColorHelper.color(for: context.state.subject),
                                width: 68
                            )

                            Text(context.state.isBreakTime ? "시작까지" : "남은 시간")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, 8)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if context.state.isFinished {
                            Text("오늘 하루도 고생 많으셨습니다!")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                        } else {
                            TimerProgressBar(
                                interval: context.state.safeInterval,
                                color: context.state.isBreakTime ? Color.green : SubjectColorHelper.color(for: context.state.subject)
                            )
                            .frame(height: 6)
                            .clipShape(Capsule())

                            HStack {
                                Text(context.state.timeRangeText)
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.7))
                                    .monospacedDigit()
                                    .lineLimit(1)

                                Spacer()

                                if let next = context.state.nextSubject, let nextPeriod = context.state.nextPeriod {
                                    Text("다음: \(nextPeriod)교시 \(next)")
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.85))
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                // MARK: - Compact Leading
                HStack(spacing: 4) {
                    Image(systemName: PhaseStyle.symbol(for: context.state))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(PhaseStyle.color(for: context.state))

                    Text(PhaseStyle.title(for: context.state))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            } compactTrailing: {
                // MARK: - Compact Trailing
                if context.state.isFinished {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.purple)
                } else {
                    Text(timerInterval: context.state.safeInterval, countsDown: true)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(context.state.isBreakTime ? Color.green : SubjectColorHelper.color(for: context.state.subject))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            } minimal: {
                // MARK: - Minimal
                if context.state.phase == .inClass {
                    Text("\(context.state.period)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(SubjectColorHelper.color(for: context.state.subject))
                } else {
                    Image(systemName: PhaseStyle.symbol(for: context.state))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(PhaseStyle.color(for: context.state))
                }
            }
        }
    }
}

// MARK: - 공통 구성 요소

/// 상태(수업 중 / 쉬는 시간 / 점심 / 완료)별 아이콘·색·제목을 한 곳에서 결정한다.
private enum PhaseStyle {
    static func symbol(for state: TimetableActivityAttributes.ContentState) -> String {
        switch state.phase {
        case .finished: "checkmark.circle.fill"
        case .lunch: "fork.knife"
        case .breakTime: "cup.and.saucer.fill"
        case .inClass: SubjectColorHelper.symbolName(for: state.subject)
        }
    }

    static func color(for state: TimetableActivityAttributes.ContentState) -> Color {
        switch state.phase {
        case .finished: .purple
        case .lunch, .breakTime: .green
        case .inClass: SubjectColorHelper.color(for: state.subject)
        }
    }

    static func title(for state: TimetableActivityAttributes.ContentState) -> String {
        switch state.phase {
        case .finished: "수업 완료"
        case .lunch, .breakTime: state.subject
        case .inClass: "\(state.periodText) \(state.subject)"
        }
    }
}

/// 카운트다운 타이머. 폭을 고정해 두고 넘치면 축소한다.
///
/// `Text(timerInterval:)`은 폭 제약이 없으면 남은 공간을 전부 차지해 옆 내용을
/// 밀어낸다. 그렇다고 `.fixedSize()`를 붙이면 이상적 폭이 정의되지 않아
/// 렌더러가 레이아웃 중 크래시한다. 자리를 명시적으로 잡아주는 게 유일한 답이다.
private struct CountdownText: View {
    let interval: ClosedRange<Date>
    let font: Font
    let color: Color
    let width: CGFloat

    var body: some View {
        Text(timerInterval: interval, countsDown: true)
            .font(font)
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .multilineTextAlignment(.trailing)
            .frame(width: width, alignment: .trailing)
    }
}

/// 시간에 따라 스스로 차오르는 진행 바.
///
/// `ProgressView(timerInterval:countsDown:)` 축약형은 CurrentValueLabel이
/// `DefaultDateProgressLabel`이라 바 아래에 카운트다운 라벨이 함께 그려진다.
/// 높이를 얇게 묶으면 바까지 뭉개져 사라지므로 두 라벨을 비워서 만든다.
private struct TimerProgressBar: View {
    let interval: ClosedRange<Date>
    let color: Color

    var body: some View {
        ProgressView(timerInterval: interval, countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(color)
    }
}

// MARK: - 잠금 화면 배너 뷰

private struct LockScreenLiveActivityView: View {
    let state: TimetableActivityAttributes.ContentState

    private var styleColor: Color {
        switch state.phase {
        case .finished: return .purple
        case .breakTime, .lunch: return .green
        case .inClass: return SubjectColorHelper.color(for: state.subject)
        }
    }

    var body: some View {
        if state.isFinished {
            finishedBody
        } else {
            scheduleBody
        }
    }

    /// 오늘 수업을 모두 마친 상태. 카운트다운·진행바가 의미 없으므로 그리지 않는다.
    private var finishedBody: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(styleColor.gradient)
                .frame(width: 42, height: 42)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                }

            VStack(alignment: .leading, spacing: 3) {
                Text("오늘 모든 수업 완료 👏")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text("총 \(state.totalPeriods)교시 수업을 모두 마쳤습니다.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
    }

    private var scheduleBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 상단: 과목/상태 정보 & 실시간 카운트다운 타이머
            HStack(alignment: .top, spacing: 12) {
                HStack(spacing: 12) {
                    Circle()
                        .fill(styleColor.gradient)
                        .frame(width: 42, height: 42)
                        .overlay {
                            Image(systemName: state.isBreakTime
                                  ? (state.isLunchTime ? "fork.knife" : "cup.and.saucer.fill")
                                  : SubjectColorHelper.symbolName(for: state.subject))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                        }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(state.isBreakTime ? state.subject : "\(state.periodText) \(state.subject)")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            if !state.isBreakTime {
                                Text(state.classroom)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.8))
                                    .lineLimit(1)
                            }
                        }

                        Text(state.isBreakTime ? state.classroom : state.timeRangeText)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                // 우측 실시간 타이머
                VStack(alignment: .trailing, spacing: 2) {
                    CountdownText(
                        interval: state.safeInterval,
                        font: .title2.weight(.bold),
                        color: styleColor,
                        width: 86
                    )

                    Text(state.isBreakTime ? "다음 수업까지" : "남은 시간")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }

            // 진행률 게이지 바 (앱이 꺼져 있어도 실시간 자동 갱신)
            VStack(spacing: 6) {
                TimerProgressBar(interval: state.safeInterval, color: styleColor)
                    .frame(height: 6)
                    .clipShape(Capsule())

                HStack {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(styleColor)
                            .frame(width: 6, height: 6)
                        Text(state.isBreakTime ? "휴식 중" : "수업 진행 중")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }

                    Spacer()

                    if let next = state.nextSubject, let nextPeriod = state.nextPeriod {
                        Text("다음 수업: \(nextPeriod)교시 \(next)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}
