import SwiftUI

/// `Text(timerInterval:)`와 `ProgressView(timerInterval:)`는 시작이 끝보다 늦은 범위를 받으면
/// 레이아웃 단계에서 죽는다. 교시 경계에서 1초쯤 어긋나는 일이 실제로 생기므로 항상 이걸 통과시킨다.
func safeTimerInterval(from start: Date, to end: Date) -> ClosedRange<Date> {
    end > start ? start...end : start...start.addingTimeInterval(1)
}

/// 오늘/주간 목록에 쓰는 한 줄짜리 교시 표시
struct WatchPeriodRow: View {
    let period: ClassPeriod
    var status: PeriodExecutionStatus?

    private var style: SubjectColorHelper.SubjectStyle {
        SubjectColorHelper.style(for: period.subject)
    }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(style.color.opacity(status?.isCompleted == true ? 0.25 : 0.9))
                    .frame(width: 22, height: 22)
                Text("\(period.period)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(period.subject)
                    .font(.body)
                    .lineLimit(1)
                Text(period.timeRangeText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            if status?.isCurrent == true {
                Image(systemName: "play.circle.fill")
                    .foregroundStyle(style.color)
            }
        }
        .opacity(status?.isCompleted == true ? 0.5 : 1.0)
    }
}

/// 카드 배경 (워치에서는 여백이 귀하므로 얕게)
struct WatchCard<Content: View>: View {
    var tint: Color = .accentColor
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
