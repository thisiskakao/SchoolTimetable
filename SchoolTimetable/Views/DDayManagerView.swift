import SwiftUI

/// 디데이 목록 관리 화면. 오늘 탭의 디데이 칩(시트)과 설정 탭(푸시)에서 같은 화면을 쓴다.
struct DDayManagerView: View {
    @Bindable var appViewModel: AppViewModel

    /// 시트로 띄울 때만 닫기 버튼이 필요하다. (설정에서는 네비게이션 back으로 돌아간다.)
    var showsCloseButton: Bool = false

    @Environment(\.dismiss) private var dismiss
    @State private var editorState: DDayEditorState?

    enum DDayEditorState: Identifiable {
        case new
        case edit(DDayEvent)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let event): event.id.uuidString
            }
        }
    }

    private var events: [DDayEvent] {
        appViewModel.settings.dDays.sortedForDisplay(from: appViewModel.currentState.date)
    }

    var body: some View {
        List {
            Section {
                if events.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("등록된 디데이가 없습니다.")
                            .font(.subheadline.weight(.semibold))
                        Text("시험, 수능, 방학처럼 남은 날짜를 세고 싶은 일정을 추가해 보세요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(events) { event in
                        Button {
                            editorState = .edit(event)
                        } label: {
                            DDayRow(
                                event: event,
                                referenceDate: appViewModel.currentState.date,
                                isPinned: appViewModel.settings.isPinnedDDay(event)
                            )
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                appViewModel.deleteDDay(id: event.id)
                            } label: {
                                Label("삭제", systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                Text("등록된 디데이")
            } footer: {
                Text("고정한 디데이가 오늘 탭과 위젯 한켠에 표시됩니다. 고정한 항목이 없으면 가장 가까운 일정이 자동으로 표시됩니다.")
            }

            Section {
                Button {
                    editorState = .new
                } label: {
                    Label("디데이 추가", systemImage: "plus")
                }
            }
        }
        .navigationTitle("디데이")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") {
                        dismiss()
                    }
                }
            }
        }
        // 기본 교시 시간 시트와 같은 이유로 `isPresented` + 옵셔널 조합은 쓰지 않는다.
        // (시트 내용이 값이 채워지기 전에 한 번 평가돼 첫 탭에서 흰 화면이 뜬다.)
        .sheet(item: $editorState) { state in
            switch state {
            case .new:
                DDayEditorSheet(
                    event: nil,
                    isPinned: appViewModel.settings.dDays.isEmpty,
                    onSave: { event, isPinned in
                        appViewModel.upsertDDay(event, isPinned: isPinned)
                    },
                    onDelete: nil
                )
            case .edit(let event):
                DDayEditorSheet(
                    event: event,
                    isPinned: appViewModel.settings.isPinnedDDay(event),
                    onSave: { updated, isPinned in
                        appViewModel.upsertDDay(updated, isPinned: isPinned)
                    },
                    onDelete: { id in
                        appViewModel.deleteDDay(id: id)
                    }
                )
            }
        }
    }
}

// MARK: - 목록 행

private struct DDayRow: View {
    let event: DDayEvent
    let referenceDate: Date
    let isPinned: Bool

    private var daysRemaining: Int {
        event.daysRemaining(from: referenceDate)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(event.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)

                    if isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.tint)
                    }
                }

                Text(event.targetDateText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(DDayEvent.badgeText(forDaysRemaining: daysRemaining))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    daysRemaining < 0 ? Color(.tertiarySystemFill) : Color.accentColor.opacity(0.15),
                    in: Capsule()
                )
                .foregroundStyle(daysRemaining < 0 ? Color.secondary : Color.accentColor)

            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
}

// MARK: - 추가 / 편집 시트

private struct DDayEditorSheet: View {
    /// nil이면 새 디데이 추가
    let event: DDayEvent?
    let isPinned: Bool
    let onSave: (DDayEvent, Bool) -> Void
    let onDelete: ((DDayEvent.ID) -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var targetDate: Date
    @State private var pinToWidget: Bool
    @State private var showDeleteConfirm = false

    init(
        event: DDayEvent?,
        isPinned: Bool,
        onSave: @escaping (DDayEvent, Bool) -> Void,
        onDelete: ((DDayEvent.ID) -> Void)?
    ) {
        self.event = event
        self.isPinned = isPinned
        self.onSave = onSave
        self.onDelete = onDelete

        self._title = State(initialValue: event?.title ?? "")
        self._targetDate = State(initialValue: event?.targetDate ?? Date())
        self._pinToWidget = State(initialValue: isPinned)
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var previewDays: Int {
        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: Date())
        let target = calendar.startOfDay(for: targetDate)
        return calendar.dateComponents([.day], from: today, to: target).day ?? 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("이름") {
                    TextField("예: 수능, 기말고사, 방학", text: $title)
                }

                Section {
                    DatePicker("날짜", selection: $targetDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)

                    HStack {
                        Text("표시")
                        Spacer()
                        Text(DDayEvent.badgeText(forDaysRemaining: previewDays))
                            .font(.headline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.tint)
                    }
                } header: {
                    Text("목표 날짜")
                } footer: {
                    Text("당일에는 D-DAY, 날짜가 지나면 D+1처럼 지난 일수가 표시됩니다.")
                }

                Section {
                    Toggle("오늘 탭·위젯에 고정", isOn: $pinToWidget)
                } footer: {
                    Text("켜면 이 디데이가 항상 한켠에 표시됩니다. 고정은 하나만 할 수 있습니다.")
                }

                if let event, let onDelete {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("이 디데이 삭제", systemImage: "trash")
                                .foregroundStyle(.red)
                        }
                        .alert("이 디데이를 삭제할까요?", isPresented: $showDeleteConfirm) {
                            Button("삭제", role: .destructive) {
                                onDelete(event.id)
                                dismiss()
                            }
                            Button("취소", role: .cancel) {}
                        }
                    }
                }
            }
            .navigationTitle(event == nil ? "디데이 추가" : "디데이 편집")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        let updated = DDayEvent(
                            id: event?.id ?? UUID(),
                            title: trimmedTitle,
                            targetDate: targetDate
                        )
                        onSave(updated, pinToWidget)
                        dismiss()
                    }
                    .bold()
                    .disabled(trimmedTitle.isEmpty)
                }
            }
        }
    }
}

// MARK: - 오늘 탭 / 설정에서 함께 쓰는 디데이 칩

/// 앱 화면 한켠에 놓이는 작은 디데이 표시. 등록된 것이 없으면 추가 버튼 모양이 된다.
struct DDayChip: View {
    let event: DDayEvent?
    let referenceDate: Date

    var body: some View {
        if let event {
            let days = event.daysRemaining(from: referenceDate)
            HStack(spacing: 6) {
                Text(DDayEvent.badgeText(forDaysRemaining: days))
                    .font(.caption.weight(.heavy))
                    .monospacedDigit()

                Text(event.title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.accentColor.opacity(0.12), in: Capsule())
            .foregroundStyle(Color.accentColor)
        } else {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.caption2.weight(.bold))
                Text("디데이")
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: Capsule())
            .foregroundStyle(.secondary)
        }
    }
}
