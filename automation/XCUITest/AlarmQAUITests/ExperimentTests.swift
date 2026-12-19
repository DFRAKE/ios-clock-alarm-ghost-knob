import XCTest

/// 실험 계획(JSON)을 받아 시행을 차례로 실행한다. LLM 없이 독립 실행된다.
///
/// 계획 형식 (호스트의 scripts/make_plan.py 가 만든다):
/// {"experiment":"E01","trials":[{"id":"E01-0001","steps":[
///    {"op":"top"}, {"op":"scroll","pt":120}, {"op":"toggle","label":"QA_TEST_00"},
///    {"op":"wait","s":1.5}, {"op":"snapshot"}, {"op":"screenshot"}, {"op":"relaunch"} ]}]}
///
/// 재개: 호스트가 완료된 시행 수를 QA_START_TRIAL 로 넘기면 그 번호부터 실행한다.
/// 안전: 시행 전 모든 알람 상태를 기록하고, 예외가 나면 즉시 멈춘 뒤 테스트 알람만 복구한다.
final class ExperimentTests: XCTestCase {

    struct Plan: Decodable {
        let experiment: String
        let trials: [Trial]
    }
    struct Trial: Decodable {
        let id: String
        let steps: [Step]
    }
    struct Step: Decodable {
        let op: String
        let pt: Double?
        let label: String?
        let s: Double?
        let y: Double?
        let delay: Double?
        let vel: Double?
        let hold: Double?
        let mode: String?
    }

    override func setUp() { continueAfterFailure = false }

    func testRunPlan() throws {
        let cfg = QAConfig.fromEnvironment()
        guard let json = cfg.planJSON, let data = json.data(using: .utf8) else {
            throw XCTSkip("QA_PLAN_B64 가 없어 실험을 건너뜀")
        }
        let plan = try JSONDecoder().decode(Plan.self, from: data)
        let driver = AlarmListDriver(config: cfg)
        if ProcessInfo.processInfo.environment["QA_FAST_TAP"] == "1" { _ = FastTap.disableQuiescenceWait() }
        addTeardownBlock { driver.ensureAllTestAlarmsOff() }
        defer { QALog.attach(to: self, name: "experiment_\(plan.experiment)") }

        try driver.launch(fresh: true)
        driver.logScreenGeometry()
        try driver.openAlarmTab()
        let baseline = try driver.allSwitchStates()
        guard baseline.keys.contains(where: { $0.contains(cfg.marker) }) else { throw QAError.noTestAlarm(cfg.marker) }
        QALog.emit("baseline", ["experiment": plan.experiment, "states": baseline])

        var failure: Error? = nil
        for (i, trial) in plan.trials.enumerated() where i >= cfg.startTrial {
            QALog.emit("trial_begin", ["trial": trial.id, "seq": i])
            do {
                for (k, step) in trial.steps.enumerated() {
                    try run(step, k: k, trial: trial.id, driver: driver)
                }
                QALog.emit("trial_end", ["trial": trial.id, "seq": i, "status": "ok"])
            } catch {
                QALog.emit("trial_end", ["trial": trial.id, "seq": i, "status": "error", "error": "\(error)"])
                failure = error
                break   // 안전 정지
            }
        }

        _ = driver.ensureAllTestAlarmsOff()
        let now = try driver.allSwitchStates()
        let mismatched = baseline.filter { now[$0.key] != nil && now[$0.key] != $0.value }.map { $0.key }
        QALog.emit("final_check", ["mismatched": mismatched, "on_now": now.filter { $0.value }.map { $0.key }])
        if let f = failure { throw f }
        XCTAssertTrue(mismatched.isEmpty, "기준 상태와 다른 알람: \(mismatched)")
    }

    private func run(_ step: Step, k: Int, trial: String, driver: AlarmListDriver) throws {
        switch step.op {
        case "top":
            try driver.scrollToTop()
        case "align":     // {"op":"align","label":"QA_TEST_01","y":209.82}
            guard let label = step.label, let y = step.y else { throw QAError.safetyViolation("align 인자 부족") }
            let got = try driver.align(label: label, toY: y)
            QALog.emit("step", ["trial": trial, "k": k, "op": "align", "label": label, "target_y": y, "mid_y": got])
        case "scroll":
            let total = try driver.scroll(toTotal: step.pt ?? 0)
            QALog.emit("step", ["trial": trial, "k": k, "op": "scroll", "requested_pt": step.pt ?? 0, "measured_pt": total])
        case "scroll_raw":   // 보정 없이 한 번만 드래그(입력 거리와 실제 거리 차이 측정용)
            let r = try driver.scroll(by: step.pt ?? 0, velocity: step.vel ?? 150, hold: step.hold ?? 1.0)
            QALog.emit("step", ["trial": trial, "k": k, "op": "scroll_raw", "requested_pt": step.pt ?? 0,
                                "measured_pt": r.measured ?? NSNull()])
        case "drag_toggle":   // {"op":"drag_toggle","pt":50,"label":"QA_TEST_04","delay":0.8}
            guard let short = step.label else { throw QAError.safetyViolation("drag_toggle 에 label 없음") }
            _ = try driver.dragThenToggle(distance: step.pt ?? 50, label: short, delay: step.delay ?? 0)
        case "toggle":
            guard let short = step.label else { throw QAError.safetyViolation("toggle 에 label 없음") }
            let label = driver.app.switches.matching(NSPredicate(format: "label CONTAINS %@", short)).firstMatch.label
            let r = try driver.toggle(label: label)
            QALog.emit("step", ["trial": trial, "k": k, "op": "toggle", "label": label,
                                "target_mid_y_pt": Double(r.before.frame.midY), "latency_s": r.latency])
        case "press_toggle":  // {"op":"press_toggle","label":"QA_TEST_04","mode":"press","s":0.15}
            guard let short = step.label else { throw QAError.safetyViolation("press_toggle 에 label 없음") }
            var r = try driver.pressToggle(label: short, mode: step.mode ?? "tap", dur: step.s ?? 0)
            r["trial"] = trial; r["k"] = k
            QALog.emit("step", r.merging(["op": "press_toggle"]) { a, _ in a })
        case "wait":
            Thread.sleep(forTimeInterval: step.s ?? 0.5)
        case "snapshot":
            let s = try driver.snapshot()
            QALog.emit("step", ["trial": trial, "k": k, "op": "snapshot", "switches": s.switches.map { $0.logDict }])
        case "screenshot":
            let shot = XCUIScreen.main.screenshot()
            let a = XCTAttachment(screenshot: shot)
            a.name = "\(trial)_k\(k)"; a.lifetime = .keepAlways
            add(a)
            QALog.emit("step", ["trial": trial, "k": k, "op": "screenshot", "name": a.name ?? ""])
        case "relaunch":
            try driver.launch(fresh: true)
            try driver.openAlarmTab()
        default:
            throw QAError.safetyViolation("알 수 없는 op: \(step.op)")
        }
    }
}
