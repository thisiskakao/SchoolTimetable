import XCTest

/// 앱을 실제로 띄워 화면에 무엇이 보이는지 검증하는 UI 테스트.
///
/// 이 프로젝트가 쓰는 Xcode에는 Simulator GUI 앱이 없어 손으로 탭할 수 없다.
/// 화면 확인이 필요한 회귀는 전부 여기에 넣어 `xcodebuild test`로 돌린다.
final class SchoolTimetableUITests: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - 저장소 상태

    /// App Group이 실제로 붙어 있는지 설정 화면 표시로 확인한다.
    ///
    /// App Group이 끊기면 위젯·잠금화면·Siri가 앱과 다른 저장소를 보게 되는데,
    /// 앱 화면만으로는 멀쩡해 보여서 놓치기 쉽다.
    func testSettingsReportsAppGroupSharing() throws {
        let app = XCUIApplication()
        app.launch()

        openSettingsTab(in: app)

        // LabeledContent는 라벨과 값을 하나의 접근성 요소로 합치므로
        // ("저장소, App Group 공유 중") 정확 일치 대신 부분 일치로 찾는다.
        let sharing = element(in: app, containing: "App Group 공유 중")
        let notShared = element(in: app, containing: "기기 전용")

        let found = scrollUntilVisible(sharing, or: notShared, in: app)
        attachScreenshot(of: app, name: "설정-저장소")

        XCTAssertTrue(
            found,
            """
            설정 화면에서 저장소 상태 행을 찾지 못했습니다.
            현재 화면 요소:
            \(app.debugDescription)
            """
        )

        XCTAssertTrue(
            sharing.exists,
            """
            App Group이 연결되어 있지 않습니다. 앱과 위젯 두 타깃 모두에
            App Groups capability(group.com.thisiskakao.SchoolTimetable)가
            설정되어 있는지 확인하세요.
            """
        )
    }

    // MARK: - 기본 화면

    /// 세 탭이 모두 열리고 각자의 제목이 뜨는지 확인한다.
    func testAllTabsOpen() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.navigationBars["오늘 시간표"].waitForExistence(timeout: 10),
            "오늘 탭이 뜨지 않았습니다."
        )

        app.tabBars.buttons["주간"].tap()
        XCTAssertTrue(
            app.navigationBars["주간 시간표"].waitForExistence(timeout: 5),
            "주간 탭이 뜨지 않았습니다."
        )

        openSettingsTab(in: app)
        XCTAssertTrue(
            app.navigationBars["설정"].waitForExistence(timeout: 5),
            "설정 탭이 뜨지 않았습니다."
        )
    }

    /// 오늘 화면에 시간표 목록이 그려지는지 확인한다.
    func testTodayScreenShowsSchedule() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.navigationBars["오늘 시간표"].waitForExistence(timeout: 10),
            "오늘 탭이 뜨지 않았습니다."
        )

        attachScreenshot(of: app, name: "오늘-시간표")

        // 주말/공휴일에는 수업이 없을 수 있으므로 섹션 제목만 확인한다.
        XCTAssertTrue(
            app.staticTexts["오늘 시간표"].firstMatch.waitForExistence(timeout: 5),
            "오늘 시간표 섹션이 없습니다."
        )
    }

    // MARK: - Helpers

    private func openSettingsTab(in app: XCUIApplication) {
        let settingsTab = app.tabBars.buttons["설정"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 10), "설정 탭 버튼을 찾지 못했습니다.")
        settingsTab.tap()
    }

    /// 둘 중 하나가 나타날 때까지 아래로 스크롤한다.
    ///
    /// SwiftUI Form은 화면 밖 행을 지연 생성하므로 스크롤 전에는 요소 자체가
    /// 접근성 트리에 없다. `swipeUp()`은 제스처가 행 안의 버튼에 먹혀 스크롤이
    /// 멈추는 일이 있어, 빈 영역을 잡고 좌표로 끄는 방식을 쓴다.
    private func scrollUntilVisible(
        _ first: XCUIElement,
        or second: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 20
    ) -> Bool {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.85))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.25))

        for _ in 0..<maxSwipes {
            if first.exists || second.exists { return true }
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        return first.exists || second.exists
    }

    /// 라벨에 주어진 문자열을 포함하는 첫 요소.
    private func element(in app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text))
            .firstMatch
    }

    private func attachScreenshot(of app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
