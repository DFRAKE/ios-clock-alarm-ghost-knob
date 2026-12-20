import XCTest

final class Lab: XCTestCase {
  @MainActor func testComparison() throws {
    #if targetEnvironment(simulator)
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launch()
      let status = app.staticTexts["complete"]
      XCTAssertTrue(status.waitForExistence(timeout: 180))
      XCTAssertEqual(status.value as? String, "pass", status.label)
    #else
      XCTFail("Simulator only")
    #endif
  }
}
