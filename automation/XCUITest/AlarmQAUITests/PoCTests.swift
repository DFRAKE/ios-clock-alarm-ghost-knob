import XCTest

/// Phase 1 PoC. 단계마다 QALOG `poc_step` 을 남기고, 실패하면 그 단계에서 멈춘다.
///  1 러너 실행  2 대상 앱 실행  3 알람 탭  4 접근성 트리  5 행·스위치 식별
///  6 좌표·상태  7 정밀 스크롤  8 테스트 알람 ON/OFF 후 원상복구
/// 8단계는 QA_ALLOW_TOGGLE=1 일 때만 실행한다.
final class PoCTests: XCTestCase {
    var driver: AlarmListDriver!

    override func setUpWithError() throws {
        continueAfterFailure = false
        let cfg = QAConfig.fromEnvironment()
        driver = AlarmListDriver(config: cfg)
        if cfg.allowToggle {
            let d = driver!
            addTeardownBlock { d.ensureAllTestAlarmsOff() }   // 성공·실패와 무관하게 QA 알람 OFF 보장
        }
        QALog.emit("poc_step", ["step": 1, "name": "runner_started", "ok": true, "config": cfg.asLogFields])
    }

    override func tearDown() {
        QALog.attach(to: self, name: "poc")
        super.tearDown()
    }

    func testPoC() throws {
        func step(_ n: Int, _ name: String, _ body: () throws -> [String: Any]) throws {
            do {
                var f = try body(); f["step"] = n; f["name"] = name; f["ok"] = true
                QALog.emit("poc_step", f)
            } catch {
                QALog.emit("poc_step", ["step": n, "name": name, "ok": false, "error": "\(error)"])
                throw error
            }
        }

        try step(2, "launch_target") { try driver.launch(fresh: true); driver.logScreenGeometry(); return [:] }
        try step(3, "alarm_tab") { try driver.openAlarmTab(); return [:] }
        try step(4, "accessibility_tree") { try driver.dumpTree(into: self, name: "initial"); return [:] }

        var snap: ListSnapshot!
        try step(5, "identify_rows") {
            snap = try driver.snapshot()
            let tests = snap.switches.filter { $0.isTestAlarm }
            return ["switches": snap.switches.count, "test_switches": tests.count,
                    "with_cell": snap.switches.filter { $0.rowFrame != nil }.count]
        }
        try step(6, "coordinates_and_state") {
            let rows = snap.switches.compactMap { $0.rowFrame?.height }
            let pitches = zip(snap.switches.dropFirst(), snap.switches).map { Double($0.frame.midY - $1.frame.midY) }
            return ["row_heights_pt": rows.map(Double.init), "switch_pitch_pt": pitches,
                    "container": snap.container.logDict]
        }
        try step(7, "precise_scroll") {
            var results: [[String: Any]] = []
            for d in [40.0, 80.0, 120.0, -120.0, -80.0, -40.0] {
                let r = try driver.scroll(by: d)
                results.append(["requested": d, "measured": r.measured ?? NSNull()])
            }
            let total = try driver.scroll(toTotal: 100)
            try driver.scroll(by: -total)
            return ["trials": results, "corrected_total_for_100": total]
        }

        guard driver.config.allowToggle else {
            QALog.emit("poc_step", ["step": 8, "name": "toggle_and_restore", "ok": true, "skipped": "QA_ALLOW_TOGGLE!=1"])
            return
        }
        try step(8, "toggle_and_restore") {
            // 목록이 길어(190여 개) 맨 위로 가지 않고, 시각순 스크롤로 테스트 알람을 화면 가운데로 가져온다
            let q = driver.app.switches.matching(NSPredicate(format: "label CONTAINS %@", driver.config.marker))
            guard q.count > 0 else { throw QAError.noTestAlarm(driver.config.marker) }
            let label = q.element(boundBy: min(3, q.count - 1)).label
            _ = try driver.scrollUntilVisible(label: label)
            _ = try driver.waitForSettle()
            let first = try driver.toggle(label: label)
            Thread.sleep(forTimeInterval: 1.0)
            _ = try driver.waitForSettle()
            let second = try driver.toggle(label: label)
            let restored = second.after.isOn == first.before.isOn
            if !restored { throw QAError.stateDidNotChange("복구 실패: \(label)") }
            let anyOn = driver.app.switches.allElementsBoundByIndex.filter { ($0.value as? String) == "1" }.map { $0.label }
            return ["label": label, "initial_on": first.before.isOn, "restored": restored,
                    "latency_s": [first.latency, second.latency],
                    "target_mid_y_pt": Double(first.before.frame.midY), "all_switches_on_after": anyOn]
        }
    }
}
