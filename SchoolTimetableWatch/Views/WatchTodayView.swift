import SwiftUI

/// 워치 첫 화면: 지금 무슨 수업인지.
///
/// 배터리를 위해 타이머를 돌리지 않는다.
/// - 화면 재구성은 `TimelineView(.explicit:)`가 교시가 바뀌는 순간에만 일으킨다.
/// - 그 사이의 초 단위 표시는 `Text(timerInterval:)` / `ProgressView(timerInterval:)`가
///   앱을 깨우지 않고 시스템에서 직접 그린다.
struct WatchTodayView: View {
    let model: WatchAppModel

    var body: some View {
        TimelineView(.explicit(model.timelineDates)) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    header(now: context.date)

                    if let state = model.state(at: context.date) {
                        statusCard(state: state, now: context.date)

                        if !state.todayPeriods.isEmpty {
                            todayList(state: state)
                        }
                    } else {
                        notSyncedCard
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .navigationTitle("오늘")
    }

    // MARK: - 머리말

    private func header(now: Date) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(now.formatted(.dateTime.month().day().weekday(.short).locale(Locale(identifier: "ko_KR"))))
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer(minLength: 4)

            if let dDay = model.displayedDDay(on: now) {
                Text("\(dDay.title) \(dDay.badgeText(from: now))")
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.tint)
            }
        }
    }

    // MARK: - 상태 카드

    @ViewBuilder
    private func statusCard(state: TimetableCurrentState, now: Date) -> some View {
        if state.isHoliday {
            messageCard(
                symbol: "party.popper.fill",
                title: state.holidayTitle ?? "휴일",
                detail: "오늘은 수업이 없어요.",
                tint: .pink
            )
        } else if state.isWeekend {
            messageCard(symbol: "sun.max.fill", title: "주말", detail: "푹 쉬어요.", tint: .orange)
        } else if state.todayPeriods.isEmpty {
            messageCard(symbol: "calendar", title: "등록된 수업 없음", detail: "아이폰에서 시간표를 채워 주세요.", tint: .gray)
        } else if let current = state.currentPeriod {
            currentPeriodCard(period: current, state: state, now: now)
        } else if state.isAllClassesFinished {
            messageCard(symbol: "checkmark.seal.fill", title: "오늘 수업 끝", detail: "고생했어요.", tint: .green)
        } else if let next = state.nextPeriod {
            upcomingCard(period: next, isBreak: state.isBreakTime, now: now)
        } else {
            messageCard(symbol: "clock", title: "대기 중", detail: "다음 수업을 기다리는 중이에요.", tint: .gray)
        }
    }

    private func currentPeriodCard(period: ClassPeriod, state: TimetableCurrentState, now: Date) -> some View {
        let style = SubjectColorHelper.style(for: period.subject)
        let start = period.startDate(on: now) ?? now
        let end = period.endDate(on: now) ?? now.addingTimeInterval(60)
        let interval = safeTimerInterval(from: start, to: end)

        return WatchCard(tint: style.color) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: style.symbolName)
                    Text("\(period.period)교시 · 수업 중")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(style.color)

                Text(period.subject)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                if let classroom = period.classroom, !classroom.isEmpty {
                    Text(classroom)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                // 아래 두 줄은 앱이 아니라 시스템이 갱신한다. (앱을 깨우지 않는다)
                ProgressView(timerInterval: interval, countsDown: false)
                    .tint(style.color)
                    .labelsHidden()

                HStack(spacing: 4) {
                    Image(systemName: "hourglass")
                        .font(.caption2)
                    Text(timerInterval: interval, countsDown: true)
                        .font(.caption.monospacedDigit())
                    Text("남음")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func upcomingCard(period: ClassPeriod, isBreak: Bool, now: Date) -> some View {
        let style = SubjectColorHelper.style(for: period.subject)
        let start = period.startDate(on: now) ?? now
        let interval = safeTimerInterval(from: now, to: start)

        return WatchCard(tint: style.color) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: isBreak ? "cup.and.saucer.fill" : "sunrise.fill")
                    Text(isBreak ? "쉬는 시간" : "수업 전")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(style.color)

                Text("\(period.period)교시 \(period.subject)")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                HStack(spacing: 4) {
                    Text(timerInterval: interval, countsDown: true)
                        .font(.caption.monospacedDigit())
                    Text("후 시작")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if let classroom = period.classroom, !classroom.isEmpty {
                    Text(classroom)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func messageCard(symbol: String, title: String, detail: String, tint: Color) -> some View {
        WatchCard(tint: tint) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var notSyncedCard: some View {
        WatchCard(tint: .orange) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "iphone.and.arrow.right.inward")
                    .foregroundStyle(.orange)
                Text("아직 받아 온 시간표가 없어요")
                    .font(.headline)
                    .lineLimit(2)
                Text("아이폰에서 앱을 연 다음 아래 버튼을 눌러 주세요.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Button {
                    model.requestManualSync()
                } label: {
                    Label("지금 동기화", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.sync.status.isSyncing)
            }
        }
    }

    // MARK: - 오늘 교시 목록

    private func todayList(state: TimetableCurrentState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("오늘 수업")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(state.todayPeriods) { item in
                WatchPeriodRow(period: item.period, status: item.status)
            }
        }
    }
}
