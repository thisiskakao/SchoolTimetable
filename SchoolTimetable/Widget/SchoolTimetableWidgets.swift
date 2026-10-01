import SwiftUI
import WidgetKit

/// WidgetKit용 타임라인 엔트리
struct TimetableWidgetEntry: TimelineEntry {
    let date: Date
    let state: TimetableCurrentState
    let timetable: Timetable
    /// 한켠에 표시할 디데이. 남은 일수는 엔트리 날짜 기준으로 계산하므로
    /// 미리 만들어 둔 엔트리가 자정을 넘겨도 숫자가 알아서 바뀐다.
    let dDay: DDayEvent?
}

/// 시간표 위젯 타임라인 제공자
struct TimetableTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimetableWidgetEntry {
        let sampleTimetable = Timetable.sample
        let engine = TimetableCalculationEngine()
        let state = engine.calculateState(for: sampleTimetable, at: Date())
        return TimetableWidgetEntry(date: Date(), state: state, timetable: sampleTimetable, dDay: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TimetableWidgetEntry) -> Void) {
        let timetable = StorageService.shared.loadTimetable()
        let settings = StorageService.shared.loadSettings()
        let engine = TimetableCalculationEngine()
        let now = Date()
        let state = engine.calculateState(for: timetable, at: now)
        let entry = TimetableWidgetEntry(
            date: now,
            state: state,
            timetable: timetable,
            dDay: settings.displayedDDay(on: now)
        )
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TimetableWidgetEntry>) -> Void) {
        let timetable = StorageService.shared.loadTimetable()
        let settings = StorageService.shared.loadSettings()
        let engine = TimetableCalculationEngine()
        let now = Date()
        let dDay = settings.displayedDDay(on: now)

        var entries: [TimetableWidgetEntry] = []

        // 향후 6시간 동안 매 15분 간격 및 주요 수업 전환점에 엔트리 생성
        for minuteOffset in stride(from: 0, through: 360, by: 15) {
            if let entryDate = Calendar.autoupdatingCurrent.date(byAdding: .minute, value: minuteOffset, to: now) {
                let state = engine.calculateState(for: timetable, at: entryDate)
                entries.append(
                    TimetableWidgetEntry(date: entryDate, state: state, timetable: timetable, dDay: dDay)
                )
            }
        }

        let nextUpdate = Calendar.autoupdatingCurrent.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        let timeline = Timeline(entries: entries, policy: .after(nextUpdate))
        completion(timeline)
    }
}

/// 홈 화면 및 잠금 화면 위젯 정의
struct SchoolTimetableWidget: Widget {
    let kind: String = "SchoolTimetableWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TimetableTimelineProvider()) { entry in
            TimetableWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) {
                    Color.card
                }
        }
        .configurationDisplayName("학교 시간표")
        .description("오늘의 수업 일정과 실시간 진행률, 다음 수업을 홈 화면과 잠금 화면에서 확인하세요.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

/// Widget Extension의 메인 엔트리포인트 번들
@main
struct SchoolTimetableWidgetsBundle: WidgetBundle {
    var body: some Widget {
        SchoolTimetableWidget()
        #if !targetEnvironment(macCatalyst)
        TimetableLiveActivityWidget()
        #endif
    }
}

/// 위젯 패밀리별 분기 뷰
struct TimetableWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    let entry: TimetableWidgetEntry

    var body: some View {
        switch family {
        case .systemSmall:
            SmallWidgetView(entry: entry)
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .systemLarge:
            LargeWidgetView(entry: entry)
        case .accessoryCircular:
            CircularAccessoryWidgetView(entry: entry)
        case .accessoryRectangular:
            RectangularAccessoryWidgetView(entry: entry)
        case .accessoryInline:
            InlineAccessoryWidgetView(entry: entry)
        default:
            // supportedFamilies에 없는 패밀리(및 향후 추가될 패밀리)까지 안전하게 처리
            SmallWidgetView(entry: entry)
        }
    }
}

// MARK: - 디데이 (위젯 한켠 표시)

/// 위젯 구석에 한 줄로 들어가는 디데이 표시.
/// 남은 일수는 엔트리 시각 기준이라 타임라인이 앞당겨 만들어 둔 엔트리에서도 값이 맞는다.
private struct WidgetDDayLabel: View {
    let event: DDayEvent
    let date: Date
    var fontSize: CGFloat = 10

    var body: some View {
        let days = event.daysRemaining(from: date)

        HStack(spacing: 4) {
            Text(DDayEvent.badgeText(forDaysRemaining: days))
                .font(.system(size: fontSize, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(days < 0 ? Color.secondary : Color.accentColor)

            Text(event.title)
                .font(.system(size: fontSize, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - 지금 상태 (소형 위젯, 중형 위젯 왼쪽)

/// "● 3교시 · 수업 중"처럼 색 점이 붙은 상태 줄
private struct WidgetStatusLine<Tint: ShapeStyle>: View {
    let text: String
    let tint: Tint

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
            Text(text)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
    }
}

/// 수업 중이면 과목·진행률을, 아니면 쉬는 시간·등교 전·하교 후 안내를 보여 준다.
private struct WidgetNowView: View {
    let entry: TimetableWidgetEntry
    /// 중형은 "10:40 – 11:30", 소형은 폭이 좁아 "11:30까지"
    var showsTimeRange = false
    /// 소형 위젯은 수업이 없을 때 남는 자리에 디데이를 둔다. 중형은 오른쪽 머리에 둔다.
    var showsDDay = true

    private var state: TimetableCurrentState { entry.state }

    var body: some View {
        if let current = state.currentPeriod {
            let color = SubjectColorHelper.color(for: current.subject)
            let time = showsTimeRange ? current.timeRangeText : "\(Self.timeText(current.endTime))까지"

            VStack(alignment: .leading, spacing: 0) {
                WidgetStatusLine(text: "\(current.period)교시 · 수업 중", tint: color)

                Text(current.subject)
                    .font(.system(size: 30, weight: .heavy))
                    .tracking(-0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 8)

                Text([current.classroom, time].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)

                Spacer(minLength: 8)

                CapsuleProgressBar(value: state.currentProgress, tint: color, height: 8)

                HStack {
                    Text("\(String(format: "%.2f", state.currentProgress * 100))%")
                    Spacer()
                    Text("\(state.remainingMinutesInCurrentPeriod)분 남음")
                        .foregroundStyle(color)
                }
                .font(.footnote.weight(.bold))
                .monospacedDigit()
                .padding(.top, 8)
            }
        } else {
            let message = self.message
            VStack(alignment: .leading, spacing: 0) {
                WidgetStatusLine(text: message.label, tint: message.tint)

                Text(message.title)
                    .font(.system(size: 24, weight: .heavy))
                    .tracking(-0.6)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 8)

                if let detail = message.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(2)
                        .padding(.top, 2)
                }

                Spacer(minLength: 0)

                if showsDDay, let dDay = entry.dDay {
                    WidgetDDayLabel(event: dDay, date: entry.date, fontSize: 11)
                }
            }
        }
    }

    private var message: (label: String, tint: Color, title: String, detail: String?) {
        if state.isBreakTime, let next = state.nextPeriod {
            let startsIn = state.remainingMinutesUntilNextPeriod.map { " · \($0)분 후 시작" } ?? ""
            return ("쉬는 시간", SubjectColorHelper.color(for: next.subject), next.subject, "\(next.period)교시\(startsIn)")
        }
        if state.isBeforeFirstClass, let first = state.todayPeriods.first?.period {
            return ("수업 시작 전", .accentColor, first.subject, "\(first.period)교시 · \(Self.timeText(first.startTime)) 시작")
        }
        if state.isAllClassesFinished {
            return ("오늘 수업 끝", .accentColor, "수업 완료", "오늘 모든 일정을 마쳤습니다.")
        }
        return ("학교 시간표", .secondary, "수업 없음", "등록된 일정이 없습니다.")
    }

    static func timeText(_ components: DateComponents) -> String {
        String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }
}

// MARK: - Small Widget

private struct SmallWidgetView: View {
    let entry: TimetableWidgetEntry

    var body: some View {
        WidgetNowView(entry: entry)
    }
}

// MARK: - Medium Widget

private struct MediumWidgetView: View {
    let entry: TimetableWidgetEntry

    /// 아직 시작하지 않은 오늘 수업
    private var upcoming: [PeriodWithStatus] {
        entry.state.todayPeriods.filter {
            if case .upcoming = $0.status { return true }
            return false
        }
    }

    var body: some View {
        HStack(spacing: 16) {
            WidgetNowView(entry: entry, showsTimeRange: true, showsDDay: false)
                .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(Color.hairline)
                .frame(width: 1)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("다음 수업")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let dDay = entry.dDay {
                        WidgetDDayLabel(event: dDay, date: entry.date, fontSize: 10)
                    }
                }

                if upcoming.isEmpty {
                    Text(entry.state.todayPeriods.isEmpty ? "수업 없음" : "남은 수업 없음")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(upcoming.prefix(3)) { item in
                        let color = SubjectColorHelper.color(for: item.period.subject)
                        HStack(spacing: 10) {
                            Text("\(item.period.period)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(color)
                                .frame(width: 28, height: 28)
                                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                            Text(item.period.subject)
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text(WidgetNowView.timeText(item.period.startTime))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Large Widget

private struct LargeWidgetView: View {
    let entry: TimetableWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 상단 헤더
            HStack(alignment: .firstTextBaseline) {
                Text(entry.date.formatted(.dateTime.month().day().weekday(.wide).locale(Locale(identifier: "ko_KR"))))
                    .font(.title3.weight(.heavy))
                    .tracking(-0.5)

                Spacer()

                if let dDay = entry.dDay {
                    WidgetDDayLabel(event: dDay, date: entry.date, fontSize: 11)
                } else {
                    Text("총 \(entry.state.todayPeriods.count)교시")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // 수업 중이면 진행 막대를 한 줄로
            if let current = entry.state.currentPeriod {
                let color = SubjectColorHelper.color(for: current.subject)
                VStack(spacing: 6) {
                    HStack {
                        WidgetStatusLine(text: "\(current.period)교시 · \(current.subject) 수업 중", tint: color)
                        Spacer()
                        Text("\(entry.state.remainingMinutesInCurrentPeriod)분 남음")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(color)
                    }
                    CapsuleProgressBar(value: entry.state.currentProgress, tint: color, height: 6)
                }
            }

            // 오늘 교시 전체 목록
            if entry.state.todayPeriods.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "calendar.badge.clock")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("오늘 등록된 수업이 없습니다.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 4) {
                    ForEach(entry.state.todayPeriods) { item in
                        let color = SubjectColorHelper.color(for: item.period.subject)
                        let isCurrent = item.status.isCurrent
                        let isCompleted = item.status.isCompleted
                        HStack(spacing: 10) {
                            Circle()
                                .fill(isCurrent ? color : Color.softFill)
                                .frame(width: 26, height: 26)
                                .overlay {
                                    if isCompleted {
                                        Image(systemName: "checkmark")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("\(item.period.period)")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(isCurrent ? Color.card : Color.primary)
                                    }
                                }

                            Text(item.period.subject)
                                .font(.subheadline.weight(isCurrent ? .bold : .regular))
                                .foregroundStyle(isCompleted ? .secondary : .primary)
                                .lineLimit(1)

                            if let room = item.period.classroom, !room.isEmpty {
                                Text("· \(room)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Text(item.period.timeRangeText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Lock Screen Accessory Widgets

private struct CircularAccessoryWidgetView: View {
    let entry: TimetableWidgetEntry

    var body: some View {
        if let current = entry.state.currentPeriod {
            Gauge(value: entry.state.currentProgress) {
                Text("\(current.period)")
                    .font(.caption2.weight(.bold))
            } currentValueLabel: {
                Text("\(current.period)교시")
                    .font(.system(size: 8, weight: .bold))
            }
            .gaugeStyle(.accessoryCircularCapacity)
        } else {
            Image(systemName: "calendar")
                .font(.title3)
        }
    }
}

private struct RectangularAccessoryWidgetView: View {
    let entry: TimetableWidgetEntry

    var body: some View {
        if let current = entry.state.currentPeriod {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("\(current.period)교시 \(current.subject)")
                        .font(.headline.weight(.bold))
                    Spacer()
                    Text("\(entry.state.remainingMinutesInCurrentPeriod)분")
                        .font(.caption.weight(.bold))
                }

                Text(current.timeRangeText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let next = entry.state.nextPeriod {
                    Text("다음: \(next.period)교시 \(next.subject)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
        } else if entry.state.isBreakTime, let next = entry.state.nextPeriod {
            VStack(alignment: .leading, spacing: 2) {
                Text("쉬는 시간")
                    .font(.headline.weight(.bold))
                Text("다음: \(next.period)교시 \(next.subject)")
                    .font(.caption)
                if let startsIn = entry.state.remainingMinutesUntilNextPeriod {
                    Text("\(startsIn)분 후 시작")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("학교 시간표")
                    .font(.headline.weight(.bold))
                Text(entry.state.isAllClassesFinished ? "오늘 수업 완료" : "수업 없음")
                    .font(.caption)
            }
        }
    }
}

private struct InlineAccessoryWidgetView: View {
    let entry: TimetableWidgetEntry

    var body: some View {
        if let current = entry.state.currentPeriod {
            Text("\(current.period)교시 \(current.subject) (\(entry.state.remainingMinutesInCurrentPeriod)분 남음)")
        } else if entry.state.isBreakTime, let next = entry.state.nextPeriod {
            Text("쉬는 시간 (다음: \(next.period)교시 \(next.subject))")
        } else if entry.state.isAllClassesFinished {
            Text("오늘 수업 완료 🎉")
        } else {
            Text("학교 시간표")
        }
    }
}
