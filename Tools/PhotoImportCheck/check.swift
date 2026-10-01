import Foundation

// 앱의 TimetableImageImporter로 각 이미지를 읽어, 같은 이름의 .truth.tsv와 칸 단위로 비교한다.
// run.sh가 앱 소스(Models, TimetableImageImporter)와 함께 컴파일한다.
// 사용: check <image>...

struct Cell: Hashable, Comparable {
    let day: Int
    let period: Int
    static func < (a: Cell, b: Cell) -> Bool { (a.day, a.period) < (b.day, b.period) }
}

func loadTruth(_ path: String) -> [Cell: (subject: String, room: String)] {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [:] }
    var cells: [Cell: (subject: String, room: String)] = [:]
    for line in text.split(separator: "\n") {
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 3, let day = Int(fields[0]), let period = Int(fields[1]) else { continue }
        cells[Cell(day: day, period: period)] = (fields[2], fields.count > 3 ? fields[3] : "")
    }
    return cells
}

func same(_ a: String, _ b: String) -> Bool {
    a.replacingOccurrences(of: " ", with: "") == b.replacingOccurrences(of: " ", with: "")
}

@main
struct Check {
    static func main() async {
        var totals = (subjects: 0, rooms: 0, cells: 0, extra: 0)
        for path in CommandLine.arguments.dropFirst() {
            let name = (path as NSString).lastPathComponent
            let truth = loadTruth((path as NSString).deletingPathExtension + ".truth.tsv")
            var got: [Cell: (subject: String, room: String)] = [:]
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                for entry in try await TimetableImageImporter().recognize(imageData: data).entries {
                    got[Cell(day: entry.weekday.rawValue, period: entry.period)] = (entry.subject, entry.classroom ?? "")
                }
            } catch {
                print("\(name): 오류 — \(error.localizedDescription)")
            }

            let subjects = truth.filter { cell, expected in got[cell].map { same($0.subject, expected.subject) } ?? false }.count
            let rooms = truth.filter { cell, expected in got[cell].map { same($0.room, expected.room) } ?? false }.count
            let extra = got.keys.filter { truth[$0] == nil }.count
            print("\(name): 과목 \(subjects)/\(truth.count)  교실 \(rooms)/\(truth.count)  남는 칸 \(extra)")
            for cell in truth.keys.sorted() {
                let expected = truth[cell]!
                guard let actual = got[cell] else {
                    print("    \(cell.day)/\(cell.period) \(expected.subject) → 없음")
                    continue
                }
                if !same(actual.subject, expected.subject) || !same(actual.room, expected.room) {
                    print("    \(cell.day)/\(cell.period) \(expected.subject)(\(expected.room)) → \(actual.subject)(\(actual.room))")
                }
            }
            totals = (totals.subjects + subjects, totals.rooms + rooms, totals.cells + truth.count, totals.extra + extra)
        }
        print("합계: 과목 \(totals.subjects)/\(totals.cells)  교실 \(totals.rooms)/\(totals.cells)  남는 칸 \(totals.extra)")
    }
}
