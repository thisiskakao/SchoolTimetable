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

    /// 미리보기 JSON이 화면을 다시 그릴 때마다 id·날짜가 바뀌어 보이지 않도록 고정해 둔다.
    private let previewID = UUID()
    private let previewCreatedAt = Date()

    // MARK: - 사진 처리

    func process(_ item: PhotosPickerItem) async {
        isProcessing = true
        errorMessage = nil
        rows = []
        showReview = true
        defer { isProcessing = false }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw TimetableImageImporter.ImportError.unreadableImage
            }
            let recognition = try await importer.recognize(imageData: data)
            rows = recognition.entries.map(ReviewRow.init(entry:))
            recognizedWeekdays = recognition.weekdays
            recognizedPeriods = recognition.periods
            guessedColumns = recognition.guessedColumns
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// 확인 화면을 닫을 때 부른다. 선택을 비워 두어야 같은 사진을 다시 골라도 다시 인식한다.
    func reset() {
        selectedItem = nil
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
