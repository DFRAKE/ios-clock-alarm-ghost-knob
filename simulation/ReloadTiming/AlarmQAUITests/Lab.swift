import XCTest
#if !targetEnvironment(simulator)
#error("Simulator only")
#endif

final class Lab: XCTestCase {
    @MainActor private func trial(_ mode:String, _ upper:Int, separate:Bool, name:String, mark:Int, pair:Int, key:String, lag:String) throws {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-file",name,"-mark",String(mark),"-lag",lag,"-pair",String(pair),"-mode",mode,"-upper",String(upper),"-separate",separate ? "1":"0"]
        if name.hasPrefix("async") { app.launchArguments.append("-asyncReload") }
        app.terminate()
        app.launch()
        guard app.switches["qa07"].waitForExistence(timeout:8) else { XCTFail("missing target"); return }
        Thread.sleep(forTimeInterval:0.6)
        let bounds=app.frame
        guard bounds.width==430 && bounds.height==932 && bounds.origin == .zero else { XCTFail("geometry"); return }
        let order=[key]
        for (index,key) in order.enumerated() {
            let element=app.switches["qa"+key]
            let before=try element.snapshot()
            let frame=before.frame
            let y:CGFloat=key=="07" ? 618:313.2
            guard app.state == .runningForeground, element.isHittable,
                  abs(frame.midX-380)<15, abs(frame.midY-y)<31,
                  frame.width>30,frame.width<85,frame.height>20,frame.height<55,
                  let val=before.value as? String, ["0","1"].contains(val)
            else { XCTFail("target validation"); return }
            let now=try element.snapshot()
            guard now.frame==frame, now.value as? String == val else { XCTFail("unstable"); return }
            let point=app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:frame.midX,dy:frame.midY))
            let start=ProcessInfo.processInfo.systemUptime
            point.tap()
            Thread.sleep(forTimeInterval:1.45)
            let after=try element.snapshot()
            let finalValue=after.value as? String ?? "unknown"
            print("NOINJ",index+1,key,frame.midX,frame.midY,start,val,finalValue)
            fflush(stdout)
            if finalValue != "1" { XCTFail("Switch did not turn on: " + name) }
        }
    }
    // One demonstration per condition. Pixel scoring is offline.
    @MainActor func testRound() throws {
        let cases = ["base", "async", "delay", "iso4", "pair4", "iso7", "pair7", "row"]
        for (i, k) in cases.enumerated() {
            let pair = k.hasPrefix("pair") ? Int(String(k.last!))! : 0
            try trial(k == "row" ? "reconfigure" : "reload", 0,
                      separate: k.hasPrefix("iso") || pair != 0,
                      name: k, mark: i + 1, pair: pair,
                      key: k.hasSuffix("4") ? "04" : "07", lag: k == "delay" ? "0.6" : "0")
        }
    }
}
