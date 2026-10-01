import PhotosUI
import SwiftUI
import UIKit

// MARK: - 흐름 연결

/// 사진 선택(`PhotosPicker`)과 확인 시트를 화면에 붙인다.
///
/// `PhotosPicker`는 폼의 행이나 툴바 버튼처럼 아무 데나 둘 수 있지만, 시트는 툴바 항목에 달면
/// 뜨지 않는 일이 있어 화면의 루트에 붙인다. 두 군데(설정, 주간)가 같은 흐름을 쓴다.
struct TimetableImageImportFlow: ViewModifier {
    @Bindable var viewModel: TimetableImageImportViewModel
    let appViewModel: AppViewModel

    func body(content: Content) -> some View {
        content
            .onChange(of: viewModel.selectedItem) { _, newItem in
                guard let newItem else { return }
                viewModel.start(newItem)
            }
            .sheet(isPresented: $viewModel.showReview, onDismiss: { viewModel.reset() }) {
                TimetableImageImportReviewView(viewModel: viewModel, appViewModel: appViewModel)
            }
    }
}

extension View {
    func timetableImageImportFlow(
        _ viewModel: TimetableImageImportViewModel,
        appViewModel: AppViewModel
    ) -> some View {
        modifier(TimetableImageImportFlow(viewModel: viewModel, appViewModel: appViewModel))
    }
}

// MARK: - 확인 시트

/// 사진에서 읽은 수업을 요일별로 보여 주고, 고치거나 빼고 나서 시간표에 넣는다.
struct TimetableImageImportReviewView: View {
    @Bindable var viewModel: TimetableImageImportViewModel
    let appViewModel: AppViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var showJSON = false
    @State private var didCopyJSON = false

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isProcessing {
                    processingView
                } else if let error = viewModel.errorMessage {
                    ContentUnavailableView {
                        Label("사진을 읽지 못했어요", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    }
                } else if viewModel.rows.isEmpty {
                    ContentUnavailableView {
                        Label("인식된 수업이 없습니다", systemImage: "questionmark.square.dashed")
                    } description: {
                        Text("요일과 교시가 보이는 시간표 사진인지 확인해 주세요.")
                    }
                } else {
                    reviewForm
                }
            }
            .navigationTitle("사진으로 시간표 등록")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("등록") {
                        _ = viewModel.apply(to: appViewModel)
                    }
                    .disabled(viewModel.isProcessing || viewModel.registrableRowCount == 0)
                }
            }
        }
    }

    private var processingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text("시간표를 읽는 중입니다")
                .font(.headline)
            Text("사진 속 글자를 인식하고 요일·교시 격자를 맞추고 있습니다.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reviewForm: some View {
        Form {
            Section {
                LabeledContent("인식된 수업", value: "\(viewModel.rows.count)개")
                LabeledContent("등록될 수업", value: "\(viewModel.registrableRowCount)개")
                LabeledContent("요일", value: viewModel.recognizedWeekdays.map(\.shortTitle).joined(separator: " "))
                LabeledContent("교시", value: periodsSummary)

                Picker("등록 방식", selection: $viewModel.replacesExistingTimetable) {
                    Text("기존 시간표와 합치기").tag(false)
                    Text("전체 교체").tag(true)
                }
            } header: {
                Text("요약")
            } footer: {
                Text(footerText)
            }

            ForEach(viewModel.weekdaysWithRows) { weekday in
                Section(weekday.title) {
                    ForEach(viewModel.rowIndices(for: weekday), id: \.self) { index in
                        ReviewRowView(row: $viewModel.rows[index])
                    }
                }
            }

            Section {
                DisclosureGroup("등록될 JSON 보기", isExpanded: $showJSON) {
                    Text(jsonText)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        UIPasteboard.general.string = jsonText
                        didCopyJSON = true
                    } label: {
                        Label(didCopyJSON ? "복사했어요" : "JSON 복사", systemImage: didCopyJSON ? "checkmark" : "doc.on.doc")
                    }
                }
            } footer: {
                Text("설정의 \"시간표 JSON 내보내기\"와 같은 형식입니다. 다른 기기에서는 이 JSON을 \"가져오기\"에 붙여 넣으면 됩니다.")
            }
        }
    }

    private var periodsSummary: String {
        guard let first = viewModel.recognizedPeriods.first, let last = viewModel.recognizedPeriods.last else {
            return "-"
        }
        return first == last ? "\(first)교시" : "\(first)~\(last)교시"
    }

    private var footerText: String {
        var lines: [String] = []
        if viewModel.guessedColumns {
            lines.append("요일 머리글을 찾지 못해 글자 위치로 요일을 추정했습니다. 요일이 맞는지 확인해 주세요.")
        }
        lines.append(
            viewModel.replacesExistingTimetable
                ? "기존에 등록한 수업을 모두 지우고 아래 내용만 남깁니다."
                : "같은 요일·교시에 이미 있는 수업만 바꾸고 나머지는 그대로 둡니다."
        )
        lines.append("수업 시각은 설정의 기본 교시 시간을 따릅니다.")
        return lines.joined(separator: " ")
    }

    private var jsonText: String {
        viewModel.jsonPreview(timetableName: appViewModel.timetable.name, settings: appViewModel.settings)
    }
}

// MARK: - 한 줄

private struct ReviewRowView: View {
    @Binding var row: TimetableImageImportViewModel.ReviewRow

    private var style: SubjectColorHelper.SubjectStyle {
        SubjectColorHelper.style(for: row.subject)
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle(isOn: $row.isIncluded) {
                EmptyView()
            }
            .labelsHidden()
            .accessibilityLabel("\(row.period)교시 등록")

            Circle()
                .fill(row.isIncluded ? style.color.gradient : Color(.tertiarySystemFill).gradient)
                .frame(width: 32, height: 32)
                .overlay {
                    Text("\(row.period)")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(row.isIncluded ? .white : .secondary)
                }

            VStack(alignment: .leading, spacing: 4) {
                TextField("과목", text: $row.subject)
                    .font(.body.weight(.semibold))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                TextField("교실 (선택)", text: $row.classroom)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            if row.confidence < 0.5 {
                Image(systemName: "questionmark.circle")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("인식이 불확실함")
            }
        }
        .opacity(row.isIncluded ? 1 : 0.5)
    }
}
