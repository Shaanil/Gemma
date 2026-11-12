import XCTest

final class GemmaUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testSpotlightOpensAndRecognizesTypedTool() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()

        let prompt = app.textFields["gemmaPrompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.click()
        prompt.typeText("msg Alex saying hello")
        XCTAssertTrue(app.staticTexts["Messages"].waitForExistence(timeout: 2))
    }
}
