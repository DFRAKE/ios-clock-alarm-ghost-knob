import XCTest
#if !targetEnvironment(simulator)
#error("Simulator only")
#endif

final class Lab: XCTestCase {
    @MainActor private func trial(_ mode:String, _ upper:Int, deep: Bool = false, confirm: Bool = false, separate: Bool = false) throws {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-mode",mode,"-upper",String(upper),"-separate",separate ? "1":"0"]
        if deep { app.launchArguments.append("-deep") }
        if confirm { app.launchArguments.append("-confirm") }
        app.launch()
        guard app.switches["qa07"].waitForExistence(timeout:8) else { XCTFail("missing target"); return }
        Thread.sleep(forTimeInterval:1.15)
        let bounds=app.frame
        guard bounds.width==430 && bounds.height==932 && bounds.origin == .zero else { XCTFail("geometry"); return }
        let order = deep || confirm ? ["07"] : ["07", "04", "07", "04"]
        for (index,key) in order.enumerated() {
            let element=app.switches["qa"+key]
            let before=try element.snapshot()
            let frame=before.frame
            let y: CGFloat = deep ? 586 : (key == "07" ? 618 : 313.2)
            guard app.state == .runningForeground, element.isHittable,
                  abs(frame.midX-380)<15, abs(frame.midY-y) < (deep ? 20 : 31),
                  frame.width>30,frame.width<85,frame.height>20,frame.height<55,
                  let val=before.value as? String, ["0","1"].contains(val)
            else { XCTFail("target validation"); return }
            let now=try element.snapshot()
            guard now.frame==frame, now.value as? String == val else { XCTFail("unstable"); return }
            let point=app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:frame.midX,dy:frame.midY))
            let start=ProcessInfo.processInfo.systemUptime
            point.tap()
            Thread.sleep(forTimeInterval:1.65)
            let after=try element.snapshot()
            let finalValue=after.value as? String ?? "unknown"
            print("NOINJ",index+1,key,frame.midX,frame.midY,start,val,finalValue)
            fflush(stdout)
            XCTAssertEqual(finalValue, val == "0" ? "1" : "0", "Missing transition for QA \(key)")
        }
    }
    @MainActor func testMainLocal0() throws { try trial("local", 0) }
    @MainActor func testMainLocal1() throws { try trial("local", 1) }
    @MainActor func testMainReload0() throws { try trial("reload", 0) }
    @MainActor func testMainReload1() throws { try trial("reload", 1) }
    @MainActor func testMainReconfigure0() throws { try trial("reconfigure", 0) }
    @MainActor func testMainReconfigure1() throws { try trial("reconfigure", 1) }
    @MainActor func testDeepLocal0() throws { try trial("local", 0, deep: true) }
    @MainActor func testDeepLocal1() throws { try trial("local", 1, deep: true) }
    @MainActor func testDeepReload0() throws { try trial("reload", 0, deep: true) }
    @MainActor func testDeepReload1() throws { try trial("reload", 1, deep: true) }
    @MainActor func testDeepReconfigure0() throws { try trial("reconfigure", 0, deep: true) }
    @MainActor func testDeepReconfigure1() throws { try trial("reconfigure", 1, deep: true) }
    @MainActor func testContrast() throws {
        try trial("reload", 0, confirm: true)                  // A1
        try trial("reload", 0, confirm: true, separate: true)  // B
        try trial("reconfigure", 0, confirm: true)             // C
        try trial("reload", 0, confirm: true)                  // A2
    }
}
