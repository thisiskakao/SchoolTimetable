import AppKit
import CoreImage
import UniformTypeIdentifiers

// 사진 등록 점검용 시험 이미지를 그린다. 내용은 저장소의 내시간표.json(실제 사용자 시간표) 그대로이고,
// 이미지마다 같은 이름의 .truth.tsv(요일 rawValue, 교시, 과목, 교실)에 정답을 적는다.
// 사용: render <내시간표.json> <weekly-grid.png> <출력 폴더>

struct Period: Decodable { let dayOfWeek: Int; let period: Int; let subject: String; let classroom: String? }
struct Table: Decodable { let periods: [Period] }

let arguments = CommandLine.arguments
let table = try JSONDecoder().decode(Table.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
let outputDirectory = arguments[3]

enum Label { case number, koreanNumber, time, none }

struct Spec {
    var header = true
    var longWeekdays = false          // "월요일"
    var label = Label.number
    var lunchRow = false              // 4·5교시 사이 "점 심 시 간" 줄
    var roomLine = true               // 교실을 둘째 줄에
    var spaced = false                // "수 학"
    var subjects: ((Int, Int) -> String)? = nil
}

let times = ["08:40 ~ 09:30", "09:40 ~ 10:30", "10:40 ~ 11:30", "11:40 ~ 12:30", "13:30 ~ 14:20", "14:30 ~ 15:20", "15:30 ~ 16:20"]
let weekdays = ["월", "화", "수", "목", "금"]
let commonSubjects = ["수학", "영어", "국어", "물리학", "화학", "한국사", "체육", "음악", "미술", "정보"]

/// 칸에 그릴 (과목, 교실). 공강은 빈칸.
func cell(_ spec: Spec, day: Int, period: Int) -> (subject: String, room: String) {
    let source = table.periods.first { $0.dayOfWeek == day + 2 && $0.period == period }
    var subject = spec.subjects?(day, period) ?? source?.subject ?? ""
    if subject == "공강" { subject = "" }
    return (subject, spec.roomLine && !subject.isEmpty ? source?.classroom ?? "" : "")
}

func truth(_ spec: Spec) -> String {
    var lines = ""
    for period in 1...7 {
        for day in 0..<5 {
            let (subject, room) = cell(spec, day: day, period: period)
            if !subject.isEmpty { lines += "\(day + 2)\t\(period)\t\(subject)\t\(room)\n" }
        }
    }
    return lines
}

func render(_ spec: Spec) -> CGImage {
    let columnWidth: CGFloat = 170, labelWidth: CGFloat = spec.label == .time ? 200 : 110, rowHeight: CGFloat = 110
    let headerHeight: CGFloat = spec.header ? 70 : 0, lunchHeight: CGFloat = 60, margin: CGFloat = 60, titleHeight: CGFloat = 90
    let width = margin * 2 + labelWidth + columnWidth * 5
    let height = margin * 2 + titleHeight + headerHeight + rowHeight * 7 + (spec.lunchRow ? lunchHeight : 0)
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    context.cgContext.translateBy(x: 0, y: height)
    context.cgContext.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()

    func text(_ string: String, _ rect: NSRect, size: CGFloat, bold: Bool = false, color: NSColor = .black) {
        let font = NSFont(name: bold ? "AppleSDGothicNeo-Bold" : "AppleSDGothicNeo-Regular", size: size)!
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        let textHeight = attributed.boundingRect(with: rect.size, options: [.usesLineFragmentOrigin]).height
        attributed.draw(with: NSRect(x: rect.minX, y: rect.midY - textHeight / 2, width: rect.width, height: textHeight), options: [.usesLineFragmentOrigin])
    }

    text("2학기 3학년 2반 시간표", NSRect(x: 0, y: margin, width: width, height: titleHeight - 20), size: 40, bold: true)
    let top = margin + titleHeight
    let firstColumnX = margin + labelWidth
    if spec.header {
        NSColor(white: 0.93, alpha: 1).setFill()
        NSRect(x: margin, y: top, width: width - 2 * margin, height: headerHeight).fill()
        text(spec.label == .none ? "" : "교시", NSRect(x: margin, y: top, width: labelWidth, height: headerHeight), size: 28, bold: true)
        for (index, day) in weekdays.enumerated() {
            let rect = NSRect(x: firstColumnX + columnWidth * CGFloat(index), y: top, width: columnWidth, height: headerHeight)
            text(spec.longWeekdays ? day + "요일" : day, rect, size: 30, bold: true)
        }
    }

    var y = top + headerHeight
    var lineYs: [CGFloat] = spec.header ? [top] : []
    for period in 1...7 {
        if spec.lunchRow && period == 5 {
            NSColor(white: 0.96, alpha: 1).setFill()
            NSRect(x: margin, y: y, width: width - 2 * margin, height: lunchHeight).fill()
            if spec.label == .time { text("12:30 ~ 13:30", NSRect(x: margin, y: y, width: labelWidth, height: lunchHeight), size: 22) }
            text("점 심 시 간", NSRect(x: firstColumnX, y: y, width: columnWidth * 5, height: lunchHeight), size: 26)
            lineYs.append(y)
            y += lunchHeight
        }
        lineYs.append(y)
        let labelRect = NSRect(x: margin, y: y, width: labelWidth, height: rowHeight)
        switch spec.label {
        case .number: text("\(period)", labelRect, size: 32, bold: true)
        case .koreanNumber: text("\(period)교시", labelRect, size: 28, bold: true)
        case .time: text(times[period - 1].replacingOccurrences(of: " ~ ", with: "\n~ "), labelRect, size: 22)
        case .none: break
        }
        for day in 0..<5 {
            let rect = NSRect(x: firstColumnX + columnWidth * CGFloat(day), y: y, width: columnWidth, height: rowHeight)
            var (subject, room) = cell(spec, day: day, period: period)
            if spec.spaced { subject = subject.map(String.init).joined(separator: " ") }
            if room.isEmpty {
                text(subject, rect, size: 30, bold: true)
            } else {
                text(subject, NSRect(x: rect.minX, y: rect.minY + 14, width: rect.width, height: rowHeight * 0.5), size: 30, bold: true)
                text(room, NSRect(x: rect.minX, y: rect.midY + 4, width: rect.width, height: rowHeight * 0.4), size: 22, color: .darkGray)
            }
        }
        y += rowHeight
    }
    lineYs.append(y)

    NSColor(white: 0.55, alpha: 1).setStroke()
    let grid = NSBezierPath()
    grid.lineWidth = 2
    for lineY in lineYs {
        grid.move(to: NSPoint(x: margin, y: lineY))
        grid.line(to: NSPoint(x: width - margin, y: lineY))
    }
    for x in [margin] + (0...5).map({ firstColumnX + columnWidth * CGFloat($0) }) {
        grid.move(to: NSPoint(x: x, y: lineYs[0]))
        grid.line(to: NSPoint(x: x, y: y))
    }
    grid.stroke()
    return bitmap.cgImage!
}

func save(_ spec: Spec, _ image: CIImage, as name: String, type: UTType = .jpeg, orientation: Int = 1) {
    let url = URL(fileURLWithPath: "\(outputDirectory)/\(name).\(type.preferredFilenameExtension!)")
    let cgImage = CIContext().createCGImage(image, from: image.extent)!
    let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, cgImage, [kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
    CGImageDestinationFinalize(destination)
    try! truth(spec).write(toFile: "\(outputDirectory)/\(name).truth.tsv", atomically: true, encoding: .utf8)
}

/// 책상 위 종이를 비스듬히 찍은 사진: 원근 + 회전 + 조명 얼룩 + 잡음 + 흐림. 종이 테두리가 보인다.
func photographed(_ source: CGImage, tilt: CGFloat) -> CIImage {
    let image = CIImage(cgImage: source)
    let width = image.extent.width, height = image.extent.height, pad: CGFloat = 220
    var paper = image.applyingFilter("CIPerspectiveTransform", parameters: [
        "inputTopLeft": CIVector(x: pad + 40, y: pad + height - 10),
        "inputTopRight": CIVector(x: pad + width - 30, y: pad + height + 50),
        "inputBottomRight": CIVector(x: pad + width + 20, y: pad - 30),
        "inputBottomLeft": CIVector(x: pad - 10, y: pad + 20),
    ])
    paper = paper.transformed(by: CGAffineTransform(rotationAngle: tilt * .pi / 180))
    let desk = CIImage(color: CIColor(red: 0.42, green: 0.36, blue: 0.30))
    let light = CIFilter(name: "CIRadialGradient", parameters: [
        "inputCenter": CIVector(x: width * 0.3, y: height * 0.9), "inputRadius0": 200, "inputRadius1": width * 1.3,
        "inputColor0": CIColor(red: 1, green: 1, blue: 0.97), "inputColor1": CIColor(red: 0.62, green: 0.6, blue: 0.58),
    ])!.outputImage!
    let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.applyingFilter("CIColorMatrix", parameters: [
        "inputRVector": CIVector(x: 0.06, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.06, z: 0, w: 0),
        "inputBVector": CIVector(x: 0, y: 0, z: 0.06, w: 0), "inputBiasVector": CIVector(x: -0.03, y: -0.03, z: -0.03, w: 0),
    ])
    return noise
        .applyingFilter("CIAdditionCompositing", parameters: [
            kCIInputBackgroundImageKey: light.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: paper.composited(over: desk)]),
        ])
        .applyingGaussianBlur(sigma: 1.4)
        .cropped(to: CGRect(x: -pad * 0.5, y: -pad * 0.5, width: width + pad * 3, height: height + pad * 3))
}

/// 표만 잘라 낸 기운 사진: 종이 테두리가 없어 원근 보정이 못 잡는다.
func tiltedCrop(_ source: CGImage, degrees: CGFloat) -> CIImage {
    let image = CIImage(cgImage: source)
    let center = CGAffineTransform(translationX: -image.extent.midX, y: -image.extent.midY)
    let rotated = image.transformed(by: center.concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180)).concatenating(center.inverted()))
    return rotated.composited(over: CIImage(color: .white)).applyingGaussianBlur(sigma: 1.0).cropped(to: image.extent.insetBy(dx: 20, dy: 20))
}

let numbers = Spec(roomLine: false)
let timesWithLunch = Spec(label: .time, lunchRow: true)
let noHeader = Spec(header: false)
let spaced = Spec(longWeekdays: true, label: .koreanNumber, spaced: true, subjects: { day, period in commonSubjects[(day * 3 + period) % commonSubjects.count] })

let numbersImage = render(numbers), timesImage = render(timesWithLunch), spacedImage = render(spaced)
save(numbers, CIImage(cgImage: numbersImage), as: "A-numbers", type: .png)
save(timesWithLunch, CIImage(cgImage: timesImage), as: "B-times-lunch", type: .png)
save(noHeader, CIImage(cgImage: render(noHeader)), as: "C-no-header", type: .png)
save(spaced, CIImage(cgImage: spacedImage), as: "D-spaced-tworow", type: .png)
save(numbers, photographed(numbersImage, tilt: 4), as: "E1-photo-numbers")
save(timesWithLunch, photographed(timesImage, tilt: -6), as: "E2-photo-times")
save(spaced, photographed(spacedImage, tilt: 3), as: "E3-photo-spaced")
save(numbers, tiltedCrop(numbersImage, degrees: 2.5), as: "F1-tilted-numbers")
save(timesWithLunch, tiltedCrop(timesImage, degrees: -3.5), as: "F2-tilted-times")
// 아이폰 세로 사진처럼 픽셀은 눕히고 EXIF 방향(6 = .right)으로 세운 HEIC
save(timesWithLunch, photographed(timesImage, tilt: -6).oriented(.left), as: "G-portrait-exif", type: .heic, orientation: 6)

// 앱 화면 캡처(디자인 스냅샷). 정답은 스냅샷에 보이는 그대로.
try FileManager.default.copyItem(atPath: arguments[2], toPath: "\(outputDirectory)/weekly-grid.png")
let gridRows = [
    "수학/2-3 교실 국어/2-3 교실 영어/영어실 수학/2-3 교실 국어/2-3 교실",
    "영어/영어실 수학/2-3 교실 물리학/과학실 국어/2-3 교실 영어/영어실",
    "물리학/과학실 한국사/2-3 교실 수학/2-3 교실 화학/과학실 지구과학/과학실",
    "국어/2-3 교실 영어/영어실 통합사회/2-3 교실 영어/영어실 수학/2-3 교실",
    "화학/과학실 생명과학/과학실 국어/2-3 교실 미술/미술실 체육/체육관",
    "체육/체육관 음악/음악실 정보/컴퓨터실 한국사/2-3 교실 통합사회/2-3 교실",
    "- 진로/2-3 교실 체육/체육관 동아리/동아리실 -",
]
var gridTruth = ""
for (row, line) in gridRows.enumerated() {
    // "2-3 교실"의 공백과 칸 구분 공백이 겹치므로 칸은 "과목/교실" 단위로 끊는다.
    let cells = line.split(separator: " ").reduce(into: [String]()) { cells, word in
        if word.contains("/") || word == "-" { cells.append(String(word)) } else { cells[cells.count - 1] += " \(word)" }
    }
    for (day, cell) in cells.enumerated() where cell != "-" {
        let parts = cell.split(separator: "/", maxSplits: 1)
        gridTruth += "\(day + 2)\t\(row + 1)\t\(parts[0])\t\(parts[1])\n"
    }
}
try gridTruth.write(toFile: "\(outputDirectory)/weekly-grid.truth.tsv", atomically: true, encoding: .utf8)
