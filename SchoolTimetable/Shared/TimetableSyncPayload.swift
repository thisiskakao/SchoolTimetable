import Foundation

/// 아이폰이 애플워치로 넘기는 동기화 꾸러미.
///
/// WatchConnectivity는 `[String: Any]` 딕셔너리만 실어 나르므로, 모델을 그대로 넣는 대신
/// JSON `Data` 한 덩어리로 인코딩해서 보낸다. 이렇게 하면
/// `Timetable`/`AppSettings`에 필드를 추가해도 전송 코드는 그대로 둘 수 있다.
///
/// 인터넷은 전혀 쓰지 않는다. WatchConnectivity는 블루투스/피어 Wi-Fi로 직접 붙는다.
struct TimetableSyncPayload: Codable, Hashable, Sendable {
    /// 꾸러미 형식이 바뀌면 올린다. 워치가 모르는 버전은 무시한다.
    static let currentVersion = 1

    var version: Int
    var generatedAt: Date
    /// 내용이 실제로 달라졌는지 판별하는 지문. 같으면 저장도, 화면 갱신도 건너뛴다.
    var signature: String
    var timetable: Timetable
    var settings: AppSettings
}

extension TimetableSyncPayload {
    /// WatchConnectivity 딕셔너리의 키
    enum Key {
        static let version = "v"
        static let signature = "sig"
        static let data = "data"
        /// 워치 → 아이폰 요청 종류
        static let request = "request"
    }

    /// 워치가 아이폰에 보내는 요청 종류
    enum Request {
        static let fullSync = "fullSync"
    }

    static func make(
        timetable: Timetable,
        settings: AppSettings,
        generatedAt: Date = Date()
    ) -> TimetableSyncPayload {
        TimetableSyncPayload(
            version: currentVersion,
            generatedAt: generatedAt,
            signature: signature(for: timetable, settings: settings),
            timetable: timetable,
            settings: settings
        )
    }

    /// 시간표와 설정을 합친 결정적 지문.
    ///
    /// `hashValue`는 실행마다 시드가 달라져서 껐다 켤 때마다 "바뀐 것처럼" 보이므로,
    /// `SubjectColorHelper`와 같은 이유로 FNV-1a를 쓴다. 키 순서를 고정(`sortedKeys`)해야
    /// 같은 내용이 항상 같은 지문으로 떨어진다.
    static func signature(for timetable: Timetable, settings: AppSettings) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]

        var hash: UInt64 = 0xcbf29ce484222325
        func absorb(_ data: Data) {
            for byte in data {
                hash ^= UInt64(byte)
                hash &*= 0x100000001b3
            }
        }

        if let timetableData = try? encoder.encode(timetable) { absorb(timetableData) }
        if let settingsData = try? encoder.encode(settings) { absorb(settingsData) }

        return String(hash, radix: 16)
    }

    // MARK: - WatchConnectivity 딕셔너리 변환

    func makeDictionary() throws -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return [
            Key.version: version,
            Key.signature: signature,
            Key.data: try encoder.encode(self)
        ]
    }

    /// WatchConnectivity가 넘겨주는 `[String: Any]`는 `Sendable`이 아니라서 액터를 넘길 수 없다.
    /// 델리게이트가 콜백 스레드에서 필요한 값만 여기로 옮겨 담은 뒤 메인 액터로 보낸다.
    struct Envelope: Sendable {
        var version: Int?
        var signature: String?
        var data: Data?
        var isSyncRequest: Bool

        init(dictionary: [String: Any]) {
            version = dictionary[Key.version] as? Int
            signature = dictionary[Key.signature] as? String
            data = dictionary[Key.data] as? Data
            isSyncRequest = (dictionary[Key.request] as? String) == Request.fullSync
        }

        var isEmpty: Bool {
            data == nil && !isSyncRequest
        }

        /// 지문만 보고 같은 내용이면 디코딩 자체를 건너뛸 수 있다.
        func decodePayload() -> TimetableSyncPayload? {
            guard let version, version <= TimetableSyncPayload.currentVersion, let data else { return nil }

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try? decoder.decode(TimetableSyncPayload.self, from: data)
        }
    }

    static func isSyncRequest(_ dictionary: [String: Any]) -> Bool {
        (dictionary[Key.request] as? String) == Request.fullSync
    }

    static var syncRequestDictionary: [String: Any] {
        [Key.request: Request.fullSync]
    }
}
