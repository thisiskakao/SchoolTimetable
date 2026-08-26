import SwiftUI

/// 요일별 시간표. 아이폰에서 받아 둔 데이터만 읽으므로 오프라인에서도 그대로 열린다.
struct WatchWeeklyView: View {
    let model: WatchAppModel

    var body: some View {
        List {
            if let timetable = model.timetable {
                ForEach(SchoolWeekday.allCases) { weekday in
                    let periods = timetable.periods(on: weekday)
                    NavigationLink {
                        WatchDayDetailView(weekday: weekday, periods: periods)
                    } label: {
                        HStack {
                            Text(weekday.title)
                            Spacer()
                            Text(periods.isEmpty ? "없음" : "\(periods.count)교시")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("아이폰에서 시간표를 받아 오면 여기에 표시돼요.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("주간")
    }
}

struct WatchDayDetailView: View {
    let weekday: SchoolWeekday
    let periods: [ClassPeriod]

    var body: some View {
        List {
            if periods.isEmpty {
                Text("등록된 수업이 없어요.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(periods) { period in
                    WatchPeriodRow(period: period)
                }
            }
        }
        .navigationTitle(weekday.shortTitle)
    }
}
