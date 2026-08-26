import Foundation
import Observation
import WatchConnectivity

/// 아이폰 쪽 애플워치 동기화 담당.
///
/// - 자동 동기화: 시간표/설정이 바뀔 때마다 `pushIfNeeded(...)`가 최신 꾸러미를
///   `updateApplicationContext`로 올려 둔다. 이 채널은 "마지막 하나"만 남기고 덮어쓰며,
///   시스템이 알아서 적당한 때에 워치로 넘겨 준다. 매번 깨우지 않으니 배터리에 가장 순하다.
/// - 수동 동기화: 사용자가 버튼을 누르면 `syncNow(...)`가 즉시 전달을 시도한다.
/// - 워치가 먼저 요청하는 경우(워치의 "지금 동기화")는 델리게이트가 앱 화면 없이도
///   `StorageService`에서 바로 읽어 답한다. 그래서 아이폰이 백그라운드여도 응답이 된다.
///
/// 인터넷은 쓰지 않는다. WatchConnectivity는 페어링된 두 기기가 직접 주고받는다.
@MainActor
@Observable
final class WatchSyncService {
    static let shared = WatchSyncService()

    enum Status: Equatable {
        case idle
        case syncing
        case sent(Date)
        case failed(String)

        var isSyncing: Bool {
            if case .syncing = self { return true }
            return false
        }
    }

    /// 이 기기가 WatchConnectivity를 지원하는가 (아이패드는 지원하지 않는다)
    private(set) var isSupported: Bool = WCSession.isSupported()
    private(set) var isPaired = false
    private(set) var isWatchAppInstalled = false
    /// 워치 앱이 지금 깨어 있어 즉시 전달이 가능한가
    private(set) var isReachable = false
    private(set) var lastSentAt: Date?
    private(set) var status: Status = .idle

    /// 같은 내용을 반복해서 올리지 않기 위한 지문
    private var lastSentSignature: String?

    private let delegate = SessionDelegate()
    private var hasActivated = false

    private var session: WCSession? {
        WCSession.isSupported() ? .default : nil
    }

    private init() {}

    // MARK: - 활성화

    /// 앱 시작 시 한 번 호출한다.
    func activate() {
        guard !hasActivated, let session else { return }
        hasActivated = true
        session.delegate = delegate
        session.activate()
    }

    // MARK: - 보내기

    /// 자동 동기화. 내용이 실제로 바뀐 경우에만 올린다.
    func pushIfNeeded(timetable: Timetable, settings: AppSettings) {
        let signature = TimetableSyncPayload.signature(for: timetable, settings: settings)
        guard signature != lastSentSignature else { return }
        push(timetable: timetable, settings: settings, isManual: false)
    }

    /// 수동 동기화. 내용이 같아도 무조건 다시 보낸다.
    func syncNow(timetable: Timetable, settings: AppSettings) {
        status = .syncing
        push(timetable: timetable, settings: settings, isManual: true)
    }

    private func push(timetable: Timetable, settings: AppSettings, isManual: Bool) {
        guard let session, session.activationState == .activated else {
            if isManual { status = .failed("워치 연결이 아직 준비되지 않았어요.") }
            return
        }

        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else {
            if isManual {
                status = .failed(session.isPaired ? "애플워치에 앱이 설치되어 있지 않아요." : "페어링된 애플워치가 없어요.")
            }
            return
        }
        #endif

        let payload = TimetableSyncPayload.make(timetable: timetable, settings: settings)

        do {
            let dictionary = try payload.makeDictionary()

            // 최신 상태를 항상 여기에 남겨 둔다. 워치 앱이 나중에 켜져도 이 값을 읽어 간다.
            try session.updateApplicationContext(dictionary)

            // 워치가 깨어 있으면 곧바로 밀어 넣어 사용자가 기다리지 않게 한다.
            if session.isReachable {
                session.sendMessage(dictionary, replyHandler: nil) { _ in
                    // applicationContext로 이미 올려 뒀으므로 여기서 실패해도 결국 전달된다.
                }
            }

            lastSentSignature = payload.signature
            lastSentAt = payload.generatedAt
            if isManual { status = .sent(payload.generatedAt) }
        } catch {
            if isManual { status = .failed(error.localizedDescription) }
            print("[WatchSyncService] 전송 실패: \(error)")
        }
    }

    // MARK: - 델리게이트가 알려 주는 상태

    /// `WCSession`은 `Sendable`이 아니라 액터를 넘길 수 없다.
    /// 델리게이트가 콜백 스레드에서 값만 읽어 이리로 넘긴다.
    fileprivate func updateWatchState(isPaired: Bool, isWatchAppInstalled: Bool, isReachable: Bool) {
        self.isPaired = isPaired
        self.isWatchAppInstalled = isWatchAppInstalled
        self.isReachable = isReachable
    }

    /// 워치 앱이 새로 설치되었거나 연결이 되살아난 직후에는 지문 비교를 건너뛰고 한 번 밀어준다.
    fileprivate func pushCurrentStoredData() {
        lastSentSignature = nil
        let storage = StorageService.shared
        pushIfNeeded(timetable: storage.loadTimetable(), settings: storage.loadSettings())
    }
}

// MARK: - WCSessionDelegate

/// 델리게이트 콜백은 백그라운드 큐로 들어온다. 상태 갱신은 메인 액터로 넘기고,
/// 데이터 응답은 뷰모델이 없는 상황(백그라운드 실행)에서도 되도록 저장소에서 직접 읽는다.
private final class SessionDelegate: NSObject, WCSessionDelegate, @unchecked Sendable {
    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        if let error {
            print("[WatchSyncService] 세션 활성화 실패: \(error)")
            return
        }

        guard activationState == .activated else { return }
        let state = Self.watchState(of: session)
        Task { @MainActor in
            WatchSyncService.shared.updateWatchState(
                isPaired: state.isPaired,
                isWatchAppInstalled: state.isWatchAppInstalled,
                isReachable: state.isReachable
            )
            WatchSyncService.shared.pushCurrentStoredData()
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // 워치를 바꾸면 세션이 내려간다. 새 워치와 다시 붙으려면 재활성화가 필요하다.
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        let state = Self.watchState(of: session)
        Task { @MainActor in
            WatchSyncService.shared.updateWatchState(
                isPaired: state.isPaired,
                isWatchAppInstalled: state.isWatchAppInstalled,
                isReachable: state.isReachable
            )
            // 워치 앱이 막 설치된 직후라면 아직 아무 데이터도 없다. 바로 한 번 채워 준다.
            WatchSyncService.shared.pushCurrentStoredData()
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let state = Self.watchState(of: session)
        Task { @MainActor in
            WatchSyncService.shared.updateWatchState(
                isPaired: state.isPaired,
                isWatchAppInstalled: state.isWatchAppInstalled,
                isReachable: state.isReachable
            )
        }
    }

    private static func watchState(of session: WCSession) -> (isPaired: Bool, isWatchAppInstalled: Bool, isReachable: Bool) {
        #if os(iOS)
        (session.isPaired, session.isWatchAppInstalled, session.isReachable)
        #else
        (true, true, session.isReachable)
        #endif
    }

    // MARK: 워치의 요청에 답하기

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard TimetableSyncPayload.isSyncRequest(message) else {
            replyHandler([:])
            return
        }
        replyHandler(Self.currentPayloadDictionary() ?? [:])
    }

    /// 아이폰이 백그라운드라 `sendMessage`가 닿지 않을 때 워치가 쓰는 경로.
    /// `transferUserInfo`는 아이폰 앱을 깨워서 이 콜백을 부른다.
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard TimetableSyncPayload.isSyncRequest(userInfo),
              let dictionary = Self.currentPayloadDictionary() else { return }

        try? session.updateApplicationContext(dictionary)
        session.transferUserInfo(dictionary)
    }

    private static func currentPayloadDictionary() -> [String: Any]? {
        let storage = StorageService.shared
        let payload = TimetableSyncPayload.make(
            timetable: storage.loadTimetable(),
            settings: storage.loadSettings()
        )
        return try? payload.makeDictionary()
    }
}
