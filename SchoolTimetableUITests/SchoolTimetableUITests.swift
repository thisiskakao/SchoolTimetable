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

        openTab("설정", in: app)

        // LabeledContent는 라벨과 값을 하나의 접근성 요소로 합치므로
        // ("위젯 연동, 정상") 정확 일치 대신 부분 일치로 행을 찾는다.
        let row = element(in: app, containing: "위젯 연동")

        let found = scrollUntilVisible(row, in: app)
        attachScreenshot(of: app, name: "설정-위젯연동")

        XCTAssertTrue(
            found,
            """
            설정 화면에서 '위젯 연동' 행을 찾지 못했습니다.
            현재 화면 요소:
            \(app.debugDescription)
            """
        )

        XCTAssertTrue(
            row.label.contains("정상"),
            """
            앱과 위젯이 저장소를 공유하지 못하고 있습니다. (표시값: \(row.label))
            앱과 위젯 두 타깃 모두에 App Groups capability
            (group.com.thisiskakao.SchoolTimetable)가 설정되어 있는지 확인하세요.
            """
        )
    }

    // MARK: - 기본 화면

    /// 세 탭이 모두 열리고 각자의 제목이 뜨는지 확인한다.
    func testAllTabsOpen() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.staticTexts["오늘 시간표"].firstMatch.waitForExistence(timeout: 10),
            "오늘 탭이 뜨지 않았습니다."
        )

        openTab("주간", in: app)
        XCTAssertTrue(
            app.staticTexts["주간 시간표"].firstMatch.waitForExistence(timeout: 5),
            "주간 탭이 뜨지 않았습니다."
        )

        openTab("설정", in: app)
        XCTAssertTrue(
            app.staticTexts["내 시간표"].firstMatch.waitForExistence(timeout: 5),
            "설정 탭이 뜨지 않았습니다."
        )
    }

    /// 오늘 화면에 시간표 목록이 그려지는지 확인한다.
    func testTodayScreenShowsSchedule() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.staticTexts["오늘 시간표"].firstMatch.waitForExistence(timeout: 10),
            "오늘 탭이 뜨지 않았습니다."
        )

        attachScreenshot(of: app, name: "오늘-시간표")

        // 주말/공휴일에는 수업이 없을 수 있으므로 섹션 제목만 확인한다.
        XCTAssertTrue(
            app.staticTexts["오늘 시간표"].firstMatch.waitForExistence(timeout: 5),
            "오늘 시간표 섹션이 없습니다."
        )
    }

    // MARK: - 디데이

    /// 오늘 화면 한켠의 디데이 칩으로 디데이를 만들고, 그 결과가 칩에 반영되는지 확인한다.
    ///
    /// 위젯 쪽 표시는 화면이 없어 여기서 검증할 수 없다. 앱과 위젯이 같은
    /// `AppSettings.dDays`를 읽으므로 앱에서의 저장이 확인되면 위젯도 같은 값을 본다.
    func testDDayCanBeAddedFromTodayChip() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.staticTexts["오늘 시간표"].firstMatch.waitForExistence(timeout: 10),
            "오늘 탭이 뜨지 않았습니다."
        )

        let chip = app.buttons["dDayChip"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "오늘 화면에 디데이 칩이 없습니다.")
        chip.tap()

        XCTAssertTrue(
            app.navigationBars["디데이"].waitForExistence(timeout: 5),
            "디데이 목록 화면이 열리지 않았습니다."
        )

        app.buttons["디데이 추가"].firstMatch.tap()

        let titleField = app.textFields.firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: 5), "디데이 이름 입력란이 없습니다.")
        titleField.tap()
        // 한글은 시뮬레이터 하드웨어 키보드로 입력되지 않으므로 ASCII로 넣는다.
        titleField.typeText("UITest DDay")

        app.buttons["저장"].firstMatch.tap()

        // 날짜를 건드리지 않았으므로 오늘 = D-DAY로 저장된다.
        let savedRow = element(in: app, containing: "UITest DDay")
        XCTAssertTrue(savedRow.waitForExistence(timeout: 5), "저장한 디데이가 목록에 없습니다.")

        app.buttons["닫기"].firstMatch.tap()

        attachScreenshot(of: app, name: "오늘-디데이칩")

        XCTAssertTrue(
            chip.waitForExistence(timeout: 5) && chip.label.contains("D-DAY"),
            """
            오늘 화면 한켠의 디데이 칩에 저장한 값이 반영되지 않았습니다. (표시값: \(chip.label))
            """
        )

        // 다음 실행에 영향이 남지 않도록 만든 디데이를 지운다.
        chip.tap()
        XCTAssertTrue(app.navigationBars["디데이"].waitForExistence(timeout: 5))
        savedRow.swipeLeft()
        app.buttons["삭제"].firstMatch.tap()
        XCTAssertFalse(savedRow.waitForExistence(timeout: 2), "디데이가 삭제되지 않았습니다.")
    }

    // MARK: - 애플워치

    /// 설정 화면에 애플워치 동기화 항목이 실제로 그려지는지 확인한다.
    ///
    /// 워치 쪽 화면은 이 환경에 watchOS 시뮬레이터 런타임이 없어 띄울 수 없다.
    /// 아이폰에서 확인할 수 있는 것(연결 상태 표시와 수동 전송 버튼)만 여기서 지킨다.
    func testSettingsShowsWatchSyncControls() throws {
        let app = XCUIApplication()
        app.launch()

        openTab("설정", in: app)

        let statusRow = element(in: app, containing: "연결 상태")
        let found = scrollUntilVisible(statusRow, in: app)
        attachScreenshot(of: app, name: "설정-애플워치")

        XCTAssertTrue(
            found,
            """
            설정 화면에서 애플워치 '연결 상태' 행을 찾지 못했습니다.
            현재 화면 요소:
            \(app.debugDescription)
            """
        )

        XCTAssertTrue(
            app.buttons["워치로 지금 보내기"].firstMatch.exists,
            "수동 동기화 버튼이 없습니다."
        )
    }

    // MARK: - 사진으로 시간표 등록

    /// 사진 등록 진입점이 설정 화면과 주간 화면 두 곳에 실제로 그려지는지 확인한다.
    ///
    /// 사진 보관함 선택과 OCR은 시뮬레이터에서 자동으로 돌릴 수 없으므로(선택 시트는 시스템 UI),
    /// 화면에 버튼이 있고 눌리는 상태인지까지만 지킨다.
    func testPhotoImportEntryPointsExist() throws {
        let app = XCUIApplication()
        app.launch()

        openTab("주간", in: app)
        XCTAssertTrue(
            app.staticTexts["주간 시간표"].firstMatch.waitForExistence(timeout: 5),
            "주간 탭이 뜨지 않았습니다."
        )

        let toolbarButton = app.buttons["사진으로 시간표 등록"].firstMatch
        XCTAssertTrue(toolbarButton.waitForExistence(timeout: 5), "주간 화면 툴바에 사진 등록 버튼이 없습니다.")
        XCTAssertTrue(toolbarButton.isEnabled, "주간 화면의 사진 등록 버튼이 비활성 상태입니다.")

        openTab("설정", in: app)

        let settingsRow = element(in: app, containing: "시간표 사진으로 등록")
        let found = scrollUntilVisible(settingsRow, in: app)
        attachScreenshot(of: app, name: "설정-사진으로등록")

        XCTAssertTrue(
            found,
            """
            설정 화면에서 '시간표 사진으로 등록' 행을 찾지 못했습니다.
            현재 화면 요소:
            \(app.debugDescription)
            """
        )
    }

    /// 사진 선택 → 인식 → 등록 → 주간 그리드 반영을 실제 사진으로 끝까지 돌린다. 사진 보관함 상태에 기대므로
    /// 평소에는 건너뛰고, 사진을 넣은 시뮬레이터에서만 켠다(`Docs/PhotoImport.md` "검증" 참고).
    ///
    /// 선택기는 최신 사진부터 보여 준다. 1번(둘째) 칸은 `Docs/Design/weekly-grid.png`, 0번(최신)은
    /// `내시간표.json`의 시간표를 비스듬히 찍은 사진이어야 한다. weekly-grid를 전체 교체로 넣고 사진을
    /// 합치기로 넣어, 겹치는 칸만 바뀌고 사진에서 빈 칸(수 6교시 "정보")은 남는지 본다.
    func testPhotoImportEndToEnd() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["PHOTO_IMPORT_E2E"] == "1",
            "TEST_RUNNER_PHOTO_IMPORT_E2E=1 로 켠다."
        )
        let app = XCUIApplication()
        app.launch()

        importPhoto(at: 1, replacingAll: true, in: app)
        openTab("주간", in: app)
        XCTAssertTrue(app.staticTexts["지구과학"].firstMatch.waitForExistence(timeout: 5), "전체 교체 후 금 3교시가 없습니다.")
        XCTAssertFalse(app.staticTexts["생환경"].firstMatch.exists, "전체 교체가 기존 수업을 지우지 않았습니다.")
        attachScreenshot(of: app, name: "주간-전체교체")

        // 등록 방식은 건드리지 않는다. 앞에서 고른 "전체 교체"가 남지 않고 합치기로 돌아와 있어야 한다.
        importPhoto(at: 0, replacingAll: false, in: app)
        openTab("주간", in: app)
        XCTAssertTrue(app.staticTexts["생환경"].firstMatch.waitForExistence(timeout: 5), "합치기 결과가 주간에 없습니다.")
        XCTAssertFalse(app.staticTexts["지구과학"].firstMatch.exists, "합치기가 같은 칸(금 3교시)을 바꾸지 않았습니다.")
        XCTAssertTrue(app.staticTexts["정보"].firstMatch.exists, "합치기가 겹치지 않는 칸(수 6교시)까지 지웠습니다.")
        attachScreenshot(of: app, name: "주간-합치기")
    }

    private func importPhoto(at index: Int, replacingAll: Bool, in app: XCUIApplication) {
        openTab("설정", in: app)
        let row = element(in: app, containing: "시간표 사진으로 등록")
        XCTAssertTrue(scrollUntilVisible(row, in: app))
        row.tap()

        let photo = app.images.matching(identifier: "PXGGridLayout-Info").element(boundBy: index)
        XCTAssertTrue(photo.waitForExistence(timeout: 10), "사진 선택기가 뜨지 않았습니다.")
        // 선택기는 다른 프로세스의 뷰라 요소 탭은 "hittable 아님"으로 실패한다. 좌표로 누른다.
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let summary = element(in: app, containing: "인식된 수업")
        XCTAssertTrue(summary.waitForExistence(timeout: 30), "확인 시트가 뜨지 않았습니다.\n\(app.debugDescription)")
        attachScreenshot(of: app, name: "확인-\(index)")

        if replacingAll {
            element(in: app, containing: "등록 방식").tap()
            app.buttons["전체 교체"].firstMatch.tap()
        }
        app.navigationBars["사진으로 시간표 등록"].buttons["등록"].tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5), "등록 후 시트가 닫히지 않았습니다.")
    }

    // MARK: - Helpers

    /// 탭을 연다.
    ///
    /// iPad(iPadOS 26+)는 탭 바를 화면 위쪽에 다른 컨테이너로 배치해
    /// `app.tabBars`로 잡히지 않는다. 기기별로 분기하지 말고 후보를 순서대로 시도한다.
    private func openTab(_ name: String, in app: XCUIApplication) {
        // 같은 라벨이 여러 개 잡힐 수 있으므로(iPad 탭 바 구조) firstMatch로 좁힌다.
        let candidates = [app.tabBars.buttons[name].firstMatch, app.buttons[name].firstMatch]

        for candidate in candidates where candidate.waitForExistence(timeout: 5) {
            candidate.tap()
            return
        }

        XCTFail("""
        '\(name)' 탭 버튼을 찾지 못했습니다.
        현재 화면 요소:
        \(app.debugDescription)
        """)
    }

    /// 요소가 나타날 때까지 아래로 스크롤한다.
    ///
    /// SwiftUI Form은 화면 밖 행을 지연 생성하므로 스크롤 전에는 요소 자체가
    /// 접근성 트리에 없다. `swipeUp()`은 제스처가 행 안의 버튼에 먹혀 스크롤이
    /// 멈추는 일이 있어, 빈 영역을 잡고 좌표로 끄는 방식을 쓴다.
    private func scrollUntilVisible(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 20
    ) -> Bool {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.85))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.25))

        for _ in 0..<maxSwipes {
            if element.exists { return true }
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        return element.exists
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
