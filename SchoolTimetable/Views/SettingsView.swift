import PhotosUI
import SwiftUI
import UserNotifications

/// 앱의 기본 설정(교시 시간, 알림, Live Activity, 테마, 데이터 백업 등)을 관리하는 화면
struct SettingsView: View {
    @Bindable var appViewModel: AppViewModel
    @State private var viewModel: SettingsViewModel

    @State private var editingPeriodTime: PeriodTime?
    @State private var imageImport = TimetableImageImportViewModel()

    init(appViewModel: AppViewModel) {
        self.appViewModel = appViewModel
        self._viewModel = State(initialValue: SettingsViewModel(settings: appViewModel.settings))
    }

    var body: some View {
        Form {
            // MARK: - 머리글 (시스템 내비게이션 바 대신)
            Section {
                ScreenHeader(caption: "내 시간표", title: "설정")
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    .listRowBackground(Color.clear)
            }

            // 아래 섹션들의 행은 모두 흰 카드 바탕(다크는 따뜻한 회색)을 쓴다.
            Group {
            // MARK: - 기본 교시 시간표 설정
            Section {
                ForEach(viewModel.defaultPeriodTimes) { periodTime in
                    Button {
                        editingPeriodTime = periodTime
                    } label: {
                        HStack {
                            Text("\(periodTime.period)교시")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)

                            Spacer()

                            Text(periodTime.timeRangeText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()

                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    // 폼 안의 버튼은 글자를 강조색으로 물들인다. 교시 행은 일반 글자로 보인다.
                    .tint(.primary)
                }

                Button {
                    viewModel.applyHighSchoolPreset()
                    saveSettings()
                } label: {
                    Label("고등학교 표준 시간표(50분 수업)로 재설정", systemImage: "arrow.counterclockwise")
                        .font(.footnote)
                }
            } header: {
                Text("기본 교시 시간")
            } footer: {
                Text("새 수업을 추가할 때 이 기본 교시 시간이 자동으로 적용됩니다.")
            }

            // MARK: - 디데이
            Section {
                NavigationLink {
                    DDayManagerView(appViewModel: appViewModel)
                } label: {
                    HStack {
                        Text("디데이 관리")
                            .foregroundStyle(.primary)

                        Spacer()

                        Text(dDaySummaryText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } header: {
                Text("디데이")
            } footer: {
                Text("등록한 디데이 중 하나가 오늘 탭과 홈 화면 위젯 한켠에 표시됩니다.")
            }

            // MARK: - 알림 설정
            Section("수업 알림") {
                if viewModel.notificationStatus == .denied {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("알림 권한이 비활성화되어 있습니다", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.orange)

                        Text("수업 시작/종료 알림을 받으시려면 iOS 설정에서 알림을 허용해 주세요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Toggle("수업 시작 알림", isOn: $viewModel.isStartReminderEnabled)
                    .onChange(of: viewModel.isStartReminderEnabled) { _, newValue in
                        if newValue && viewModel.notificationStatus != .authorized {
                            Task {
                                await viewModel.requestNotificationPermission()
                                saveSettings()
                            }
                        } else {
                            saveSettings()
                        }
                    }

                if viewModel.isStartReminderEnabled {
                    Picker("알림 시간", selection: $viewModel.minutesBeforeClass) {
                        Text("5분 전").tag(5)
                        Text("10분 전").tag(10)
                        Text("15분 전").tag(15)
                        Text("20분 전").tag(20)
                    }
                    .onChange(of: viewModel.minutesBeforeClass) { _, _ in
                        saveSettings()
                    }
                }

                Toggle("수업 종료 알림", isOn: $viewModel.isEndReminderEnabled)
                    .onChange(of: viewModel.isEndReminderEnabled) { _, _ in
                        saveSettings()
                    }
            }

            // MARK: - Live Activity & Dynamic Island
            #if !targetEnvironment(macCatalyst)  // Mac에는 Live Activity가 없다
            Section {
                Toggle("수업 시작 시 자동 표시", isOn: $viewModel.automaticallyStartsLiveActivity)
                    .onChange(of: viewModel.automaticallyStartsLiveActivity) { _, _ in
                        saveSettings()
                    }

                Toggle("수업 종료 시 자동 닫기", isOn: $viewModel.automaticallyEndsLiveActivity)
                    .onChange(of: viewModel.automaticallyEndsLiveActivity) { _, _ in
                        saveSettings()
                    }

                Button {
                    Task {
                        await viewModel.triggerTestLiveActivity(currentPeriod: appViewModel.currentState.currentPeriod)
                    }
                } label: {
                    Label("Live Activity 테스트 시작", systemImage: "bolt.fill")
                }

                Button(role: .destructive) {
                    Task {
                        await viewModel.stopLiveActivity()
                    }
                } label: {
                    Label("Live Activity 종료", systemImage: "stop.circle")
                }
            } header: {
                Text("Live Activities & Dynamic Island")
            } footer: {
                Text("잠금 화면 및 Dynamic Island에서 현재 진행 중인 수업과 잔여 시간을 실시간으로 확인할 수 있습니다.")
            }
            #endif

            // MARK: - 애플워치
            Section {
                LabeledContent("연결 상태") {
                    Text(watchConnectionText)
                        .foregroundStyle(watchConnectionColor)
                }

                if let lastSentAt = watchSync.lastSentAt {
                    LabeledContent("마지막 전송") {
                        Text(lastSentAt.formatted(date: .omitted, time: .shortened))
                    }
                }

                Button {
                    appViewModel.syncWatchNow()
                } label: {
                    Label("워치로 지금 보내기", systemImage: "applewatch.radiowaves.left.and.right")
                }
                .disabled(watchSync.status.isSyncing)

                switch watchSync.status {
                case .sent(let date):
                    Label("보냈어요 (\(date.formatted(date: .omitted, time: .shortened)))", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.footnote)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                case .idle, .syncing:
                    EmptyView()
                }
            } header: {
                Text("Apple Watch")
            } footer: {
                Text("시간표를 고칠 때마다 자동으로 워치에 전달됩니다. 워치에서도 직접 받아 올 수 있고, 한 번 받아 둔 시간표는 인터넷 없이도 워치에서 그대로 보입니다.")
            }

            // MARK: - 테마 및 화면 스타일
            Section("화면 스타일") {
                LabeledContent("앱 테마") {
                    Picker("앱 테마", selection: $viewModel.selectedTheme) {
                        ForEach(AppTheme.allCases) { theme in
                            Text(theme.shortTitle).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .onChange(of: viewModel.selectedTheme) { _, _ in
                    saveSettings()
                }

                LabeledContent("강조 색상") {
                    AccentColorSwatches(selection: $viewModel.selectedAccentColorName)
                }
                .onChange(of: viewModel.selectedAccentColorName) { _, _ in
                    saveSettings()
                }
            }

            // MARK: - 데이터 관리 & 백업
            // 행 글자는 일반 글자색으로 두고, 삭제만 빨간색으로 남긴다.
            Section("데이터 관리") {
                // 사진 속 시간표를 읽어 JSON으로 만들고 등록한다. 시트와 처리 흐름은
                // 아래 `timetableImageImportFlow`가 붙인다.
                PhotosPicker(selection: $imageImport.selectedItem, matching: .images) {
                    Label("시간표 사진으로 등록", systemImage: "photo.badge.plus")
                }

                Button {
                    viewModel.prepareExportJSON(from: appViewModel.timetable)
                } label: {
                    Label("시간표 JSON 내보내기 / 백업", systemImage: "square.and.arrow.up")
                }

                Button {
                    viewModel.importJSONText = ""
                    viewModel.importErrorMessage = nil
                    viewModel.showImportSheet = true
                } label: {
                    Label("시간표 JSON 가져오기 / 복원", systemImage: "square.and.arrow.down")
                }

                Button {
                    viewModel.showResetConfirmAlert = true
                } label: {
                    Label("기본 샘플 시간표로 초기화", systemImage: "arrow.uturn.backward")
                }

                Button(role: .destructive) {
                    viewModel.showClearConfirmAlert = true
                } label: {
                    Label("모든 시간표 데이터 삭제", systemImage: "trash")
                        .foregroundStyle(.red)
                }
            }
            .tint(.primary)

            // MARK: - 앱 정보
            Section("앱 정보") {
                LabeledContent("버전", value: appVersionText)

                // 앱과 위젯이 같은 저장소를 공유하는지. 끊기면 위젯·잠금 화면이
                // 편집 내용을 반영하지 못하는데 앱 화면만으로는 알 수 없다.
                LabeledContent("위젯 연동") {
                    if StorageService.shared.isUsingAppGroup {
                        Text("정상")
                    } else {
                        Text("연결 안 됨")
                            .foregroundStyle(.orange)
                    }
                }

                if !StorageService.shared.isUsingAppGroup {
                    Text("앱과 위젯이 시간표를 공유하지 못하고 있습니다. 홈 화면 위젯과 잠금 화면에는 변경 내용이 반영되지 않습니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            }
            .listRowBackground(Color.card)
        }
        .scrollContentBackground(.hidden)
        .statusBarScrim()
        .background(Color.paper)
        .navigationTitle("설정")
        .toolbar(.hidden, for: .navigationBar)
        // 사진으로 시간표 등록: 선택 감지 → 인식 → 확인 시트
        .timetableImageImportFlow(imageImport, appViewModel: appViewModel)
        // 개별 교시 시간 편집 시트.
        //
        // `isPresented` + 별도 옵셔널 조합은 쓰지 않는다. 시트 내용이 플래그가 켜진
        // 직후 한 번 평가되면서 그때는 옵셔널이 아직 비어 있어 흰 화면만 올라오고,
        // 두 번째 탭에서야 값이 남아 있어 제대로 뜨는 증상이 생긴다.
        .sheet(item: $editingPeriodTime) { periodTime in
            PeriodTimeEditorSheet(periodTime: periodTime) { updated in
                if let index = viewModel.defaultPeriodTimes.firstIndex(where: { $0.period == updated.period }) {
                    viewModel.defaultPeriodTimes[index] = updated
                    saveSettings()
                }
            }
        }
        // JSON 내보내기 시트
        .sheet(isPresented: $viewModel.showExportSheet) {
            JSONExportSheet(jsonText: viewModel.exportedJSONText)
        }
        // JSON 가져오기 시트
        .sheet(isPresented: $viewModel.showImportSheet) {
            JSONImportSheet(
                jsonText: $viewModel.importJSONText,
                errorMessage: viewModel.importErrorMessage,
                onImport: {
                    // 시간표만 바꾸는 동작이므로 설정은 건드리지 않는다.
                    // (여기서 saveSettings를 부르면 화면이 들고 있던 옛 설정이 되살아난다.)
                    _ = viewModel.performImportJSON(into: appViewModel)
                }
            )
        }
        .alert("샘플 시간표로 초기화하시겠습니까?", isPresented: $viewModel.showResetConfirmAlert) {
            Button("초기화", role: .destructive) {
                appViewModel.resetToSample()
                viewModel.reload(from: appViewModel.settings)
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("기존에 입력한 수업 목록이 표준 샘플 시간표로 대체됩니다.")
        }
        .alert("모든 데이터를 삭제하시겠습니까?", isPresented: $viewModel.showClearConfirmAlert) {
            Button("모두 삭제", role: .destructive) {
                appViewModel.clearAllPeriods()
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("시간표에 등록된 모든 교시 정보가 완전히 삭제됩니다.")
        }
    }

    /// 지금 한켠에 표시 중인 디데이 요약. 등록된 게 없으면 개수 대신 안내를 보여 준다.
    private var dDaySummaryText: String {
        guard let displayed = appViewModel.displayedDDay else {
            return "없음"
        }
        return "\(displayed.badgeText(from: appViewModel.currentState.date)) \(displayed.title)"
    }

    /// 번들에서 읽는다. 하드코딩하면 빌드 설정과 어긋난 값이 화면에 남는다.

    // MARK: - 애플워치 상태

    private var watchSync: WatchSyncService {
        appViewModel.watchSyncService
    }

    private var watchConnectionText: String {
        guard watchSync.isSupported else { return "지원 안 함" }
        guard watchSync.isPaired else { return "페어링된 워치 없음" }
        guard watchSync.isWatchAppInstalled else { return "워치에 앱 미설치" }
        return watchSync.isReachable ? "연결됨" : "연결 대기 중"
    }

    private var watchConnectionColor: Color {
        guard watchSync.isSupported, watchSync.isPaired, watchSync.isWatchAppInstalled else { return .orange }
        return watchSync.isReachable ? .green : .secondary
    }

    private var appVersionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    private func saveSettings() {
        let updated = viewModel.buildUpdatedSettings(basedOn: appViewModel.settings)
        appViewModel.updateSettings(updated)
    }
}

private extension AppTheme {
    /// 세그먼트 안에 들어가는 짧은 이름
    var shortTitle: String {
        switch self {
        case .system: "시스템"
        case .light: "라이트"
        case .dark: "다크"
        }
    }
}

// MARK: - 강조 색상 선택

/// 강조색 동그라미 줄. 고른 색은 바깥 고리로 표시한다.
private struct AccentColorSwatches: View {
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(SettingsViewModel.AccentColorChoice.allCases) { choice in
                let isSelected = selection == choice.rawValue
                Button {
                    selection = choice.rawValue
                } label: {
                    Circle()
                        .fill(choice.color)
                        .frame(width: 26, height: 26)
                        .padding(3)
                        .overlay {
                            Circle().strokeBorder(isSelected ? choice.color : .clear, lineWidth: 2)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(choice.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

// MARK: - 교시 시간 편집 시트

private struct PeriodTimeEditorSheet: View {
    let periodTime: PeriodTime
    let onSave: (PeriodTime) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var startTime: Date
    @State private var endTime: Date

    init(periodTime: PeriodTime, onSave: @escaping (PeriodTime) -> Void) {
        self.periodTime = periodTime
        self.onSave = onSave

        let calendar = Calendar.autoupdatingCurrent
        let now = Date()

        var startComp = calendar.dateComponents([.year, .month, .day], from: now)
        startComp.hour = periodTime.startTime.hour
        startComp.minute = periodTime.startTime.minute
        startComp.second = 0

        var endComp = calendar.dateComponents([.year, .month, .day], from: now)
        endComp.hour = periodTime.endTime.hour
        endComp.minute = periodTime.endTime.minute
        endComp.second = 0

        self._startTime = State(initialValue: calendar.date(from: startComp) ?? now)
        self._endTime = State(initialValue: calendar.date(from: endComp) ?? now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("\(periodTime.period)교시 기본 시간 설정") {
                    DatePicker("시작 시간", selection: $startTime, displayedComponents: .hourAndMinute)
                    DatePicker("종료 시간", selection: $endTime, displayedComponents: .hourAndMinute)
                }
            }
            .navigationTitle("\(periodTime.period)교시 시간")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        let calendar = Calendar.autoupdatingCurrent
                        let startComp = calendar.dateComponents([.hour, .minute], from: startTime)
                        let endComp = calendar.dateComponents([.hour, .minute], from: endTime)

                        let updated = PeriodTime(
                            period: periodTime.period,
                            startTime: .periodTime(hour: startComp.hour ?? 8, minute: startComp.minute ?? 30),
                            endTime: .periodTime(hour: endComp.hour ?? 9, minute: endComp.minute ?? 20)
                        )
                        onSave(updated)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}

// MARK: - JSON 내보내기 시트

private struct JSONExportSheet: View {
    let jsonText: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("아래 JSON 데이터를 복사하여 백업하거나 다른 기기에서 복원할 수 있습니다.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)

                TextEditor(text: .constant(jsonText))
                    .font(.system(.footnote, design: .monospaced))
                    .padding(8)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal)

                ShareLink(item: jsonText) {
                    Label("JSON 공유 또는 파일로 저장", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(Color.card)
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .padding(.top)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("시간표 백업 (JSON)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - JSON 가져오기 시트

private struct JSONImportSheet: View {
    @Binding var jsonText: String
    let errorMessage: String?
    let onImport: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("백업해 둔 시간표 JSON 데이터를 아래에 붙여넣고 가져오기를 누르세요.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)

                if let error = errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }

                TextEditor(text: $jsonText)
                    // 맥의 스마트 따옴표 치환이 JSON의 "를 “ ”로 바꿔 파싱을 깨뜨린다.
                    .autocorrectionDisabled()
                    .font(.system(.footnote, design: .monospaced))
                    .padding(8)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal)

                Button {
                    onImport()
                } label: {
                    Label("시간표 복원하기", systemImage: "arrow.down.doc.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(jsonText.isEmpty ? AnyShapeStyle(Color.gray) : AnyShapeStyle(.tint), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(Color.card)
                }
                .disabled(jsonText.isEmpty)
                .padding(.horizontal)
                .padding(.bottom)
            }
            .padding(.top)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("시간표 복원 (JSON)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        dismiss()
                    }
                }
            }
        }
    }
}
