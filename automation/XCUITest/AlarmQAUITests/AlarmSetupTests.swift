import XCTest

/// 테스트 알람 준비. 1단계는 탐색만: "+" 로 추가 화면을 열어 구조를 기록하고 저장 없이 취소한다.
final class AlarmSetupTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testExploreAddSheet() throws {
        let cfg = QAConfig.fromEnvironment()
        let d = AlarmListDriver(config: cfg)
        defer { QALog.attach(to: self, name: "setup_explore") }
        try d.launch(fresh: false)
        try d.openAlarmTab()

        let navButtons = d.app.navigationBars.buttons.allElementsBoundByIndex.map { ["label": $0.label, "id": $0.identifier] }
        QALog.emit("nav_buttons", ["buttons": navButtons])
        let addButton = d.app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@",
                                                                     ["추가", "Add", "알람 추가", "+"], ["Add"])).firstMatch
        guard addButton.waitForExistence(timeout: 3) else { throw QAError.safetyViolation("추가 버튼을 찾지 못함") }
        addButton.tap()
        sleep(2)

        let a = XCTAttachment(string: d.app.debugDescription)
        a.name = "add_sheet_tree.txt"; a.lifetime = .keepAlways
        add(a)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "add_sheet"; shot.lifetime = .keepAlways
        add(shot)

        QALog.emit("add_sheet", [
            "buttons": d.app.buttons.allElementsBoundByIndex.prefix(40).map { ["label": $0.label, "id": $0.identifier] },
            "pickers": d.app.pickerWheels.allElementsBoundByIndex.map { ["value": ($0.value as? String) ?? "", "id": $0.identifier] },
            "datePickers": d.app.datePickers.count,
            "textFields": d.app.textFields.allElementsBoundByIndex.map { ["label": $0.label, "value": ($0.value as? String) ?? "", "placeholder": $0.placeholderValue ?? ""] },
            "cells": d.app.cells.allElementsBoundByIndex.prefix(20).map { $0.label },
            "switches": d.app.switches.allElementsBoundByIndex.prefix(10).map { ["label": $0.label, "value": ($0.value as? String) ?? ""] }
        ])

        // 저장하지 않고 취소
        let cancel = d.app.buttons.matching(NSPredicate(format: "label IN %@", ["취소", "Cancel"])).firstMatch
        guard cancel.waitForExistence(timeout: 3) else { throw QAError.safetyViolation("취소 버튼을 찾지 못함 — 화면을 직접 닫아 주세요") }
        cancel.tap()
        sleep(1)
        let after = try d.snapshot()
        QALog.emit("explore_done", ["switches_visible": after.switches.count, "sheet_closed": !cancel.exists])
    }
}

extension AlarmSetupTests {
    /// 2단계 탐색: 추가 화면 → 사운드 목록 구조 기록 → 뒤로 → 취소(저장 안 함)
    func testExploreSoundPicker() throws {
        let cfg = QAConfig.fromEnvironment()
        let d = AlarmListDriver(config: cfg)
        defer { QALog.attach(to: self, name: "setup_explore_sound") }
        try d.launch(fresh: false)
        try d.openAlarmTab()
        let addButton = d.app.navigationBars.buttons["추가"]
        guard addButton.waitForExistence(timeout: 3) else { throw QAError.safetyViolation("추가 버튼 없음") }
        addButton.tap()
        let cancel = d.app.buttons["Cancel"]
        guard cancel.waitForExistence(timeout: 3) else { throw QAError.safetyViolation("추가 화면이 열리지 않음") }
        defer {
            // 어떤 경우에도 저장하지 않고 닫는다
            let back = d.app.navigationBars.buttons.element(boundBy: 0)
            if !d.app.buttons["Cancel"].exists && back.exists { back.tap(); sleep(1) }
            if d.app.buttons["Cancel"].exists { d.app.buttons["Cancel"].tap() }
        }
        let sound = d.app.cells.containing(.staticText, identifier: "사운드").firstMatch
        guard sound.waitForExistence(timeout: 3) else { throw QAError.safetyViolation("사운드 칸 없음") }
        sound.tap()
        sleep(2)
        let a = XCTAttachment(string: d.app.debugDescription); a.name = "sound_tree.txt"; a.lifetime = .keepAlways; add(a)
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.name = "sound_screen"; s.lifetime = .keepAlways; add(s)
        let none = d.app.cells.containing(.staticText, identifier: "없음")
        QALog.emit("sound_screen", [
            "nav": d.app.navigationBars.allElementsBoundByIndex.map { $0.identifier },
            "nav_buttons": d.app.navigationBars.buttons.allElementsBoundByIndex.map { $0.label },
            "none_cells": none.count,
            "first_cells": d.app.cells.allElementsBoundByIndex.prefix(12).map { $0.label }
        ])
    }
}

// MARK: - 테스트 알람 생성·삭제
// 안전: 소리 "없음", 다시 알림 끔, 저장 직후 목록에서 OFF 로 전환·확인. 실패하면 그 알람을 지우고 멈춘다.
extension AlarmSetupTests {
    /// 휠 값 목록은 "00"~"23" 처럼 숫자만, 표시 value 는 "03시" 처럼 단위가 붙는다.
    private func wheelSet(_ wheel: XCUIElement, _ number: Int) -> Bool {
        let v = String(format: "%02d", number)
        wheel.adjust(toPickerWheelValue: v)
        return ((wheel.value as? String) ?? "").hasPrefix(v)
    }

    private func qaSwitch(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.switches.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    }

    /// 알람 하나를 만든다. 반환: 목록 스위치 레이블
    @discardableResult
    func createAlarm(_ d: AlarmListDriver, hour: Int, minute: Int, label: String) throws -> String {
        let app = d.app
        let addButton = app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "추가")).firstMatch
        guard addButton.waitForExistence(timeout: 5) else {
            QALog.emit("add_missing", ["buttons": app.buttons.allElementsBoundByIndex.prefix(30).map { $0.label },
                                       "navs": app.navigationBars.allElementsBoundByIndex.map { $0.identifier }])
            let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.name = "add_missing"; s.lifetime = .keepAlways; add(s)
            throw QAError.safetyViolation("추가 버튼 없음")
        }
        addButton.tap()
        guard app.buttons["Cancel"].waitForExistence(timeout: 3) else { throw QAError.safetyViolation("추가 화면 안 열림") }
        var saved = false
        defer { if !saved, app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() } }

        let wheels = app.pickerWheels.allElementsBoundByIndex
        guard wheels.count >= 2 else { throw QAError.safetyViolation("시간 휠 \(wheels.count)개") }
        guard wheelSet(wheels[0], hour), wheelSet(wheels[1], minute) else {
            QALog.emit("wheel_fail", ["h": (wheels[0].value as? String) ?? "", "m": (wheels[1].value as? String) ?? ""])
            throw QAError.safetyViolation("시간 휠 설정 실패")
        }

        let field = app.textFields.firstMatch
        field.tap()
        if let cur = field.value as? String, !cur.isEmpty, cur != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: cur.count))
        }
        field.typeText(label + "\n")

        let snooze = app.switches["다시 알림"]
        if snooze.exists, (snooze.value as? String) == "1" { snooze.tap() }
        guard (snooze.value as? String) == "0" else { throw QAError.safetyViolation("다시 알림 끄기 실패") }

        app.cells.containing(.staticText, identifier: "사운드").firstMatch.tap()
        let none = app.cells.containing(.staticText, identifier: "없음").firstMatch
        guard none.waitForExistence(timeout: 3) else { throw QAError.safetyViolation("사운드 '없음' 없음") }
        none.tap()
        app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "알람 추가")).firstMatch.tap()
        guard app.buttons["Cancel"].waitForExistence(timeout: 3) else { throw QAError.safetyViolation("추가 화면 복귀 실패") }
        let soundValue = app.cells.containing(.staticText, identifier: "사운드").firstMatch.staticTexts.allElementsBoundByIndex.map { $0.label }
        guard soundValue.contains("없음") else {
            QALog.emit("sound_fail", ["texts": soundValue]); throw QAError.safetyViolation("사운드가 '없음'이 아님")
        }

        app.buttons["Save"].tap()
        saved = true
        sleep(1)

        // 저장 직후 OFF 로 전환·확인: 시각순 스크롤로 화면 가운데로 가져온 뒤 스위치 요소를 누른다
        let sw = qaSwitch(app, label)
        guard sw.waitForExistence(timeout: 3) else { throw QAError.noTestAlarm(label) }
        _ = try d.scrollUntilVisible(label: sw.label)
        _ = try d.waitForSettle()
        for _ in 0..<2 where (sw.value as? String) == "1" {
            guard sw.isHittable else { break }
            sw.tap(); sleep(1)
        }
        guard (sw.value as? String) == "0", app.navigationBars.matching(identifier: "알람").count > 0 else {
            QALog.emit("off_fail_deleting", ["label": label])
            try deleteAlarm(d, label: label)
            throw QAError.safetyViolation("OFF 전환 실패 → \(label) 삭제 후 중단")
        }
        QALog.emit("alarm_created", ["label": label, "switch_label": sw.label, "on": false, "sound": "없음", "snooze": false])
        return sw.label
    }

    func deleteAlarm(_ d: AlarmListDriver, label: String) throws {
        guard label.contains(d.config.marker) else { throw QAError.safetyViolation("QA 표식 없는 알람 삭제 금지: \(label)") }
        let app = d.app
        let full = qaSwitch(app, label).label
        _ = try d.scrollUntilVisible(label: full)
        _ = try d.waitForSettle()
        let cell = app.cells.containing(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        guard cell.waitForExistence(timeout: 3), cell.isHittable else { throw QAError.noTestAlarm(label) }
        cell.swipeLeft()
        let del = app.buttons.matching(NSPredicate(format: "label IN %@", ["삭제", "Delete"])).firstMatch
        guard del.waitForExistence(timeout: 3) else { throw QAError.safetyViolation("삭제 버튼 없음: \(label)") }
        del.tap()
        sleep(1)
        QALog.emit("alarm_deleted", ["label": label, "gone": !qaSwitch(app, label).exists])
    }

    /// QA_CREATE_COUNT(기본 1)개를 3시 1분부터 만든다. 이미 있는 레이블은 건너뛴다.
    func testCreateTestAlarms() throws {
        let cfg = QAConfig.fromEnvironment()
        guard cfg.allowToggle else { throw XCTSkip("QA_ALLOW_TOGGLE=1 필요") }
        let n = Int(ProcessInfo.processInfo.environment["QA_CREATE_COUNT"] ?? "1") ?? 1
        let d = AlarmListDriver(config: cfg)
        defer { QALog.attach(to: self, name: "setup_create") }
        try d.launch(fresh: true)
        try d.openAlarmTab()
        let env = ProcessInfo.processInfo.environment
        let hour = Int(env["QA_CREATE_HOUR"] ?? "3") ?? 3            // 시각 = hour:(minStart + k)
        let minStart = Int(env["QA_CREATE_MIN_START"] ?? "1") ?? 1
        let numStart = Int(env["QA_CREATE_NUM_START"] ?? "1") ?? 1    // 레이블 번호 = numStart + k
        for k in 0..<n {
            let label = String(format: "%@_%02d", cfg.marker, numStart + k)
            if qaSwitch(d.app, label).exists { QALog.emit("alarm_exists", ["label": label]); continue }
            try createAlarm(d, hour: hour, minute: minStart + k, label: label)
        }
        // 최종 안전 검사: 모든 QA 알람 OFF
        let all = d.app.switches.matching(NSPredicate(format: "label CONTAINS %@", cfg.marker)).allElementsBoundByIndex
        let on = all.filter { ($0.value as? String) == "1" }.map { $0.label }
        let anyOn = d.app.switches.allElementsBoundByIndex.filter { ($0.value as? String) == "1" }.map { $0.label }
        QALog.emit("qa_alarms_final", ["count": all.count, "on": on, "all_switches_on": anyOn])
        XCTAssertTrue(on.isEmpty, "켜진 QA 알람: \(on)")
    }

    func testDeleteTestAlarms() throws {
        let cfg = QAConfig.fromEnvironment()
        guard cfg.allowToggle else { throw XCTSkip("QA_ALLOW_TOGGLE=1 필요") }
        let d = AlarmListDriver(config: cfg)
        defer { QALog.attach(to: self, name: "setup_delete") }
        try d.launch(fresh: true)
        try d.openAlarmTab()
        while true {
            let sw = d.app.switches.matching(NSPredicate(format: "label CONTAINS %@", cfg.marker)).firstMatch
            guard sw.exists else { break }
            let label = sw.label.components(separatedBy: ", ").last ?? sw.label
            try deleteAlarm(d, label: label)
        }
    }
}

extension AlarmSetupTests {
    /// 모든 QA_TEST 알람을 OFF 로 만든다. 스위치가 화면에 보일 때까지 목록을 조금씩 움직여 좌표로 탭한다.
    func testEnsureQAAlarmsOff() throws {
        let cfg = QAConfig.fromEnvironment()
        guard cfg.allowToggle else { throw XCTSkip("QA_ALLOW_TOGGLE=1 필요") }
        let d = AlarmListDriver(config: cfg)
        defer { QALog.attach(to: self, name: "ensure_off") }
        try d.launch(fresh: true)
        try d.openAlarmTab()
        let q = d.app.switches.matching(NSPredicate(format: "label CONTAINS %@", cfg.marker))
        let all = q.allElementsBoundByIndex
        QALog.emit("qa_before", ["items": all.map { ["label": $0.label, "value": ($0.value as? String) ?? "?", "frame": $0.frame.logDict] }])
        for label in all.filter({ ($0.value as? String) == "1" }).map({ $0.label }) {
            _ = try d.scrollUntilVisible(label: label)
            _ = try d.waitForSettle()
            // 좌표 대신 스위치 요소 자체를 누른다(요소의 hit point = 스위치 중앙)
            let el = d.app.switches.matching(NSPredicate(format: "label == %@", label)).firstMatch
            for _ in 0..<2 where (el.value as? String) == "1" {
                guard el.isHittable else { break }
                el.tap(); sleep(1)
            }
            QALog.emit("ensure_off", ["label": label, "value": (el.value as? String) ?? "?",
                                      "navs": d.app.navigationBars.allElementsBoundByIndex.map { $0.identifier }])
        }
        let on = q.allElementsBoundByIndex.filter { ($0.value as? String) == "1" }.map { $0.label }
        QALog.emit("qa_after", ["count": q.count, "on": on])
        XCTAssertTrue(on.isEmpty, "아직 켜진 QA 알람: \(on)")
    }
}

extension AlarmSetupTests {
    /// 진단(탭 없음): QA_TEST_03 근처 화면과 트리를 기록한다.
    func testInspectQARow() throws {
        let cfg = QAConfig.fromEnvironment()
        let d = AlarmListDriver(config: cfg)
        defer { QALog.attach(to: self, name: "inspect") }
        try d.launch(fresh: true)
        try d.openAlarmTab()
        let label = ProcessInfo.processInfo.environment["QA_INSPECT_LABEL"] ?? "QA_TEST_03"
        let full = d.app.switches.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch.label
        _ = try d.scrollUntilVisible(label: full)
        let snap = try d.snapshot()
        QALog.emit("inspect", ["navs": d.app.navigationBars.allElementsBoundByIndex.map { $0.identifier },
                               "rows": snap.switches.filter { $0.frame.midY > 100 && $0.frame.midY < 850 }.map { $0.logDict }])
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.name = "inspect"; s.lifetime = .keepAlways; add(s)
        let t = XCTAttachment(string: d.app.debugDescription); t.name = "inspect_tree.txt"; t.lifetime = .keepAlways; add(t)
    }
}
