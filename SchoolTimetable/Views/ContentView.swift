import SwiftUI

/// 앱 메인 화면: 오늘 탭, 주간 탭, 설정 탭과 테마/액센트 컬러 제어를 담당
struct ContentView: View {
    @State private var appViewModel = AppViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            NavigationStack {
                TodayView(appViewModel: appViewModel)
            }
            .tabItem {
                Label("오늘", systemImage: "calendar")
            }

            NavigationStack {
                WeeklyTimetableView(appViewModel: appViewModel)
            }
            .tabItem {
                Label("주간", systemImage: "tablecells")
            }

            NavigationStack {
                SettingsView(appViewModel: appViewModel)
            }
            .tabItem {
                Label("설정", systemImage: "gearshape")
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
        return SettingsViewModel.AccentColorChoice(rawValue: name)?.color ?? .blue
    }
}

#Preview {
    ContentView()
}
