import SwiftUI

/// 특정 교시의 상세 정보를 표시하고 편집/삭제로 연결하는 시트 뷰
struct PeriodDetailView: View {
    let period: ClassPeriod
    let onEdit: (ClassPeriod) -> Void
    let onDelete: (ClassPeriod) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation: Bool = false

    private var weekdayTitle: String {
        SchoolWeekday(rawValue: period.dayOfWeek)?.title ?? "\(period.dayOfWeek)요일"
    }

    private var style: SubjectColorHelper.SubjectStyle {
        SubjectColorHelper.style(for: period.subject)
    }

    var body: some View {
        NavigationStack {
            List {
                // MARK: - 과목 헤더 섹션
                Section {
                    HStack(spacing: 16) {
                        Circle()
                            .fill(style.color.gradient)
                            .frame(width: 56, height: 56)
                            .overlay {
                                Image(systemName: style.symbolName)
                                    .font(.title2.weight(.bold))
                                    .foregroundStyle(.white)
                            }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(period.subject)
                                .font(.title2.weight(.bold))

                            Text("\(weekdayTitle) \(period.period)교시")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                }

                // MARK: - 상세 정보 섹션
                Section("수업 정보") {
                    LabeledContent {
                        Text(period.timeRangeText)
                            .monospacedDigit()
                    } label: {
                        Label("수업 시간", systemImage: "clock")
                    }

                    LabeledContent {
                        Text("\(period.durationMinutes)분")
                    } label: {
                        Label("수업 소요 시간", systemImage: "timer")
                    }

                    if let classroom = period.classroom, !classroom.isEmpty {
                        LabeledContent {
                            Text(classroom)
                        } label: {
                            Label("교실 / 장소", systemImage: "building.2")
                        }
                    } else {
                        LabeledContent {
                            Text("미지정")
                                .foregroundStyle(.tertiary)
                        } label: {
                            Label("교실 / 장소", systemImage: "building.2")
                        }
                    }

                    if let teacher = period.teacher, !teacher.isEmpty {
                        LabeledContent {
                            Text(teacher)
                        } label: {
                            Label("담당 선생님", systemImage: "person")
                        }
                    } else {
                        LabeledContent {
                            Text("미지정")
                                .foregroundStyle(.tertiary)
                        } label: {
                            Label("담당 선생님", systemImage: "person")
                        }
                    }
                }

                // MARK: - 관리 액션 섹션
                Section {
                    Button {
                        dismiss()
                        onEdit(period)
                    } label: {
                        Label("수업 내용 수정하기", systemImage: "pencil")
                    }

                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Label("수업 삭제하기", systemImage: "trash")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("수업 상세")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog(
                "\(period.period)교시 \(period.subject) 수업을 삭제하시겠습니까?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("삭제", role: .destructive) {
                    dismiss()
                    onDelete(period)
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("삭제된 수업은 복구할 수 없습니다.")
            }
        }
    }
}
