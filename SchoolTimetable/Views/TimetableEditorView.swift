import SwiftUI

/// 교시 추가 및 수정을 위한 시트 뷰
struct TimetableEditorView: View {
    @State var viewModel: TimetableEditorViewModel
    let timetable: Timetable
    let settings: AppSettings
    let onSave: (ClassPeriod) -> Void
    let onDelete: ((UUID) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation: Bool = false
    @State private var showConflictAlert: Bool = false
    @State private var conflictingPeriod: ClassPeriod?

    init(
        weekday: SchoolWeekday = .monday,
        period: Int = 1,
        timetable: Timetable,
        settings: AppSettings,
        onSave: @escaping (ClassPeriod) -> Void,
        onDelete: ((UUID) -> Void)? = nil
    ) {
        self._viewModel = State(initialValue: TimetableEditorViewModel(weekday: weekday, period: period, settings: settings))
        self.timetable = timetable
        self.settings = settings
        self.onSave = onSave
        self.onDelete = onDelete
    }

    init(
        editing period: ClassPeriod,
        timetable: Timetable,
        settings: AppSettings,
        onSave: @escaping (ClassPeriod) -> Void,
        onDelete: ((UUID) -> Void)? = nil
    ) {
        self._viewModel = State(initialValue: TimetableEditorViewModel(editing: period))
        self.timetable = timetable
        self.settings = settings
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - 요일 및 교시 선택
                Section("기본 설정") {
                    Picker("요일", selection: $viewModel.selectedWeekday) {
                        ForEach(SchoolWeekday.allCases) { weekday in
                            Text(weekday.title).tag(weekday)
                        }
                    }

                    Picker("교시", selection: $viewModel.periodNumber) {
                        ForEach(1...8, id: \.self) { num in
                            Text("\(num)교시").tag(num)
                        }
                    }
                    .onChange(of: viewModel.periodNumber) { _, _ in
                        viewModel.applyDefaultTime(from: settings)
                    }

                    Button {
                        viewModel.applyDefaultTime(from: settings)
                    } label: {
                        Label("기본 교시 시간으로 맞추기", systemImage: "clock.arrow.2.circlepath")
                            .font(.footnote)
                    }
                }

                // MARK: - 과목 입력 & 프리셋
                Section {
                    TextField("과목명 입력 (필수)", text: $viewModel.subject)
                        .font(.body.weight(.medium))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(viewModel.presetSubjects, id: \.self) { preset in
                                Button {
                                    viewModel.subject = preset
                                } label: {
                                    let style = SubjectColorHelper.style(for: preset)
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(style.color)
                                            .frame(width: 8, height: 8)
                                        Text(preset)
                                    }
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        viewModel.subject == preset
                                            ? style.color.opacity(0.2)
                                            : Color(.secondarySystemFill),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                viewModel.subject == preset ? style.color : Color.clear,
                                                lineWidth: 1.5
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("과목")
                } footer: {
                    if let error = viewModel.validationErrorMessage {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }

                // MARK: - 교실 및 담당 교사
                Section("상세 정보 (선택)") {
                    TextField("교실 / 장소 (예: 2-3반, 과학실)", text: $viewModel.classroom)
                    TextField("담당 선생님 성함", text: $viewModel.teacher)
                }

                // MARK: - 시간 설정
                Section("수업 시간") {
                    DatePicker("시작 시간", selection: $viewModel.startTime, displayedComponents: .hourAndMinute)
                    DatePicker("종료 시간", selection: $viewModel.endTime, displayedComponents: .hourAndMinute)
                }

                // MARK: - 삭제 버튼 (수정 모드 시)
                if viewModel.isEditing, onDelete != nil, viewModel.editingPeriodId != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            HStack {
                                Spacer()
                                Text("수업 삭제")
                                    .foregroundStyle(.red)
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle(viewModel.isEditing ? "수업 편집" : "새 수업 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        handleSave()
                    }
                    .bold()
                }
            }
            .alert("동일한 교시가 이미 있습니다", isPresented: $showConflictAlert) {
                Button("덮어쓰기", role: .destructive) {
                    performSave(overwriting: conflictingPeriod)
                }
                Button("취소", role: .cancel) {
                    conflictingPeriod = nil
                }
            } message: {
                Text("\(viewModel.selectedWeekday.title) \(viewModel.periodNumber)교시에 이미 \(conflictingPeriod?.subject ?? "다른") 수업이 등록되어 있습니다. 덮어쓰시겠습니까?")
            }
            .confirmationDialog(
                "수업을 삭제하시겠습니까?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("삭제", role: .destructive) {
                    if let periodId = viewModel.editingPeriodId {
                        onDelete?(periodId)
                        dismiss()
                    }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("삭제된 수업은 복구할 수 없습니다.")
            }
        }
    }

    private func handleSave() {
        guard viewModel.validate() else {
            return
        }

        // 편집 중에 교시 번호를 바꿔 다른 수업과 겹치는 경우도 검사해야 한다.
        if let conflict = viewModel.conflictingPeriod(in: timetable) {
            conflictingPeriod = conflict
            showConflictAlert = true
        } else {
            performSave()
        }
    }

    private func performSave(overwriting existing: ClassPeriod? = nil) {
        let period = viewModel.buildPeriod(overwriting: existing)
        onSave(period)
        dismiss()
    }
}
