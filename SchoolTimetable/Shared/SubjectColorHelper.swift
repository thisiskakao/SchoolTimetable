import SwiftUI

/// 과목명에 따라 산뜻하고 일관된 컬러 및 SF Symbol 아이콘을 제공하는 헬퍼
enum SubjectColorHelper {
    struct SubjectStyle {
        let color: Color
        let symbolName: String
    }

    static func style(for subject: String) -> SubjectStyle {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)

        switch trimmed {
        case "국어", "문학", "독서", "언어와매체", "화법과작문":
            return SubjectStyle(color: Tone.red, symbolName: "book.fill")
        case "수학", "수학 I", "수학 II", "미적분", "확률과통계", "기하":
            return SubjectStyle(color: Tone.blue, symbolName: "function")
        case "영어", "영어 I", "영어 II", "영어회화", "영어독해":
            return SubjectStyle(color: Tone.indigo, symbolName: "globe.americas.fill")
        case "한국사", "역사", "세계사", "동아시아사":
            return SubjectStyle(color: Tone.brown, symbolName: "clock.arrow.circlepath")
        case "통합사회", "사회", "윤리와사상", "생활과윤리", "정치와법", "경제", "사회문화":
            return SubjectStyle(color: Tone.orange, symbolName: "person.3.fill")
        case "통합과학", "과학", "물리학", "물리학 I", "물리학 II":
            return SubjectStyle(color: Tone.cyan, symbolName: "atom")
        case "화학", "화학 I", "화학 II":
            return SubjectStyle(color: Tone.teal, symbolName: "flask.fill")
        case "생명과학", "생명과학 I", "생명과학 II", "생물":
            return SubjectStyle(color: Tone.green, symbolName: "leaf.fill")
        case "지구과학", "지구과학 I", "지구과학 II":
            return SubjectStyle(color: Tone.mint, symbolName: "globe.asia.australia.fill")
        case "체육", "운동과 건강", "스포츠":
            return SubjectStyle(color: Tone.green, symbolName: "figure.run")
        case "음악", "음악 연주":
            return SubjectStyle(color: Tone.purple, symbolName: "music.note")
        case "미술", "미술 창작":
            return SubjectStyle(color: Tone.pink, symbolName: "paintpalette.fill")
        case "정보", "인공지능", "프로그래밍", "컴퓨터":
            return SubjectStyle(color: Tone.cyan, symbolName: "desktopcomputer")
        case "기술가정", "기술", "가정":
            return SubjectStyle(color: Tone.yellow, symbolName: "wrench.and.screwdriver.fill")
        case "제2외국어", "일본어", "중국어", "독일어", "프랑스어", "스페인어":
            return SubjectStyle(color: Tone.indigo, symbolName: "character.book.closed.fill")
        case "한문":
            return SubjectStyle(color: Tone.brown, symbolName: "character.bubble.fill")
        case "진로", "진로와 직업":
            return SubjectStyle(color: Tone.teal, symbolName: "sparkles")
        case "자율", "동아리", "봉사", "창체", "학급회의":
            return SubjectStyle(color: Tone.orange, symbolName: "star.fill")
        default:
            let colors: [Color] = [Tone.blue, Tone.indigo, Tone.purple, Tone.pink, Tone.teal, Tone.cyan, Tone.green, Tone.orange, Tone.brown]
            let symbols = ["book.closed.fill", "graduationcap.fill", "pencil.and.ruler.fill", "bookmark.fill", "lightbulb.fill"]
            let hash = stableHash(trimmed)
            let color = colors[Int(hash % UInt64(colors.count))]
            let symbol = symbols[Int(hash % UInt64(symbols.count))]
            return SubjectStyle(color: color, symbolName: symbol)
        }
    }

    /// `String.hashValue`는 실행할 때마다 시드가 달라져 같은 과목의 색이 앱을 껐다 켤 때마다 바뀐다.
    /// 앱과 위젯이 항상 같은 색을 쓰도록 결정적인 FNV-1a 해시를 사용한다.
    private static func stableHash(_ value: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        return hash
    }

    static func color(for subject: String) -> Color {
        style(for: subject).color
    }

    static func symbolName(for subject: String) -> String {
        style(for: subject).symbolName
    }

    /// 시스템 원색은 아이보리 바탕에서 튀어서, 색상 계열은 그대로 두고 채도·명도를 맞춘 톤을 쓴다.
    /// 다크 모드는 어두운 카드 위에서 읽히도록 한 단계 밝힌다.
    private enum Tone {
        static let red = Color.adaptive(light: 0xB5483F, dark: 0xE07A6E)
        static let blue = Color.adaptive(light: 0x2F5D8A, dark: 0x7FA7D6)
        static let indigo = Color.adaptive(light: 0x5B4F9E, dark: 0x9C93DB)
        static let brown = Color.adaptive(light: 0x8A6A3E, dark: 0xC9A574)
        static let orange = Color.adaptive(light: 0xC4762E, dark: 0xE6A266)
        static let cyan = Color.adaptive(light: 0x2A7F8E, dark: 0x5AAFC9)
        static let teal = Color.adaptive(light: 0x2E7D6B, dark: 0x62B8A2)
        static let green = Color.adaptive(light: 0x4E8A3E, dark: 0x86C174)
        static let mint = Color.adaptive(light: 0x3E9A8A, dark: 0x74C9B8)
        static let purple = Color.adaptive(light: 0x7D4F9E, dark: 0xB58BD6)
        static let pink = Color.adaptive(light: 0xB8457A, dark: 0xE27CAB)
        static let yellow = Color.adaptive(light: 0xA8841E, dark: 0xD9B650)
    }
}

// MARK: - 화면 팔레트 (앱·위젯 공용)

extension Color {
    /// 화면 바탕. 따뜻한 아이보리 위에 흰 카드를 얹는다.
    static let paper = adaptive(light: 0xF5F2EC, dark: 0x131211)
    static let card = adaptive(light: 0xFFFFFF, dark: 0x1E1C19)
    /// 카드 테두리와 구분선
    static let hairline = adaptive(light: 0xE8E3D9, dark: 0x2E2B27)
    /// 완료·예정 배지, 교시 동그라미, 진행 막대 바탕
    static let softFill = adaptive(light: 0xEFEBE3, dark: 0x2A2724)

    /// 라이트·다크에 따라 바뀌는 색. 워치는 늘 어두운 바탕이라 다크 쪽만 쓴다.
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        #if os(watchOS)
        Color(rgb: dark)
        #else
        Color(UIColor { traits in
            UIColor(Color(rgb: traits.userInterfaceStyle == .dark ? dark : light))
        })
        #endif
    }

    init(rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

/// 둥근 끝의 굵은 진행 막대. 시스템 `ProgressView`는 굵기와 바탕색을 정할 수 없어 앱과 위젯이 이것을 쓴다.
struct CapsuleProgressBar: View {
    let value: Double
    let tint: Color
    var height: CGFloat = 10

    var body: some View {
        Capsule()
            .fill(Color.softFill)
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * min(max(value, 0), 1))
                }
            }
            .accessibilityElement()
            .accessibilityValue(Text("\(Int(value * 100))%"))
    }
}
