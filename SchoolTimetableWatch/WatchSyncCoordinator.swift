import Foundation
import Observation
import WatchConnectivity

/// 워치 쪽 동기화 담당.
///
/// 데이터는 전부 아이폰에서 온다. 받은 꾸러미는 이 기기의 `StorageService`에 저장해 두므로,
/// 아이폰이 꺼져 있든 인터넷이 끊겨 있든 워치 혼자서 시간표를 계산해 보여 줄 수 있다.
///
/// 배터리를 위해 폴링은 하지 않는다.
/// - 자동: 아이폰이 올려 둔 `applicationContext`를 시스템이 알아서 넘겨 준다.
///   앱이 꺼져 있는 동안 온 내용도 다음 실행 때 `receivedApplicationContext`로 그대로 읽힌다.
/// - 수동: 사용자가 버튼을 눌렀을 때만 아이폰에 요청을 보낸다.
@MainActor
@Observable
final class WatchSyncCoordinator {
    static let shared = WatchSyncCoordinator()

    enum Status: Equatable {
        case idle
        case syncing
        /// 새 내용을 받아 반영했다
        case updated(Date)
        /// 이미 최신이었다
        case upToDate(Date)
        case failed(String)

        var isSyncing: Bool {
            if case .syncing = self { return true }
            return false
        }
    }

    private(set) var status: Status = .idle
    /// 아이폰 앱이 지금 깨어 있어 즉시 응답할 수 있는가
    private(set) var isPhoneReachable = false
    private(set) var lastSyncedAt: Date?

    /// 자동 동기화를 꺼 둔 동안 도착해서 아직 반영하지 않은 꾸러미
    private(set) var pendingPayload: TimetableSyncPayload?

    /// 새 데이터를 저장한 뒤 화면에 알리는 통로
    var onPayloadApplied: (@MainActor (TimetableSyncPayload) -> Void)?

    private let storage = StorageService.shared
    private let delegate = SessionDelegate()
    private var hasActivated = false
    private var requestTimeoutTask: Task<Void, Never>?

    private static let automaticSyncKey = "watch_automatic_sync_enabled"

    /// 워치에만 있는 설정. 아이폰에서 내려오는 `AppSettings`와 섞지 않는다.
    var isAutomaticSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isAutomaticSyncEnabled, forKey: Self.automaticSyncKey)
            // 꺼 둔 사이에 도착해 있던 것이 있으면 켜는 즉시 반영한다.
            if isAutomaticSyncEnabled, let pendingPayload {
                apply(pendingPayload, markedAs: .updated(Date()))
            }
        }
    }

    private var session: WCSession? {
        WCSession.isSupported() ? .default : nil
    }

    private init() {
        let defaults = UserDefaults.standard
        // 키가 없으면 켜진 상태가 기본값이다.
        isAutomaticSyncEnabled = defaults.object(forKey: Self.automaticSyncKey) as? Bool ?? true
        lastSyncedAt = storage.lastSyncDate
    }

    // MARK: - 활성화

    func activate() {
        guard !hasActivated, let session else { return }
        hasActivated = true
        session.delegate = delegate
        session.activate()
    }

    /// 앱이 화면에 올라올 때마다 호출한다.
    /// 앱이 꺼져 있는 동안 도착한 `applicationContext`를 여기서 집어 온다. (통신 발생 없음)
    func consumeReceivedContext() {
        guard let session, session.activationState == .activated else { return }
        isPhoneReachable = session.isReachable

        let envelope = TimetableSyncPayload.Envelope(dictionary: session.receivedApplicationContext)
        guard !envelope.isEmpty else { return }
        handleIncoming(envelope, isReplyToRequest: false)
    }

    // MARK: - 수동 동기화

    func requestSyncFromPhone() {
        guard let session, session.activationState == .activated else {
            status = .failed("아이폰과 연결되어 있지 않아요.")
            return
        }

        status = .syncing
        startRequestTimeout()

        if session.isReachable {
            session.sendMessage(
                TimetableSyncPayload.syncRequestDictionary,
                replyHandler: { [weak self] reply in
                    let envelope = TimetableSyncPayload.Envelope(dictionary: reply)
                    Task { @MainActor in
                        self?.handleIncoming(envelope, isReplyToRequest: true)
                    }
                },
                errorHandler: { [weak self] _ in
                    // 요청 도중 아이폰이 잠들었을 수 있다. 깨워서 받아 오는 경로로 넘어간다.
                    Task { @MainActor in
                        self?.queueBackgroundRequest()
                    }
                }
            )
        } else {
            queueBackgroundRequest()
        }
    }

    /// `transferUserInfo`는 아이폰 앱이 백그라운드여도 깨워서 답하게 만든다.
    /// 대신 즉시 오지 않으므로 화면은 "받는 중"으로 두고 기다린다.
    private func queueBackgroundRequest() {
        guard let session else { return }
        session.transferUserInfo(TimetableSyncPayload.syncRequestDictionary)
    }

    private func startRequestTimeout() {
        requestTimeoutTask?.cancel()
        requestTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.status.isSyncing else { return }
                self.status = .failed("아이폰에서 응답이 없어요. 아이폰에서 앱을 한 번 열어 주세요.")
            }
        }
    }

    // MARK: - 받은 내용 처리

    fileprivate func handleIncoming(_ envelope: TimetableSyncPayload.Envelope, isReplyToRequest: Bool) {
        requestTimeoutTask?.cancel()
        requestTimeoutTask = nil

        // 통째로 디코딩하기 전에 지문만 보고 같은 내용이면 넘어간다.
        if let signature = envelope.signature, signature == storage.lastSyncSignature {
            let now = Date()
            storage.lastSyncDate = now
            lastSyncedAt = now
            if isReplyToRequest || status.isSyncing {
                status = .upToDate(now)
            }
            return
        }

        guard let payload = envelope.decodePayload() else {
            if isReplyToRequest || status.isSyncing {
                status = .failed("받은 데이터를 읽지 못했어요.")
            }
            return
        }

        // 사용자가 자동 동기화를 꺼 뒀다면 바로 덮어쓰지 않고 알림만 남긴다.
        // 단, 직접 누른 수동 동기화는 사용자의 의사이므로 항상 반영한다.
        guard isAutomaticSyncEnabled || isReplyToRequest else {
            pendingPayload = payload
            return
        }

        apply(payload, markedAs: .updated(Date()))
    }

    /// 자동 동기화를 꺼 둔 사용자가 "적용" 버튼을 눌렀을 때
    func applyPendingPayload() {
        guard let pendingPayload else { return }
        apply(pendingPayload, markedAs: .updated(Date()))
    }

    private func apply(_ payload: TimetableSyncPayload, markedAs newStatus: Status) {
        storage.saveTimetable(payload.timetable)
        storage.saveSettings(payload.settings)
        storage.lastSyncSignature = payload.signature

        let now = Date()
        storage.lastSyncDate = now
        lastSyncedAt = now
        pendingPayload = nil
        status = newStatus

        onPayloadApplied?(payload)
    }

    fileprivate func updateReachability(_ reachable: Bool) {
        isPhoneReachable = reachable
    }
}

// MARK: - WCSessionDelegate

private final class SessionDelegate: NSObject, WCSessionDelegate, @unchecked Sendable {
    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        guard error == nil, activationState == .activated else { return }
        let reachable = session.isReachable
        let envelope = TimetableSyncPayload.Envelope(dictionary: session.receivedApplicationContext)

        Task { @MainActor in
            WatchSyncCoordinator.shared.updateReachability(reachable)
            if !envelope.isEmpty {
                WatchSyncCoordinator.shared.handleIncoming(envelope, isReplyToRequest: false)
            }
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            WatchSyncCoordinator.shared.updateReachability(reachable)
        }
    }

    /// 아이폰이 시간표를 고칠 때마다 올려 두는 자동 동기화 채널
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let envelope = TimetableSyncPayload.Envelope(dictionary: applicationContext)
        Task { @MainActor in
            WatchSyncCoordinator.shared.handleIncoming(envelope, isReplyToRequest: false)
        }
    }

    /// 아이폰이 깨어 있을 때 즉시 밀어 넣는 경로
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let envelope = TimetableSyncPayload.Envelope(dictionary: message)
        Task { @MainActor in
            WatchSyncCoordinator.shared.handleIncoming(envelope, isReplyToRequest: false)
        }
    }

    /// 워치가 요청해 두고 기다리던 응답이 뒤늦게 도착하는 경로
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let envelope = TimetableSyncPayload.Envelope(dictionary: userInfo)
        Task { @MainActor in
            WatchSyncCoordinator.shared.handleIncoming(envelope, isReplyToRequest: true)
        }
    }
}
