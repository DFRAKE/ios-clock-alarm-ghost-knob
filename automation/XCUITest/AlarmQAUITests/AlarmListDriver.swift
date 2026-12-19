import XCTest

/// 한 시점의 알람 스위치 하나. 좌표는 논리 좌표 pt(화면 왼쪽 위 원점).
struct AlarmSwitch {
    let index: Int            // 화면에 보이는 순서(위→아래), 스냅샷마다 바뀔 수 있다
    let label: String
    let identifier: String
    let isOn: Bool
    let frame: CGRect         // 스위치 프레임
    let rowFrame: CGRect?     // 스위치를 담은 셀 프레임(셀이 없으면 nil)
    let isTestAlarm: Bool

    var logDict: [String: Any] {
        var d: [String: Any] = ["index": index, "label": label, "identifier": identifier,
                                "on": isOn, "frame": frame.logDict, "test": isTestAlarm]
        if let r = rowFrame { d["row_frame"] = r.logDict }
        return d
    }
}

struct ListSnapshot {
    let switches: [AlarmSwitch]
    let container: CGRect      // 스크롤 영역(테이블/컬렉션 뷰) 프레임
    let takenAt: TimeInterval  // mono

    func find(_ label: String) -> AlarmSwitch? { switches.first { $0.label == label } }
    /// 스위치 전체가 컨테이너 안에 들어와 있고, 위·아래 여백(내비/탭 바 겹침 방지)도 지키는지.
    func isSafelyVisible(_ s: AlarmSwitch, margin: CGFloat = 8) -> Bool {
        s.frame.minY >= container.minY + margin && s.frame.maxY <= container.maxY - margin
    }
}

struct ScrollResult {
    let requested: Double      // 입력한 드래그 거리(pt, 양수 = 목록을 위로 밀어 아래 내용이 보임)
    let measured: Double?      // 기준 스위치의 실제 이동량(pt). 공통 기준이 없으면 nil
    let referenceLabel: String?
    let startPoint: CGPoint
    let endPoint: CGPoint
}

/// 알람 목록 조작. 읽기는 XCUIElement.snapshot() 한 번으로 해서 빠르고 일관되게 한다.
final class AlarmListDriver {
    let app: XCUIApplication
    let config: QAConfig

    init(config: QAConfig) {
        self.config = config
        self.app = XCUIApplication(bundleIdentifier: config.bundleID)
    }

    // MARK: - 실행·탐색

    func launch(fresh: Bool) throws {
        if fresh { app.terminate() }
        app.activate()
        guard app.wait(for: .runningForeground, timeout: 10) else {
            throw QAError.appNotFound("\(config.bundleID) state=\(app.state.rawValue)")
        }
        QALog.emit("app_foreground", ["bundle_id": config.bundleID, "fresh": fresh])
    }

    func openAlarmTab() throws {
        // 시계 앱은 재실행해도 이전 화면(저장 안 된 '알람 추가' 등)을 복원한다. 저장 없이 닫는다.
        for _ in 0..<2 {
            let cancel = app.buttons["Cancel"]
            if cancel.exists && app.navigationBars.matching(NSPredicate(format: "identifier IN %@", ["알람 추가", "알람 편집"])).count > 0 {
                cancel.tap(); sleep(1)
                QALog.emit("dismissed_unsaved_sheet")
            } else if app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "알람 추가")).count > 0 {
                app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "알람 추가")).firstMatch.tap(); sleep(1)
            } else { break }
        }
        for name in config.tabLabels {
            let b = app.tabBars.buttons[name]
            if b.waitForExistence(timeout: 2) {
                if !b.isSelected { b.tap() }
                QALog.emit("tab_selected", ["label": name])
                return
            }
        }
        // 탭 바 버튼 이름이 다를 수 있어 실제 목록을 남긴다.
        let names = app.tabBars.buttons.allElementsBoundByIndex.map { $0.label }
        QALog.emit("tab_not_found", ["candidates": config.tabLabels, "found": names])
        throw QAError.tabNotFound(names)
    }

    func logScreenGeometry() {
        let shot = XCUIScreen.main.screenshot()
        let win = app.windows.firstMatch.frame
        QALog.emit("screen", [
            "image_pt": ["w": Double(shot.image.size.width), "h": Double(shot.image.size.height)],
            "image_scale": Double(shot.image.scale),
            "window_pt": win.logDict,
            "note": "px = pt * image_scale (녹화 영상이 다운스케일되면 영상폭/window_w 로 다시 계산)"
        ])
    }

    // MARK: - 읽기

    func snapshot() throws -> ListSnapshot {
        let root = try app.snapshot()
        var switches: [(XCUIElementSnapshot, CGRect?)] = []
        var container: CGRect? = nil

        func walk(_ s: XCUIElementSnapshot, cell: CGRect?) {
            var cellFrame = cell
            switch s.elementType {
            case .cell: cellFrame = s.frame
            case .table, .collectionView, .scrollView:
                // 가장 큰 스크롤 영역을 목록으로 본다.
                if container == nil || s.frame.height * s.frame.width > container!.height * container!.width {
                    container = s.frame
                }
            case .switch:
                switches.append((s, cellFrame))
            default: break
            }
            for c in s.children { walk(c, cell: cellFrame) }
        }
        walk(root, cell: nil)

        // 실기기 시계 앱은 목록 전체(185개 등)를 트리에 노출하고, 멀리 떨어진 행은
        // 자리표시 프레임(예: x=0, y=-5876)을 준다. 스위치는 화면 오른쪽 절반에 있으므로
        // 그 밖의 프레임과 화면에서 한 화면 높이 이상 떨어진 것은 버린다(헤더 밑 숨은 행은 남긴다).
        let screen = root.frame
        let sorted = switches
            .filter { $0.0.frame.minX > screen.midX && $0.0.frame.midY > screen.minY - screen.height
                      && $0.0.frame.midY < screen.maxY + screen.height }
            .sorted { $0.0.frame.midY < $1.0.frame.midY }
        let items = sorted.enumerated().map { i, pair -> AlarmSwitch in
            let (s, cell) = pair
            let label = s.label
            let on = (s.value as? String) == "1" || (s.value as? NSNumber)?.boolValue == true
            return AlarmSwitch(index: i, label: label, identifier: s.identifier, isOn: on,
                               frame: s.frame, rowFrame: cell,
                               isTestAlarm: label.contains(config.marker))
        }
        return ListSnapshot(switches: items, container: container ?? root.frame,
                            takenAt: ProcessInfo.processInfo.systemUptime)
    }

    /// 접근성 트리 원문과 스위치 목록을 첨부로 남긴다.
    func dumpTree(into testCase: XCTestCase, name: String) throws {
        let a = XCTAttachment(string: app.debugDescription)
        a.name = "\(name)_tree.txt"; a.lifetime = .keepAlways
        testCase.add(a)
        let snap = try snapshot()
        QALog.emit("tree_dump", ["name": name, "container": snap.container.logDict,
                                 "switch_count": snap.switches.count,
                                 "switches": snap.switches.map { $0.logDict }])
    }

    // MARK: - 스크롤

    /// 지정 거리만큼 드래그하고 끝에서 잠시 멈춰 관성 스크롤을 막는다.
    /// 실제 이동량은 드래그 전후 같은 스위치의 midY 차이로 잰다(입력 거리와 구분).
    @discardableResult
    func scroll(by distance: Double, velocity: Double = 150, hold: Double = 1.0,
                xFraction: Double = 0.3) throws -> ScrollResult {
        let before = try snapshot()
        let c = before.container
        let maxLen = Double(c.height) - 120
        precondition(abs(distance) <= maxLen, "한 번의 드래그는 \(Int(maxLen))pt 이하로 나눠서 요청")

        let x = Double(c.minX) + Double(c.width) * xFraction
        let midY = Double(c.midY)
        let startY = midY + distance / 2
        let endY = midY - distance / 2
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: x, dy: startY))
        let end = origin.withOffset(CGVector(dx: x, dy: endY))

        QALog.emit("scroll_begin", ["requested_pt": distance, "velocity_pps": velocity, "hold_s": hold,
                                    "start": ["x": x, "y": startY], "end": ["x": x, "y": endY]])
        start.press(forDuration: 0.05, thenDragTo: end,
                    withVelocity: XCUIGestureVelocity(CGFloat(velocity)),
                    thenHoldForDuration: hold)
        let after = try waitForSettle()

        // 전후에 모두 보이는 스위치 중 화면 중앙에 가까운 것을 기준으로 삼는다.
        var ref: (String, Double)? = nil
        var bestDist = Double.infinity
        for s in before.switches {
            guard let t = after.find(s.label) else { continue }
            let d = abs(Double(s.frame.midY) - midY)
            if d < bestDist { bestDist = d; ref = (s.label, Double(s.frame.midY - t.frame.midY)) }
        }
        let r = ScrollResult(requested: distance, measured: ref?.1, referenceLabel: ref?.0,
                             startPoint: CGPoint(x: x, y: startY), endPoint: CGPoint(x: x, y: endY))
        QALog.emit("scroll_end", ["requested_pt": distance, "measured_pt": r.measured ?? NSNull(),
                                  "reference": r.referenceLabel ?? NSNull(),
                                  "error_pt": r.measured.map { $0 - distance } ?? NSNull()])
        return r
    }

    /// 관성 스크롤이 끝날 때까지 기다린다: 보이는 스위치들의 midY 가 연속 두 번 같으면 정지로 본다.
    func waitForSettle(timeout: TimeInterval = 4.0, interval: TimeInterval = 0.15) throws -> ListSnapshot {
        let t0 = ProcessInfo.processInfo.systemUptime
        var last = try snapshot()
        while ProcessInfo.processInfo.systemUptime - t0 < timeout {
            Thread.sleep(forTimeInterval: interval)
            let cur = try snapshot()
            let a = last.switches.map { ($0.label, $0.frame.midY) }
            let b = cur.switches.map { ($0.label, $0.frame.midY) }
            if a.count == b.count && zip(a, b).allSatisfy({ $0.0 == $1.0 && abs($0.1 - $1.1) < 0.5 }) {
                QALog.emit("settled", ["waited_s": ProcessInfo.processInfo.systemUptime - t0])
                return cur
            }
            last = cur
        }
        QALog.emit("settle_timeout", ["waited_s": timeout])
        return last
    }

    /// 목표 이동량에 맞을 때까지 작은 보정 드래그를 반복한다. 반환값은 누적 실측 이동량.
    func scroll(toTotal target: Double, tolerance: Double = 2, maxCorrections: Int = 4) throws -> Double {
        var total = 0.0
        var remaining = target
        var attempt = 0
        while abs(remaining) > tolerance && attempt <= maxCorrections {
            let r = try scroll(by: remaining, velocity: attempt == 0 ? 150 : 80)
            guard let m = r.measured else { break }
            total += m
            if abs(m) < 0.5 { break }          // 끝에 닿아 더 안 움직임
            remaining = target - total
            attempt += 1
        }
        QALog.emit("scroll_corrected", ["target_pt": target, "total_pt": total,
                                        "residual_pt": target - total, "corrections": attempt])
        return total
    }

    /// "HH:MM, 레이블" 에서 분 단위 시각을 얻는다.
    static func minutes(of label: String) -> Int? {
        let p = label.prefix(5).split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    /// 목록이 시각순이라는 점을 이용해, 보이는 행의 시각과 비교하며 목표 행이 화면 안쪽에 올 때까지 움직인다.
    func scrollUntilVisible(label: String, maxMoves: Int = 80) throws -> AlarmSwitch {
        guard let target = AlarmListDriver.minutes(of: label) else { throw QAError.noTestAlarm(label) }
        for _ in 0..<maxMoves {
            let snap = try snapshot()
            if let s = snap.find(label), snap.isSafelyVisible(s, margin: 150) { return s }
            let visible = snap.switches.filter { $0.frame.midY > 150 && $0.frame.midY < 800 }
            let times = visible.compactMap { AlarmListDriver.minutes(of: $0.label) }
            guard let lo = times.min(), let hi = times.max() else { try scroll(by: -300); continue }
            if let s = snap.find(label) {           // 화면 근처에 있으나 가장자리 → 가운데로
                try scroll(by: Double(s.frame.midY) - 466)
            } else if target < lo {                 // 위쪽(이른 시각)에 있음 → 손가락을 아래로
                let rows = Double(lo - target) > 60 ? 600.0 : 300.0
                try scroll(by: -rows, velocity: 1500, hold: 0.5)
            } else if target > hi {
                let rows = Double(target - hi) > 60 ? 600.0 : 300.0
                try scroll(by: rows, velocity: 1500, hold: 0.5)
            } else {
                try scroll(by: 100)
            }
        }
        throw QAError.safetyViolation("\(label) 를 화면에 가져오지 못함")
    }

    func scrollToTop(maxSwipes: Int = 10) throws {
        var last: Double? = nil
        for _ in 0..<maxSwipes {
            let first = try snapshot().switches.first?.frame.midY
            if let f = first, let l = last, abs(Double(f) - l) < 0.5 { break }
            last = first.map(Double.init)
            app.swipeDown(velocity: .fast)
        }
        // 관성이 멈출 때까지 대기
        Thread.sleep(forTimeInterval: 0.8)
        QALog.emit("scrolled_to_top")
    }

    // MARK: - 토글

    /// 테스트 알람 스위치 하나를 탭한다. 대상 검증 → 탭 → 상태 변화 확인 → 다른 알람 불변 확인.
    @discardableResult
    func toggle(label: String, timeout: TimeInterval = 3.0) throws -> (before: AlarmSwitch, after: AlarmSwitch, latency: Double) {
        guard config.allowToggle else { throw QAError.safetyViolation("QA_ALLOW_TOGGLE=1 이 아님") }
        guard label.contains(config.marker) else { throw QAError.safetyViolation("표식 없는 알람: \(label)") }

        let snap = try snapshot()
        guard let target = snap.find(label) else { throw QAError.noTestAlarm(label) }
        guard snap.isSafelyVisible(target) else { throw QAError.safetyViolation("화면 가장자리에 걸린 스위치: \(label)") }
        let others = Dictionary(snap.switches.filter { !$0.isTestAlarm }.map { ($0.label, $0.isOn) },
                                uniquingKeysWith: { a, _ in a })

        let p = CGPoint(x: target.frame.midX, y: target.frame.midY)
        let t0 = ProcessInfo.processInfo.systemUptime
        QALog.emit("toggle_tap", ["label": label, "from_on": target.isOn, "tap": ["x": Double(p.x), "y": Double(p.y)],
                                  "switch": target.logDict])
        // 실기기(iOS 27)에서는 좌표 탭이 스위치를 바꾸지 못했다(2026-12-18 확인). 스위치 요소 자체를 누른다.
        // XCUITest 는 요소의 hit point(대개 중앙)를 누르므로 위에 기록한 좌표와 같다.
        let el = app.switches.matching(NSPredicate(format: "label == %@", label)).firstMatch
        guard el.exists, el.isHittable else { throw QAError.safetyViolation("누를 수 없는 스위치: \(label)") }
        el.tap()

        // 전체 스냅샷은 느리고(190여 행) 갱신이 늦어 변화를 놓친다. 그 스위치 하나의 value 를 직접 본다.
        var changed = false
        while ProcessInfo.processInfo.systemUptime - t0 < timeout {
            let v = (el.value as? String) == "1"
            if v != target.isOn { changed = true; break }
            Thread.sleep(forTimeInterval: 0.03)
        }
        let latest = try snapshot()
        let after: AlarmSwitch? = changed ? (latest.find(label) ?? target) : nil
        let latency = ProcessInfo.processInfo.systemUptime - t0
        guard let a = after else {
            let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            QALog.emit("toggle_no_change", ["label": label, "waited_s": latency,
                                            "app_alerts": app.alerts.allElementsBoundByIndex.map { $0.label },
                                            "springboard_alerts": sb.alerts.allElementsBoundByIndex.map { $0.label },
                                            "sb_buttons": sb.alerts.buttons.allElementsBoundByIndex.map { $0.label },
                                            "navs": app.navigationBars.allElementsBoundByIndex.map { $0.identifier },
                                            "el_value": (app.switches.matching(NSPredicate(format: "label == %@", label)).firstMatch.value as? String) ?? "?"])
            XCTContext.runActivity(named: "toggle_no_change") { act in
                let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.name = "toggle_no_change"; s.lifetime = .keepAlways
                act.add(s)
            }
            throw QAError.stateDidNotChange(label)
        }
        for s in latest.switches where !s.isTestAlarm {
            if let was = others[s.label], was != s.isOn {
                QALog.emit("unexpected_change", ["label": s.label, "was": was, "now": s.isOn])
                throw QAError.unexpectedChange(s.label)
            }
        }
        QALog.emit("toggle_done", ["label": label, "to_on": a.isOn, "latency_s": latency, "switch_after": a.logDict])
        return (target, a, latency)
    }

    /// 트리 전체(화면 밖 포함)의 스위치 상태. 화면 밖 행도 value 는 정확하다(2026-12-18 확인).
    func allSwitchStates() throws -> [String: Bool] {
        let root = try app.snapshot()
        var out: [String: Bool] = [:]
        func walk(_ s: XCUIElementSnapshot) {
            if s.elementType == .switch, !s.label.isEmpty {
                out[s.label] = (s.value as? String) == "1" || (s.value as? NSNumber)?.boolValue == true
            }
            s.children.forEach(walk)
        }
        walk(root)
        return out
    }

    /// 지정 알람의 스위치 중심이 화면 y(pt)에 오도록 맞춘다. 실측 = 요청 − 10pt(터치 슬롭) 보정 후 반복.
    @discardableResult
    func align(label: String, toY y: Double, tolerance: Double = 1.0) throws -> Double {
        let full = app.switches.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch.label
        var s = try scrollUntilVisible(label: full)
        for _ in 0..<5 {
            let delta = Double(s.frame.midY) - y          // +면 위로 밀어야 함
            if abs(delta) <= tolerance { break }
            let req = delta + (delta > 0 ? 10 : -10)
            try scroll(by: max(-600, min(600, req)), velocity: 150, hold: 1.0)
            guard let n = try snapshot().find(full) else { break }
            s = n
        }
        QALog.emit("aligned", ["label": full, "target_y": y, "mid_y": Double(s.frame.midY), "error_pt": Double(s.frame.midY) - y])
        return Double(s.frame.midY)
    }

    /// 드래그(정착 대기 없음) → delay 초 → 테스트 알람 스위치 탭. 스크롤 직후 시간에 따른 현상 확인용.
    /// 화면 밖이거나 표식이 없으면 탭하지 않는다. 반환: 탭 직전 손 뗀 뒤 경과(기기 시계), 상태 변화 여부
    func dragThenToggle(distance: Double, label short: String, delay: Double,
                        velocity: Double = 150, hold: Double = 0.3) throws -> [String: Any] {   // v300 은 관성으로 이동량이 40~181pt 로 흔들림(실측), v150 은 요청−10pt 고정
        guard short.contains(config.marker) else { throw QAError.safetyViolation("표식 없는 알람: \(short)") }
        let el = app.switches.matching(NSPredicate(format: "label CONTAINS %@", short)).firstMatch
        guard el.exists else { throw QAError.noTestAlarm(short) }
        let label = el.label
        let before = (el.value as? String) == "1"
        let statesBefore = try allSwitchStates()      // 좌표 탭이라 다른 알람을 누를 수 있다 → 탭 뒤 전체 비교
        let snap = try snapshot()
        let c = snap.container
        guard let sw = snap.find(label) else { throw QAError.noTestAlarm(label) }
        // 실측: 스크롤 = 요청 − 10pt. 드래그 뒤 스위치 중심 예상 위치를 미리 계산(탭 때 요소 검색 생략)
        let expected = CGPoint(x: sw.frame.midX, y: sw.frame.midY - CGFloat(distance - 10))
        guard expected.y > 230, expected.y < 820 else { throw QAError.safetyViolation("예상 위치가 화면 밖: \(expected)") }
        let x = Double(c.minX) + Double(c.width) * 0.3
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: x, dy: Double(c.midY) + distance / 2))
        let end = origin.withOffset(CGVector(dx: x, dy: Double(c.midY) - distance / 2))
        QALog.emit("drag_begin", ["requested_pt": distance, "label": label, "delay_s": delay])
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(CGFloat(velocity)),
                    thenHoldForDuration: hold)
        let lifted = ProcessInfo.processInfo.systemUptime
        QALog.emit("drag_end", ["label": label])
        let remain = delay - (ProcessInfo.processInfo.systemUptime - lifted)
        if remain > 0 { Thread.sleep(forTimeInterval: remain) }
        let tapAt = ProcessInfo.processInfo.systemUptime
        origin.withOffset(CGVector(dx: expected.x, dy: expected.y)).tap()
        let tapped = ProcessInfo.processInfo.systemUptime
        var changed = false
        while ProcessInfo.processInfo.systemUptime - tapped < 3 {
            if ((el.value as? String) == "1") != before { changed = true; break }
            Thread.sleep(forTimeInterval: 0.05)
        }
        let statesAfter = try allSwitchStates()
        let others = statesBefore.filter { $0.key != label && statesAfter[$0.key] != nil && statesAfter[$0.key] != $0.value }.map { $0.key }
        if !others.isEmpty {
            QALog.emit("safety_other_changed", ["target": label, "others": others])
            throw QAError.safetyViolation("다른 알람 상태가 바뀜: \(others)")
        }
        let after = try snapshot().find(label)
        let r: [String: Any] = ["label": label, "from_on": before, "changed": changed, "delay_req_s": delay,
                                "expected_y": Double(expected.y), "actual_mid_y": after.map { Double($0.frame.midY) } ?? NSNull(),
                                "navs": app.navigationBars.allElementsBoundByIndex.map { $0.identifier },
                                "since_lift_at_tap_call_s": tapAt - lifted, "tap_call_duration_s": tapped - tapAt]
        QALog.emit("drag_toggle", r)
        if !changed { throw QAError.stateDidNotChange(label) }
        return r
    }

    /// 터치 방식을 바꿔 테스트 알람 스위치를 한 번 전환한다(손가락 탭과 자동 탭 차이 실험용).
    /// mode: "tap"(요소 tap, 기존 방식) / "press"(스위치 중심을 dur 초 누름) / "slide"(dur 초 누른 채 오른쪽·왼쪽으로 drift pt 밀기)
    /// 안전: 표식·화면 안 확인, 탭 뒤 화면에 보이는 다른 알람 불변·편집 화면 미열림 확인. 실패하면 예외(시행 중단).
    @discardableResult
    func pressToggle(label short: String, mode: String, dur: Double, drift: Double = 4) throws -> [String: Any] {
        guard config.allowToggle else { throw QAError.safetyViolation("QA_ALLOW_TOGGLE=1 이 아님") }
        guard short.contains(config.marker) else { throw QAError.safetyViolation("표식 없는 알람: \(short)") }
        let el = app.switches.matching(NSPredicate(format: "label CONTAINS %@", short)).firstMatch
        guard el.exists else { throw QAError.noTestAlarm(short) }
        let label = el.label
        let snap = try snapshot()
        guard let target = snap.find(label) else { throw QAError.noTestAlarm(label) }
        guard snap.isSafelyVisible(target) else { throw QAError.safetyViolation("화면 가장자리에 걸린 스위치: \(label)") }
        // 탭 바 바로 위 행은 XCUITest 가 isHittable=false 로 보지만 손가락으로는 눌린다(usb235100 영상).
        // 화면 안(탭 바 위 경계 850pt 미만)일 때만 좌표로 누른다.
        let hittable = el.isHittable
        guard hittable || target.frame.maxY < 845 else {
            QALog.emit("press_unhittable", ["label": label, "switch": target.logDict, "container": snap.container.logDict])
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "press_unhittable"; a.lifetime = .keepAlways
            XCTContext.runActivity(named: "press_unhittable") { $0.add(a) }
            throw QAError.safetyViolation("누를 수 없는 스위치: \(label) maxY=\(target.frame.maxY)")
        }
        let others = Dictionary(snap.switches.filter { !$0.isTestAlarm }.map { ($0.label, $0.isOn) }, uniquingKeysWith: { a, _ in a })
        let before = target.isOn
        // 요소 기준 좌표는 XCUITest 가 누르기 전에 목록을 움직였다(두 차례 실측 74pt). 앱 원점 기준 절대 좌표로 누른다.
        let c = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: Double(target.frame.midX), dy: Double(target.frame.midY)))
        QALog.emit("press_begin", ["label": label, "mode": mode, "dur_s": dur, "from_on": before,
                                   "mid_y_pt": Double(target.frame.midY), "switch": target.logDict])
        let t0 = ProcessInfo.processInfo.systemUptime
        switch mode {
        case "tap": if hittable { el.tap() } else { c.tap() }
        case "ctap": c.tap()
        case "press": c.press(forDuration: dur)
        case "slide":
            // 끄는 방향(ON→OFF 는 왼쪽)으로 살짝 민다. 손가락의 미세한 움직임 흉내.
            let dx = before ? -drift : drift
            c.press(forDuration: dur, thenDragTo: c.withOffset(CGVector(dx: dx, dy: 0)))
        default: throw QAError.safetyViolation("알 수 없는 mode: \(mode)")
        }
        let t1 = ProcessInfo.processInfo.systemUptime
        var changed = false
        while ProcessInfo.processInfo.systemUptime - t1 < 3 {
            if ((el.value as? String) == "1") != before { changed = true; break }
            Thread.sleep(forTimeInterval: 0.03)
        }
        let navs = app.navigationBars.allElementsBoundByIndex.map { $0.identifier }
        let latest = try snapshot()
        let flipped = latest.switches.filter { !$0.isTestAlarm }.filter { s in others[s.label].map { $0 != s.isOn } ?? false }.map { $0.label }
        let r: [String: Any] = ["label": label, "mode": mode, "dur_s": dur, "from_on": before, "changed": changed,
                                "call_s": t1 - t0, "navs": navs, "hittable": hittable, "mid_y_pt": Double(target.frame.midY)]
        QALog.emit("press_toggle", r)
        if !flipped.isEmpty {
            QALog.emit("unexpected_change", ["labels": flipped]); throw QAError.unexpectedChange(flipped.joined(separator: ","))
        }
        if app.buttons["Cancel"].exists || app.buttons["취소"].exists {
            QALog.emit("edit_sheet_opened", ["label": label]); throw QAError.safetyViolation("편집 화면이 열림: \(label)")
        }
        if !changed { throw QAError.stateDidNotChange(label) }
        return r
    }

    // MARK: - 안전망

    /// 모든 QA 알람을 OFF 로 만든다(테스트 종료 시 항상 호출). 개인 알람은 건드리지 않는다.
    @discardableResult
    func ensureAllTestAlarmsOff() -> [String] {
        let q = app.switches.matching(NSPredicate(format: "label CONTAINS %@", config.marker))
        for label in q.allElementsBoundByIndex.filter({ ($0.value as? String) == "1" }).map({ $0.label }) {
            do {
                _ = try scrollUntilVisible(label: label)
                _ = try waitForSettle()
                let el = app.switches.matching(NSPredicate(format: "label == %@", label)).firstMatch
                for _ in 0..<2 where (el.value as? String) == "1" && el.isHittable { el.tap(); sleep(1) }
            } catch { QALog.emit("ensure_off_error", ["label": label, "error": "\(error)"]) }
        }
        let on = q.allElementsBoundByIndex.filter { ($0.value as? String) == "1" }.map { $0.label }
        QALog.emit("safety_all_off", ["still_on": on])
        return on
    }

    // MARK: - 기준 상태 기록·복구

    /// 목록 전체를 위에서부터 훑어 모든 스위치의 (레이블 → 상태)를 모은다.
    func collectAllStates(step: Double = 300) throws -> [String: Bool] {
        try scrollToTop()
        var states: [String: Bool] = [:]
        var stalls = 0
        while stalls < 2 {
            let snap = try snapshot()
            let before = states.count
            for s in snap.switches { states[s.label] = s.isOn }
            let r = try scroll(by: min(step, Double(snap.container.height) - 140))
            // 더 움직이지 않으면(목록 끝) 멈춘다. before 는 디버그용 증가량 기록에 쓴다.
            if (r.measured ?? 0) < 1 { stalls += 1 }
            _ = before
        }
        QALog.emit("states_collected", ["count": states.count,
                                        "test_count": states.keys.filter { $0.contains(config.marker) }.count])
        return states
    }

    /// 테스트 알람만 기준 상태로 되돌린다. 비테스트 알람이 달라졌으면 손대지 않고 보고만 한다.
    func restore(to baseline: [String: Bool]) throws -> [String] {
        try scrollToTop()
        var fixed: [String] = []
        var pending = baseline.filter { $0.key.contains(config.marker) }
        var stalls = 0
        while !pending.isEmpty && stalls < 2 {
            let snap = try snapshot()
            for s in snap.switches {
                guard let want = pending[s.label] else { continue }
                if s.isOn != want && snap.isSafelyVisible(s) {
                    try toggle(label: s.label)
                    fixed.append(s.label)
                }
                if snap.isSafelyVisible(s) || s.isOn == want { pending.removeValue(forKey: s.label) }
            }
            let r = try scroll(by: min(250, Double(snap.container.height) - 140))
            if (r.measured ?? 0) < 1 { stalls += 1 }
        }
        let now = try collectAllStates()
        let mismatched = baseline.filter { now[$0.key] != nil && now[$0.key] != $0.value }.map { $0.key }
        QALog.emit("restore_done", ["fixed": fixed, "still_mismatched": mismatched])
        return mismatched
    }
}
