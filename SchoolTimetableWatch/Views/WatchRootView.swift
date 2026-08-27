import SwiftUI

struct WatchRootView: View {
    @State private var model = WatchAppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            NavigationStack {
                WatchTodayView(model: model)
            }

            NavigationStack {
                WatchWeeklyView(model: model)
            }

            NavigationStack {
                WatchSyncView(model: model)
            }
        }
        .tabViewStyle(.verticalPage)
        // 화면이 다시 보일 때만 저장소와 갱신 시각표를 맞춘다.
        // 백그라운드에서 도는 타이머는 두지 않는다.
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            guard newPhase == .active else { return }
            model.refresh()
        }
    }
}

#Preview {
    WatchRootView()
}
