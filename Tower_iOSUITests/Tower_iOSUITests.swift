//
// Copyright (c) 2023-2026 valo.media GmbH
// All rights reserved.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as
// published by the Free Software Foundation, either version 3 of the
// License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import Foundation
import XCTest

// MARK: Tower_iOSUITests

/// Exercises the real app against deterministic HTTP fixtures and retains reviewer screenshots.
///
/// OS permission prompts, StoreKit purchases, and connected ACS calls are outside this suite.
final class Tower_iOSUITests: XCTestCase {

    private var app = XCUIApplication()

    // MARK: - Life cycle methods

    /// Stops on the first failed assertion and gives each scenario a fresh app handle.
    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        XCUIDevice.shared.orientation = .portrait
    }

    /// Retains the device screen on failure, even if the application crashed.
    override func tearDownWithError() throws {
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let attachment = XCTAttachment(
                data: XCUIScreen.main.screenshot().pngRepresentation,
                uniformTypeIdentifier: "public.png"
            )
            attachment.name = "Failure - \(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        app.terminate()
    }

    // MARK: - Tests

    /// Registers an anonymous user, submits signup, and checks saved details after relaunch.
    func testSignupPersistsProfile() {
        // Signup and a second app launch take longer than the default allowance on CI simulators.
        executionTimeAllowance = 240
        launch("signup")
        let signupTitle = app.navigationBars["Angaben zu dir"]
        XCTAssertTrue(signupTitle.waitForExistence(timeout: 10))
        let signup = app.buttons["Anmelden"]
        XCTAssertFalse(signup.isEnabled)
        screenshot("signup-01-required-fields")

        enter("Alex", in: app.textFields["signup.firstName"])
        XCTAssertFalse(signup.isEnabled)
        enter("Test", in: app.textFields["signup.lastName"])
        enter("alex@example.com\n", in: app.textFields["signup.email"])
        XCTAssertTrue(signup.isEnabled)
        if !signup.isHittable { app.swipeUp() }
        waitUntilHittable(signup)
        screenshot("signup-02-completed-form")
        signup.tap()

        waitUntilGone(signupTitle)
        waitForHome()
        waitForRequests(["registerUser": 1, "contact": 1])
        screenshot("signup-03-registered-home")
        assertProfile()
        screenshot("signup-04-saved-profile")

        app.terminate()
        // Keep the real persisted preferences, but rebuild the mock transport in the new process.
        app.useMockBackend("signup", reset: false)
        app.launch()
        waitForHome()
        waitForRequests(["index": 1, "registerUser": 0, "contact": 0])
        XCTAssertFalse(signupTitle.exists)
        assertProfile()
        screenshot("signup-05-profile-after-relaunch")
    }

    /// Displays the backend's opening-hours description and allows scheduled callers to continue.
    func testClosedServiceShowsOpeningHours() {
        launch("closed")
        let title = app.staticTexts["Willkommen bei Tower!"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts[
            "Spontan erreichst du uns Dienstag bis Donnerstag von 12 bis 16 Uhr."
        ].exists)
        XCTAssertTrue(app.buttons["Jetzt Termin vereinbaren"].exists)
        screenshot("closed-01-opening-hours")

        let continueButton = app.navigationBars.buttons["Weiter"]
        waitUntilHittable(continueButton)
        continueButton.tap()
        waitUntilGone(title)
        waitForHome()
        screenshot("closed-02-home")
    }

    /// Shows a server failure and retries the real login request when the error is dismissed.
    func testBackendFailureCanBeRetried() {
        launch("unavailableOnce")
        let title = app.staticTexts["Es ist ein Fehler aufgetreten!"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Serverfehler"].exists)
        XCTAssertTrue(app.buttons["Bericht kopieren"].exists)
        XCTAssertFalse(app.buttons["Jetzt anrufen"].isHittable)
        screenshot("retry-01-backend-unavailable")

        let close = app.navigationBars.buttons["Schließen"]
        waitUntilHittable(close)
        close.tap()
        waitUntilGone(title)
        waitForHome()
        waitForRequests(["index": 2])
        screenshot("retry-02-recovered-home")
    }

    /// Blocks registration and calling when the backend requires a newer app major version.
    func testIncompatibleBackendRequiresUpdate() {
        launch("updateRequired")
        XCTAssertTrue(app.staticTexts["Deine App benötigt ein Update"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts[
            "Bitte aktualisiere TOWER Assist über den App Store, bevor du einen Anruf startest"
        ].exists)
        XCTAssertTrue(app.buttons["AppStore öffnen"].exists)
        XCTAssertFalse(app.buttons["Jetzt anrufen"].isHittable)
        XCTAssertFalse(app.navigationBars["Angaben zu dir"].exists)
        screenshot("update-01-mandatory-update")
    }

    /// Measures launch with the same isolated backend used by the functional tests.
    func testLaunchPerformance() {
        app.useMockBackend("home")
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            app.launch()
        }
    }

    // MARK: - Helpers

    private func launch(_ scenario: String) {
        app.useMockBackend(scenario)
        app.launch()
    }

    private func waitForHome() {
        waitUntilHittable(app.buttons["Jetzt anrufen"])
    }

    private func waitForRequests(_ expected: [String: Int], file: StaticString = #filePath, line: UInt = #line) {
        let received = XCTNSPredicateExpectation(predicate: NSPredicate { [self] _, _ in
            guard let value = app.buttons["Jetzt anrufen"].value as? String,
                  let counts = try? JSONDecoder().decode([String: Int].self, from: Data(value.utf8)) else {
                return false
            }
            return expected.allSatisfy { route, count in counts[route, default: 0] == count }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [received], timeout: 10), .completed, file: file, line: line)
    }

    private func assertProfile() {
        let profile = app.tabBars.buttons["Profil"]
        waitUntilHittable(profile)
        profile.tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["profile.firstName"].value as? String, "Alex")
        XCTAssertEqual(app.textFields["profile.lastName"].value as? String, "Test")
        let email = app.textFields["profile.email"]
        if !email.isHittable { app.swipeUp() }
        XCTAssertEqual(email.value as? String, "alex@example.com")
    }

    private func enter(_ text: String, in field: XCUIElement) {
        waitUntilHittable(field)
        field.tap()
        field.typeText(text)
    }

    private func waitUntilHittable(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true AND enabled == true"),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, file: file, line: line)
    }

    private func waitUntilGone(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 10), .completed, file: file, line: line)
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

// MARK: XCUIApplication mock configuration

extension XCUIApplication {

    /// Selects a Debug-only in-app backend before launch, with no real HTTP fallback.
    ///
    /// Reset on each test's first launch; preserve preferences explicitly for persistence checks.
    func useMockBackend(_ scenario: String, reset: Bool = true) {
        launchEnvironment["TOWER_UI_TEST_SCENARIO"] = scenario
        launchEnvironment["TOWER_UI_TEST_RESET"] = reset ? "1" : "0"
    }
}
