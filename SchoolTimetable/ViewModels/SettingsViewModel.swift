import Foundation
import SwiftUI
import UserNotifications

/// 설정 화면의 상태 및 액션을 관리하는 뷰모델
@Observable
@MainActor
final class SettingsViewModel {
    var settings: AppSettings

    var isStartReminderEnabled: Bool
    var minutesBeforeClass: Int
    var isEndReminderEnabled: Bool

    var automaticallyStartsLiveActivity: Bool
    var automaticallyEndsLiveActivity: Bool

    var selectedTheme: AppTheme
    var selectedAccentColorName: String

    var defaultPeriodTimes: [PeriodTime]

    var notificationStatus: UNAuthorizationStatus = .notDetermined
    var areLiveActivitiesEnabled: Bool = false

    var showResetConfirmAlert: Bool = false
    var showClearConfirmAlert: Bool = false
    var showExportSheet: Bool = false
    var showImportSheet: Bool = false
    var exportedJSONText: String = ""
    var importJSONText: String = ""
    var importErrorMessage: String?

    var showLiveActivityStartedToast: Bool = false

    enum AccentColorChoice: String, CaseIterable, Identifiable {
        case blue = "Blue"
        case indigo = "Indigo"
        case purple = "Purple"
        case pink = "Pink"
        case teal = "Teal"
        case green = "Green"
        case orange = "Orange"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .blue: "클래식 블루"
            case .indigo: "딥 인디고"
            case .purple: "로열 퍼플"
            case .pink: "로즈 핑크"
            case .teal: "청량 틸"
            case .green: "포레스트 그린"
            case .orange: "선셋 오렌지"
            }
        }

        /// 과목 색과 같은 톤으로 맞춘 강조색. 다크 모드에서는 한 단계 밝힌다.
        var color: Color {
            switch self {
            case .blue: .adaptive(light: 0x2C5C8F, dark: 0x8FB0E0)
            case .indigo: .adaptive(light: 0x4F4A9E, dark: 0x9C97DB)
            case .purple: .adaptive(light: 0x7E52A0, dark: 0xB88DD8)
            case .pink: .adaptive(light: 0xB04A7A, dark: 0xE281AE)
            case .teal: .adaptive(light: 0x2E7B6B, dark: 0x66BBA6)
            case .green: .adaptive(light: 0x4C8A3C, dark: 0x8AC477)
            case .orange: .adaptive(light: 0xC4762E, dark: 0xE8A66A)
            }
        }
    }

    init(settings: AppSettings = AppSettings()) {
        self.settings = settings
        self.isStartReminderEnabled = settings.notifications.isStartReminderEnabled
        self.minutesBeforeClass = settings.notifications.minutesBeforeClass
        self.isEndReminderEnabled = settings.notifications.isEndReminderEnabled

        self.automaticallyStartsLiveActivity = settings.liveActivity.automaticallyStartsCurrentClass
        self.automaticallyEndsLiveActivity = settings.liveActivity.automaticallyEndsCurrentClass

        self.selectedTheme = settings.theme
        self.selectedAccentColorName = settings.accentColorName ?? "Blue"

        self.defaultPeriodTimes = settings.defaultPeriodTimes

        Task {
            await refreshSystemStatus()
        }
    }

    /// 초기화 등으로 앱 설정이 바깥에서 바뀌었을 때 편집 중인 값 전체를 다시 맞춘다.
    /// (일부 필드만 갱신하면 다음 저장 때 예전 값이 되살아난다.)
    func reload(from settings: AppSettings) {
        self.settings = settings
        isStartReminderEnabled = settings.notifications.isStartReminderEnabled
        minutesBeforeClass = settings.notifications.minutesBeforeClass
        isEndReminderEnabled = settings.notifications.isEndReminderEnabled

        automaticallyStartsLiveActivity = settings.liveActivity.automaticallyStartsCurrentClass
        automaticallyEndsLiveActivity = settings.liveActivity.automaticallyEndsCurrentClass

        selectedTheme = settings.theme
        selectedAccentColorName = settings.accentColorName ?? "Blue"
        defaultPeriodTimes = settings.defaultPeriodTimes
    }

    func refreshSystemStatus() async {
        self.notificationStatus = await NotificationService.shared.checkAuthorizationStatus()
        self.areLiveActivitiesEnabled = LiveActivityManager.shared.areActivitiesEnabled
    }

    func requestNotificationPermission() async {
        let granted = await NotificationService.shared.requestAuthorization()
        await refreshSystemStatus()
        if granted {
            isStartReminderEnabled = true
        }
    }

    /// 이 화면이 실제로 편집하는 항목만 `base` 위에 덮어쓴다.
    /// `base`는 반드시 저장소의 현재 설정이어야 한다. 뷰모델이 들고 있는 사본을 바탕으로 하면
    /// 다른 화면(예: 오늘 탭의 디데이)에서 바뀐 값이 저장할 때마다 옛 값으로 되돌아간다.
    func buildUpdatedSettings(basedOn base: AppSettings) -> AppSettings {
        var newSettings = base
        newSettings.notifications.isStartReminderEnabled = isStartReminderEnabled
        newSettings.notifications.minutesBeforeClass = minutesBeforeClass
        newSettings.notifications.isEndReminderEnabled = isEndReminderEnabled

        newSettings.liveActivity.automaticallyStartsCurrentClass = automaticallyStartsLiveActivity
        newSettings.liveActivity.automaticallyEndsCurrentClass = automaticallyEndsLiveActivity

        newSettings.theme = selectedTheme
        newSettings.accentColorName = selectedAccentColorName
        newSettings.defaultPeriodTimes = defaultPeriodTimes

        return newSettings
    }

    func applyHighSchoolPreset() {
        self.defaultPeriodTimes = .defaultHighSchoolTimes
    }

    // MARK: - JSON Export & Import

    func prepareExportJSON(from timetable: Timetable) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        do {
            let data = try encoder.encode(timetable)
            if let string = String(data: data, encoding: .utf8) {
                self.exportedJSONText = string
                self.showExportSheet = true
            }
        } catch {
            print("Failed to export JSON: \(error)")
        }
    }

    func performImportJSON(into appViewModel: AppViewModel) -> Bool {
        // 맥 스마트 따옴표(“ ”)나 메모 앱을 거치며 깨진 문자를 복원한 뒤 디코딩한다.
        let sanitized = importJSONText
            .replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        guard let data = sanitized.data(using: .utf8) else {
            importErrorMessage = "유효하지 않은 텍스트 인코딩입니다."
            return false
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        do {
            let timetable = try decoder.decode(Timetable.self, from: data)
            // 저장 → 재계산 → 위젯 갱신 → 알림/Live Activity 재동기화를 한 번에 처리한다.
            appViewModel.replaceTimetable(timetable)
            importErrorMessage = nil
            showImportSheet = false
            return true
        } catch {
            importErrorMessage = "JSON 파싱 실패: 올바른 시간표 형식인지 확인해 주세요. (\(error.localizedDescription))"
            return false
        }
    }

    // MARK: - Live Activity Test

    /// 실제 수업이 있으면 그 수업으로, 없으면 샘플 수업으로 Live Activity를 띄운다.
    /// `Activity.request`를 직접 부르면 매니저가 추적하지 못하는 Activity가 생기고
    /// 실패해도 아무 안내가 없으므로 반드시 매니저를 거친다.
    func triggerTestLiveActivity(currentPeriod: ClassPeriod?) async {
        let period = currentPeriod ?? ClassPeriod(
            dayOfWeek: SchoolWeekday.monday.rawValue,
            period: 3,
            subject: "물리학",
            teacher: "김선생님",
            classroom: "과학실",
            startTime: .periodTime(hour: 10, minute: 30),
            endTime: .periodTime(hour: 11, minute: 20)
        )

        let started = await LiveActivityManager.shared.startPreviewActivity(
            period: period,
            dayTitle: currentPeriod == nil ? "미리보기" : "오늘 시간표"
        )

        showLiveActivityStartedToast = started
    }

    func stopLiveActivity() async {
        await LiveActivityManager.shared.endAllActivities()
    }
}
