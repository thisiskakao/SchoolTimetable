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
                    Color(.systemBackground)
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

// MARK: - Small Widget

private struct SmallWidgetView: View {
    let entry: TimetableWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(entry.date.formatted(.dateTime.weekday(.short).locale(Locale(identifier: "ko_KR"))))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.blue)

                Spacer()

                if let current = entry.state.currentPeriod {
                    Text("\(current.period)교시")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.15), in: Capsule())
                        .foregroundStyle(.blue)
                }
            }

            if let current = entry.state.currentPeriod {
                let style = SubjectColorHelper.style(for: current.subject)
                VStack(alignment: .leading, spacing: 2) {
                    Text(current.subject)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(current.classroom ?? "교실 미지정")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: entry.state.currentProgress)
                        .tint(style.color)

                    HStack {
                        Text("\(String(format: "%.2f", entry.state.currentProgress * 100))%")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer()
                        Text("\(entry.state.remainingMinutesInCurrentPeriod)분 남음")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(style.color)
                    }
                }
            } else if entry.state.isBreakTime {
                VStack(alignment: .leading, spacing: 4) {
                    Text("쉬는 시간 ☕️")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.green)

                    if let next = entry.state.nextPeriod {
                        Text("다음: \(next.period)교시 \(next.subject)")
                            .font(.caption)
                            .foregroundStyle(.primary)

                        if let startsIn = entry.state.remainingMinutesUntilNextPeriod {
                            Text("\(startsIn)분 후 시작")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
            } else if entry.state.isBeforeFirstClass {
                VStack(alignment: .leading, spacing: 4) {
                    Text("수업 시작 전 🌅")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.indigo)

                    if let first = entry.state.todayPeriods.first?.period {
                        Text("\(first.period)교시: \(first.subject)")
                            .font(.caption.weight(.semibold))
                    }
                }
                Spacer()
            } else if entry.state.isAllClassesFinished {
                VStack(alignment: .leading, spacing: 4) {
                    Text("수업 완료! 👏")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.purple)
                    Text("오늘 모든 일정을 마쳤습니다.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("수업 없음")
                        .font(.headline.weight(.bold))
                    Text("등록된 일정이 없습니다.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if let dDay = entry.dDay {
                WidgetDDayLabel(event: dDay, date: entry.date, fontSize: 9)
            }
        }
        .padding(8)
    }
}

// MARK: - Medium Widget

private struct MediumWidgetView: View {
    let entry: TimetableWidgetEntry

    var body: some View {
        HStack(spacing: 12) {
            // 좌측: 현재 수업 상태 카드
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(entry.date.formatted(.dateTime.month().day().weekday(.short).locale(Locale(identifier: "ko_KR"))))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)

                    Spacer()

                    if let dDay = entry.dDay {
                        WidgetDDayLabel(event: dDay, date: entry.date, fontSize: 9)
                    }
                }

                if let current = entry.state.currentPeriod {
                    let style = SubjectColorHelper.style(for: current.subject)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(current.period)교시 \(current.subject)")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.primary)

                        Text("\(current.timeRangeText) · \(current.classroom ?? "교실")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    VStack(spacing: 4) {
                        ProgressView(value: entry.state.currentProgress)
                            .tint(style.color)

                        HStack {
                            Text("\(String(format: "%.2f", entry.state.currentProgress * 100))%")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Spacer()
                            Text("\(entry.state.remainingMinutesInCurrentPeriod)분 남음")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(style.color)
                        }
                    }
                } else if entry.state.isBreakTime {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("쉬는 시간 ☕️")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.green)

                        if let next = entry.state.nextPeriod {
                            Text("다음: \(next.period)교시 \(next.subject)")
                                .font(.caption.weight(.semibold))
                            if let startsIn = entry.state.remainingMinutesUntilNextPeriod {
                                Text("\(startsIn)분 후 시작")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer()
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.state.isAllClassesFinished ? "하교 완료 🎉" : "수업 없음")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text(entry.state.isAllClassesFinished ? "오늘 수업을 모두 마쳤습니다." : "일정이 없습니다.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            // 우측: 오늘 전체 교시 미니 타임라인
            VStack(alignment: .leading, spacing: 4) {
                Text("오늘 일정")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)

                if entry.state.todayPeriods.isEmpty {
                    Text("수업 없음")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                } else {
                    ForEach(entry.state.todayPeriods.prefix(4)) { item in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(item.status.isCurrent ? Color.blue : (item.status.isCompleted ? Color.secondary : Color(.tertiarySystemFill)))
                                .frame(width: 6, height: 6)

                            Text("\(item.period.period)교시 \(item.period.subject)")
                                .font(.caption.weight(item.status.isCurrent ? .bold : .regular))
                                .foregroundStyle(item.status.isCompleted ? .secondary : .primary)
                                .lineLimit(1)

                            Spacer()

                            Text(shortTime(item.period.startTime))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(4)
    }

    private func shortTime(_ components: DateComponents) -> String {
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return String(format: "%02d:%02d", hour, minute)
    }
}

// MARK: - Large Widget

private struct LargeWidgetView: View {
    let entry: TimetableWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 상단 헤더
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.date.formatted(.dateTime.month().day().weekday(.wide).locale(Locale(identifier: "ko_KR"))))
                        .font(.headline.weight(.bold))
                    Text("오늘 시간표 요약")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("총 \(entry.state.todayPeriods.count)교시")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.12), in: Capsule())
                        .foregroundStyle(.blue)

                    if let dDay = entry.dDay {
                        WidgetDDayLabel(event: dDay, date: entry.date, fontSize: 10)
                    }
                }
            }

            Divider()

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
                VStack(spacing: 6) {
                    ForEach(entry.state.todayPeriods) { item in
                        let style = SubjectColorHelper.style(for: item.period.subject)
                        HStack(spacing: 10) {
                            Text("\(item.period.period)교시")
                                .font(.caption.weight(.bold))
                                .frame(width: 36, alignment: .leading)
                                .foregroundStyle(item.status.isCurrent ? style.color : .secondary)

                            Text(item.period.subject)
                                .font(.subheadline.weight(item.status.isCurrent ? .bold : .medium))
                                .foregroundStyle(item.status.isCompleted ? .secondary : .primary)

                            if let room = item.period.classroom, !room.isEmpty {
                                Text("· \(room)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text(item.period.timeRangeText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 2)
                        .padding(.horizontal, 6)
                        .background(
                            item.status.isCurrent ? style.color.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                    }
                }
                Spacer()
            }
        }
        .padding(6)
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
