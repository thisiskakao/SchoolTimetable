import SwiftUI

/// 동기화 화면: 아이폰과의 연결 상태, 자동/수동 동기화.
struct WatchSyncView: View {
    let model: WatchAppModel

    private var sync: WatchSyncCoordinator { model.sync }

    var body: some View {
        List {
            Section {
                statusRow
                if let lastSyncedAt = sync.lastSyncedAt {
                    LabeledContent("마지막 동기화") {
                        Text(lastSyncedAt.formatted(date: .omitted, time: .shortened))
                    }
                    .font(.caption2)
                }
                LabeledContent("아이폰") {
                    Text(sync.isPhoneReachable ? "연결됨" : "대기 중")
                        .foregroundStyle(sync.isPhoneReachable ? .green : .secondary)
                }
                .font(.caption2)
            }

            Section {
                Button {
                    model.requestManualSync()
                } label: {
                    Label("지금 동기화", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(sync.status.isSyncing)

                Toggle(isOn: Bindable(sync).isAutomaticSyncEnabled) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("자동 동기화")
                        Text("아이폰에서 고치면 알아서 받아 와요")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("동기화")
            }

            if sync.pendingPayload != nil {
                Section {
                    Button {
                        sync.applyPendingPayload()
                    } label: {
                        Label("새 시간표 적용", systemImage: "arrow.down.circle.fill")
                    }
                } footer: {
                    Text("자동 동기화가 꺼져 있어 반영을 기다리고 있어요.")
                        .font(.caption2)
                }
            }

            Section {
                Text("시간표는 이 워치에 저장돼요. 인터넷이 없어도 그대로 볼 수 있어요.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("동기화")
    }

    @ViewBuilder
    private var statusRow: some View {
        switch sync.status {
        case .idle:
            Label(model.hasSyncedData ? "시간표 있음" : "받아 온 시간표 없음",
                  systemImage: model.hasSyncedData ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(model.hasSyncedData ? .green : .orange)
                .font(.caption)
        case .syncing:
            Label("받는 중…", systemImage: "arrow.triangle.2.circlepath")
                .font(.caption)
        case .updated:
            Label("새 시간표를 받았어요", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.caption)
        case .upToDate:
            Label("이미 최신이에요", systemImage: "checkmark.circle")
                .foregroundStyle(.green)
                .font(.caption)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.caption2)
        }
    }
}
