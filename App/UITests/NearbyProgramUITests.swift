#if LOOPL_MESH
import XCTest
import CoreImage

@MainActor
final class NearbyProgramUITests: XCTestCase {
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }

    private func tap(_ id: String, in app: XCUIApplication, timeout: TimeInterval = 10,
                     file: StaticString = #filePath, line: UInt = #line) throws {
        let button = app.buttons[id].firstMatch
        guard button.waitForExistence(timeout: timeout) else {
            capture("missing-" + id)
            XCTFail("Can't find \(id)", file: file, line: line)
            throw CancellationError()
        }
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: button)
        guard XCTWaiter.wait(for: [enabled], timeout: timeout) == .completed, button.isHittable else {
            capture("blocked-" + id)
            XCTFail("\(id) isn't tappable", file: file, line: line)
            throw CancellationError()
        }
        button.tap()
    }

    func testNeedALocalModel() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--design-fixture", "offline", "--design-models", "empty", "--design-tab", "models"]
        app.launch()
        try tap("mesh-host", in: app, timeout: 25)
        XCTAssertTrue(app.buttons["mesh-choose"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["mesh-start"].exists)
        capture("mesh-choose")
        try tap("mesh-choose", in: app)
        XCTAssertTrue(app.buttons["mesh-host"].waitForExistence(timeout: 5))
    }

    func testPreparingAModelDoesNotAskForAnotherOne() throws {
        for (state, action) in [("opening", "Opening"), ("downloading", "Downloading"), ("repairing", "Repairing")] {
            let app = XCUIApplication()
            app.launchArguments = ["--design-fixture", state, "--design-tab", "models"]
            app.launch()
            try tap("mesh-host", in: app, timeout: 25)
            let progress = app.descendants(matching: .any).matching(identifier: "mesh-preparing").firstMatch
            XCTAssertTrue(progress.waitForExistence(timeout: 8))
            XCTAssertTrue(progress.label.contains(action))
            XCTAssertTrue(progress.label.contains("Qwen3"))
            XCTAssertFalse(app.buttons["mesh-choose"].exists)
            XCTAssertFalse(app.buttons["mesh-start"].exists)
            XCTAssertFalse(app.buttons["mesh-demo"].exists)
            XCTAssertTrue(app.buttons["Done"].isHittable)
            capture("mesh-" + state)
            app.terminate()
        }
    }

    func testLeavingTheAppInvalidatesTheInvitationAtLargeText() throws {
        guard ProcessInfo.processInfo.environment["LOOPL_GGUF_SEEDED"] == "1" else {
            throw XCTSkip("Requires the downloaded Qwen3 model.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-loopl.offline", "YES", "-loopl.onboarded", "YES",
                               "-loopl.lastModel", "qwen3-0.6b-q4_k_m", "--design-tab", "models",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"]
        app.launch()
        try tap("mesh-host", in: app, timeout: 25)
        try tap("mesh-demo", in: app, timeout: 30)
        let phrase = app.staticTexts["mesh-phrase"].firstMatch
        XCTAssertTrue(phrase.waitForExistence(timeout: 5))
        let first = phrase.label
        capture("mesh-accessible")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.buttons["mesh-start"].waitForExistence(timeout: 10))
        XCTAssertFalse(phrase.exists)
        XCTAssertFalse(app.buttons["mesh-allow"].exists)
        try tap("mesh-demo", in: app)
        XCTAssertTrue(phrase.waitForExistence(timeout: 5))
        XCTAssertFalse(first.isEmpty)
        try tap("mesh-stop", in: app)
    }

    /// Seed the catalog's Qwen3 0.6B Q4_K_M file in Application Support/models/unsloth--Qwen3-0.6B-GGUF.
    /// The actual model must be present. No design fixture, Internet, Bluetooth permission or second phone.
    func testDemoWithDownloadedModel() throws {
        guard ProcessInfo.processInfo.environment["LOOPL_GGUF_SEEDED"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_LOOPL_GGUF_SEEDED=1 after installing the public model file.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-loopl.offline", "YES", "-loopl.onboarded", "YES",
                               "-loopl.lastModel", "qwen3-0.6b-q4_k_m", "--design-tab", "models"]
        app.launch()
        try tap("mesh-host", in: app, timeout: 25)
        XCTAssertTrue(app.buttons["mesh-demo"].waitForExistence(timeout: 25))
        capture("mesh-ready")
        try tap("mesh-demo", in: app)
        XCTAssertTrue(app.staticTexts["mesh-phrase"].waitForExistence(timeout: 5))
        capture("mesh-invite")
        let phrase = app.staticTexts["mesh-phrase"].label
        let address = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Mesh ID ")).firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        let displayed = address.label.dropFirst("Mesh ID ".count).filter(\.isHexDigit).lowercased()
        XCTAssertEqual(displayed.count, 32)
        try tap("mesh-show-code", in: app)
        let code = app.descendants(matching: .any).matching(identifier: "mesh-verification-code").firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["mesh-phrase"].exists)
        XCTAssertFalse(app.buttons["mesh-demo-invite"].exists)
        capture("mesh-code")
        // Decode the rendered pixels with a software context. Some simulators
        // cannot initialize Vision's hardware inference context.
        let picture = try XCTUnwrap(code.screenshot().image.cgImage)
        let scanner = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode,
                                              context: CIContext(options: [.useSoftwareRenderer: true]),
                                              options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let codes = scanner.features(in: CIImage(cgImage: picture))
        let payload = try XCTUnwrap((codes.first as? CIQRCodeFeature)?.messageString)
        XCTAssertEqual(payload, "btm:" + displayed)
        XCTAssertFalse(payload.contains(phrase))
        try tap("mesh-back-to-phrase", in: app)
        XCTAssertTrue(app.staticTexts["mesh-phrase"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["mesh-phrase"].label, phrase)
        try tap("mesh-demo-invite", in: app)
        XCTAssertTrue(app.buttons["mesh-allow"].waitForExistence(timeout: 5))
        XCTAssertFalse(code.exists)
        XCTAssertFalse(app.buttons["mesh-show-code"].exists)
        XCTAssertFalse(app.buttons["mesh-scan-guest"].exists)
        XCTAssertFalse(app.buttons["mesh-demo-ask"].exists)
        XCTAssertFalse(app.staticTexts["mesh-phrase"].exists)
        capture("mesh-allow")
        try tap("mesh-allow", in: app)
        try tap("mesh-demo-ask", in: app)
        let delivered = app.buttons["Ask again"].firstMatch
        let complete = app.descendants(matching: .any).matching(identifier: "mesh-activity").firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Answer delivered'"), object: complete)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 90), .completed)
        XCTAssertTrue(delivered.exists || app.buttons["mesh-demo-ask"].label == "Ask again")
        let answer = app.descendants(matching: .any).matching(identifier: "mesh-demo-answer").firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 4))
        XCTAssertGreaterThan(app.frame.intersection(answer.frame).height, 12, "The answer is visible without a swipe")
        XCTAssertFalse(answer.frame.intersects(app.buttons["mesh-demo-ask"].frame), "The controls leave room for the text")
        capture("mesh-answer")
        try tap("mesh-stop", in: app)
        try tap("mesh-host", in: app)
        XCTAssertTrue(app.buttons["mesh-start"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["mesh-stop"].exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "mesh-demo-answer").firstMatch.exists)
    }
}
#endif
