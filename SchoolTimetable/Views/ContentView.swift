import SwiftUI

/// 앱 메인 화면: 오늘 탭, 주간 탭, 설정 탭과 테마/액센트 컬러 제어를 담당
struct ContentView: View {
    @State private var appViewModel = AppViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            Tab("오늘", systemImage: "calendar") {
                NavigationStack {
                    TodayView(appViewModel: appViewModel)
                }
            }

            Tab("주간", systemImage: "tablecells") {
                NavigationStack {
                    WeeklyTimetableView(appViewModel: appViewModel)
                }
            }

            Tab("설정", systemImage: "gearshape") {
                NavigationStack {
                    SettingsView(appViewModel: appViewModel)
                }
            }
        }
        .tint(accentColor)
        .preferredColorScheme(preferredColorScheme)
        .environment(appViewModel)
        // 화면이 보일 때만 실시간 갱신을 돌린다. 백그라운드에서 초당 타이머를 계속
        // 돌리면 배터리만 소모되고, 복귀 시점에는 어차피 새로 계산해야 한다.
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            switch newPhase {
            case .active:
                appViewModel.refreshCurrentState()
                appViewModel.startTimer()
            case .inactive, .background:
                appViewModel.stopTimer()
            @unknown default:
                appViewModel.stopTimer()
            }
        }
    }

    private var preferredColorScheme: ColorScheme? {
        switch appViewModel.settings.theme {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }

    private var accentColor: Color {
        let name = appViewModel.settings.accentColorName ?? "Blue"
        return (SettingsViewModel.AccentColorChoice(rawValue: name) ?? .blue).color
    }
}

#Preview {
    ContentView()
}

// MARK: - 탭 화면 공용 모양

/// 탭 화면 맨 위 머리글: 작은 캡션 위에 굵은 큰 제목. 시스템 내비게이션 바 대신 쓴다.
/// 캡션 줄 오른쪽(디데이 칩)과 제목 줄 오른쪽(동그란 버튼)에 뷰를 붙일 수 있다.
struct ScreenHeader<CaptionTrailing: View, TitleTrailing: View>: View {
    let caption: String
    let title: String
    let captionTrailing: CaptionTrailing
    let titleTrailing: TitleTrailing

    init(
        caption: String,
        title: String,
        @ViewBuilder captionTrailing: () -> CaptionTrailing = { EmptyView() },
        @ViewBuilder titleTrailing: () -> TitleTrailing = { EmptyView() }
    ) {
        self.caption = caption
        self.title = title
        self.captionTrailing = captionTrailing()
        self.titleTrailing = titleTrailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(caption)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                captionTrailing
            }

            HStack {
                Text(title)
                    .font(.largeTitle.weight(.heavy))
                    .tracking(-0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                titleTrailing
            }
        }
        .padding(.top, 8)
    }
}

extension View {
    /// 아이보리 바탕 위의 흰 카드
    nonisolated func card(cornerRadius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(Color.card, in: shape)
            .overlay(shape.strokeBorder(Color.hairline))
    }

    /// 머리글 오른쪽의 동그란 아이콘 버튼 모양. `Label(...).labelStyle(.iconOnly)`에 붙여
    /// 제목이 VoiceOver·UI 테스트 이름으로 남게 한다.
    nonisolated func circleIcon() -> some View {
        font(.title3.weight(.medium))
            .foregroundStyle(.primary)
            .frame(width: 48, height: 48)
            .background(Color.card, in: Circle())
            .overlay(Circle().strokeBorder(Color.hairline))
    }

    /// 내비게이션 바를 숨긴 화면은 스크롤한 내용이 상태 막대 글자와 겹친다. 위쪽을 바탕색으로 덮고 살짝 흐리게 끊는다.
    func statusBarScrim() -> some View {
        overlay(alignment: .top) {
            GeometryReader { proxy in
                let top = proxy.safeAreaInsets.top
                LinearGradient(
                    stops: [
                        .init(color: .paper, location: 0),
                        .init(color: .paper, location: top / (top + 16)),
                        .init(color: .paper.opacity(0), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: top + 16)
                .ignoresSafeArea(edges: .top)
            }
            .allowsHitTesting(false)
        }
    }

    /// "완료", "48분 후" 같은 작은 둥근 배지
    nonisolated func pill<Background: ShapeStyle>(_ background: Background) -> some View {
        font(.footnote.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(background, in: Capsule())
    }
}
