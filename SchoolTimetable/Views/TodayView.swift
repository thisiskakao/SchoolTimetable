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
            VStack(alignment: .leading, spacing: 20) {
                // MARK: - 상단 헤더 & Live Activity 상태 제어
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
                    }
                )

                // MARK: - 현재 수업 / 쉬는시간 / 상태 카드
                CurrentStatusCard(
                    state: state,
                    onPeriodTap: { period in
                        selectedPeriodForDetail = period
                    },
                    onToggleLiveActivity: {
                        Task {
                            await appViewModel.toggleLiveActivity()
                        }
                    }
                )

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
                    onAddPeriod: {
                        let currentWeekdayNum = Calendar.autoupdatingCurrent.component(.weekday, from: state.date)
                        let weekday = SchoolWeekday(rawValue: currentWeekdayNum) ?? .monday
                        let nextPeriodNum = (state.todayPeriods.map(\.period.period).max() ?? 0) + 1
                        editorState = .new(weekday: weekday, period: min(nextPeriodNum, 8))
                    }
                )
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("오늘 시간표")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 8) {
                    #if !targetEnvironment(macCatalyst)  // Mac에는 Live Activity가 없다
                    Button {
                        Task {
                            await appViewModel.toggleLiveActivity()
                        }
                    } label: {
                        Image(systemName: LiveActivityManager.shared.isActivityRunning ? "bolt.badge.automatic.fill" : "bolt.circle")
                            .foregroundStyle(LiveActivityManager.shared.isActivityRunning ? .green : .primary)
                    }
                    #endif

                    Button {
                        let currentWeekdayNum = Calendar.autoupdatingCurrent.component(.weekday, from: state.date)
                        let weekday = SchoolWeekday(rawValue: currentWeekdayNum) ?? .monday
                        let nextPeriodNum = (state.todayPeriods.map(\.period.period).max() ?? 0) + 1
                        editorState = .new(weekday: weekday, period: min(nextPeriodNum, 8))
                    } label: {
                        Label("수업 추가", systemImage: "plus")
                    }
                }
            }
        }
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
        // 디데이 목록 (헤더 한켠의 칩에서 진입)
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
}

// MARK: - 오늘 헤더 뷰

private struct TodayHeaderView: View {
    let state: TimetableCurrentState
    let dDay: DDayEvent?
    let onToggleLiveActivity: () -> Void
    let onTapDDay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 디데이는 화면 오른쪽 한켠에만 조용히 둔다. (탭하면 목록에서 자유롭게 편집)
            HStack {
                Spacer()

                Button {
                    onTapDDay()
                } label: {
                    DDayChip(event: dDay, referenceDate: state.date)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dDayChip")
            }

            HStack {
                Text(state.date.formatted(.dateTime.month().day().weekday(.wide).locale(Locale(identifier: "ko_KR"))))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)

                Spacer()

                if state.isHoliday {
                    Text(state.holidayTitle ?? "공휴일")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.15), in: Capsule())
                        .foregroundStyle(.red)
                } else if state.isWeekend {
                    Text("주말")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                        .foregroundStyle(.orange)
                }

                // Live Activity 빠른 시작/상태 버튼
                #if !targetEnvironment(macCatalyst)  // Mac에는 Live Activity가 없다
                Button {
                    onToggleLiveActivity()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(LiveActivityManager.shared.isActivityRunning ? Color.green : Color.gray)
                            .frame(width: 7, height: 7)

                        Text(LiveActivityManager.shared.isActivityRunning ? "Live Activity 켜짐" : "Live Activity 켜기")
                            .font(.caption2.weight(.bold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        LiveActivityManager.shared.isActivityRunning ? Color.green.opacity(0.15) : Color(.tertiarySystemFill),
                        in: Capsule()
                    )
                    .foregroundStyle(LiveActivityManager.shared.isActivityRunning ? .green : .secondary)
                }
                .buttonStyle(.plain)
                #endif
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 현재 상태 카드 (진행 중 / 쉬는시간 / 등교 전 / 하교 후 / 주말)

private struct CurrentStatusCard: View {
    let state: TimetableCurrentState
    let onPeriodTap: (ClassPeriod) -> Void
    let onToggleLiveActivity: () -> Void

    var body: some View {
        Group {
            if state.isWeekend || state.isHoliday {
                HolidayWeekendCard(isHoliday: state.isHoliday, title: state.holidayTitle)
            } else if state.todayPeriods.isEmpty {
                NoClassTodayCard()
            } else if let current = state.currentPeriod {
                ActivePeriodCard(
                    period: current,
                    progress: state.currentProgress,
                    formattedProgress: state.formattedProgress,
                    formattedRemainingTime: state.formattedRemainingTime,
                    onTap: { onPeriodTap(current) },
                    onToggleLiveActivity: onToggleLiveActivity
                )
            } else if state.isBreakTime {
                BreakTimeCard(nextPeriod: state.nextPeriod, startsIn: state.remainingMinutesUntilNextPeriod)
            } else if state.isBeforeFirstClass {
                BeforeFirstClassCard(firstPeriod: state.todayPeriods.first?.period, startsIn: state.remainingMinutesUntilNextPeriod)
            } else if state.isAllClassesFinished {
                AfterSchoolCard(totalPeriods: state.todayPeriods.count)
            } else {
                NoClassTodayCard()
            }
        }
    }
}

// MARK: - 진행 중인 수업 카드

private struct ActivePeriodCard: View {
    let period: ClassPeriod
    let progress: Double
    let formattedProgress: String
    let formattedRemainingTime: String
    let onTap: () -> Void
    let onToggleLiveActivity: () -> Void

    private var style: SubjectColorHelper.SubjectStyle {
        SubjectColorHelper.style(for: period.subject)
    }

    var body: some View {
        Button {
            onTap()
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                // 상단 라벨 & 교시
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(style.color)
                            .frame(width: 8, height: 8)
                        Text("현재 수업 진행 중")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(style.color)
                    }

                    Spacer()

                    Text("\(period.period)교시")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(style.color.opacity(0.15), in: Capsule())
                        .foregroundStyle(style.color)
                }

                // 과목 및 교실/선생님
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(period.subject)
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(.primary)

                        HStack(spacing: 8) {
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
                    }

                    Spacer()

                    Image(systemName: style.symbolName)
                        .font(.system(size: 38))
                        .foregroundStyle(style.color.opacity(0.85))
                }

                // 진행률 바 & 실시간 수치 (소수점 2자리)
                VStack(spacing: 8) {
                    HStack {
                        Text(period.startTimeText)
                        Spacer()
                        Text(period.endTimeText)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                    // 부드럽고 역동적인 진행률 바
                    ProgressView(value: progress)
                        .tint(style.color)
                        .scaleEffect(x: 1, y: 1.6, anchor: .center)
                        .clipShape(Capsule())
                        .animation(.linear(duration: 1.0), value: progress)

                    HStack {
                        Text("진행률 \(formattedProgress)%")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.primary)
                            .monospacedDigit()

                        Spacer()

                        Text("남은 시간 \(formattedRemainingTime)")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(style.color)
                            .monospacedDigit()
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(style.color.opacity(0.35), lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 쉬는 시간 / 점심 시간 카드

private struct BreakTimeCard: View {
    let nextPeriod: ClassPeriod?
    let startsIn: Int?

    var isLunchTime: Bool {
        let hour = Calendar.autoupdatingCurrent.component(.hour, from: Date())
        return hour >= 12 && hour < 14
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(
                    isLunchTime ? "점심 시간 🍱" : "쉬는 시간 ☕️",
                    systemImage: isLunchTime ? "fork.knife" : "cup.and.saucer.fill"
                )
                .font(.headline)
                .foregroundStyle(.green)

                Spacer()

                if let startsIn = startsIn {
                    Text("\(startsIn)분 후 시작")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            if let next = nextPeriod {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("다음 수업: \(next.period)교시 \(next.subject)")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)

                        Text("\(next.timeRangeText) · \(next.classroom ?? "교실")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.green.opacity(0.3), lineWidth: 1)
        )
    }
}

// MARK: - 등교 전 카드

private struct BeforeFirstClassCard: View {
    let firstPeriod: ClassPeriod?
    let startsIn: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("수업 시작 전 🌅", systemImage: "sunrise.fill")
                .font(.headline)
                .foregroundStyle(.indigo)

            if let first = firstPeriod {
                Text("\(first.period)교시: \(first.subject) (\(first.timeRangeText))")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)

                if let startsIn = startsIn {
                    Text("수업 시작까지 약 \(startsIn)분 남았습니다. 오늘도 활기찬 하루 보내세요!")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("오늘 하루도 힘차게 시작해 보세요!")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - 방과 후 (모든 수업 종료) 카드

private struct AfterSchoolCard: View {
    let totalPeriods: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("오늘 모든 수업 완료! 👏", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(.purple)

            Text("총 \(totalPeriods)교시 수업을 모두 마쳤습니다.")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)

            Text("오늘 하루도 고생 많으셨습니다. 편안한 저녁 시간 되세요!")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - 공휴일 / 주말 카드

private struct HolidayWeekendCard: View {
    let isHoliday: Bool
    let title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(
                isHoliday ? (title ?? "공휴일") : "주말 휴일 ✨",
                systemImage: isHoliday ? "flag.fill" : "sun.max.fill"
            )
            .font(.headline)
            .foregroundStyle(.orange)

            Text("오늘은 수업이 없는 날입니다.")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)

            Text("충분한 휴식을 취하거나 주간 탭에서 다음 주 시간표를 확인해 보세요.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - 오늘 수업 없음 카드

private struct NoClassTodayCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("등록된 수업 없음", systemImage: "calendar.badge.exclamationmark")
                .font(.headline)
                .foregroundStyle(.blue)

            Text("오늘 등록된 수업이 없습니다.")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)

            Text("상단의 '+' 버튼을 눌러 오늘 시간표를 등록해 보세요.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - 다음 수업 카드

private struct NextClassCard: View {
    let nextPeriod: ClassPeriod
    let startsIn: Int?
    let onTap: () -> Void

    var body: some View {
        Button {
            onTap()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "forward.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 3) {
                    Text("다음 수업: \(nextPeriod.period)교시 \(nextPeriod.subject)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)

                    Text("\(nextPeriod.timeRangeText) · \(nextPeriod.classroom ?? "교실 미지정")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if let startsIn = startsIn {
                    Text("\(startsIn)분 후")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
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
            HStack {
                Text("오늘 시간표")
                    .font(.title3.weight(.bold))

                Spacer()

                Text("총 \(periods.count)교시")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if periods.isEmpty {
                VStack(spacing: 12) {
                    Text(isHoliday || isWeekend ? "수업 일정이 없습니다." : "등록된 교시가 없습니다.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Button {
                        onAddPeriod()
                    } label: {
                        Label("수업 추가하기", systemImage: "plus")
                            .font(.footnote.weight(.semibold))
                    }
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            } else {
                VStack(spacing: 0) {
                    ForEach(periods) { item in
                        TodayPeriodRow(item: item) {
                            onSelectPeriod(item.period)
                        }

                        if item.id != periods.last?.id {
                            Divider()
                                .padding(.leading, 56)
                        }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

// MARK: - 개별 교시 행

private struct TodayPeriodRow: View {
    let item: PeriodWithStatus
    let onTap: () -> Void

    private var style: SubjectColorHelper.SubjectStyle {
        SubjectColorHelper.style(for: item.period.subject)
    }

    var body: some View {
        Button {
            onTap()
        } label: {
            HStack(spacing: 14) {
                // 교시 번호 & 아이콘
                Circle()
                    .fill(item.status.isCurrent ? style.color.gradient : Color(.tertiarySystemFill).gradient)
                    .frame(width: 36, height: 36)
                    .overlay {
                        if item.status.isCompleted {
                            Image(systemName: "checkmark")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("\(item.period.period)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(item.status.isCurrent ? .white : .primary)
                        }
                    }

                // 과목 및 정보
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(item.period.subject)
                            .font(.body.weight(item.status.isCurrent ? .bold : .medium))
                            .foregroundStyle(item.status.isCompleted ? .secondary : .primary)

                        if let classroom = item.period.classroom, !classroom.isEmpty {
                            Text("· \(classroom)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(item.period.timeRangeText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer()

                // 상태 뱃지 (소수점 2자리 실시간 진행률 반영)
                StatusBadgeView(status: item.status, tintColor: style.color)
            }
            .padding()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 상태 뱃지

private struct StatusBadgeView: View {
    let status: PeriodExecutionStatus
    let tintColor: Color

    var body: some View {
        switch status {
        case .completed:
            Text("완료")
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(.secondary)

        case .inProgress(let progress, _, _):
            Text("\(String(format: "%.2f", progress * 100))% 진행 중")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(tintColor.opacity(0.15), in: Capsule())
                .foregroundStyle(tintColor)
                .monospacedDigit()

        case .upcoming(let startsIn):
            if startsIn > 0 && startsIn <= 60 {
                Text("\(startsIn)분 후")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.blue.opacity(0.1), in: Capsule())
                    .foregroundStyle(.blue)
            } else {
                Text("예정")
                    .font(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private extension ClassPeriod {
    var startTimeText: String {
        let hour = startTime.hour ?? 0
        let minute = startTime.minute ?? 0
        return String(format: "%02d:%02d", hour, minute)
    }

    var endTimeText: String {
        let hour = endTime.hour ?? 0
        let minute = endTime.minute ?? 0
        return String(format: "%02d:%02d", hour, minute)
    }
}
