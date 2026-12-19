import XCTest

/// 읽기 전용 스크롤 보정: 드래그 속도·끝 정지 시간·거리별로 요청 거리와 실측 이동량을 비교한다.
/// 매 드래그 뒤 같은 거리만큼 반대로 되돌려 목록 위치를 유지한다. 스위치는 누르지 않는다.
final class ScrollCalibrationTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCalibrateScroll() throws {
        let cfg = QAConfig.fromEnvironment()
        let d = AlarmListDriver(config: cfg)
        defer { QALog.attach(to: self, name: "scroll_cal") }
        try d.launch(fresh: false)
        try d.openAlarmTab()
        _ = try d.waitForSettle()
        for hold in [0.3, 1.0] {
            for v in [80.0, 150.0, 300.0, 600.0] {
                for dist in [40.0, 80.0, 120.0, 200.0] {
                    let f = try d.scroll(by: dist, velocity: v, hold: hold)
                    let b = try d.scroll(by: -(f.measured ?? dist), velocity: 80, hold: 1.0)
                    QALog.emit("cal", ["hold_s": hold, "velocity_pps": v, "requested_pt": dist,
                                       "measured_pt": f.measured ?? NSNull(),
                                       "return_measured_pt": b.measured ?? NSNull()])
                }
            }
        }
    }
}
