import Foundation

/// 시간표 및 앱 설정 데이터를 로컬(UserDefaults / App Group)에 영속화하는 서비스
final class StorageService: @unchecked Sendable {
    static let shared = StorageService()

    static let appGroupIdentifier = "group.com.thisiskakao.SchoolTimetable"

    private let timetableKey = "saved_school_timetable"
    private let settingsKey = "saved_school_settings"

    /// App Group suite를 쓰지 못하면 앱과 위젯이 서로 다른 저장소를 보게 되어
    /// "위젯이 편집 내용을 반영하지 않는" 증상이 된다. 조용히 넘어가지 않도록 상태를 노출한다.
    let isUsingAppGroup: Bool
    private let defaults: UserDefaults

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private init() {
        // `UserDefaults(suiteName:)`는 App Groups entitlement가 없어도 nil을 돌려주지 않는다.
        // (읽고 쓰는 시늉만 하는 객체가 나와서 앱과 위젯이 조용히 갈라진다.)
        // entitlement 유무를 실제로 알려주는 건 컨테이너 URL 조회뿐이다.
        let hasEntitlement = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier) != nil

        if hasEntitlement, let shared = UserDefaults(suiteName: Self.appGroupIdentifier) {
            defaults = shared
            isUsingAppGroup = true
            print("[StorageService] App Group '\(Self.appGroupIdentifier)' 공유 중")
            Self.migrateFromStandardDefaultsIfNeeded(
                into: shared,
                keys: [timetableKey, settingsKey]
            )
        } else {
            defaults = .standard
            isUsingAppGroup = false
            print("""
            [StorageService] App Group '\(Self.appGroupIdentifier)'을 사용할 수 없어 표준 UserDefaults로 대체합니다. \
            앱과 위젯 타깃 모두에 App Groups capability가 설정되어 있는지 확인하세요.
            """)
        }
    }

    /// App Groups capability를 나중에 켜면 저장 위치가 표준 UserDefaults에서 그룹 suite로 바뀐다.
    /// 그대로 두면 그룹 suite가 비어 있어 기존 시간표가 사라진 것처럼 보이고 샘플로 초기화되므로,
    /// 그룹 쪽에 값이 아직 없을 때 한 번만 옮겨온다.
    private static func migrateFromStandardDefaultsIfNeeded(
        into shared: UserDefaults,
        keys: [String]
    ) {
        let standard = UserDefaults.standard

        for key in keys where shared.data(forKey: key) == nil {
            guard let legacy = standard.data(forKey: key) else { continue }
            shared.set(legacy, forKey: key)
            print("[StorageService] '\(key)'를 App Group 저장소로 이관했습니다.")
        }
    }

    // MARK: - Timetable Storage

    func loadTimetable() -> Timetable {
        guard let data = defaults.data(forKey: timetableKey) else {
            let initialTimetable = Timetable.sample
            saveTimetable(initialTimetable)
            return initialTimetable
        }

        do {
            return try decoder.decode(Timetable.self, from: data)
        } catch {
            print("Failed to decode Timetable: \(error). Falling back to sample.")
            return Timetable.sample
        }
    }

    func saveTimetable(_ timetable: Timetable) {
        do {
            let data = try encoder.encode(timetable)
            defaults.set(data, forKey: timetableKey)
        } catch {
            print("Failed to encode Timetable: \(error)")
        }
    }

    // MARK: - Settings Storage

    func loadSettings() -> AppSettings {
        guard let data = defaults.data(forKey: settingsKey) else {
            let initialSettings = AppSettings()
            saveSettings(initialSettings)
            return initialSettings
        }

        do {
            return try decoder.decode(AppSettings.self, from: data)
        } catch {
            print("Failed to decode AppSettings: \(error). Falling back to default.")
            return AppSettings()
        }
    }

    func saveSettings(_ settings: AppSettings) {
        do {
            let data = try encoder.encode(settings)
            defaults.set(data, forKey: settingsKey)
        } catch {
            print("Failed to encode AppSettings: \(error)")
        }
    }

    // MARK: - Reset / Clear

    func resetToSample() -> (Timetable, AppSettings) {
        let sampleTimetable = Timetable.sample
        let defaultSettings = AppSettings()
        saveTimetable(sampleTimetable)
        saveSettings(defaultSettings)
        return (sampleTimetable, defaultSettings)
    }

    func clearAll() {
        defaults.removeObject(forKey: timetableKey)
        defaults.removeObject(forKey: settingsKey)
    }
}
