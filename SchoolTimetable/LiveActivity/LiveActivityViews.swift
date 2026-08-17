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
                        Image(systemName: context.state.isBreakTime
                              ? (context.state.isLunchTime ? "fork.knife" : "cup.and.saucer.fill")
                              : SubjectColorHelper.symbolName(for: context.state.subject))
                            .font(.title3.weight(.bold))
                            .foregroundStyle(context.state.isBreakTime ? Color.green : SubjectColorHelper.color(for: context.state.subject))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.state.isBreakTime ? context.state.subject : "\(context.state.periodText) \(context.state.subject)")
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
                        Text(timerInterval: context.state.safeInterval, countsDown: true)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(context.state.isBreakTime ? Color.green : SubjectColorHelper.color(for: context.state.subject))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        Text(context.state.isBreakTime ? "시작까지" : "남은 시간")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .layoutPriority(1)
                    .padding(.trailing, 8)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(timerInterval: context.state.safeInterval, countsDown: false)
                            .tint(context.state.isBreakTime ? Color.green : SubjectColorHelper.color(for: context.state.subject))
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
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                // MARK: - Compact Leading
                HStack(spacing: 4) {
                    Image(systemName: context.state.isBreakTime
                          ? (context.state.isLunchTime ? "fork.knife" : "cup.and.saucer.fill")
                          : SubjectColorHelper.symbolName(for: context.state.subject))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(context.state.isBreakTime ? Color.green : SubjectColorHelper.color(for: context.state.subject))

                    Text(context.state.isBreakTime ? context.state.subject : "\(context.state.periodText) \(context.state.subject)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            } compactTrailing: {
                // MARK: - Compact Trailing (잘림 없는 자동 너비 카운트다운 타이머)
                Text(timerInterval: context.state.safeInterval, countsDown: true)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(context.state.isBreakTime ? Color.green : SubjectColorHelper.color(for: context.state.subject))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            } minimal: {
                // MARK: - Minimal
                if context.state.isBreakTime {
                    Image(systemName: context.state.isLunchTime ? "fork.knife" : "cup.and.saucer.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.green)
                } else {
                    Text("\(context.state.period)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(SubjectColorHelper.color(for: context.state.subject))
                }
            }
        }
    }
}

// MARK: - 잠금 화면 배너 뷰

private struct LockScreenLiveActivityView: View {
    let state: TimetableActivityAttributes.ContentState

    private var styleColor: Color {
        if state.isBreakTime {
            return .green
        }
        return SubjectColorHelper.color(for: state.subject)
    }

    var body: some View {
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

                // 우측 실시간 타이머 (layoutPriority로 압축 및 잘림 완전 방지)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(timerInterval: state.safeInterval, countsDown: true)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(styleColor)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Text(state.isBreakTime ? "다음 수업까지" : "남은 시간")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .layoutPriority(1)
            }

            // 진행률 게이지 바 (앱이 꺼져 있어도 실시간 자동 갱신)
            VStack(spacing: 6) {
                ProgressView(timerInterval: state.safeInterval, countsDown: false)
                    .tint(styleColor)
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
