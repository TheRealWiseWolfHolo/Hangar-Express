import XCTest
import Vision

final class PerformanceUITests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HANGAR_RUN_UI_BENCHMARKS"] == "1")
        continueAfterFailure = false
    }

    @MainActor
    private func application() -> XCUIApplication {
        let app = XCUIApplication()
        let size = ProcessInfo.processInfo.environment["HANGAR_BENCHMARK_UI_SIZE"] ?? "1000"
        XCTAssertTrue(["100", "1000", "10000"].contains(size), "A supported offline fixture is required")
        app.launchEnvironment["HANGAR_BENCHMARK_UI_SIZE"] = size
        app.launchEnvironment["HANGAR_BENCHMARK_ASCII_KEYBOARD"] = "1"
        return app
    }

    @MainActor
    private func assertOfflineFixture(_ app: XCUIApplication) {
        let size = app.launchEnvironment["HANGAR_BENCHMARK_UI_SIZE"]!
        XCTAssertTrue(app.descendants(matching: .any)["OfflineBenchmark-\(size)"].firstMatch.waitForExistence(timeout: 60))
    }

    @MainActor
    private func pull(_ app: XCUIApplication, by distance: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.41))
        start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
                    withVelocity: .slow, thenHoldForDuration: 0.5)
    }

    @MainActor
    func testAccountDeepPullRunsFullRefresh() {
        let app = application()
        app.launchEnvironment["HANGAR_BENCHMARK_UI_SIZE"] = "100"
        app.launch()
        defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        let originalCredit = app.staticTexts["$500"].firstMatch
        XCTAssertTrue(originalCredit.waitForExistence(timeout: 10))
        pull(app, by: 145)
        XCTAssertTrue(originalCredit.exists)
        pull(app, by: 345)
        XCTAssertTrue(app.staticTexts["$145"].firstMatch.waitForExistence(timeout: 8))

        // A refresh restricted to Account would leave both inventories unchanged.
        for (tab, name) in [("Hangar", "Polaris"), ("Buy Back", "Spirit C1 Warbond")] {
            app.buttons[tab].firstMatch.tap()
            let updated = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name))
            XCTAssertTrue(updated.firstMatch.waitForExistence(timeout: 8))
        }
    }

    @MainActor
    func testInventoryLightAndDeepPulls() {
        let app = application()
        app.launchEnvironment["HANGAR_BENCHMARK_UI_SIZE"] = "100"
        defer { app.terminate() }
        for tab in ["Hangar", "Fleet", "Buy Back"] {
            app.launch()
            assertOfflineFixture(app)
            if tab != "Hangar" { app.buttons[tab].firstMatch.tap() }
            let items = app.descendants(matching: .any)
            let original = items.matching(NSPredicate(format: "label CONTAINS %@", "Benchmark Ship")).firstMatch
            XCTAssertTrue(original.waitForExistence(timeout: 10))
            pull(app, by: 145)
            XCTAssertTrue(original.exists, "A light pull should leave \(tab) untouched")
            pull(app, by: 345)
            let expected = tab == "Buy Back" ? "Spirit C1 Warbond" : "Polaris"
            let refreshed = items.matching(NSPredicate(format: "label CONTAINS %@", expected)).firstMatch
            XCTAssertTrue(refreshed.waitForExistence(timeout: 8), "A deep pull should refresh \(tab)")
            XCTAssertFalse(original.exists)
            app.terminate()
        }
    }

    @MainActor
    func testHangarSortByDateAndPrice() {
        let app = application()
        app.launchEnvironment["HANGAR_BENCHMARK_UI_SIZE"] = "100"
        app.launchEnvironment["HANGAR_PLEDGE_SORT_RELAUNCH"] = "0"
        app.launch()
        defer { app.terminate() }
        assertOfflineFixture(app)

        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Benchmark Ship"))
        func checkFirst(_ name: String) {
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(rows.firstMatch.label.contains(name), rows.firstMatch.label)
        }
        func choose(_ option: String) {
            app.buttons["Sort"].firstMatch.tap()
            let item = app.buttons[option].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            if option == "Oldest First" { captureReview(app, "Hangar sort menu") }
            let frame = item.frame
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
            XCTAssertTrue(item.waitForNonExistence(timeout: 5))
        }

        checkFirst("Benchmark Ship 40")
        choose("Oldest First")
        checkFirst("Benchmark Ship 39 99")
        choose("High to Low")
        checkFirst("Benchmark Ship 59 59")
        captureReview(app, "Hangar highest price first")
        app.terminate()
        app.launchEnvironment["HANGAR_PLEDGE_SORT_RELAUNCH"] = "1"
        app.launch()
        assertOfflineFixture(app)
        checkFirst("Benchmark Ship 59 59")
        choose("Low to High")
        checkFirst("Benchmark Ship 40")
        XCTAssertTrue(rows.element(boundBy: 1).label.contains("Benchmark Ship 05"))
        choose("Newest First")
        checkFirst("Benchmark Ship 40")
        XCTAssertTrue(rows.element(boundBy: 1).label.contains("Benchmark Ship 01 1"))
    }

    @MainActor
    func testFleetSortSurvivesRelaunch() {
        let app = application()
        defer { app.terminate() }
        app.launchEnvironment["HANGAR_FLEET_SORT_RELAUNCH"] = "0"
        for expected in ["Manufacturer", "MSRP", "Function"] {
            app.launch()
            assertOfflineFixture(app)
            let sort = app.buttons["Sort"].firstMatch
            XCTAssertTrue(sort.waitForExistence(timeout: 10))
            sort.tap()
            let current = app.buttons[expected].firstMatch
            XCTAssertTrue(current.waitForExistence(timeout: 5))
            XCTAssertTrue(current.isSelected, "Expected Fleet to sort by \(expected)")
            if expected == "Function" { break }
            // The native popup reports an invalid activation point on iOS 26.5.
            let next = app.buttons[expected == "Manufacturer" ? "MSRP" : "Function"].firstMatch
            let frame = next.frame
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
            XCTAssertTrue(current.waitForNonExistence(timeout: 5))
            app.terminate()
            app.launchEnvironment["HANGAR_FLEET_SORT_RELAUNCH"] = "1"
        }
    }

    @MainActor
    func testOfflineEventRewards() {
        let app = application()
        app.launchEnvironment["HANGAR_UI_CHINESE"] = "1"
        app.launchEnvironment["HANGAR_REWARDS_FIXTURE"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["账户"].firstMatch.tap()
        let tool = app.buttons["活动奖励"].firstMatch
        for _ in 0..<8 {
            if tool.exists && tool.isHittable { break }
            app.swipeUp()
        }
        tool.tap()
        let accept = app.buttons["继续"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 8))
        XCTAssertFalse(accept.isEnabled)
        captureReview(app, "Rewards disclaimer")
        app.buttons["rewards.accept"].firstMatch.tap()
        XCTAssertTrue(accept.isEnabled)
        accept.tap()
        let calendar = app.descendants(matching: .any)["rewards.21461-Luminalia-2956"].firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 8))
        let activeHeader = app.staticTexts["进行中的活动"].firstMatch
        let pastHeader = app.staticTexts["往期活动"].firstMatch
        let past = app.descendants(matching: .any)["rewards.10000-Winter-2955"].firstMatch
        XCTAssertTrue(activeHeader.exists && pastHeader.exists && past.exists)
        XCTAssertLessThan(activeHeader.frame.midY, calendar.frame.midY)
        XCTAssertLessThan(calendar.frame.midY, pastHeader.frame.midY)
        XCTAssertLessThan(pastHeader.frame.midY, past.frame.midY)
        captureReview(app, "Active and past reward calendars")
        past.tap()
        let archive = app.navigationBars["2955 冬季活动"]
        XCTAssertTrue(archive.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Winter 2955 Day 02 - Snow Globe"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["第 2 天"].exists)
        XCTAssertFalse(app.buttons["重新加载活动日历"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ OR label BEGINSWITH %@",
                                                        "rewards.claim.", "一键领取")).firstMatch.exists)
        captureReview(app, "Read-only past rewards")
        archive.buttons.firstMatch.tap()
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        calendar.tap()
        let all = app.buttons["一键领取（5）"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["皮可光灯节立体贺卡"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["光灯节礼盒"].exists)
        captureReview(app, "Available rewards")
        all.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "5, 6, 7, 8, 9")).firstMatch.waitForExistence(timeout: 5))
        alert.buttons["取消"].tap()
        XCTAssertTrue(all.exists)
        let single = app.buttons["rewards.claim.5"].firstMatch
        if !single.isHittable { app.swipeUp() }
        single.tap()
        app.alerts.buttons["领取 1 份礼物"].tap()
        let remaining = app.buttons["一键领取（4）"].firstMatch
        XCTAssertTrue(app.staticTexts["光灯节礼盒"].waitForExistence(timeout: 8))
        let details = app.buttons["rewards.details.5"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        if !details.isHittable { app.swipeUp() }
        details.tap()
        let detail = app.navigationBars["第 5 天"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["光灯节礼盒"].exists)
        captureReview(app, "Newly claimed gift details")
        detail.buttons.firstMatch.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        if !remaining.exists || !remaining.isHittable { app.swipeDown() }
        XCTAssertTrue(remaining.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["本次已领取 1 / 1 份所选礼物。"].exists)
        XCTAssertFalse(app.buttons["领完这份后停止"].exists)
        XCTAssertTrue(app.staticTexts["已领取 5 / 13 份礼物"].exists)
        captureReview(app, "Individual reward updates remaining count")
        remaining.tap()
        app.alerts.buttons["领取 4 份礼物"].tap()
        XCTAssertTrue(app.staticTexts["本次已领取 4 / 4 份所选礼物。"].waitForExistence(timeout: 30))
        captureReview(app, "Completed rewards")
    }

    @MainActor
    func testChineseSettingsLocalization() {
        let app = application()
        app.launchEnvironment["HANGAR_UI_CHINESE"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        func reveal(_ element: XCUIElement) {
            for _ in 0..<12 {
                if element.exists && element.isHittable { return }
                app.swipeUp()
            }
        }
        app.buttons["账户"].firstMatch.tap()
        app.buttons["打开设置"].firstMatch.tap()
        let interval = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "库存自动刷新间隔")).firstMatch
        reveal(interval)
        XCTAssertTrue(interval.exists)
        interval.tap()
        XCTAssertTrue(app.buttons["每次打开应用"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["1 天"].exists)
        XCTAssertTrue(app.buttons["7 天"].exists)
        XCTAssertTrue(app.buttons["从不"].firstMatch.exists)
        captureReview(app, "Chinese Settings refresh choices")
    }

    @MainActor
    func testChineseFeedbackLocalization() {
        let app = application()
        app.launchEnvironment["HANGAR_UI_CHINESE"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        func reveal(_ element: XCUIElement) {
            for _ in 0..<12 {
                if element.exists && element.isHittable { return }
                app.swipeUp()
            }
        }
        app.buttons["账户"].firstMatch.tap()
        app.buttons["打开设置"].firstMatch.tap()
        let feedback = app.buttons["反馈"].firstMatch
        reveal(feedback); feedback.tap()
        let message = app.textViews["feedback.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        message.tap(); message.typeText("Fixture feedback")
        let hide = app.buttons["收起键盘"].firstMatch
        if hide.exists { hide.tap() }
        let details = app.buttons["feedback.includeDetails"].firstMatch
        reveal(details); details.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "设备：")).firstMatch.exists)
        let preview = app.buttons["feedback.previewEmail"].firstMatch
        reveal(preview); preview.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "本次反馈包含：")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "诊断日志：不附上")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Included with this feedback:")).firstMatch.exists)
        captureReview(app, "Chinese Feedback message and device details")
    }

    @MainActor
    func testChineseHangarBulkActionLocalization() {
        let app = application()
        app.launchEnvironment["HANGAR_UI_CHINESE"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["选择"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["未选择认购"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["清除"].exists)
        let pledge = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "未选择", "Benchmark Ship 01")).firstMatch
        for _ in 0..<6 {
            if pledge.exists && pledge.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(pledge.exists)
        pledge.tap()
        for _ in 0..<6 {
            if app.buttons["赠送"].firstMatch.isHittable { break }
            app.swipeDown()
        }
        app.buttons["赠送"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["确认赠送"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["收件人"].firstMatch.exists)
        XCTAssertTrue(app.textFields["收件人邮箱"].exists)
        XCTAssertTrue(app.buttons["粘贴收件人邮箱"].exists)
        XCTAssertFalse(app.buttons["Paste"].exists)
        captureReview(app, "Chinese bulk gift confirmation")
        app.buttons["取消"].firstMatch.tap()
        app.buttons["回收"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["确认回收"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["可赠送认购警告"].firstMatch.exists)
        XCTAssertTrue(app.switches["我已知晓正在回收仍可赠送的认购"].exists)
        XCTAssertFalse(app.staticTexts["Giftable Pledge Warning"].exists)
        captureReview(app, "Chinese bulk melt warnings")
        // Leave before authentication or submission; these checks only open native sheets.
    }

    @MainActor
    func testProcessLaunch() {
        let app = application()
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        // A memory metric may retain a previous PID across launch iterations.
        // Measure memory only in the stable-process tests below.
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) {
            app.launch()
            XCTAssertTrue(app.buttons["Fleet"].waitForExistence(timeout: 60))
        }
        assertOfflineFixture(app)
        app.terminate()
    }

    @MainActor
    func testLaunchToReady() {
        let app = application()
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        options.invocationOptions = [.manuallyStart]
        // Keep this separate: XCTest discards companion metrics when a native
        // launch event is missing, even though the automation clock succeeded.
        measure(metrics: [XCTClockMetric()], options: options) {
            app.terminate()
            startMeasuring()
            app.launch()
            assertOfflineFixture(app)
            XCTAssertTrue(app.buttons["Fleet"].waitForExistence(timeout: 60))
        }
        app.terminate()
    }

    @MainActor
    func testResume() {
        let app = application()
        app.launch()
        assertOfflineFixture(app)
        XCTAssertTrue(app.buttons["Fleet"].waitForExistence(timeout: 60))
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        options.invocationOptions = [.manuallyStart]
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric(application: app)], options: options) {
            XCUIDevice.shared.press(.home)
            startMeasuring()
            app.activate()
            XCTAssertTrue(app.buttons["Fleet"].waitForExistence(timeout: 30))
        }
    }

    @MainActor
    func testSearchTypingAndClear() {
        let app = application()
        app.launch()
        assertOfflineFixture(app)
        XCTAssertTrue(app.buttons["Buy Back"].waitForExistence(timeout: 60))
        app.buttons["Buy Back"].firstMatch.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric(application: app)], options: options) {
            field.tap()
            // Submit separate key events and validate every prefix. Bulk iPad
            // typeText dropped a character; never time an incorrect query.
            // These clocks include automation round trips, not typing latency.
            var prefix = ""
            for character in "ship 12" {
                prefix.append(character)
                field.typeText(String(character))
                XCTAssertEqual(field.value as? String, prefix)
            }
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
            let remaining = field.value as? String ?? ""
            XCTAssertTrue(remaining.isEmpty || remaining == "Search buy-back titles and notes")
            let dismiss = app.buttons["Hide Keyboard"]
            if dismiss.exists { dismiss.tap() }
        }
    }
    @MainActor
    func testBuybackOpensDetailsBeforeCheckout() {
        let app = application()
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Buy Back"].firstMatch.tap()
        let checkout = app.buttons["Continue to Checkout"]
        XCTAssertFalse(checkout.exists)
        let item = app.descendants(matching: .any)["buyback.item"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        XCTAssertTrue(app.navigationBars["Buy Back Details"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Buy Back Price"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["From Ship"].exists)
        XCTAssertTrue(app.staticTexts["To Ship"].exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "USD", "60.00")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Contents"].exists)
        XCTAssertTrue(checkout.isEnabled)
        captureReview(app, "Buy Back details")
        checkout.tap()
        XCTAssertTrue(app.buttons["Open Browser"].waitForExistence(timeout: 10))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.navigationBars["Buy Back Details"].exists)
    }

    @MainActor
    func testBuybackCentersLoadingAndLabelsUnconfirmedPrice() {
        let app = application()
        app.launchEnvironment["HANGAR_BUYBACK_ESTIMATE_FIXTURE"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Buy Back"].firstMatch.tap()
        let item = app.descendants(matching: .any)["buyback.item"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        let loading = app.descendants(matching: .any)["buyback.details.loading"].firstMatch
        XCTAssertTrue(loading.waitForExistence(timeout: 4))
        XCTAssertEqual(loading.frame.midX, app.frame.midX, accuracy: 2)
        captureReview(app, "Centered Buy Back loading")
        XCTAssertTrue(app.staticTexts["Catalog estimate"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Price unavailable"].exists)
        XCTAssertTrue(app.staticTexts["Confirm the final price at RSI checkout."].exists)
        captureReview(app, "Buy Back catalog estimate")
    }

    @MainActor
    func testBulkSearchKeepsTypedQueryAfterKeyboardDismissal() {
        let app = application()
        app.launch()
        assertOfflineFixture(app)
        XCTAssertTrue(app.buttons["Buy Back"].waitForExistence(timeout: 60))
        app.buttons["Buy Back"].firstMatch.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("ship 12")
        XCTAssertEqual(field.value as? String, "ship 12")
        let dismiss = app.buttons["Hide Keyboard"]
        if dismiss.exists { dismiss.tap() }
        XCTAssertEqual(field.value as? String, "ship 12")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Close Search"].firstMatch.tap()
        let remaining = field.value as? String ?? ""
        XCTAssertTrue(remaining.isEmpty || remaining == "Search buy-back titles and notes")
    }

    @MainActor
    func testHangarLogSearchSurvivesRefreshAndKeyboardDismissal() {
        let app = application()
        app.launch()
        assertOfflineFixture(app)
        let logButton = app.buttons["Log"].firstMatch
        XCTAssertTrue(logButton.waitForExistence(timeout: 30))
        logButton.tap()
        let title = app.staticTexts["Polaris Expedition Pack"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Polaris")
        XCTAssertEqual(field.value as? String, "Polaris")
        app.buttons["Refresh"].firstMatch.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertEqual(field.value as? String, "Polaris")
        let dismiss = app.buttons["Hide Keyboard"].firstMatch
        if dismiss.exists { dismiss.tap() }
        XCTAssertEqual(field.value as? String, "Polaris")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Close Search"].firstMatch.tap()
        let remaining = field.value as? String ?? ""
        XCTAssertTrue(remaining.isEmpty || remaining == "Search log entries")
        XCTAssertTrue(app.staticTexts["Zeus Mk II MR Patrol Build"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(logButton.waitForExistence(timeout: 10))
    }

    @MainActor
    func testHangarLogRefreshesOnEveryOpenWithSavedEntries() {
        let app = application()
        app.launchEnvironment["HANGAR_LOG_OPEN_FIXTURE"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        let log = app.buttons["Log"].firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 10))
        log.tap()
        XCTAssertTrue(app.staticTexts["Log opened 1"].waitForExistence(timeout: 10))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(log.waitForExistence(timeout: 10))
        log.tap()
        XCTAssertTrue(app.staticTexts["Log opened 2"].waitForExistence(timeout: 10))
        captureReview(app, "Hangar Log refreshes again when reopened with saved entries")
    }

    @MainActor
    func testGameAccessTilesShowMatchingPackagesAndEmptyState() {
        let app = application()
        app.launch()
        assertOfflineFixture(app)
        let account = app.buttons["Account"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 30))
        account.tap()
        let sc = app.buttons["GameAccess-starCitizen"]
        XCTAssertTrue(sc.waitForExistence(timeout: 15))
        sc.tap()
        XCTAssertTrue(app.staticTexts["Game Packages"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Star Citizen Digital Download"].firstMatch.waitForExistence(timeout: 15))
        let scImage = XCTAttachment(screenshot: app.screenshot())
        scImage.name = "Star Citizen game packages"
        scImage.lifetime = .keepAlways
        add(scImage)
        app.buttons["Done"].firstMatch.tap()
        app.buttons["GameAccess-squadron42"].tap()
        XCTAssertTrue(app.staticTexts["No matching game packages"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Star Citizen Digital Download"].firstMatch.exists)
        let sqImage = XCTAttachment(screenshot: app.screenshot())
        sqImage.name = "Squadron 42 no matching package"
        sqImage.lifetime = .keepAlways
        add(sqImage)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(sc.waitForExistence(timeout: 10))
    }

    @MainActor
    func testCCUCalculatorShowsSimpleRouteAndStepActions() {
        verifyCCUCalculator(chinese: false)
    }

    @MainActor
    func testCCUCalculatorChineseNamesAndGroupedExclusions() {
        verifyCCUCalculator(chinese: true)
    }

    @MainActor
    private func verifyCCUCalculator(chinese: Bool) {
        let app = application()
        app.launchEnvironment["HANGAR_CCU_UI_FIXTURE"] = "1"
        if chinese { app.launchEnvironment["HANGAR_CCU_UI_CHINESE"] = "1" }
        app.launch()
        defer { app.terminate() }
        assertOfflineFixture(app)
        func text(_ english: String, _ cn: String) -> String { chinese ? cn : english }
        func reveal(_ element: XCUIElement, up: Bool = true) {
            for _ in 0..<7 {
                if element.exists && element.isHittable { return }
                if up { app.swipeUp() } else { app.swipeDown() }
            }
        }
        app.buttons[text("Account", "账户")].firstMatch.tap()
        let calculator = app.buttons[text("CCU Calculator", "CCU计算器")].firstMatch
        reveal(calculator)
        XCTAssertTrue(calculator.waitForExistence(timeout: 10))
        calculator.tap()
        XCTAssertTrue(app.buttons["ccu.source"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["ccu.source"].isEnabled)
        app.buttons["ccu.source"].tap()
        let sourceName = text("Aurora MR", "极光 MR")
        let targetName = text("Zeus Mk II MR", "宙斯 Mk II MR")
        let sourceOption = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", sourceName)).firstMatch
        XCTAssertTrue(sourceOption.waitForExistence(timeout: 5))
        sourceOption.tap()
        XCTAssertTrue(app.buttons["ccu.source"].label.contains(sourceName))
        app.buttons["ccu.destination"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text("Cutlass Black", "弯刀黑"))).firstMatch.waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", targetName)).firstMatch.tap()
        XCTAssertTrue(app.staticTexts[text("Best CCU Chain", "最佳 CCU 链")].firstMatch.waitForExistence(timeout: 20))
        app.buttons["ccu.source"].tap()
        let clearHistory = app.buttons["ccu.clearHistory"]
        XCTAssertTrue(clearHistory.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", sourceName)).count, 1)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", targetName)).firstMatch.exists)
        captureReview(app, chinese ? "Recent ships Chinese" : "Recent ships English")
        clearHistory.tap()
        XCTAssertTrue(clearHistory.waitForNonExistence(timeout: 5))
        XCTAssertTrue(sourceOption.waitForExistence(timeout: 5))
        sourceOption.tap()
        XCTAssertTrue(app.staticTexts[text("Best CCU Chain", "最佳 CCU 链")].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[text("Total Savings", "总节省")].firstMatch.exists)
        XCTAssertTrue(app.staticTexts[text("New Money", "新资金")].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Source MSRP"].firstMatch.exists)
        let summary = XCTAttachment(screenshot: app.screenshot())
        summary.name = chinese ? "CCU Chinese compact route" : "CCU calculator compact route"
        summary.lifetime = .keepAlways
        add(summary)
        app.buttons[text("Cost details", "费用明细")].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[text("Destination MSRP", "目标舰船 MSRP")].firstMatch.waitForExistence(timeout: 5))
        let pair = text("Aurora MR -> Cutlass Black", "极光 MR -> 弯刀黑")
        let firstStep = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", pair)).firstMatch
        reveal(firstStep)
        XCTAssertTrue(firstStep.waitForExistence(timeout: 5))
        firstStep.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@", sourceName, text("Cutlass Black", "弯刀黑"), "Upgrade")).firstMatch.exists)
        let exclude = app.buttons[text("Exclude", "排除此 CCU")].firstMatch
        reveal(exclude)
        exclude.tap()
        let excludedHeader = app.staticTexts[text("Excluded CCUs", "已排除的 CCU")].firstMatch
        reveal(excludedHeader)
        XCTAssertTrue(excludedHeader.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", pair)).firstMatch.exists)
        XCTAssertTrue(app.staticTexts[pair].firstMatch.exists)
        let excluded = XCTAttachment(screenshot: app.screenshot())
        excluded.name = chinese ? "CCU Chinese grouped exclusion" : "CCU English grouped exclusion"
        excluded.lifetime = .keepAlways
        add(excluded)
        let restore = app.buttons[text("Restore", "恢复")].firstMatch
        reveal(restore)
        restore.tap()
        reveal(firstStep, up: false)
        XCTAssertTrue(firstStep.waitForExistence(timeout: 10))
        XCTAssertFalse(excludedHeader.exists)
        let restored = XCTAttachment(screenshot: app.screenshot())
        restored.name = chinese ? "CCU Chinese names and restored copies" : "CCU English restored copies"
        restored.lifetime = .keepAlways
        add(restored)
    }

    @MainActor
    private func captureReview(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name; image.lifetime = .keepAlways; add(image)
    }

    @MainActor
    func testInterfaceReviewAuthentication() {
        let app = application()
        app.launchEnvironment["HANGAR_UI_COPY_AUTH"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        XCTAssertTrue(app.textFields["RSI Email or Login ID"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Log In"].exists)
        captureReview(app, "Sign in compact header and fields")
        let advanced = app.buttons["Advanced"].firstMatch
        for _ in 0..<6 { if advanced.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(advanced.isHittable)
        advanced.tap()
        XCTAssertTrue(app.buttons["Remove Saved Keychain Content"].waitForExistence(timeout: 5))
        captureReview(app, "Sign in advanced controls")
    }

    @MainActor
    func testInterfaceReviewTranslationChoices() {
        let app = application()
        app.launchEnvironment["HANGAR_UI_COPY_TRANSLATION"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        XCTAssertTrue(app.buttons["Use Cloud"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Use Local"].exists)
        captureReview(app, "Translation choices and upload disclosure")
    }

    @MainActor
    func testInterfaceReviewAccountTools() {
        let app = application()
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        let background = app.buttons["Change profile background"]
        XCTAssertTrue(background.waitForExistence(timeout: 10))
        background.tap()
        XCTAssertTrue(app.navigationBars["Choose Background"].waitForExistence(timeout: 10))
        captureReview(app, "Profile background choices")
        app.buttons["Done"].firstMatch.tap()
        for (tool, title) in [("Character Repair", "Character Repair"), ("Logged in Device Management", "Logged In Devices")] {
            let entry = app.buttons[tool].firstMatch
            for _ in 0..<7 { if entry.exists && entry.isHittable { break }; app.swipeUp() }
            XCTAssertTrue(entry.isHittable)
            entry.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10))
            captureReview(app, "Account tool \(title)")
            app.buttons["Done"].firstMatch.tap()
        }
    }

    @MainActor
    func testInterfaceReviewInventory() {
        let app = application()
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        for tab in ["Hangar", "Fleet", "Buy Back", "Account"] {
            app.buttons[tab].firstMatch.tap()
            captureReview(app, "Inventory tab \(tab)")
        }
        app.buttons["Hangar"].firstMatch.tap()
        let item = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Benchmark")).firstMatch
        if item.waitForExistence(timeout: 10) {
            item.tap()
            captureReview(app, "Hangar package details")
            app.navigationBars.buttons.firstMatch.tap()
        }
        app.buttons["Log"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Hangar Log"].waitForExistence(timeout: 10))
        captureReview(app, "Hangar Log filters and entries")
        app.swipeUp()
        captureReview(app, "Hangar Log access limit")
    }

    @MainActor
    func testInterfaceReviewPlans() {
        let app = application()
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        app.buttons["Open Settings"].tap()
        app.buttons["settings.plans"].tap()
        XCTAssertTrue(app.navigationBars["Hangar Express Early Access"].waitForExistence(timeout: 10))
        captureReview(app, "Early Access concise support and Labs notice")
        for index in 0..<4 {
            app.swipeUp()
            captureReview(app, "Early Access section \(index + 1)")
        }
        XCTAssertTrue(app.buttons["Restore Access"].exists)
    }

    @MainActor
    func testLocalTranslationModelDownloads() {
        verifyTranslationModelDownloads(scenario: "ready")
    }

    @MainActor
    func testLocalTranslationModelDownloadFailure() {
        verifyTranslationModelDownloads(scenario: "failed")
    }

    @MainActor
    func testLocalTranslationModelUnavailable() {
        verifyTranslationModelDownloads(scenario: "unavailable")
    }

    @MainActor
    func testLocalTranslationModelRemovalOnCheck() { verifyRemovedTranslationModel(background: false) }

    @MainActor
    func testLocalTranslationModelRemovalOnReturn() { verifyRemovedTranslationModel(background: true) }

    @MainActor
    private func verifyRemovedTranslationModel(background: Bool) {
        let app = application()
        app.launchEnvironment["HANGAR_TRANSLATION_MODEL_UI_FIXTURE"] = "removed"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["账户"].firstMatch.tap()
        app.buttons["打开设置"].tap()
        app.buttons["settings.translationModels"].tap()
        XCTAssertTrue(app.staticTexts["可离线使用"].waitForExistence(timeout: 10))
        if background {
            XCUIDevice.shared.press(.home)
            app.activate()
        } else {
            app.buttons["translationModel.check"].tap()
        }
        XCTAssertTrue(app.staticTexts["未下载"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["可离线使用"].exists)
        XCTAssertTrue(app.buttons["translationModel.download"].isEnabled)
        captureReview(app, "Removed translation model — \(background ? "return" : "manual check")")
    }

    @MainActor
    private func verifyTranslationModelDownloads(scenario: String) {
        let app = application()
        app.launchEnvironment["HANGAR_TRANSLATION_MODEL_UI_FIXTURE"] = scenario
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["账户"].firstMatch.tap()
        app.buttons["打开设置"].tap()
        let entry = app.buttons["settings.translationModels"]
        for _ in 0..<3 { if entry.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        let status = app.staticTexts["translationModel.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        if scenario == "unavailable" {
            XCTAssertEqual(status.label, "此设备不支持")
            XCTAssertFalse(app.buttons["translationModel.download"].exists)
        } else {
            XCTAssertEqual(status.label, "未下载")
            app.buttons["translationModel.download"].tap()
            if scenario == "failed" {
                XCTAssertTrue(app.staticTexts["模型下载未完成，请重试。"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["translationModel.download"].isEnabled)
                XCTAssertEqual(status.label, "未下载")
            } else {
                XCTAssertTrue(app.staticTexts["可离线使用"].waitForExistence(timeout: 5))
                XCTAssertFalse(app.buttons["translationModel.download"].exists)
            }
        }
        app.buttons["translationModel.check"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        captureReview(app, "Local translation model — \(scenario)")
    }

    @MainActor
    func testAccountHeaderShowsDashboardNameAndOrganization() {
        let app = application()
        app.launchEnvironment["HANGAR_PROFILE_HANDLE_UI_FIXTURE"] = "1"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        let name = app.staticTexts["account.profile.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertEqual(name.label, "Sample Pilot")
        XCTAssertTrue(app.staticTexts["Explorer's Club"].exists)
        XCTAssertFalse(app.staticTexts["pilot@example.invalid"].exists)
        captureReview(app, "Account dashboard name and organization")
    }

    @MainActor
    func testInterfaceReviewSettings() {
        let app = application()
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        app.buttons["Open Settings"].tap()
        XCTAssertTrue(app.buttons["settings.plans"].waitForExistence(timeout: 10))
        captureReview(app, "Settings top")
        app.buttons["settings.privacy"].tap()
        let enabled = app.switches["privacy.enabled"]
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        XCTAssertEqual(enabled.value as? String, "0")
        captureReview(app, "Compact privacy settings")
        app.navigationBars["Privacy & Security"].buttons.firstMatch.tap()
        for index in 0..<5 {
            app.swipeUp()
            captureReview(app, "Settings section \(index + 1)")
        }
        let feedback = app.buttons["Feedback"].firstMatch
        for _ in 0..<7 { if feedback.isHittable { break }; app.swipeDown() }
        XCTAssertTrue(feedback.isHittable)
        feedback.tap()
        XCTAssertTrue(app.textViews["feedback.message"].waitForExistence(timeout: 5))
        captureReview(app, "Feedback optional-data controls")
        app.navigationBars.buttons["Cancel"].tap()
    }

    @MainActor
    func testAppPrivacyLockAndSettings() throws {
        let app = application()
        app.launchEnvironment["HANGAR_PRIVACY_UI_FIXTURE"] = "1"
        app.launch()
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        app.buttons["Open Settings"].tap()
        let privacy = app.buttons["settings.privacy"].firstMatch
        for _ in 0..<12 {
            if privacy.exists && privacy.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(privacy.waitForExistence(timeout: 5))
        privacy.tap()
        let enabled = app.switches["privacy.enabled"].firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        XCTAssertEqual(enabled.value as? String, "0")
        XCTAssertFalse(app.staticTexts["App Previews"].exists)
        // Explicit offline-only authenticator: first attempt cancels.
        enabled.tap()
        XCTAssertTrue(NSPredicate(format: "value == '0'").evaluate(with: enabled)
            || XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: enabled)], timeout: 5) == .completed)
        enabled.tap()
        let on = expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: enabled)
        wait(for: [on], timeout: 5)
        XCTAssertTrue(app.buttons["privacy.lockNow"].waitForExistence(timeout: 5))
        app.buttons["privacy.lockNow"].tap()
        let unlock = app.buttons["privacy.unlock"]
        // The first automatic attempt cancels in this explicit offline fixture.
        // A recovery button appears without an initial unlock tap.
        XCTAssertTrue(unlock.waitForExistence(timeout: 5))
        XCTAssertEqual(unlock.label, "Try Again")
        XCTAssertFalse(enabled.isHittable)
        let cover = XCTAttachment(screenshot: app.screenshot())
        cover.name = "Privacy cover above Settings sheet"
        cover.lifetime = .keepAlways
        add(cover)
        XCTAssertTrue(app.staticTexts["privacy.locked"].exists)
        unlock.tap()
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        XCTAssertTrue(enabled.isHittable)
        XCUIDevice.shared.press(.home)
        app.activate()
        // Subsequent fixture authentication succeeds automatically on return.
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        XCTAssertFalse(unlock.exists)
        XCTAssertEqual(enabled.value as? String, "1")
        let settings = XCTAttachment(screenshot: app.screenshot())
        settings.name = "App Lock settings preserved after return"
        settings.lifetime = .keepAlways
        add(settings)
        app.navigationBars["Privacy & Security"].buttons.firstMatch.tap()
        let feedback = app.buttons["Feedback"].firstMatch
        for _ in 0..<12 {
            if feedback.exists && feedback.isHittable { break }
            app.swipeUp()
        }
        feedback.tap()
        let draft = app.textViews["feedback.message"]
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        draft.tap(); draft.typeText("Keep this unsent draft.")
        app.buttons["Hide Keyboard"].tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertFalse(unlock.exists)
        XCTAssertEqual(draft.value as? String, "Keep this unsent draft.")
        let retained = XCTAttachment(screenshot: app.screenshot())
        retained.name = "Unsent feedback draft retained after App Lock"
        retained.lifetime = .keepAlways
        add(retained)
        app.navigationBars.buttons["Cancel"].tap()
        app.terminate()
    }

    @MainActor
    func testAppPrivacyArrowRevealAndInterruption() throws {
        let app = application()
        app.launchEnvironment["HANGAR_PRIVACY_UI_FIXTURE"] = "1"
        app.launchEnvironment["HANGAR_PRIVACY_TRANSITION_FRAME"] = "0.48"
        app.launch()
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        app.buttons["Open Settings"].tap()
        let privacy = app.buttons["settings.privacy"].firstMatch
        for _ in 0..<12 {
            if privacy.exists && privacy.isHittable { break }
            app.swipeUp()
        }
        privacy.tap()
        let enabled = app.switches["privacy.enabled"].firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        enabled.tap() // Settings fixture cancels its first verification.
        XCTAssertEqual(enabled.value as? String, "0")
        enabled.tap()
        wait(for: [expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: enabled)], timeout: 5)
        app.buttons["privacy.lockNow"].tap()
        let retry = app.buttons["privacy.unlock"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        let transition = app.descendants(matching: .any)["privacy.unlockTransition"].firstMatch
        XCTAssertFalse(transition.exists) // Cancelled verification cannot reveal.
        retry.tap()
        XCTAssertTrue(transition.waitForExistence(timeout: 5))
        XCTAssertFalse(enabled.isHittable)
        let flight = XCTAttachment(screenshot: app.screenshot())
        flight.name = "Arrow upward reveal at 48 percent"
        flight.lifetime = .keepAlways
        add(flight)
        // Interrupt a held, authenticated reveal. Returning must start a new
        // verification/transition rather than accept the old visual completion.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(transition.waitForExistence(timeout: 5))
        XCTAssertFalse(enabled.isHittable)
        transition.tap() // Test-only still frame ends on tap.
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        XCTAssertTrue(enabled.isHittable)
        XCTAssertEqual(enabled.value as? String, "1")
        XCTAssertFalse(transition.exists)
        app.terminate()
    }

    @MainActor
    func testTranslationsWaitUntilUnlockRevealCompletes() throws {
        let app = application()
        app.launchEnvironment["HANGAR_PRIVACY_UI_FIXTURE"] = "1"
        app.launchEnvironment["HANGAR_PRIVACY_LOCKED_LAUNCH"] = "1"
        app.launchEnvironment["HANGAR_PRIVACY_TRANSLATION_FIXTURE"] = "1"
        app.launchEnvironment["HANGAR_PRIVACY_TRANSITION_FRAME"] = "0.48"
        app.launch(); defer { app.terminate() }
        let retry = app.buttons["privacy.unlock"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        retry.tap()
        let transition = app.descendants(matching: .any)["privacy.unlockTransition"].firstMatch
        XCTAssertTrue(transition.waitForExistence(timeout: 5))
        // The real translation dictionary changes during this indefinitely held
        // ship reveal. Its exposed text must still be English in the screenshot.
        let screenshot = app.screenshot()
        let held = XCTAttachment(screenshot: screenshot)
        held.name = "Translation stays English until ship reveal finishes"
        held.lifetime = .keepAlways
        add(held)
        let recognition = VNRecognizeTextRequest()
        recognition.recognitionLevel = .accurate
        recognition.recognitionLanguages = ["en-US"]
        let image = try XCTUnwrap(screenshot.image.cgImage)
        try VNImageRequestHandler(cgImage: image).perform([recognition])
        let visibleText = recognition.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
        XCTAssertTrue(visibleText.contains("Test fighter"), "Translation must wait behind the held ship reveal: \(visibleText)")
        XCTAssertFalse(app.buttons["Translate again"].isHittable)
        transition.tap()
        XCTAssertTrue(app.staticTexts["测试舰船"].waitForExistence(timeout: 5))
        XCTAssertFalse(transition.exists)
        app.buttons["Translate again"].tap()
        XCTAssertTrue(app.staticTexts["最新舰船"].waitForExistence(timeout: 5))
        let translated = XCTAttachment(screenshot: app.screenshot())
        translated.name = "Translation released after ship reveal and later updates still work"
        translated.lifetime = .keepAlways
        add(translated)
    }

    @MainActor
    func testUnlockBladePreview() { verifyFighterUnlock("blade", title: "Esperia Blade") }

    @MainActor
    func testUnlockGladiusPreview() { verifyFighterUnlock("gladius", title: "Gladius") }

    @MainActor
    func testUnlockHornetPreview() { verifyFighterUnlock("hornet-mk-ii", title: "F7C Hornet Mk II") }

    @MainActor
    func testUnlockSabrePreview() { verifyFighterUnlock("sabre", title: "Sabre") }

    @MainActor
    func testUnlockVanguardPreview() { verifyFighterUnlock("vanguard-warden", title: "Vanguard Warden") }

    @MainActor
    private func verifyFighterUnlock(_ ship: String, title: String) {
        let app = application()
        app.launchEnvironment["HANGAR_PRIVACY_UI_FIXTURE"] = "1"
        app.launchEnvironment["HANGAR_PRIVACY_LOCKED_LAUNCH"] = "1"
        app.launchEnvironment["HANGAR_PRIVACY_SHIP"] = ship
        app.launchEnvironment["HANGAR_PRIVACY_TRANSITION_FRAME"] = "0.48"
        app.launch(); defer { app.terminate() }
        let retry = app.buttons["privacy.unlock"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Account"].isHittable)
        retry.tap()
        let transition = app.descendants(matching: .any)["privacy.unlockTransition"].firstMatch
        XCTAssertTrue(transition.waitForExistence(timeout: 5))
        XCTAssertEqual(transition.value as? String, title)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Unlock silhouette and cutouts — \(title)"
        image.lifetime = .keepAlways
        add(image)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(transition.waitForExistence(timeout: 5))
        XCTAssertEqual(transition.value as? String, title)
        XCTAssertFalse(app.buttons["Account"].isHittable)
        transition.tap()
        assertOfflineFixture(app)
        XCTAssertTrue(app.buttons["Account"].isHittable)
    }

    @MainActor
    func testUnlockShipSelection() {
        let app = application()
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        app.buttons["Open Settings"].tap()
        app.buttons["settings.privacy"].tap()
        let choice = app.buttons["privacy.unlockShip"]
        func revealChoice() {
            for _ in 0..<12 {
                if choice.exists && choice.isHittable && choice.frame.maxY < app.frame.maxY - 80 { break }
                app.swipeUp()
            }
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
        }
        revealChoice()
        XCTAssertEqual(choice.value as? String, "Arrow")
        captureReview(app, "Unlock controls directly below App Lock")
        choice.tap()
        captureReview(app, "Unlock fighter choices")
        app.buttons["unlockShip.option.arrow"].tap()
        for (raw, title) in [("gladius", "Gladius"), ("hornet-mk-ii", "F7C Hornet Mk II"),
                             ("sabre", "Sabre"), ("vanguard-warden", "Vanguard Warden"), ("blade", "Esperia Blade")] {
            choice.tap()
            let row = app.buttons["unlockShip.option.\(raw)"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            XCTAssertEqual(choice.value as? String, title)
        }
        app.navigationBars["Privacy & Security"].buttons["Settings"].tap()
        app.navigationBars["Settings"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        wait(for: [expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: app.buttons["Open Settings"])], timeout: 5)
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 5))
        app.buttons["Open Settings"].tap()
        app.buttons["settings.privacy"].tap()
        revealChoice()
        XCTAssertEqual(choice.value as? String, "Esperia Blade")
    }

    @MainActor
    func testUnlockColorPicker() {
        let app = application()
        app.launchEnvironment["HANGAR_PRIVACY_UI_FIXTURE"] = "1"
        app.launchEnvironment["HANGAR_PRIVACY_SHIP"] = "blade"
        app.launchEnvironment["HANGAR_PRIVACY_TRANSITION_FRAME"] = "0.48"
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        app.buttons["Open Settings"].tap()
        app.buttons["settings.privacy"].tap()
        let color = app.descendants(matching: .any)["privacy.unlockColor"].firstMatch
        func revealColor() {
            for _ in 0..<12 {
                if color.exists && color.isHittable && color.frame.maxY < app.frame.maxY - 80 { break }
                app.swipeUp()
            }
            XCTAssertTrue(color.waitForExistence(timeout: 5))
        }
        revealColor()
        color.tap()
        for preset in ["white", "cyan", "blue", "purple", "pink", "red", "orange", "green"] {
            XCTAssertTrue(app.buttons["unlockColor.option.\(preset)"].exists)
        }
        captureReview(app, "Eight unlock color presets including red")
        app.buttons["unlockColor.option.green"].tap()
        XCTAssertEqual(color.value as? String, "Green")
        color.tap()
        app.buttons["unlockColor.option.red"].tap()
        XCTAssertEqual(color.value as? String, "Red")
        app.buttons["privacy.unlockShip"].tap()
        captureReview(app, "All six ships use the chosen unlock color")
        app.buttons["unlockShip.option.blade"].tap()
        app.navigationBars["Privacy & Security"].buttons["Settings"].tap()
        app.navigationBars["Settings"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        wait(for: [expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: app.buttons["Open Settings"])], timeout: 5)
        app.buttons["Open Settings"].tap()
        app.buttons["settings.privacy"].tap()
        revealColor()
        XCTAssertEqual(color.value as? String, "Red")
        color.tap()
        XCTAssertEqual(app.buttons["unlockColor.option.red"].value as? String, "Selected")
        app.buttons["unlockColor.option.red"].tap()
        let enabled = app.switches["privacy.enabled"].firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        enabled.tap() // Settings verification cancels on its first fixture attempt.
        XCTAssertEqual(enabled.value as? String, "0")
        enabled.tap()
        wait(for: [expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: enabled)], timeout: 5)
        app.buttons["privacy.lockNow"].tap()
        let retry = app.buttons["privacy.unlock"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        let transition = app.descendants(matching: .any)["privacy.unlockTransition"].firstMatch
        XCTAssertTrue(transition.waitForExistence(timeout: 5))
        XCTAssertEqual(transition.value as? String, "Esperia Blade")
        captureReview(app, "Blade reveal uses the saved preset color")
        transition.tap()
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        XCTAssertTrue(enabled.isHittable)
    }

    @MainActor
    func testWBCCUPullToRefreshEmptyResults() { verifyWBCCUPullToRefresh("empty", initial: "No WBCCU Deals") }

    @MainActor
    func testWBCCUPullToRefreshShortResults() { verifyWBCCUPullToRefresh("one", initial: "Initial Fighter") }

    @MainActor
    func testWBCCUPullToRefreshFailedLoad() { verifyWBCCUPullToRefresh("failed", initial: "Unable to Load Deals") }

    @MainActor
    private func verifyWBCCUPullToRefresh(_ scenario: String, initial: String) {
        let app = application()
        app.launchEnvironment["HANGAR_WBCCU_REFRESH_FIXTURE"] = scenario
        app.launch(); defer { app.terminate() }
        XCTAssertTrue(app.staticTexts[initial].waitForExistence(timeout: 10))
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.exists)
        func pullToRefresh() {
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
                .press(forDuration: 0.1, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        }
        pullToRefresh()
        XCTAssertTrue(app.staticTexts["Refreshed Fighter 2"].waitForExistence(timeout: 10))
        pullToRefresh()
        XCTAssertTrue(app.staticTexts["Refreshed Fighter 3"].waitForExistence(timeout: 10))
        captureReview(app, "WBCCU repeated pull-to-refresh — \(scenario)")
    }

    @MainActor
    func testWBCCUCancelledRefreshKeepsDealsAndCanRetry() { verifyWBCCUCancelledRefresh("cancelled") }

    @MainActor
    func testWBCCUURLCancelledRefreshKeepsDealsAndCanRetry() { verifyWBCCUCancelledRefresh("url-cancelled") }

    @MainActor
    private func verifyWBCCUCancelledRefresh(_ scenario: String) {
        let app = application()
        app.launchEnvironment["HANGAR_WBCCU_REFRESH_FIXTURE"] = scenario
        app.launch(); defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Initial Fighter"].waitForExistence(timeout: 10))
        let scroll = app.scrollViews.firstMatch
        func pullToRefresh() {
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
                .press(forDuration: 0.1, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        }
        pullToRefresh()
        XCTAssertTrue(app.staticTexts["Initial Fighter"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(app.buttons["Refresh WBCCU deals"].isEnabled)
        pullToRefresh()
        XCTAssertTrue(app.staticTexts["Refreshed Fighter 3"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        captureReview(app, "WBCCU cancellation is silent and next refresh succeeds — \(scenario)")
    }

    @MainActor
    func testUnlockAnimationSpeed() {
        let app = application()
        app.launch(); defer { app.terminate() }
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        app.buttons["Open Settings"].tap()
        app.buttons["settings.privacy"].tap()
        let toggle = app.switches["privacy.unlockSpeed.enabled"]
        func revealSpeedControl() {
            for _ in 0..<12 {
                if toggle.exists && toggle.isHittable && toggle.frame.maxY < app.frame.maxY - 80 { break }
                app.swipeUp()
            }
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        }
        revealSpeedControl()
        XCTAssertEqual(toggle.value as? String, "0")
        let slower = app.buttons["privacy.unlockSpeed.slower"]
        let faster = app.buttons["privacy.unlockSpeed.faster"]
        func revealAdjustment() {
            for _ in 0..<5 {
                if slower.exists && slower.isHittable && slower.frame.maxY < app.frame.maxY - 80 { break }
                app.swipeUp()
            }
        }
        XCTAssertFalse(slower.exists)
        toggle.tap()
        wait(for: [expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: toggle)], timeout: 5)
        revealAdjustment()
        XCTAssertTrue(slower.waitForExistence(timeout: 5))
        let value = app.staticTexts["privacy.unlockSpeed.value"]
        XCTAssertEqual(value.label, "1.0×")
        for _ in 0..<7 { slower.tap() }
        XCTAssertEqual(value.label, "0.3×")
        XCTAssertFalse(slower.isEnabled)
        for _ in 0..<17 { faster.tap() }
        XCTAssertEqual(value.label, "2.0×")
        XCTAssertFalse(faster.isEnabled)
        captureReview(app, "Unlock speed controls next to App Lock")
        app.navigationBars["Privacy & Security"].buttons["Settings"].tap()
        app.navigationBars["Settings"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        wait(for: [expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: app.buttons["Open Settings"])], timeout: 5)
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 5))
        app.buttons["Open Settings"].tap()
        app.buttons["settings.privacy"].tap()
        revealSpeedControl()
        XCTAssertEqual(toggle.value as? String, "1")
        revealAdjustment()
        XCTAssertEqual(value.label, "2.0×")
        toggle.tap()
        wait(for: [expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: toggle)], timeout: 5)
        XCTAssertFalse(slower.exists)
        toggle.tap()
        wait(for: [expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: toggle)], timeout: 5)
        XCTAssertEqual(value.label, "2.0×")
    }

    @MainActor
    func testEmailFeedbackPrivacyAndPreview() throws {
        let app = application()
        app.launch()
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        func reveal(_ element: XCUIElement, swipeUp: Bool = true, limit: Int = 6) {
            for _ in 0..<limit {
                if element.exists && element.isHittable { return }
                if swipeUp { app.swipeUp() } else { app.swipeDown() }
            }
        }
        app.buttons["Open Settings"].tap()
        let feedback = app.buttons["Feedback"].firstMatch
        reveal(feedback, limit: 12)
        XCTAssertTrue(feedback.waitForExistence(timeout: 10))
        feedback.tap()
        XCTAssertTrue(app.textViews["feedback.message"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["feedback.recipient"].exists)
        XCTAssertFalse(app.buttons["Copy email address"].exists)
        let initial = XCTAttachment(screenshot: app.screenshot())
        initial.name = "Feedback simplified Settings form"
        initial.lifetime = .keepAlways
        add(initial)
        let logs = app.descendants(matching: .any)["feedback.includeLogs"].firstMatch
        let details = app.descendants(matching: .any)["feedback.includeDetails"].firstMatch
        reveal(logs)
        XCTAssertEqual(logs.value as? String, "Not included")
        XCTAssertEqual(details.value as? String, "Not included")
        let message = app.textViews["feedback.message"]
        message.tap()
        message.typeText("A private feedback message for preview only.")
        XCTAssertTrue(app.buttons["Hide Keyboard"].waitForExistence(timeout: 5))
        app.buttons["Hide Keyboard"].tap()
        let preview = app.buttons["feedback.previewEmail"]
        reveal(preview)
        preview.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Diagnostic log: Not included")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Screenshots: 0")).firstMatch.exists)
        app.navigationBars.buttons.firstMatch.tap()
        reveal(logs, swipeUp: false)
        logs.tap()
        let toggled = XCTAttachment(screenshot: app.screenshot())
        toggled.name = "Feedback after diagnostic opt-in"
        toggled.lifetime = .keepAlways
        add(toggled)
        XCTAssertEqual(logs.value as? String, "Included")
        app.buttons["feedback.previewLogs"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Hangar Express diagnostic log")).firstMatch.waitForExistence(timeout: 5))
        let logPreview = XCTAttachment(screenshot: app.screenshot())
        logPreview.name = "Feedback diagnostic log preview"
        logPreview.lifetime = .keepAlways
        add(logPreview)
        app.navigationBars.buttons.firstMatch.tap()
        logs.tap()
        XCTAssertEqual(logs.value as? String, "Not included")
        XCTAssertFalse(app.buttons["feedback.previewLogs"].exists)
        for _ in 0..<6 {
            if details.isHittable && details.frame.minY >= app.navigationBars["Feedback"].frame.maxY { break }
            app.swipeDown()
        }
        details.tap()
        XCTAssertEqual(details.value as? String, "Included")
        let form = XCTAttachment(screenshot: app.screenshot())
        form.name = "Feedback message and optional details"
        form.lifetime = .keepAlways
        add(form)
        reveal(preview)
        preview.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Diagnostic log: Not included")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "App: Hangar Express")).firstMatch.exists)
        app.navigationBars.buttons.firstMatch.tap()
        let review = XCTAttachment(screenshot: app.screenshot())
        review.name = "Feedback attachment review"
        review.lifetime = .keepAlways
        add(review)
        // Inspect the simulator's no-Mail fallback only; never send an email.
        let continueButton = app.buttons["feedback.continue"]
        reveal(continueButton)
        if continueButton.label == "Share email draft" {
            continueButton.tap()
            XCTAssertTrue(app.alerts["Use another email app"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.alerts.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "support@example.invalid")).firstMatch.exists)
            app.alerts.buttons["Cancel"].tap()
        }
        app.navigationBars.buttons["Cancel"].tap()
        reveal(feedback)
        feedback.tap()
        XCTAssertTrue(logs.waitForExistence(timeout: 5))
        XCTAssertEqual(logs.value as? String, "Not included")
        XCTAssertEqual(details.value as? String, "Not included")
        XCTAssertEqual(app.textViews["feedback.message"].value as? String, "")
        app.navigationBars.buttons["Cancel"].tap()
        app.terminate()
    }

    @MainActor
    func testReferralRewardsLaddersAndLegacyViewOnly() throws {
        try verifyReferralRewards(lightMode: false)
    }

    @MainActor
    func testReferralRewardsLightAppearance() throws {
        try verifyReferralRewards(lightMode: true)
    }

    @MainActor
    private func verifyReferralRewards(lightMode: Bool) throws {
        let app = application()
        app.launchEnvironment["HANGAR_REFERRAL_UI_FIXTURE"] = "1"
        app.launchEnvironment["HANGAR_BENCHMARK_LIGHT_MODE"] = lightMode ? "1" : "0"
        for (key, name) in [("current_1", "referral-current-1"), ("current_2", "referral-current-2"), ("current_3", "referral-current-3"), ("current_10", "referral-current-10"), ("legacy_1", "referral-legacy-1"), ("legacy_25", "referral-legacy-25"), ("legacy_200", "referral-legacy-200")] {
            let url = try XCTUnwrap(Bundle(for: PerformanceUITests.self).url(forResource: name, withExtension: "jpg"))
            app.launchEnvironment["HANGAR_REFERRAL_ARTWORK_\(key)"] = try Data(contentsOf: url).base64EncodedString()
        }
        app.launch()
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        let tool = app.buttons["Referrals, Early Access"].firstMatch
        for _ in 0..<5 {
            if tool.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(tool.waitForExistence(timeout: 15))
        tool.tap()
        XCTAssertTrue(app.staticTexts["9 referrals"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["1 more to the next reward"].exists)
        let firstReward = app.descendants(matching: .any)["referrals.reward.current.1"].firstMatch
        XCTAssertTrue(firstReward.exists)
        XCTAssertTrue(firstReward.label.contains("CDS GCD-Army Medium Armor Set"))
        XCTAssertTrue(firstReward.label.contains("Milestone Reached"))
        let current = XCTAttachment(screenshot: app.screenshot())
        current.name = "New referral ladder — \(lightMode ? "light" : "dark")"
        current.lifetime = .keepAlways
        add(current)
        let legacyButton = app.buttons["referrals.ladder.legacy"]
        let currentButton = app.buttons["referrals.ladder.current"]
        // Hit empty space near each segment's edge, away from the centered text.
        legacyButton.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["View Only"].waitForExistence(timeout: 10))
        let legacyReward = app.descendants(matching: .any)["referrals.reward.legacy.1"].firstMatch
        XCTAssertTrue(legacyReward.exists)
        XCTAssertTrue(legacyReward.label.contains("Badger and Badges"))
        XCTAssertFalse(legacyReward.label.contains("Milestone Reached"))
        XCTAssertFalse(app.staticTexts["9 referrals"].exists)
        XCTAssertFalse(app.staticTexts["Milestone Reached"].exists)
        assertLegacyPictureRatio(app, threshold: 1, title: "Badger and Badges", expected: 285.0 / 120.0)
        let legacy = XCTAttachment(screenshot: app.screenshot())
        legacy.name = "Legacy referral ladder view only — \(lightMode ? "light" : "dark")"
        legacy.lifetime = .keepAlways
        add(legacy)
        for (threshold, title, ratio) in [(25, "Arena Commander Racing Package", 800.0 / 480.0), (200, "Ready For Battle", 560.0 / 392.0)] {
            let titleElement = app.staticTexts[title].firstMatch
            for _ in 0..<4 {
                if titleElement.exists && titleElement.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(titleElement.waitForExistence(timeout: 10))
            assertLegacyPictureRatio(app, threshold: threshold, title: title, expected: ratio)
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "Legacy picture \(threshold) — \(lightMode ? "light" : "dark")"
            picture.lifetime = .keepAlways
            add(picture)
        }
        for _ in 0..<5 {
            if currentButton.isHittable { break }
            app.swipeDown()
        }
        currentButton.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["9 referrals"].waitForExistence(timeout: 10))
        legacyButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10)).tap()
        XCTAssertTrue(app.staticTexts["View Only"].waitForExistence(timeout: 10))
        currentButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.90)).tap()
        XCTAssertTrue(app.staticTexts["9 referrals"].waitForExistence(timeout: 10))
        app.buttons["Done"].firstMatch.tap()
    }

    @MainActor
    func testAcquiredReferralOpensHangarDetailsAndHandlesMissingAndMultipleMatches() throws {
        let app = application()
        app.launchEnvironment["HANGAR_REFERRAL_UI_FIXTURE"] = "1"
        for (key, name) in [("current_1", "referral-current-1"), ("current_2", "referral-current-2"), ("current_3", "referral-current-3"), ("current_10", "referral-current-10")] {
            let url = try XCTUnwrap(Bundle(for: PerformanceUITests.self).url(forResource: name, withExtension: "jpg"))
            app.launchEnvironment["HANGAR_REFERRAL_ARTWORK_\(key)"] = try Data(contentsOf: url).base64EncodedString()
        }
        app.launch()
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        let tool = app.buttons["Referrals, Early Access"].firstMatch
        for _ in 0..<5 { if tool.isHittable { break }; app.swipeUp() }
        tool.tap()
        let first = app.descendants(matching: .any)["referrals.reward.current.1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        first.tap()
        XCTAssertTrue(app.navigationBars["CDS GCD-Army Medium Armor Set - Referral Reward"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["GCD-Army Helmet"].firstMatch.exists)
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "Referral reward using Hangar detail page"
        detail.lifetime = .keepAlways
        add(detail)
        app.navigationBars.buttons["Referrals"].firstMatch.tap()
        let missing = app.descendants(matching: .any)["referrals.reward.current.2"].firstMatch
        for _ in 0..<4 { if missing.isHittable { break }; app.swipeUp() }
        missing.tap()
        XCTAssertTrue(app.alerts["Hangar item unavailable"].waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        let multiple = app.descendants(matching: .any)["referrals.reward.current.3"].firstMatch
        for _ in 0..<4 { if multiple.isHittable { break }; app.swipeUp() }
        multiple.tap()
        XCTAssertTrue(app.staticTexts["Choose a Hangar item"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Pledge #2"].exists)
        XCTAssertTrue(app.staticTexts["Pledge #3"].exists)
        app.buttons["referrals.match.2"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Gladius Dunlevy Model - Referral Reward"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testStandardReferralToolShowsEarlyAccessPage() {
        let app = application()
        app.launchEnvironment["HANGAR_REFERRAL_UI_FIXTURE"] = "1"
        app.launchEnvironment["HANGAR_REFERRAL_STANDARD_ACCESS"] = "1"
        app.launch()
        assertOfflineFixture(app)
        app.buttons["Account"].firstMatch.tap()
        let tool = app.buttons["Referrals, Early Access"].firstMatch
        for _ in 0..<5 { if tool.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(tool.waitForExistence(timeout: 15))
        let badge = XCTAttachment(screenshot: app.screenshot())
        badge.name = "Referrals tool with Early Access badge"
        badge.lifetime = .keepAlways
        add(badge)
        tool.tap()
        XCTAssertTrue(app.navigationBars["Hangar Express Early Access"].waitForExistence(timeout: 15))
        let release = app.staticTexts["1.2.0"].firstMatch
        for _ in 0..<5 { if release.exists && release.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(release.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Expected release"].exists)
        XCTAssertEqual(app.staticTexts.matching(identifier: "TBD").count, 4)
        XCTAssertFalse(app.staticTexts["Referrals shows your progress and reward pictures for both ladders. Tap reached rewards to view matching Hangar items."].exists)
        XCTAssertTrue(app.staticTexts["Referrals"].exists)
        XCTAssertFalse(app.staticTexts["9 referrals"].exists)
        let page = XCTAttachment(screenshot: app.screenshot())
        page.name = "Early Access page includes Referrals"
        page.lifetime = .keepAlways
        add(page)
    }

    @MainActor
    private func assertLegacyPictureRatio(_ app: XCUIApplication, threshold: Int, title: String, expected: Double) {
        let card = app.descendants(matching: .any)["referrals.reward.legacy.\(threshold)"].firstMatch
        let label = app.staticTexts[title].firstMatch
        let correctProportions = NSPredicate { _, _ in
            guard card.exists, label.exists else { return false }
            // The title has a 16-point top inset below the picture.
            let imageHeight = label.frame.minY - card.frame.minY - 16
            return imageHeight > 0 && abs(Double(card.frame.width / imageHeight) - expected) < 0.03
        }
        let check = XCTNSPredicateExpectation(predicate: correctProportions, object: card)
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 10), .completed,
                       "Legacy picture must use its actual proportions, even with stale or missing catalog metadata")
    }

    @MainActor
    func testScrolling() {
        let app = application()
        app.launch()
        assertOfflineFixture(app)
        XCTAssertTrue(app.buttons["Buy Back"].waitForExistence(timeout: 60))
        app.buttons["Buy Back"].firstMatch.tap()
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTMemoryMetric(application: app)], options: options) {
            app.swipeUp(velocity: .fast)
            app.swipeDown(velocity: .fast)
        }
    }

}
