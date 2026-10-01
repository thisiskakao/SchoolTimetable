import Foundation
import PhotosUI
import SwiftUI

/// 사진으로 시간표를 등록하는 흐름(사진 선택 → 인식 → 확인·수정 → 등록)의 상태를 든다.
@Observable
@MainActor
final class TimetableImageImportViewModel {

    /// 확인 화면에서 고칠 수 있는 한 줄. 인식 결과에 "등록할지" 여부를 더한 것이다.
    struct ReviewRow: Identifiable, Hashable {
        let id: UUID
        var weekday: SchoolWeekday
        var period: Int
        var subject: String
        var classroom: String
        var confidence: Double
        var isIncluded: Bool = true

        init(entry: TimetableImageImporter.Entry) {
            self.id = entry.id
            self.weekday = entry.weekday
            self.period = entry.period
            self.subject = entry.subject
            self.classroom = entry.classroom ?? ""
            self.confidence = entry.confidence
        }
    }

    var selectedItem: PhotosPickerItem?
    var isProcessing = false
    var showReview = false
    var errorMessage: String?

    var rows: [ReviewRow] = []
    var recognizedWeekdays: [SchoolWeekday] = []
    var recognizedPeriods: [Int] = []
    var guessedColumns = false
    /// true면 기존 수업을 모두 지우고 인식 결과로 바꾼다. false면 같은 요일·교시만 제자리에서 바꾼다.
    var replacesExistingTimetable = false

    private let importer = TimetableImageImporter()

    /// 진행 중인 인식. 시트를 닫거나 다른 사진을 고르면 취소해, 늦게 돌아온 결과가 새 상태를 덮지 않게 한다.
    @ObservationIgnored
    private var processingTask: Task<Void, Never>?

    /// 미리보기 JSON이 화면을 다시 그릴 때마다 id·날짜가 바뀌어 보이지 않도록 고정해 둔다.
    private let previewID = UUID()
    private let previewCreatedAt = Date()

    // MARK: - 사진 처리

    /// 사진이 골라졌을 때 뷰가 부른다. 앞선 인식이 아직 돌고 있으면 취소하고 새로 시작한다.
    func start(_ item: PhotosPickerItem) {
        processingTask?.cancel()
        processingTask = Task { await process(item) }
    }

    /// `@MainActor` 함수는 await마다 다른 작업이 끼어들 수 있다. 시트를 닫고 다른 사진을 고르는 사이에
    /// 이전 인식이 돌아오면 그 결과가 새 화면에 나타나므로, await 뒤마다 취소 여부를 확인한다.
    func process(_ item: PhotosPickerItem) async {
        isProcessing = true
        errorMessage = nil
        rows = []
        showReview = true
        // 취소된 호출(= 뒤에 새 호출이 시작됐거나 시트가 닫힘)은 새 호출의 진행 표시를 끄면 안 된다.
        defer { if !Task.isCancelled { isProcessing = false } }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw TimetableImageImporter.ImportError.unreadableImage
            }
            try Task.checkCancellation()
            // recognize 안의 Task.detached는 취소를 물려받지 않으므로 결과를 받은 뒤 다시 확인한다.
            let recognition = try await importer.recognize(imageData: data)
            try Task.checkCancellation()
            rows = recognition.entries.map(ReviewRow.init(entry:))
            recognizedWeekdays = recognition.weekdays
            recognizedPeriods = recognition.periods
            guessedColumns = recognition.guessedColumns
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// 확인 화면을 닫을 때 부른다. 진행 중인 인식도 함께 버리고, 선택을 비워 두어야 같은 사진을 다시 골라도 다시 인식한다.
    /// 등록 방식도 합치기로 되돌린다. 지난번 "전체 교체"가 남으면 다음 사진이 말없이 기존 시간표를 지운다.
    func reset() {
        replacesExistingTimetable = false
        processingTask?.cancel()
        processingTask = nil
        selectedItem = nil
        isProcessing = false
        rows = []
        errorMessage = nil
        recognizedWeekdays = []
        recognizedPeriods = []
        guessedColumns = false
    }

    // MARK: - 결과 조회

    var includedRowCount: Int {
        rows.filter(\.isIncluded).count
    }

    /// 실제로 등록될 줄 수. 토글이 켜져 있어도 과목을 지운 줄은 등록되지 않으므로 버튼 활성 조건은 이 값을 쓴다.
    var registrableRowCount: Int {
        rows.filter { $0.isIncluded && !$0.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    func rowIndices(for weekday: SchoolWeekday) -> [Int] {
        rows.indices.filter { rows[$0].weekday == weekday }
    }

    var weekdaysWithRows: [SchoolWeekday] {
        SchoolWeekday.allCases.filter { weekday in rows.contains { $0.weekday == weekday } }
    }

    /// 등록할 줄만 `ClassPeriod`로 만든다. 시각은 설정의 기본 교시 시간을 따른다.
    func buildPeriods(settings: AppSettings) -> [ClassPeriod] {
        rows.filter(\.isIncluded).compactMap { row in
            let subject = row.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !subject.isEmpty else { return nil }

            let classroom = row.classroom.trimmingCharacters(in: .whitespacesAndNewlines)
            let (start, end) = Self.periodTime(for: row.period, settings: settings)

            return ClassPeriod(
                id: row.id,
                dayOfWeek: row.weekday.rawValue,
                period: row.period,
                subject: subject,
                teacher: nil,
                classroom: classroom.isEmpty ? nil : classroom,
                startTime: start,
                endTime: end
            )
        }
    }

    /// 등록될 내용을 앱의 백업 JSON과 같은 형식으로 보여 준다. (설정의 "JSON 내보내기"와 같은 인코더 설정)
    func jsonPreview(timetableName: String, settings: AppSettings) -> String {
        let timetable = Timetable(
            id: previewID,
            name: timetableName,
            periods: buildPeriods(settings: settings),
            holidays: [],
            createdAt: previewCreatedAt,
            updatedAt: previewCreatedAt
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        guard let data = try? encoder.encode(timetable), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    // MARK: - 등록

    /// 저장 → 재계산 → 위젯 → 워치 → 알림/Live Activity 순서는 `AppViewModel`이 책임진다.
    func apply(to appViewModel: AppViewModel) -> Int {
        let periods = buildPeriods(settings: appViewModel.settings)
        guard !periods.isEmpty else { return 0 }
        appViewModel.importPeriods(periods, replacingAll: replacesExistingTimetable)
        showReview = false
        return periods.count
    }

    // MARK: - 교시 시각

    /// 기본 교시 시간에 없는 교시(8교시 등)는 마지막 교시 뒤에 같은 간격으로 이어 붙인다.
    static func periodTime(for period: Int, settings: AppSettings) -> (DateComponents, DateComponents) {
        if let known = settings.defaultPeriodTimes.first(where: { $0.period == period }) {
            return (known.startTime, known.endTime)
        }

        if let last = settings.defaultPeriodTimes.max(by: { $0.period < $1.period }) {
            let lastStart = minutes(of: last.startTime)
            let duration = max(minutes(of: last.endTime) - lastStart, 40)
            let start = lastStart + (period - last.period) * (duration + 10)
            return (components(fromMinutes: start), components(fromMinutes: start + duration))
        }

        // 설정 자체가 비어 있으면 편집 화면과 같은 규칙(08:30부터 한 시간 간격, 50분 수업)을 쓴다.
        let start = (8 * 60 + 30) + (period - 1) * 60
        return (components(fromMinutes: start), components(fromMinutes: start + 50))
    }

    private static func minutes(of components: DateComponents) -> Int {
        (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    private static func components(fromMinutes minutes: Int) -> DateComponents {
        let clamped = min(max(minutes, 0), 23 * 60 + 59)
        return .periodTime(hour: clamped / 60, minute: clamped % 60)
    }
}
