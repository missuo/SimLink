import XCTest

final class SimLinkUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchApp(arguments: [String], language: String = "zh-Hans") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language] + arguments
        app.launch()
        return app
    }

    private func tapTab(_ identifier: String, in app: XCUIApplication) {
        let tabBarButton = app.tabBars.buttons[identifier]
        if tabBarButton.waitForExistence(timeout: 2) {
            tabBarButton.tap()
            return
        }
        // iPhone Duo places tabs inside the vertical side bar rather than a bottom TabBar.
        let sideBarButton = app.buttons[identifier]
        XCTAssertTrue(sideBarButton.waitForExistence(timeout: 4), "missing tab button: \(identifier)")
        sideBarButton.tap()
    }

    private func tapBack(in app: XCUIApplication, fallbackTitles: [String] = ["BackButton", "Back", "返回", "诊断", "Diagnostics"]) {
        let navBack = app.navigationBars.buttons.element(boundBy: 0)
        if navBack.exists && navBack.isHittable {
            navBack.tap()
            return
        }
        for title in fallbackTitles {
            let button = app.buttons[title]
            if button.exists && button.isHittable {
                button.tap()
                return
            }
        }
        XCTFail("Could not locate Back button in navigation bar or vertical side bar")
    }

    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication, downward: Bool = true) -> Bool {
        for _ in 0..<12 {
            if element.exists && element.isHittable { return true }
            if downward {
                app.swipeUp()
            } else {
                app.swipeDown()
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return element.exists && element.isHittable
    }

    func testSwitchFlowWithDemoData() {
        let app = launchApp(arguments: ["--demo-ready"])

        XCTAssertTrue(app.staticTexts["当前模式：worse_query"].waitForExistence(timeout: 8))
        let cmcc = app.cells["target-cmcc"]
        XCTAssertTrue(scrollUntilHittable(cmcc, in: app))
        cmcc.tap()

        let switchButton = app.buttons["switch-button"]
        XCTAssertTrue(scrollUntilHittable(switchButton, in: app))
        XCTAssertTrue(switchButton.label.contains("CMCC"))
        switchButton.tap()

        let alert = app.alerts["确认切换？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["备份并切换"].tap()

        XCTAssertTrue(app.staticTexts["切换完成"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["中国移动 · 46000"].exists)
        XCTAssertTrue(app.staticTexts["CMHK · 45412"].exists)

        app.buttons["summary-done-button"].tap()
        XCTAssertTrue(scrollUntilHittable(switchButton, in: app))
        XCTAssertTrue(app.buttons["switch-button"].label.contains("当前已是此配置"))
    }

    func testSlotAndCarrierChoices() {
        let app = launchApp(arguments: ["--demo-ready"])

        let picker = app.segmentedControls["slot-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        picker.buttons.element(boundBy: 1).tap()

        let cmhk = app.cells["target-cmhk"]
        XCTAssertTrue(scrollUntilHittable(cmhk, in: app))
        cmhk.tap()

        for identifier in ["check-slot", "check-data", "check-restart"] {
            let row = app.cells[identifier]
            XCTAssertTrue(scrollUntilHittable(row, in: app), "missing checklist row: \(identifier)")
            row.tap()
        }

        let switchButton = app.buttons["switch-button"]
        XCTAssertTrue(scrollUntilHittable(switchButton, in: app))
        XCTAssertTrue(switchButton.label.contains("CMHK"))
        XCTAssertTrue(switchButton.isEnabled)
        switchButton.tap()

        let alert = app.alerts["确认切换？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["备份并切换"].tap()

        XCTAssertTrue(app.staticTexts["切换完成"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["CMHK · 45412"].exists)
        XCTAssertTrue(app.staticTexts["CTM · 45501"].exists)

        app.buttons["summary-done-button"].tap()
        XCTAssertTrue(scrollUntilHittable(switchButton, in: app))
        XCTAssertTrue(switchButton.label.contains("当前已是此配置"))
    }

    func testAutoDetectsCurrentDataCard() {
        let app = launchApp(arguments: ["--demo-ready", "--demo-auto-data-slot2"])

        let picker = app.segmentedControls["slot-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        XCTAssertTrue(picker.buttons.element(boundBy: 1).isSelected)
        XCTAssertTrue(app.staticTexts["当前蜂窝数据卡：卡2 · CTM（自动识别）"].exists)

        picker.buttons.element(boundBy: 0).tap()
        let useDataSlot = app.cells["use-data-slot"]
        XCTAssertTrue(useDataSlot.waitForExistence(timeout: 3))
        useDataSlot.tap()
        XCTAssertTrue(picker.buttons.element(boundBy: 1).isSelected)
    }

    func testNeedsAccessAndDiagnosticsTab() {
        let app = launchApp(arguments: ["--demo-needs-access"])

        XCTAssertTrue(app.staticTexts["尚未取得文件访问权限"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["当前模式：不可用（worse_query 与 hotd0g 均无法运行）"].exists)
        tapTab("tab-diagnostics", in: app)
        XCTAssertTrue(app.navigationBars["诊断"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["文件访问"].exists)
        XCTAssertTrue(app.buttons["diagnostics-copy-button"].exists)

        let copyLogButton = app.buttons["log-copy-button"]
        XCTAssertTrue(scrollUntilHittable(copyLogButton, in: app))
        XCTAssertTrue(app.buttons["log-share-button"].exists)
        copyLogButton.tap()
        XCTAssertTrue(app.buttons["log-copy-button"].label.contains("已复制日志") || app.staticTexts["已复制日志"].waitForExistence(timeout: 2))

        let viewFullLog = app.cells["log-view-full-row"]
        XCTAssertTrue(scrollUntilHittable(viewFullLog, in: app))
        viewFullLog.tap()
        XCTAssertTrue(app.navigationBars["访问日志"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["log-detail-copy-button"].exists)
        XCTAssertTrue(app.buttons["log-detail-share-button"].exists)
        tapBack(in: app)

        tapTab("tab-switch", in: app)
        XCTAssertTrue(app.staticTexts["尚未取得文件访问权限"].waitForExistence(timeout: 3))
    }

    func testBackupsTabAndRestoreFlow() {
        let app = launchApp(arguments: ["--demo-ready", "--demo-with-backup"])

        tapTab("tab-backups", in: app)
        XCTAssertTrue(app.navigationBars["备份"].waitForExistence(timeout: 4))

        let restore = app.buttons["restore-backup-button"]
        XCTAssertTrue(restore.waitForExistence(timeout: 4))
        restore.tap()

        let alert = app.alerts["恢复这个备份？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["恢复"].tap()

        XCTAssertTrue(app.staticTexts["已恢复备份"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["CMHK · 45412"].exists)
        app.buttons["summary-done-button"].tap()
    }

    func testPickMoreCarriers() {
        let app = launchApp(arguments: ["--demo-ready"])
        let more = app.cells["target-more"]
        XCTAssertTrue(scrollUntilHittable(more, in: app))
        more.tap()
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 4) {
            // iPhone Duo collapses the search field into a button in the vertical side bar.
            let searchButton = app.buttons["搜索"]
            XCTAssertTrue(searchButton.waitForExistence(timeout: 2), "missing search field and search button")
            searchButton.tap()
            XCTAssertTrue(search.waitForExistence(timeout: 4))
        }
        search.tap()
        search.typeText("giffgaff")
        let carrier = app.cells["carrier-23410"].firstMatch
        XCTAssertTrue(carrier.waitForExistence(timeout: 3))
        carrier.tap()

        let button = app.buttons["switch-button"]
        XCTAssertTrue(scrollUntilHittable(button, in: app))
        XCTAssertEqual(button.label, "备份并切换到 O2 / giffgaff")
        button.tap()
        app.alerts["确认切换？"].buttons["备份并切换"].tap()
        XCTAssertTrue(app.staticTexts["O2 / giffgaff · 23410"].waitForExistence(timeout: 6))
    }

    func testRestoreDefaultForCurrentSIM() {
        let app = launchApp(arguments: ["--demo-ready", "--demo-with-backup"])
        tapTab("tab-backups", in: app)
        let button = app.cells["restore-default-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        button.tap()

        let codeAlert = app.alerts["输入运营商代码"]
        XCTAssertTrue(codeAlert.waitForExistence(timeout: 3))
        codeAlert.textFields.firstMatch.typeText("23410")
        codeAlert.buttons["查找"].tap()

        let confirm = app.alerts["恢复默认配置？"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.buttons["恢复"].tap()

        XCTAssertTrue(app.staticTexts["已恢复默认配置"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["0755"].exists)
        app.buttons["summary-done-button"].tap()
    }

    func testDeleteOldAndSingleBackups() {
        let app = launchApp(arguments: ["--demo-ready", "--demo-with-backup", "--demo-old-backups"])

        tapTab("tab-backups", in: app)
        XCTAssertTrue(app.navigationBars["备份"].waitForExistence(timeout: 4))

        let cleanUp = app.cells["delete-old-backups-button"]
        XCTAssertTrue(cleanUp.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["历史备份（3）"].exists)

        cleanUp.tap()
        let cleanUpAlert = app.alerts["删除 1 份旧的自动备份？"]
        XCTAssertTrue(cleanUpAlert.waitForExistence(timeout: 3))
        cleanUpAlert.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["历史备份（3）"].exists)

        cleanUp.tap()
        XCTAssertTrue(cleanUpAlert.waitForExistence(timeout: 3))
        cleanUpAlert.buttons["删除"].tap()
        XCTAssertTrue(app.staticTexts["历史备份（2）"].waitForExistence(timeout: 3))
        XCTAssertFalse(cleanUp.exists)

        let deleteButtons = app.buttons.matching(identifier: "delete-backup-button")
        for expectedRemaining in [1, 0] {
            let firstDelete = deleteButtons.element(boundBy: 0)
            XCTAssertTrue(scrollUntilHittable(firstDelete, in: app))
            firstDelete.tap()
            let alert = app.alerts["删除这个备份？"]
            XCTAssertTrue(alert.waitForExistence(timeout: 3))
            alert.buttons["删除"].tap()
            if expectedRemaining > 0 {
                XCTAssertTrue(app.staticTexts["历史备份（\(expectedRemaining)）"].waitForExistence(timeout: 3))
            }
        }
        XCTAssertTrue(app.cells["backups-empty-state"].waitForExistence(timeout: 3))
    }

    func testManualBundleLinksLockToggle() {
        let app = launchApp(arguments: ["--demo-ready"])

        let cmcc = app.cells["target-cmcc"]
        XCTAssertTrue(scrollUntilHittable(cmcc, in: app))
        cmcc.tap()

        let lockToggle = app.switches["bundlelinks-lock-toggle"]
        XCTAssertTrue(scrollUntilHittable(lockToggle, in: app))
        XCTAssertEqual(lockToggle.value as? String, "1")

        lockToggle.tap()
        expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: lockToggle)
        waitForExpectations(timeout: 3)

        let switchButton = app.buttons["switch-button"]
        XCTAssertTrue(scrollUntilHittable(switchButton, in: app))
        XCTAssertEqual(switchButton.label, "请先打开上方写入开关")
        XCTAssertFalse(switchButton.isEnabled)

        XCTAssertTrue(scrollUntilHittable(lockToggle, in: app, downward: false))
        lockToggle.tap()
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: lockToggle)
        waitForExpectations(timeout: 3)

        XCTAssertTrue(scrollUntilHittable(switchButton, in: app))
        XCTAssertTrue(switchButton.isEnabled)
        switchButton.tap()

        let alert = app.alerts["确认切换？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["备份并切换"].tap()

        XCTAssertTrue(app.staticTexts["切换完成"].waitForExistence(timeout: 6))
        app.buttons["summary-done-button"].tap()

        XCTAssertTrue(scrollUntilHittable(lockToggle, in: app, downward: false))
        XCTAssertEqual(lockToggle.value as? String, "0")
    }

    func testEnglishLocalizationAcrossTabs() {
        let app = launchApp(arguments: ["--demo-ready", "--demo-with-backup"], language: "en")

        XCTAssertTrue(app.navigationBars["SimLink"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Mode: worse_query"].exists)

        tapTab("tab-backups", in: app)
        XCTAssertTrue(app.navigationBars["Backups"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["restore-backup-button"].exists)

        tapTab("tab-diagnostics", in: app)
        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["File Access"].exists)
        XCTAssertTrue(app.staticTexts["Ready"].exists)
    }

    func testUpdatePromptAndDiagnosticsUpdateRow() {
        let app = launchApp(arguments: ["--demo-ready", "--demo-update-available"])

        let alert = app.alerts["发现新版本 v2.1.0"]
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        XCTAssertTrue(alert.buttons["跳转 LCSign 安装"].exists)
        XCTAssertTrue(alert.buttons["查看 GitHub 发布页"].exists)
        alert.buttons["稍后"].tap()

        tapTab("tab-diagnostics", in: app)
        let updateRow = app.cells["diagnostics-update-row"]
        XCTAssertTrue(scrollUntilHittable(updateRow, in: app))
        updateRow.tap()

        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        alert.buttons["稍后"].tap()
    }
}
