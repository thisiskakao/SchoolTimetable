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
            return SubjectStyle(color: .red, symbolName: "book.fill")
        case "수학", "수학 I", "수학 II", "미적분", "확률과통계", "기하":
            return SubjectStyle(color: .blue, symbolName: "function")
        case "영어", "영어 I", "영어 II", "영어회화", "영어독해":
            return SubjectStyle(color: .indigo, symbolName: "globe.americas.fill")
        case "한국사", "역사", "세계사", "동아시아사":
            return SubjectStyle(color: .brown, symbolName: "clock.arrow.circlepath")
        case "통합사회", "사회", "윤리와사상", "생활과윤리", "정치와법", "경제", "사회문화":
            return SubjectStyle(color: .orange, symbolName: "person.3.fill")
        case "통합과학", "과학", "물리학", "물리학 I", "물리학 II":
            return SubjectStyle(color: .cyan, symbolName: "atom")
        case "화학", "화학 I", "화학 II":
            return SubjectStyle(color: .teal, symbolName: "flask.fill")
        case "생명과학", "생명과학 I", "생명과학 II", "생물":
            return SubjectStyle(color: .green, symbolName: "leaf.fill")
        case "지구과학", "지구과학 I", "지구과학 II":
            return SubjectStyle(color: .mint, symbolName: "globe.asia.australia.fill")
        case "체육", "운동과 건강", "스포츠":
            return SubjectStyle(color: .green, symbolName: "figure.run")
        case "음악", "음악 연주":
            return SubjectStyle(color: .purple, symbolName: "music.note")
        case "미술", "미술 창작":
            return SubjectStyle(color: .pink, symbolName: "paintpalette.fill")
        case "정보", "인공지능", "프로그래밍", "컴퓨터":
            return SubjectStyle(color: .cyan, symbolName: "desktopcomputer")
        case "기술가정", "기술", "가정":
            return SubjectStyle(color: .yellow, symbolName: "wrench.and.screwdriver.fill")
        case "제2외국어", "일본어", "중국어", "독일어", "프랑스어", "스페인어":
            return SubjectStyle(color: .indigo, symbolName: "character.book.closed.fill")
        case "한문":
            return SubjectStyle(color: .brown, symbolName: "character.bubble.fill")
        case "진로", "진로와 직업":
            return SubjectStyle(color: .teal, symbolName: "sparkles")
        case "자율", "동아리", "봉사", "창체", "학급회의":
            return SubjectStyle(color: .orange, symbolName: "star.fill")
        default:
            let colors: [Color] = [.blue, .indigo, .purple, .pink, .teal, .cyan, .green, .orange, .brown]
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
}
