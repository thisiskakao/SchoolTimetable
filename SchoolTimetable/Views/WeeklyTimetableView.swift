import PhotosUI
import SwiftUI

/// 주간 시간표(월~금) 그리드 뷰 및 요일별 리스트 뷰를 제공하는 화면
struct WeeklyTimetableView: View {
    @Bindable var appViewModel: AppViewModel
    @State private var viewModel = WeeklyViewModel()

    @State private var selectedPeriodForDetail: ClassPeriod?
    @State private var editorState: EditorSheetState?
    @State private var imageImport = TimetableImageImportViewModel()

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
            // MARK: - 머리글 & 모드 선택기
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(caption: weekRangeText, title: "주간 시간표") {
                    EmptyView()
                } titleTrailing: {
                    HStack(spacing: 10) {
                        // 시간표 사진을 골라 한 번에 등록한다. 시트는 버튼이 아니라 화면 루트에 붙어 있다.
                        PhotosPicker(selection: $imageImport.selectedItem, matching: .images) {
                            Label("사진으로 시간표 등록", systemImage: "photo.badge.plus")
                                .labelStyle(.iconOnly)
                                .circleIcon()
                        }

                        Button {
                            let currentWeekdayNum = Calendar.autoupdatingCurrent.component(.weekday, from: Date())
                            let weekday = SchoolWeekday(rawValue: currentWeekdayNum) ?? .monday
                            editorState = .new(weekday: weekday, period: 1)
                        } label: {
                            Label("수업 추가", systemImage: "plus")
                                .labelStyle(.iconOnly)
                                .circleIcon()
                        }
                    }
                    .buttonStyle(.plain)
                }

                Picker("보기 모드", selection: $viewModel.displayMode) {
                    ForEach(WeeklyViewModel.WeeklyDisplayMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)

            // MARK: - 컨텐츠 영역
            if viewModel.displayMode == .grid {
                WeeklyGridView(
                    timetable: appViewModel.timetable,
                    settings: appViewModel.settings,
                    currentPeriodID: appViewModel.currentState.currentPeriod?.id,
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
        .background(Color.paper)
        .navigationTitle("주간 시간표")
        .toolbar(.hidden, for: .navigationBar)
        .timetableImageImportFlow(imageImport, appViewModel: appViewModel)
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

    /// "9월 28일 – 10월 2일". 주말에는 다가오는 주를 보여 준다.
    private var weekRangeText: String {
        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today)  // 1 = 일요일
        let offsetToMonday = weekday == 1 ? 1 : (weekday == 7 ? 2 : 2 - weekday)
        guard let monday = calendar.date(byAdding: .day, value: offsetToMonday, to: today),
              let friday = calendar.date(byAdding: .day, value: 4, to: monday) else { return "" }
        let style = Date.FormatStyle.dateTime.month().day().locale(Locale(identifier: "ko_KR"))
        return "\(monday.formatted(style)) – \(friday.formatted(style))"
    }
}

// MARK: - 주간 그리드 뷰

private struct WeeklyGridView: View {
    let timetable: Timetable
    let settings: AppSettings
    /// 지금 진행 중인 수업. 그리드에서 테두리로 표시한다.
    let currentPeriodID: UUID?
    let onSelectPeriod: (ClassPeriod) -> Void
    let onAddPeriod: (SchoolWeekday, Int) -> Void

    private let weekdays = SchoolWeekday.allCases

    /// 8교시까지 등록할 수 있으므로 행 수를 고정하면 등록한 수업이 그리드에서 사라진다.
    /// 기본 7행을 유지하되 실제 데이터가 더 많으면 늘린다.
    private var periodNumbers: [Int] {
        let maxRegistered = timetable.periods.map(\.period).max() ?? 0
        return Array(1...max(7, maxRegistered))
    }

    // 셀 크기를 고정하면 iPad처럼 넓은 화면에서 그리드가 한쪽에 몰려 작아 보인다.
    // 남는 폭을 요일 칸에 나눠 주고, 좁은 화면에서는 최소 크기를 지켜 가로 스크롤한다.
    // 최소 폭은 iPhone에서 월~금이 한 화면에 들어오는 크기다.
    private let periodColumnWidth: CGFloat = 44
    private let gridSpacing: CGFloat = 6
    private let outerPadding: CGFloat = 16
    private let minCellWidth: CGFloat = 52
    private let minCellHeight: CGFloat = 64

    private func cellWidth(for availableWidth: CGFloat) -> CGFloat {
        let columns = CGFloat(weekdays.count)
        let used = periodColumnWidth + gridSpacing * columns + outerPadding * 2
        return max(minCellWidth, (availableWidth - used) / columns)
    }

    private func cellHeight(for width: CGFloat) -> CGFloat {
        // 너무 길쭉해지지 않게 상한을 둔다.
        max(minCellHeight, min(width * 1.2, 104))
    }

    var body: some View {
        GeometryReader { proxy in
            let width = cellWidth(for: proxy.size.width)
            let height = cellHeight(for: width)
            grid(cellWidth: width, cellHeight: height)
        }
    }

    private func grid(cellWidth: CGFloat, cellHeight: CGFloat) -> some View {
        let isWide = cellWidth >= 100   // iPad처럼 칸이 넉넉할 때는 글자도 키운다
        let cellShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ScrollView([.vertical, .horizontal]) {
            VStack(spacing: gridSpacing) {
                // 요일 헤더 행. 오늘 요일은 강조색으로 채운다.
                HStack(spacing: gridSpacing) {
                    Text("교시")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: periodColumnWidth, height: 40)

                    ForEach(weekdays) { weekday in
                        let today = isToday(weekday)
                        Text(weekday.shortTitle)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(today ? AnyShapeStyle(Color.card) : AnyShapeStyle(.primary))
                            .frame(width: cellWidth, height: 40)
                            .background(today ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.card), in: cellShape)
                    }
                }

                // 교시별 행
                ForEach(periodNumbers, id: \.self) { periodNum in
                    HStack(spacing: gridSpacing) {
                        // 교시 번호 및 시작 시각
                        VStack(spacing: 4) {
                            Text("\(periodNum)")
                                .font(.headline.weight(.bold))
                            if let time = settings.defaultPeriodTimes.first(where: { $0.period == periodNum }) {
                                Text(shortTime(time.startTime))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .frame(width: periodColumnWidth, height: cellHeight)
                        .background(Color.card, in: cellShape)

                        // 월~금 해당 교시 셀
                        ForEach(weekdays) { weekday in
                            let matchPeriod = timetable.periods(on: weekday).first { $0.period == periodNum }

                            if let classPeriod = matchPeriod {
                                let color = SubjectColorHelper.color(for: classPeriod.subject)
                                Button {
                                    onSelectPeriod(classPeriod)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Circle()
                                            .fill(color)
                                            .frame(width: 7, height: 7)
                                            .padding(.bottom, 3)

                                        Text(classPeriod.subject)
                                            .font(isWide ? .headline.weight(.bold) : .subheadline.weight(.bold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.8)

                                        if let room = classPeriod.classroom, !room.isEmpty {
                                            Text(room)
                                                .font(isWide ? .subheadline : .caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer(minLength: 0)
                                    }
                                    .padding(isWide ? 12 : 8)
                                    .frame(width: cellWidth, height: cellHeight, alignment: .topLeading)
                                    .background(color.opacity(0.14), in: cellShape)
                                    .overlay {
                                        if classPeriod.id == currentPeriodID {
                                            cellShape.strokeBorder(.tint, lineWidth: 2.5)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button {
                                    onAddPeriod(weekday, periodNum)
                                } label: {
                                    cellShape
                                        .strokeBorder(Color.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                                        .frame(width: cellWidth, height: cellHeight)
                                        .overlay {
                                            Image(systemName: "plus")
                                                .font(.body)
                                                .foregroundStyle(.tertiary)
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(weekday.shortTitle) \(periodNum)교시 수업 추가")
                            }
                        }
                    }
                }
            }
            .padding(outerPadding)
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
                                            ? Color.card.opacity(0.3)
                                            : Color.softFill,
                                        in: Capsule()
                                    )
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                selectedWeekday == weekday
                                    ? AnyShapeStyle(.tint)
                                    : AnyShapeStyle(Color.card),
                                in: Capsule()
                            )
                            .foregroundStyle(selectedWeekday == weekday ? Color.card : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }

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
                            .background(.tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(Color.card)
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
                                    .fill(style.color)
                                    .frame(width: 40, height: 40)
                                    .overlay {
                                        Image(systemName: style.symbolName)
                                            .font(.footnote.weight(.bold))
                                            .foregroundStyle(Color.card)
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
                        .tint(.primary)
                        .listRowBackground(Color.card)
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
                .scrollContentBackground(.hidden)
            }
        }
    }
}
