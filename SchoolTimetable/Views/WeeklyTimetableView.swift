import SwiftUI

/// 주간 시간표(월~금) 그리드 뷰 및 요일별 리스트 뷰를 제공하는 화면
struct WeeklyTimetableView: View {
    @Bindable var appViewModel: AppViewModel
    @State private var viewModel = WeeklyViewModel()

    @State private var selectedPeriodForDetail: ClassPeriod?
    @State private var editorState: EditorSheetState?

    enum EditorSheetState: Identifiable {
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

    var body: some View {
        VStack(spacing: 0) {
            // MARK: - 상단 모드 선택기
            Picker("보기 모드", selection: $viewModel.displayMode) {
                ForEach(WeeklyViewModel.WeeklyDisplayMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Color(.systemBackground))

            Divider()

            // MARK: - 컨텐츠 영역
            if viewModel.displayMode == .grid {
                WeeklyGridView(
                    timetable: appViewModel.timetable,
                    settings: appViewModel.settings,
                    onSelectPeriod: { period in
                        selectedPeriodForDetail = period
                    },
                    onAddPeriod: { weekday, period in
                        editorState = .new(weekday: weekday, period: period)
                    }
                )
            } else {
                WeeklyListView(
                    timetable: appViewModel.timetable,
                    selectedWeekday: $viewModel.selectedWeekday,
                    onSelectPeriod: { period in
                        selectedPeriodForDetail = period
                    },
                    onAddPeriod: { weekday in
                        let nextPeriodNum = (appViewModel.timetable.periods(on: weekday).map(\.period).max() ?? 0) + 1
                        editorState = .new(weekday: weekday, period: min(nextPeriodNum, 8))
                    },
                    onDeletePeriod: { periodId in
                        appViewModel.deletePeriod(id: periodId)
                    }
                )
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("주간 시간표")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    let currentWeekdayNum = Calendar.autoupdatingCurrent.component(.weekday, from: Date())
                    let weekday = SchoolWeekday(rawValue: currentWeekdayNum) ?? .monday
                    editorState = .new(weekday: weekday, period: 1)
                } label: {
                    Label("수업 추가", systemImage: "plus")
                }
            }
        }
        // 수업 상세 시트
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
        // 수업 추가/편집 시트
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

// MARK: - 주간 그리드 뷰

private struct WeeklyGridView: View {
    let timetable: Timetable
    let settings: AppSettings
    let onSelectPeriod: (ClassPeriod) -> Void
    let onAddPeriod: (SchoolWeekday, Int) -> Void

    private let weekdays = SchoolWeekday.allCases

    /// 8교시까지 등록할 수 있으므로 행 수를 고정하면 등록한 수업이 그리드에서 사라진다.
    /// 기본 7행을 유지하되 실제 데이터가 더 많으면 늘린다.
    private var periodNumbers: [Int] {
        let maxRegistered = timetable.periods.map(\.period).max() ?? 0
        return Array(1...max(7, maxRegistered))
    }

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            VStack(spacing: 4) {
                // 요일 헤더 행
                HStack(spacing: 4) {
                    Text("교시")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 32)

                    ForEach(weekdays) { weekday in
                        VStack(spacing: 2) {
                            Text(weekday.shortTitle)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(isToday(weekday) ? .blue : .primary)
                        }
                        .frame(width: 66, height: 32)
                        .background(
                            isToday(weekday)
                                ? Color.blue.opacity(0.12)
                                : Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                    }
                }

                // 교시별 행
                ForEach(periodNumbers, id: \.self) { periodNum in
                    HStack(spacing: 4) {
                        // 교시 번호 및 시간 라벨
                        VStack(spacing: 2) {
                            Text("\(periodNum)")
                                .font(.caption.weight(.bold))
                            if let time = settings.defaultPeriodTimes.first(where: { $0.period == periodNum }) {
                                Text(shortTime(time.startTime))
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 44, height: 68)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 6))

                        // 월~금 해당 교시 셀
                        ForEach(weekdays) { weekday in
                            let matchPeriod = timetable.periods(on: weekday).first { $0.period == periodNum }

                            if let classPeriod = matchPeriod {
                                let style = SubjectColorHelper.style(for: classPeriod.subject)
                                Button {
                                    onSelectPeriod(classPeriod)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(classPeriod.subject)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)

                                        if let room = classPeriod.classroom, !room.isEmpty {
                                            Text(room)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer(minLength: 0)
                                    }
                                    .padding(6)
                                    .frame(width: 66, height: 68, alignment: .topLeading)
                                    .background(style.color.opacity(0.15))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(style.color.opacity(0.4), lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button {
                                    onAddPeriod(weekday, periodNum)
                                } label: {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(.secondarySystemGroupedBackground).opacity(0.6))
                                        .frame(width: 66, height: 68)
                                        .overlay {
                                            Image(systemName: "plus")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }

    private func isToday(_ weekday: SchoolWeekday) -> Bool {
        Calendar.autoupdatingCurrent.component(.weekday, from: Date()) == weekday.rawValue
    }

    private func shortTime(_ components: DateComponents) -> String {
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return String(format: "%02d:%02d", hour, minute)
    }
}

// MARK: - 주간 리스트 뷰

private struct WeeklyListView: View {
    let timetable: Timetable
    @Binding var selectedWeekday: SchoolWeekday
    let onSelectPeriod: (ClassPeriod) -> Void
    let onAddPeriod: (SchoolWeekday) -> Void
    let onDeletePeriod: (UUID) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // 요일 세그먼트 버튼 바
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SchoolWeekday.allCases) { weekday in
                        let count = timetable.periods(on: weekday).count
                        Button {
                            selectedWeekday = weekday
                        } label: {
                            HStack(spacing: 6) {
                                Text(weekday.shortTitle)
                                    .font(.subheadline.weight(.semibold))

                                Text("\(count)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        selectedWeekday == weekday
                                            ? Color.white.opacity(0.3)
                                            : Color(.tertiarySystemFill),
                                        in: Capsule()
                                    )
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                selectedWeekday == weekday
                                    ? Color.blue
                                    : Color(.secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .foregroundStyle(selectedWeekday == weekday ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .background(Color(.systemBackground))

            Divider()

            // 해당 요일 수업 리스트
            let dayPeriods = timetable.periods(on: selectedWeekday)

            if dayPeriods.isEmpty {
                ContentUnavailableView(
                    "\(selectedWeekday.title) 수업이 없습니다",
                    systemImage: "calendar.badge.plus",
                    description: Text("새로운 수업을 추가하여 시간표를 완성해 보세요.")
                )
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    Button {
                        onAddPeriod(selectedWeekday)
                    } label: {
                        Label("수업 추가하기", systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.blue, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(.white)
                    }
                    .padding()
                }
            } else {
                List {
                    ForEach(dayPeriods) { period in
                        let style = SubjectColorHelper.style(for: period.subject)

                        Button {
                            onSelectPeriod(period)
                        } label: {
                            HStack(spacing: 14) {
                                Circle()
                                    .fill(style.color.gradient)
                                    .frame(width: 40, height: 40)
                                    .overlay {
                                        Image(systemName: style.symbolName)
                                            .font(.footnote.weight(.bold))
                                            .foregroundStyle(.white)
                                    }

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("\(period.period)교시 \(period.subject)")
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.primary)

                                        Spacer()

                                        Text(period.timeRangeText)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }

                                    HStack(spacing: 8) {
                                        if let room = period.classroom, !room.isEmpty {
                                            Label(room, systemImage: "building.2")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }

                                        if let teacher = period.teacher, !teacher.isEmpty {
                                            Label(teacher, systemImage: "person")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                onDeletePeriod(period.id)
                            } label: {
                                Label("삭제", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }
}
