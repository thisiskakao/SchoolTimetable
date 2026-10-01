import SwiftUI

/// 오늘 시간표 메인 화면: 실시간 수업 진행률(소수점 2자리 초 단위 갱신), 현재/다음 수업 카드, Live Activity 제어, 오늘 교시 목록을 제공
struct TodayView: View {
    @Bindable var appViewModel: AppViewModel

    @State private var selectedPeriodForDetail: ClassPeriod?
    @State private var editorState: TodayEditorSheetState?
    @State private var showDDayManager = false

    enum TodayEditorSheetState: Identifiable {
        case new(weekday: SchoolWeekday, period: Int)
        case edit(ClassPeriod)

        var id: String {
            switch self {
            case .new(let weekday, let period):
                return "new_\(weekday.rawValue)_\(period)"
            case .edit(let p):
                return "edit_\(p.id.uuidString)"
            }
        }
    }

    private var state: TimetableCurrentState {
        appViewModel.currentState
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // MARK: - 상단 머리글 & Live Activity 상태
                TodayHeaderView(
                    state: state,
                    dDay: appViewModel.displayedDDay,
                    onToggleLiveActivity: {
                        Task {
                            await appViewModel.toggleLiveActivity()
                        }
                    },
                    onTapDDay: {
                        showDDayManager = true
                    },
                    onAddPeriod: addPeriodForToday
                )

                // MARK: - 현재 수업 / 쉬는시간 / 상태 카드
                CurrentStatusCard(state: state) { period in
                    selectedPeriodForDetail = period
                }

                // MARK: - 다음 수업 카드 (수업 중이고 다음 수업이 있는 경우)
                if state.currentPeriod != nil, let next = state.nextPeriod {
                    NextClassCard(nextPeriod: next, startsIn: state.remainingMinutesUntilNextPeriod) {
                        selectedPeriodForDetail = next
                    }
                }

                // MARK: - 오늘 시간표 리스트
                TodayScheduleSection(
                    periods: state.todayPeriods,
                    isHoliday: state.isHoliday,
                    isWeekend: state.isWeekend,
                    onSelectPeriod: { period in
                        selectedPeriodForDetail = period
                    },
                    onAddPeriod: addPeriodForToday
                )
                .padding(.top, 8)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .statusBarScrim()
        .background(Color.paper)
        .navigationTitle("오늘 시간표")
        // 날짜 머리글이 제목 노릇을 한다. (시안: 작은 "오늘 시간표" 위에 굵은 날짜)
        .toolbar(.hidden, for: .navigationBar)
        // Live Activity 에러 또는 권한 안내 알림
        .alert(
            "Live Activity 안내",
            isPresented: Binding(
                get: { LiveActivityManager.shared.lastErrorMessage != nil },
                set: { if !$0 { LiveActivityManager.shared.lastErrorMessage = nil } }
            )
        ) {
            Button("확인", role: .cancel) {
                LiveActivityManager.shared.lastErrorMessage = nil
            }
        } message: {
            Text(LiveActivityManager.shared.lastErrorMessage ?? "")
        }
        // 디데이 목록 (머리글 한켠의 칩에서 진입)
        .sheet(isPresented: $showDDayManager) {
            NavigationStack {
                DDayManagerView(appViewModel: appViewModel, showsCloseButton: true)
            }
        }
        // 수업 상세 모달
        .sheet(item: $selectedPeriodForDetail) { period in
            PeriodDetailView(
                period: period,
                onEdit: { p in
                    editorState = .edit(p)
                },
                onDelete: { p in
                    appViewModel.deletePeriod(id: p.id)
                }
            )
        }
        // 수업 추가 / 편집 시트
        .sheet(item: $editorState) { state in
            switch state {
            case .new(let weekday, let period):
                TimetableEditorView(
                    weekday: weekday,
                    period: period,
                    timetable: appViewModel.timetable,
                    settings: appViewModel.settings,
                    onSave: { newPeriod in
                        appViewModel.upsertPeriod(newPeriod)
                    }
                )
            case .edit(let period):
                TimetableEditorView(
                    editing: period,
                    timetable: appViewModel.timetable,
                    settings: appViewModel.settings,
                    onSave: { updatedPeriod in
                        appViewModel.upsertPeriod(updatedPeriod)
                    },
                    onDelete: { periodId in
                        appViewModel.deletePeriod(id: periodId)
                    }
                )
            }
        }
    }

    private func addPeriodForToday() {
        let currentWeekdayNum = Calendar.autoupdatingCurrent.component(.weekday, from: state.date)
        let weekday = SchoolWeekday(rawValue: currentWeekdayNum) ?? .monday
        let nextPeriodNum = (state.todayPeriods.map(\.period.period).max() ?? 0) + 1
        editorState = .new(weekday: weekday, period: min(nextPeriodNum, 8))
    }
}

// MARK: - 오늘 머리글

private struct TodayHeaderView: View {
    let state: TimetableCurrentState
    let dDay: DDayEvent?
    let onToggleLiveActivity: () -> Void
    let onTapDDay: () -> Void
    let onAddPeriod: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScreenHeader(
                caption: "오늘 시간표",
                title: state.date.formatted(.dateTime.month().day().weekday(.wide).locale(Locale(identifier: "ko_KR")))
            ) {
                // 디데이는 머리글 오른쪽 한켠에만 조용히 둔다. (탭하면 목록에서 자유롭게 편집)
                Button(action: onTapDDay) {
                    DDayChip(event: dDay, referenceDate: state.date)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dDayChip")
            } titleTrailing: {
                Button(action: onAddPeriod) {
                    Label("수업 추가", systemImage: "plus")
                        .labelStyle(.iconOnly)
                        .circleIcon()
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                #if !targetEnvironment(macCatalyst)  // Mac에는 Live Activity가 없다
                liveActivityButton
                #endif

                if state.isHoliday {
                    Text(state.holidayTitle ?? "공휴일")
                        .pill(Color.red.opacity(0.12))
                        .foregroundStyle(.red)
                } else if state.isWeekend {
                    Text("주말")
                        .pill(Color.orange.opacity(0.14))
                        .foregroundStyle(.orange)
                }

                if let summary = daySummary {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "6교시 · 15:20 하교"
    private var daySummary: String? {
        guard let last = state.todayPeriods.last?.period else { return nil }
        let hour = last.endTime.hour ?? 0
        let minute = last.endTime.minute ?? 0
        return "\(state.todayPeriods.count)교시 · \(String(format: "%02d:%02d", hour, minute)) 하교"
    }

    #if !targetEnvironment(macCatalyst)
    private var liveActivityButton: some View {
        let isRunning = LiveActivityManager.shared.isActivityRunning
        let green = Color.adaptive(light: 0x3E7B4A, dark: 0x7CC08A)
        return Button(action: onToggleLiveActivity) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isRunning ? green : Color.secondary)
                    .frame(width: 7, height: 7)
                Text(isRunning ? "Live Activity 켜짐" : "Live Activity 켜기")
            }
            .pill(isRunning ? green.opacity(0.16) : Color.softFill)
            .foregroundStyle(isRunning ? green : .secondary)
        }
        .buttonStyle(.plain)
    }
    #endif
}

// MARK: - 현재 상태 카드 (진행 중 / 쉬는시간 / 등교 전 / 하교 후 / 주말)

private struct CurrentStatusCard: View {
    let state: TimetableCurrentState
    let onPeriodTap: (ClassPeriod) -> Void

    var body: some View {
        if state.isWeekend || state.isHoliday {
            MessageCard(
                label: state.isHoliday ? (state.holidayTitle ?? "공휴일") : "주말",
                tint: Color.orange,
                title: "오늘은 수업이 없는 날입니다.",
                message: "충분히 쉬고, 주간 탭에서 다음 주 시간표를 확인해 보세요."
            )
        } else if state.todayPeriods.isEmpty {
            MessageCard(
                label: "등록된 수업 없음",
                tint: .tint,
                title: "오늘 등록된 수업이 없습니다.",
                message: "오른쪽 위 + 버튼으로 오늘 시간표를 등록해 보세요."
            )
        } else if let current = state.currentPeriod {
            ActivePeriodCard(
                period: current,
                progress: state.currentProgress,
                formattedProgress: state.formattedProgress,
                formattedRemainingTime: state.formattedRemainingTime
            ) {
                onPeriodTap(current)
            }
        } else if state.isBreakTime {
            breakCard
        } else if state.isBeforeFirstClass {
            let first = state.todayPeriods.first?.period
            MessageCard(
                label: "수업 시작 전",
                tint: .tint,
                title: first.map { "\($0.period)교시 \($0.subject)" } ?? "오늘 하루도 힘차게 시작해 보세요!",
                message: first.map { first in
                    let startsIn = state.remainingMinutesUntilNextPeriod.map { " · 약 \($0)분 뒤 시작" } ?? ""
                    return first.timeRangeText + startsIn
                }
            )
        } else if state.isAllClassesFinished {
            MessageCard(
                label: "오늘 수업 끝",
                tint: .tint,
                title: "총 \(state.todayPeriods.count)교시를 모두 마쳤습니다.",
                message: "오늘 하루도 고생 많으셨습니다. 편안한 저녁 보내세요!"
            )
        } else {
            MessageCard(label: "등록된 수업 없음", tint: .tint, title: "오늘 등록된 수업이 없습니다.", message: nil)
        }
    }

    private var breakCard: some View {
        let hour = Calendar.autoupdatingCurrent.component(.hour, from: state.date)
        let isLunchTime = hour >= 12 && hour < 14
        let next = state.nextPeriod
        return MessageCard(
            label: isLunchTime ? "점심 시간" : "쉬는 시간",
            tint: next.map { SubjectColorHelper.color(for: $0.subject) } ?? .green,
            title: next.map { "다음 수업 · \($0.period)교시 \($0.subject)" } ?? (isLunchTime ? "점심 시간" : "쉬는 시간"),
            message: next.map { "\($0.timeRangeText) · \($0.classroom ?? "교실 미지정")" },
            badge: state.remainingMinutesUntilNextPeriod.map { "\($0)분 후" }
        )
    }
}

// MARK: - 진행 중인 수업 카드

private struct ActivePeriodCard: View {
    let period: ClassPeriod
    let progress: Double
    let formattedProgress: String
    let formattedRemainingTime: String
    let onTap: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var subjectSize: CGFloat = 44

    private var color: Color {
        SubjectColorHelper.color(for: period.subject)
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    StatusDot(text: "\(period.period)교시 · 수업 중", tint: color)
                    Spacer()
                    Text(period.timeRangeText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(period.subject)
                            .font(.system(size: subjectSize, weight: .heavy))
                            .tracking(-1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(.primary)

                        if let classroom = period.classroom, !classroom.isEmpty {
                            Label(classroom, systemImage: "building.2")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if let teacher = period.teacher, !teacher.isEmpty {
                            Label(teacher, systemImage: "person")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 0)

                    ProgressRing(progress: progress, tint: color, label: "\(formattedProgress)%")
                        .frame(width: 104, height: 104)
                }

                CapsuleProgressBar(value: progress, tint: color)
                    .animation(.linear(duration: 1.0), value: progress)

                HStack {
                    Text("진행률 \(formattedProgress)%")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("남은 시간 \(formattedRemainingTime)")
                        .foregroundStyle(color)
                }
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        .buttonStyle(.plain)
    }
}

/// 수업 중 카드 오른쪽의 진행률 링. 같은 숫자가 아래 줄에도 있어 VoiceOver에서는 뺀다.
private struct ProgressRing: View {
    let progress: Double
    let tint: Color
    let label: String

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.14), lineWidth: 10)
            // 호만 매끄럽게 움직인다. 숫자까지 애니메이션에 넣으면 1초씩 늦게 바뀐다.
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1.0), value: progress)
            Text(label)
                .font(.callout.weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
        }
        .accessibilityHidden(true)
    }
}

/// "● 3교시 · 수업 중"처럼 색 점이 붙은 상태 줄
private struct StatusDot<Tint: ShapeStyle>: View {
    let text: String
    let tint: Tint

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
            Text(text)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
        }
    }
}

// MARK: - 수업이 없을 때의 안내 카드 (쉬는 시간 / 등교 전 / 하교 후 / 주말)

private struct MessageCard<Tint: ShapeStyle>: View {
    let label: String
    let tint: Tint
    let title: String
    let message: String?
    var badge: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                StatusDot(text: label, tint: tint)
                Spacer()
                if let badge {
                    Text(badge)
                        .pill(Color.softFill)
                        .foregroundStyle(.secondary)
                }
            }

            Text(title)
                .font(.title2.weight(.heavy))
                .tracking(-0.5)
                .foregroundStyle(.primary)

            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - 다음 수업 카드

private struct NextClassCard: View {
    let nextPeriod: ClassPeriod
    let startsIn: Int?
    let onTap: () -> Void

    var body: some View {
        let color = SubjectColorHelper.color(for: nextPeriod.subject)

        Button(action: onTap) {
            HStack(spacing: 14) {
                Text("\(nextPeriod.period)")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(color)
                    .frame(width: 48, height: 48)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text("다음 수업 · \(nextPeriod.subject)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.primary)

                    Text("\(nextPeriod.timeRangeText) · \(nextPeriod.classroom ?? "교실 미지정")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if let startsIn {
                    Text("\(startsIn)분 후")
                        .pill(Color.softFill)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 오늘 시간표 리스트 섹션

private struct TodayScheduleSection: View {
    let periods: [PeriodWithStatus]
    let isHoliday: Bool
    let isWeekend: Bool
    let onSelectPeriod: (ClassPeriod) -> Void
    let onAddPeriod: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("오늘 시간표")
                    .font(.title3.weight(.heavy))

                Spacer()

                Text("총 \(periods.count)교시")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            if periods.isEmpty {
                VStack(spacing: 12) {
                    Text(isHoliday || isWeekend ? "수업 일정이 없습니다." : "등록된 교시가 없습니다.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Button(action: onAddPeriod) {
                        Label("수업 추가하기", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .card()
            } else {
                VStack(spacing: 0) {
                    ForEach(periods) { item in
                        TodayPeriodRow(item: item) {
                            onSelectPeriod(item.period)
                        }

                        if item.id != periods.last?.id {
                            Rectangle()
                                .fill(Color.hairline)
                                .frame(height: 1)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .card()
            }
        }
    }
}

// MARK: - 개별 교시 행

private struct TodayPeriodRow: View {
    let item: PeriodWithStatus
    let onTap: () -> Void

    var body: some View {
        let color = SubjectColorHelper.color(for: item.period.subject)
        let isCurrent = item.status.isCurrent
        let isCompleted = item.status.isCompleted

        Button(action: onTap) {
            HStack(spacing: 14) {
                Circle()
                    .fill(isCurrent ? color : Color.softFill)
                    .frame(width: 44, height: 44)
                    .overlay {
                        if isCompleted {
                            Image(systemName: "checkmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("\(item.period.period)")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(isCurrent ? Color.card : Color.primary)
                        }
                    }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(item.period.subject)
                            .font(.body.weight(isCurrent ? .bold : .regular))
                            .foregroundStyle(isCompleted ? .secondary : .primary)

                        if let classroom = item.period.classroom, !classroom.isEmpty {
                            Text("· \(classroom)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)

                    Text(item.period.timeRangeText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer(minLength: 0)

                // 상태 뱃지 (소수점 2자리 실시간 진행률 반영)
                StatusBadgeView(status: item.status, tint: color)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 상태 뱃지

private struct StatusBadgeView: View {
    let status: PeriodExecutionStatus
    let tint: Color

    var body: some View {
        switch status {
        case .completed:
            Text("완료")
                .pill(Color.softFill)
                .foregroundStyle(.secondary)

        case .inProgress(let progress, _, _):
            Text("\(String(format: "%.2f", progress * 100))% 진행 중")
                .pill(tint.opacity(0.14))
                .foregroundStyle(tint)
                .monospacedDigit()

        case .upcoming(let startsIn):
            if startsIn > 0 && startsIn <= 60 {
                Text("\(startsIn)분 후")
                    .pill(.tint.opacity(0.12))
                    .foregroundStyle(.tint)
            } else {
                Text("예정")
                    .pill(Color.softFill)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
