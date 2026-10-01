import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UIKit
import Vision

/// 시간표 사진을 읽어 요일·교시별 수업 목록으로 바꾸는 서비스.
///
/// 흐름: 기기 내 Vision OCR로 글자 조각과 위치를 얻는다 → 요일 머리글("월 화 수 목 금")로 열을,
/// 왼쪽의 교시 라벨("1", "1교시", "08:40")로 행을 잡아 격자를 복원한다 → 칸마다 과목과 교실을 뽑는다.
/// 네트워크는 쓰지 않으며, 결과는 화면에서 한 번 확인·수정한 뒤에 시간표에 들어간다.
struct TimetableImageImporter: Sendable {

    /// OCR로 읽은 글자 한 조각(단어 단위). 좌표는 왼쪽 위가 원점인 0...1 정규화 값이다.
    struct Token: Sendable {
        var text: String
        var box: CGRect
        var confidence: Double

        var midX: CGFloat { box.midX }
        var midY: CGFloat { box.midY }
    }

    /// 격자에서 읽어 낸 수업 하나.
    struct Entry: Identifiable, Hashable, Sendable {
        var id = UUID()
        var weekday: SchoolWeekday
        var period: Int
        var subject: String
        var classroom: String?
        /// 칸을 이룬 글자들의 평균 인식 신뢰도(0...1)
        var confidence: Double
    }

    struct Recognition: Sendable {
        var entries: [Entry]
        var weekdays: [SchoolWeekday]
        var periods: [Int]
        /// 머리글 없이 열 위치를 추정했으면 true. 화면에서 요일이 맞는지 한 번 더 보라고 알린다.
        var guessedColumns: Bool
    }

    enum ImportError: LocalizedError {
        case unreadableImage
        case noText
        case noGrid

        var errorDescription: String? {
            switch self {
            case .unreadableImage:
                "사진을 열 수 없습니다. 다른 사진을 골라 주세요."
            case .noText:
                "사진에서 글자를 찾지 못했습니다. 시간표가 크고 또렷하게 나온 사진을 써 주세요."
            case .noGrid:
                "요일과 교시 격자를 찾지 못했습니다. 월~금 요일과 교시 번호가 함께 보이도록 찍어 주세요."
            }
        }
    }

    // MARK: - 진입점

    func recognize(imageData: Data) async throws -> Recognition {
        let tokens = try await Self.recognizeTokens(in: imageData)
        guard !tokens.isEmpty else { throw ImportError.noText }
        return try Self.reconstructGrid(from: tokens)
    }

    // MARK: - OCR

    /// Vision은 한 줄에 놓인 여러 칸("수학 영어 물리학")을 하나의 관측으로 묶어 돌려주기도 한다.
    /// 그대로 쓰면 칸 구분이 사라지므로 단어 단위로 쪼개고, 단어마다 자기 위치를 다시 구한다.
    private static func recognizeTokens(in data: Data) async throws -> [Token] {
        try await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: data), let original = image.cgImage else {
                throw ImportError.unreadableImage
            }
            var cgImage = original
            var orientation = cgOrientation(from: image.imageOrientation)
            if let flat = straightenedDocument(in: original, orientation: orientation) {
                cgImage = flat
                orientation = .up
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ko-KR", "en-US"]
            // 언어 보정은 "2-3"이나 "물리학I" 같은 짧은 표기를 엉뚱한 단어로 바꿔 놓는 일이 있다.
            request.usesLanguageCorrection = false

            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            try handler.perform([request])

            var tokens: [Token] = []
            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let string = candidate.string
                let confidence = Double(candidate.confidence)

                for range in string.ranges(of: #/\S+/#) {
                    let word = String(string[range])
                    let box = (try? candidate.boundingBox(for: range))?.boundingBox ?? observation.boundingBox
                    tokens.append(Token(text: word, box: flippedToTopLeft(box), confidence: confidence))
                }
            }
            // 좌표는 방향을 바로잡은 이미지 기준이므로, 옆으로 누운 사진이면 가로·세로를 바꿔 비율을 잡는다.
            let sideways = [.left, .right, .leftMirrored, .rightMirrored].contains(orientation)
            let (width, height) = sideways ? (cgImage.height, cgImage.width) : (cgImage.width, cgImage.height)
            return deskewed(tokens, aspect: CGFloat(height) / CGFloat(max(width, 1)))
        }.value
    }

    /// 표만 잘라 찍어 종이 테두리가 없는 사진은 원근 보정이 못 잡고, 몇 도만 기울어도 오른쪽 칸이 이웃 행으로 넘어간다.
    /// 글자 중심들이 가로줄로 가장 잘 늘어서는 각도(±6°)를 찾아 그만큼 좌표를 되돌린다. 곧은 이미지는 0°가 이긴다.
    /// `aspect`는 이미지의 세로/가로 비. 정규화 좌표는 가로·세로 단위가 달라 그대로 돌리면 찌그러진다.
    private static func deskewed(_ tokens: [Token], aspect: CGFloat) -> [Token] {
        guard tokens.count >= 6 else { return tokens }
        let center = CGPoint(x: 0.5, y: 0.5 * aspect)
        let points = tokens.map { CGPoint(x: $0.midX - center.x, y: $0.midY * aspect - center.y) }
        let tolerances = tokens.map { $0.box.height * aspect * 0.25 }

        // 같은 줄(글자 높이의 1/4 안)에 놓이는 토큰 쌍의 수
        func alignedPairs(_ angle: CGFloat) -> Int {
            let ys = points.map { $0.y * cos(angle) - $0.x * sin(angle) }
            var count = 0
            for i in ys.indices {
                for j in ys.indices where j != i && abs(ys[i] - ys[j]) < tolerances[i] {
                    count += 1
                }
            }
            return count
        }

        var bestAngle: CGFloat = 0
        var bestScore = alignedPairs(0)
        for degrees in stride(from: -6.0, through: 6.0, by: 0.25) where degrees != 0 {
            let angle = CGFloat(degrees) * .pi / 180
            let score = alignedPairs(angle)
            if score > bestScore {
                bestScore = score
                bestAngle = angle
            }
        }
        guard bestAngle != 0 else { return tokens }

        return zip(tokens, points).map { token, point in
            let x = point.x * cos(bestAngle) + point.y * sin(bestAngle) + center.x
            let y = (point.y * cos(bestAngle) - point.x * sin(bestAngle) + center.y) / aspect
            var rotated = token
            rotated.box.origin = CGPoint(x: x - token.box.width / 2, y: y - token.box.height / 2)
            return rotated
        }
    }

    /// 책상 위 종이를 비스듬히 찍은 사진은 줄이 기울어 "같은 행 = 같은 y"가 깨진다. 종이 네 귀퉁이를 찾아
    /// 원근을 펴 준다. 화면 캡처처럼 흰 바탕이 이미지를 채우면 귀퉁이가 가장자리에 붙은 엉뚱한 사각형이
    /// 나오므로, 네 귀퉁이가 모두 가장자리 안쪽에 있고 종이가 충분히 클 때만 편다.
    private static func straightenedDocument(in cgImage: CGImage, orientation: CGImagePropertyOrientation) -> CGImage? {
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:]).perform([request])
        guard let page = request.results?.first, page.confidence > 0.5 else { return nil }

        let corners = [page.topLeft, page.topRight, page.bottomRight, page.bottomLeft]
        let inset: CGFloat = 0.02
        guard corners.allSatisfy({ (inset...(1 - inset)).contains($0.x) && (inset...(1 - inset)).contains($0.y) }) else {
            return nil
        }
        // 신발끈 공식으로 사각형 넓이(정규화 좌표)를 구한다. 작은 조각(표 안의 칸 하나 등)은 펴지 않는다.
        let area = abs(zip(corners, corners.dropFirst() + [corners[0]])
            .map { $0.x * $1.y - $1.x * $0.y }
            .reduce(0, +)) / 2
        guard area >= 0.2 else { return nil }

        let upright = CIImage(cgImage: cgImage).oriented(orientation)
        let size = upright.extent.size
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }

        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = upright
        filter.topLeft = point(page.topLeft)
        filter.topRight = point(page.topRight)
        filter.bottomRight = point(page.bottomRight)
        filter.bottomLeft = point(page.bottomLeft)
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }

    /// Vision의 좌표계는 왼쪽 아래가 원점이다. 격자 계산은 "위에서 아래로"가 자연스러우므로 뒤집는다.
    private static func flippedToTopLeft(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    private static func cgOrientation(from orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }

    // MARK: - 격자 복원

    private struct Column {
        var weekday: SchoolWeekday
        var x: CGFloat
    }

    private struct Row {
        var period: Int
        var y: CGFloat
    }

    private struct CellKey: Hashable {
        var weekday: SchoolWeekday
        var period: Int
    }

    static func reconstructGrid(from rawTokens: [Token]) throws -> Recognition {
        let tokens = rawTokens.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        let (columns, headerY, headerLineY) = detectColumns(in: tokens)
        guard let firstColumn = columns.first else { throw ImportError.noGrid }

        let columnSpacing = typicalSpacing(of: columns.map(\.x), fallback: 0.16)
        let leftLimit = firstColumn.x - columnSpacing * 0.5

        let rows = detectRows(in: tokens, leftLimit: leftLimit, headerY: headerY)
        guard !rows.isEmpty else { throw ImportError.noGrid }
        let rowSpacing = typicalSpacing(of: rows.map(\.y), fallback: 0.1)

        // 머리글로 채택되지 못한 요일 글자 줄은 첫 행보다 위에 있을 때만 머리글로 본다.
        // 본문 행에 "수 학"·"화 학"이 나란히 있으면 그 줄도 요일 글자가 모인 줄이 되는데, 그 행을 버리면 안 된다.
        let firstRowY = rows.map(\.y).min() ?? 0
        let bandY: CGFloat? = headerY ?? headerLineY.flatMap { y in
            y < firstRowY - rowSpacing * 0.5 ? y : nil
        }

        // 본문 토큰을 가장 가까운 열·행에 붙인다. 머리글 줄, 교시 라벨 열, 안내 문구는 뺀다.
        // 요일 한 글자("수", "화")는 위치로만 거른다. 글자 사이를 띄운 칸("수 학")의 "수"까지 버리면 안 된다.
        var cells: [CellKey: [Token]] = [:]
        for token in tokens {
            if isNoise(token.text) { continue }
            if token.midX < leftLimit { continue }
            if let bandY, abs(token.midY - bandY) < rowSpacing * 0.4 { continue }
            if periodNumber(from: token.text) != nil { continue }

            guard
                let column = nearest(columns, to: token.midX, key: \.x, tolerance: columnSpacing * 0.55),
                let row = nearest(rows, to: token.midY, key: \.y, tolerance: rowSpacing * 0.55)
            else { continue }

            cells[CellKey(weekday: column.weekday, period: row.period), default: []].append(token)
        }

        var entries: [Entry] = []
        for (key, cellTokens) in cells {
            guard let parsed = parseCell(cellTokens) else { continue }
            entries.append(
                Entry(
                    weekday: key.weekday,
                    period: key.period,
                    subject: parsed.subject,
                    classroom: parsed.classroom,
                    confidence: parsed.confidence
                )
            )
        }
        entries.sort {
            if $0.weekday.rawValue == $1.weekday.rawValue {
                return $0.period < $1.period
            }
            return $0.weekday.rawValue < $1.weekday.rawValue
        }

        guard !entries.isEmpty else { throw ImportError.noGrid }

        return Recognition(
            entries: entries,
            weekdays: columns.map(\.weekday),
            periods: rows.map(\.period).sorted(),
            guessedColumns: headerY == nil
        )
    }

    // MARK: 열(요일)

    /// 요일 머리글이 같은 줄에 3개 이상, 왼쪽→오른쪽이 월→금 순서로 놓여 있으면 그 x 위치를 열로 쓴다.
    /// 머리글을 못 찾으면 본문 글자의 x 분포를 뭉쳐 열을 추정한다.
    ///
    /// 돌려주는 값: (열, 머리글로 채택한 줄의 y, 요일 글자가 둘 이상 모인 줄의 y). 세 번째 값은 머리글로
    /// 채택되지 못한 줄(요일이 두 개만 읽힌 경우 등)이라도 본문에서 빼기 위한 것이다.
    private static func detectColumns(in tokens: [Token]) -> ([Column], CGFloat?, CGFloat?) {
        let labeled: [(weekday: SchoolWeekday, token: Token)] = tokens.compactMap { token in
            guard let day = weekday(from: token.text) else { return nil }
            return (weekday: day, token: token)
        }

        // 같은 줄(y가 글자 높이의 1.5배 안)에 놓인 요일이 가장 많은 묶음을 머리글 후보로 삼는다.
        let sortedByY = labeled.sorted { $0.token.midY < $1.token.midY }
        var best: [(weekday: SchoolWeekday, token: Token)] = []
        var current: [(weekday: SchoolWeekday, token: Token)] = []
        for item in sortedByY {
            if let last = current.last,
               item.token.midY - last.token.midY > max(item.token.box.height, last.token.box.height) * 1.5 {
                if current.count > best.count { best = current }
                current = []
            }
            current.append(item)
        }
        if current.count > best.count { best = current }

        var seen = Set<SchoolWeekday>()
        var columns: [Column] = []
        for item in best.sorted(by: { $0.token.midX < $1.token.midX }) where !seen.contains(item.weekday) {
            seen.insert(item.weekday)
            columns.append(Column(weekday: item.weekday, x: item.token.midX))
        }

        let weekdayOrder = columns.map { $0.weekday.rawValue }
        let orderedLikeAWeek = weekdayOrder == weekdayOrder.sorted()
        // 같은 요일이 두 번("수 학"이 두 칸) 있는 줄은 머리글 후보가 아니다. 서로 다른 요일이 둘 이상이어야 한다.
        let bestLineY: CGFloat? = columns.count >= 2
            ? best.map { $0.token.midY }.reduce(0, +) / CGFloat(best.count)
            : nil

        if columns.count >= 3, orderedLikeAWeek, let bestLineY {
            return (fillMissingWeekdays(columns), bestLineY, bestLineY)
        }

        return (guessColumns(in: tokens), nil, bestLineY)
    }

    /// "화"를 못 읽었더라도 "월"과 "수" 사이에 있어야 하므로 위치를 채워 넣는다.
    private static func fillMissingWeekdays(_ found: [Column]) -> [Column] {
        guard let first = found.first, let last = found.last, first.weekday != last.weekday else { return found }
        let unit = (last.x - first.x) / CGFloat(last.weekday.rawValue - first.weekday.rawValue)
        guard unit > 0.02 else { return found }

        var columns = found
        for day in SchoolWeekday.allCases where !found.contains(where: { $0.weekday == day }) {
            let x = first.x + unit * CGFloat(day.rawValue - first.weekday.rawValue)
            if x >= 0, x <= 1 {
                columns.append(Column(weekday: day, x: x))
            }
        }
        return columns.sorted { $0.x < $1.x }
    }

    /// 머리글이 없을 때: 교시 라벨과 안내 문구를 뺀 글자를 x로 뭉쳐 가장 큰 다섯 묶음을 월~금으로 본다.
    private static func guessColumns(in tokens: [Token]) -> [Column] {
        // 과목이 될 수 없는(글자가 없는) 토큰은 열 후보에서 뺀다. "1." 같은 교시 라벨 열이 월요일이 되면 안 된다.
        let body = tokens.filter {
            periodNumber(from: $0.text) == nil && !isTimeLabel($0.text) && !isNoise($0.text)
                && $0.text.rangeOfCharacter(from: .letters) != nil
        }
        let clusters = clusterCenters(body.map(\.midX), minimumGap: 0.06)
        guard !clusters.isEmpty else { return [] }

        let kept = clusters
            .sorted { $0.count > $1.count }
            .prefix(SchoolWeekday.allCases.count)
            .sorted { $0.center < $1.center }

        return zip(SchoolWeekday.allCases, kept).map { Column(weekday: $0, x: $1.center) }
    }

    // MARK: 행(교시)

    /// 첫 열 왼쪽에 있는 "1", "1교시" 라벨의 y를 행으로 쓴다. 번호가 없고 시각("08:40")만 있으면
    /// 위에서부터 1교시로 세고, 그것도 없으면 본문 글줄을 y로 뭉쳐 위에서부터 번호를 매긴다.
    private static func detectRows(in tokens: [Token], leftLimit: CGFloat, headerY: CGFloat?) -> [Row] {
        let labelTokens = tokens.filter { token in
            guard token.midX < leftLimit else { return false }
            if let headerY { return token.midY > headerY }
            return true
        }
        // 라벨은 줄 단위로 읽는다. 흐린 사진에서 "08:40"은 콜론이 빠진 "08 40"으로 읽히는데,
        // 토큰 하나씩 보면 "08"이 8교시가 된다.
        let labels = textLines(labelTokens).map { line in
            (
                text: line.map(\.text).joined(separator: " "),
                first: line[0].text,
                y: line.map(\.midY).reduce(0, +) / CGFloat(line.count),
                height: line.map(\.box.height).max() ?? 0
            )
        }

        var seen = Set<Int>()
        var rows: [Row] = []
        for label in labels {
            // "1교시 08:40"처럼 번호 뒤에 시각이 붙은 줄은 앞 토큰으로 번호를 읽는다.
            let period = periodNumber(from: label.text)
                ?? (label.first.hasSuffix("교시") ? periodNumber(from: label.first) : nil)
            guard let period, !seen.contains(period) else { continue }
            seen.insert(period)
            rows.append(Row(period: period, y: label.y))
        }
        if rows.count >= 2 { return fillMissingPeriods(rows, headerY: headerY) }

        let body = tokens.filter { token in
            guard token.midX >= leftLimit, !isWeekdayLabel(token.text), !isNoise(token.text) else { return false }
            if let headerY { return token.midY > headerY }
            return true
        }

        // "08:40 ~ 09:30"처럼 시작·끝 시각이 함께 적힌 라벨은 토큰 두 개가 되므로 줄(y)로 먼저 묶는다.
        // 시각은 있지만 수업 칸이 없는 줄(점심시간)은 교시로 세지 않는다.
        let times = labels.filter { isTimeLabel($0.text) }
        if times.count >= 2 {
            let timeLineHeight = median(times.map(\.height))
            let timeRows = clusterCenters(times.map(\.y), minimumGap: max(0.035, timeLineHeight * 1.8))
            let spacing = typicalSpacing(of: timeRows.map(\.center), fallback: 0.1)
            // 본문 토큰마다 가장 가까운 시각 줄 하나에만 붙인다. 창을 이웃 줄까지 넓히면 점심 줄이
            // 4교시 칸의 글자를 빌려 "수업 있음"으로 살아남는다.
            var rowText = [String](repeating: "", count: timeRows.count)
            for token in body {
                guard let index = timeRows.indices.min(by: {
                    abs(timeRows[$0].center - token.midY) < abs(timeRows[$1].center - token.midY)
                }), abs(timeRows[index].center - token.midY) <= spacing * 0.55 else { continue }
                rowText[index] += token.text
            }
            // 글자 사이를 띄운 "점 심 시 간"은 한 글자씩 읽혀 잡음 거르기를 빠져나오므로 줄 전체로 본다.
            let hasBody = rowText.map { text in
                !text.isEmpty && !["점심", "중식", "석식"].contains { text.contains($0) }
            }
            let withBody = timeRows.indices.filter { hasBody[$0] }.map { timeRows[$0] }
            let candidates = withBody.count >= 2 ? withBody : timeRows
            if candidates.count >= 2 {
                var ys = candidates.prefix(12).map(\.center)
                // 첫 시각 라벨을 못 읽으면(흐린 사진) 위에서부터 센 교시가 모두 하나씩 밀린다. 머리글과 첫 줄 사이에
                // 행이 들어갈 자리가 있고 거기 수업 글자가 있으면 그 줄을 1교시로 넣는다.
                let unit = ys[1] - ys[0]
                let missingFirst = ys[0] - unit
                if let headerY, missingFirst > headerY + unit * 0.5,
                   body.contains(where: { abs($0.midY - missingFirst) <= unit * 0.55 }) {
                    ys.insert(missingFirst, at: 0)
                }
                return ys.enumerated().map { Row(period: $0.offset + 1, y: $0.element) }
            }
        }

        // 라벨이 전혀 없으면 본문 글줄을 y로 뭉친다. 한 칸의 과목 줄과 교실 줄(글자 높이의 1.2~1.5배 간격)은
        // 한 행으로 묶이고, 행과 행(보통 3배 이상)은 갈라지도록 간격을 글자 높이에 비례시킨다.
        guard !body.isEmpty else { return [] }
        let lineHeight = median(body.map(\.box.height))
        let clusters = clusterCenters(body.map(\.midY), minimumGap: max(0.035, lineHeight * 1.8))
        return clusters.prefix(12).enumerated().map { Row(period: $0.offset + 1, y: $0.element.center) }
    }

    /// OCR은 한 글자짜리 라벨("4")을 곧잘 놓치거나 옆 칸 글자에 붙여 읽는다("1자율"). 읽힌 앞뒤 교시 사이의
    /// 빈 번호는 간격을 나눠 채운다. 1교시 쪽이 빠졌으면 머리글 아래에 행이 들어갈 자리가 있을 때만 채운다.
    /// 번호 순서와 위아래 순서가 어긋나면(오인식) 채우지 않는다.
    private static func fillMissingPeriods(_ found: [Row], headerY: CGFloat?) -> [Row] {
        let sorted = found.sorted { $0.period < $1.period }
        guard zip(sorted, sorted.dropFirst()).allSatisfy({ $0.y < $1.y }) else { return found }

        var rows: [Row] = []
        let first = sorted[0]
        let unit = (sorted[1].y - first.y) / CGFloat(sorted[1].period - first.period)
        if let headerY {
            for period in (1..<first.period).reversed() {
                let y = first.y - unit * CGFloat(first.period - period)
                guard y > headerY + unit * 0.5 else { break }
                rows.append(Row(period: period, y: y))
            }
        }
        for (upper, lower) in zip(sorted, sorted.dropFirst()) {
            rows.append(upper)
            let step = (lower.y - upper.y) / CGFloat(lower.period - upper.period)
            for period in (upper.period + 1)..<lower.period {
                rows.append(Row(period: period, y: upper.y + step * CGFloat(period - upper.period)))
            }
        }
        rows.append(sorted[sorted.count - 1])
        return rows
    }

    // MARK: 칸

    private struct ParsedCell {
        var subject: String
        var classroom: String?
        var confidence: Double
    }

    /// 칸 안의 단어를 읽는 순서(위→아래, 왼쪽→오른쪽)로 늘어놓고, 교실처럼 보이는 단어 앞까지를 과목으로 본다.
    private static func parseCell(_ tokens: [Token]) -> ParsedCell? {
        // 맨 앞의 교실 표기는 이 칸 것이 아니라 기울어진 사진에서 윗 칸의 교실 줄이 넘어온 것이다("3-1 정법").
        let words = Array(textLines(tokens).flatMap { $0.map(\.text) }.drop(while: looksLikeRoom))
        guard !words.isEmpty else { return nil }

        let roomIndex = words.indices.first { index in index > 0 && looksLikeRoom(words[index]) }
        let subjectWords = Array(words[..<(roomIndex ?? words.endIndex)])
        let roomWords = roomIndex.map { Array(words[$0...]) } ?? []

        // 띄어쓰기는 남긴다. 아는 과목은 subjectKey가 공백을 무시해 맞춰 주고, 모르는 과목("음악 연주")은 읽은 대로 둔다.
        let subject = canonicalSubject(from: subjectWords.joined(separator: " "))
        guard !subject.isEmpty, subject.rangeOfCharacter(from: .letters) != nil else { return nil }

        let classroom = roomWords.joined(separator: " ")
            .replacing(#/[~–—]/#, with: "-")
            .trimmingCharacters(in: .whitespaces)
        let averageConfidence = tokens.map(\.confidence).reduce(0, +) / Double(tokens.count)

        return ParsedCell(subject: subject, classroom: classroom.isEmpty ? nil : classroom, confidence: averageConfidence)
    }

    /// 토큰을 글줄로 묶는다(위→아래). 줄 안은 왼쪽→오른쪽.
    private static func textLines(_ tokens: [Token]) -> [[Token]] {
        var lines: [[Token]] = []
        for token in tokens.sorted(by: { $0.midY < $1.midY }) {
            if let last = lines.last?.last,
               abs(token.midY - last.midY) < max(token.box.height, last.box.height) * 0.6 {
                lines[lines.count - 1].append(token)
            } else {
                lines.append([token])
            }
        }
        return lines.map { $0.sorted { $0.midX < $1.midX } }
    }

    // MARK: - 글자 분류

    private static let weekdayNames: [String: SchoolWeekday] = [
        "월": .monday, "화": .tuesday, "수": .wednesday, "목": .thursday, "금": .friday,
        "mon": .monday, "tue": .tuesday, "wed": .wednesday, "thu": .thursday, "fri": .friday,
    ]

    static func weekday(from text: String) -> SchoolWeekday? {
        var key = text.lowercased()
        key.removeAll { !$0.isLetter }
        if key.hasSuffix("요일") { key.removeLast(2) }
        if key.count > 3, let prefix = weekdayNames.keys.first(where: { key.hasPrefix($0) && $0.count == 3 }) {
            key = prefix
        }
        return weekdayNames[key]
    }

    static func isWeekdayLabel(_ text: String) -> Bool {
        weekday(from: text) != nil
    }

    /// "1", "1교시", "(1)", "1." → 1. 12교시까지만 교시 번호로 본다.
    static func periodNumber(from text: String) -> Int? {
        guard let match = text.wholeMatch(of: #/[\(\[]?\s*(\d{1,2})\s*(교시)?\s*[\)\]\.]?/#),
              let number = Int(match.1), (1...12).contains(number) else { return nil }
        return number
    }

    /// "08:40", "8.40", 흐린 사진에서 콜론이 빠진 "08 40"·"0840"
    static func isTimeLabel(_ text: String) -> Bool {
        text.firstMatch(of: #/\d{1,2}\s?[:.;]\s?\d{2}|\d{1,2}\s\d{2}|\d{3,4}/#) != nil
    }

    private static let noiseWords: Set<String> = [
        "교시", "시간", "요일", "구분", "시간표", "학년", "반", "점심", "점심시간", "중식", "석식",
        "쉬는시간", "휴식", "조회", "종례", "방과후", "-", "~", "·", "•", "|", "/",
    ]

    static func isNoise(_ text: String) -> Bool {
        var key = text
        key.removeAll { $0.isWhitespace }
        if key.isEmpty { return true }
        if noiseWords.contains(key) { return true }
        if key.hasPrefix("점심") || key.hasPrefix("쉬는") { return true }
        return key.rangeOfCharacter(from: .alphanumerics) == nil
    }

    /// "2-3", "301", "과학실", "체육관", "1학년3반"처럼 장소로 읽히는 단어. 흐린 사진에선 대시가 "~"로 읽힌다.
    static func looksLikeRoom(_ text: String) -> Bool {
        if text.wholeMatch(of: #/\d{1,2}[-~–—]\d{1,2}(반|교실)?/#) != nil { return true }
        if text.wholeMatch(of: #/[A-Za-z]?\d{3,4}(호)?/#) != nil { return true }
        if text.wholeMatch(of: #/\d학년\d반/#) != nil { return true }
        return ["실", "관", "장", "교실", "강당", "호"].contains { text.hasSuffix($0) } && text.count >= 2
    }

    /// 앱이 색과 아이콘을 알고 있는 표기(`SubjectColorHelper`)로 맞춘다. 모르는 과목은 읽은 그대로 둔다.
    static let knownSubjects: [String] = [
        "국어", "문학", "독서", "언어와매체", "화법과작문",
        "수학", "수학 I", "수학 II", "미적분", "확률과통계", "기하",
        "영어", "영어 I", "영어 II", "영어회화", "영어독해",
        "한국사", "역사", "세계사", "동아시아사",
        "통합사회", "사회", "윤리와사상", "생활과윤리", "정치와법", "경제", "사회문화",
        "통합과학", "과학", "물리학", "물리학 I", "물리학 II",
        "화학", "화학 I", "화학 II",
        "생명과학", "생명과학 I", "생명과학 II",
        "지구과학", "지구과학 I", "지구과학 II",
        "체육", "운동과 건강", "스포츠",
        "음악", "미술", "정보", "인공지능", "프로그래밍",
        "기술가정", "기술", "가정",
        "일본어", "중국어", "독일어", "프랑스어", "스페인어", "한문",
        "진로", "진로와 직업", "자율", "동아리", "봉사", "창체", "학급회의",
        "보건", "환경", "철학", "심리학", "논술",
    ]

    private static let knownSubjectsByKey: [String: String] = {
        var table: [String: String] = [:]
        for subject in knownSubjects {
            table[subjectKey(subject)] = subject
        }
        return table
    }()

    static func canonicalSubject(from text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        // OCR은 과목 끝의 로마 숫자 I를 "|", "!", "l", "1"로 읽는다("화II" → "화|I"·"화11", "심영I" → "심영l").
        // 줄임말 과목은 아래 목록에 없으므로 목록과 상관없이 한글 바로 뒤의 그런 글자 줄을 I로 되돌린다.
        if let match = trimmed.wholeMatch(of: #/(.*\p{Script=Hangul})\s*([|!lIiⅠ1]{1,3})/#) {
            trimmed = String(match.1) + String(repeating: "I", count: match.2.count)
        }
        return knownSubjectsByKey[subjectKey(trimmed)] ?? trimmed
    }

    /// 띄어쓰기와 로마 숫자 표기 차이("물리학1", "물리학Ⅰ", "물리학 I")를 무시하고 비교하기 위한 키
    private static func subjectKey(_ text: String) -> String {
        var key = text
        key.removeAll { $0.isWhitespace }
        key = key
            .replacingOccurrences(of: "Ⅱ", with: "II")
            .replacingOccurrences(of: "Ⅰ", with: "I")
            .replacingOccurrences(of: "ll", with: "II")
            .replacingOccurrences(of: "l", with: "I")
        if let match = key.wholeMatch(of: #/(.+?)([12])/#) {
            key = String(match.1) + (match.2 == "1" ? "I" : "II")
        }
        return key.lowercased()
    }

    // MARK: - 기하 보조

    private struct Cluster {
        var center: CGFloat
        var count: Int
    }

    /// 1차원 값들을 정렬해, 이웃과의 간격이 `minimumGap`보다 벌어지는 곳에서 끊어 묶는다.
    private static func clusterCenters(_ values: [CGFloat], minimumGap: CGFloat) -> [Cluster] {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return [] }

        var clusters: [[CGFloat]] = [[sorted[0]]]
        for value in sorted.dropFirst() {
            if let last = clusters[clusters.count - 1].last, value - last > minimumGap {
                clusters.append([value])
            } else {
                clusters[clusters.count - 1].append(value)
            }
        }
        return clusters.map { Cluster(center: $0.reduce(0, +) / CGFloat($0.count), count: $0.count) }
    }

    private static func median(_ values: [CGFloat]) -> CGFloat {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[sorted.count / 2]
    }

    private static func typicalSpacing(of positions: [CGFloat], fallback: CGFloat) -> CGFloat {
        let sorted = positions.sorted()
        guard sorted.count >= 2 else { return fallback }
        let gaps = zip(sorted.dropFirst(), sorted).map { $0 - $1 }.filter { $0 > 0.005 }
        guard !gaps.isEmpty else { return fallback }
        return gaps.sorted()[gaps.count / 2]
    }

    private static func nearest<T>(
        _ items: [T],
        to value: CGFloat,
        key: KeyPath<T, CGFloat>,
        tolerance: CGFloat
    ) -> T? {
        guard let best = items.min(by: { abs($0[keyPath: key] - value) < abs($1[keyPath: key] - value) }) else {
            return nil
        }
        return abs(best[keyPath: key] - value) <= tolerance ? best : nil
    }
}
