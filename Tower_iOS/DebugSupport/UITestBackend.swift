//
// Copyright (c) 2026 valo.media GmbH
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

#if DEBUG
import Foundation
import SwiftUI

// MARK: UITestBackend

/// Isolated fixtures for UI tests running in the separate application process.
///
/// Unknown scenarios and requests crash deliberately, rather than reaching a real service
/// or returning an error that could accidentally satisfy an error-screen assertion.
enum UITestBackend {

    private enum Scenario: String {
        case home, signup, closed, unavailableOnce, updateRequired
    }

    private static let scenario: Scenario? = {
        guard let name = ProcessInfo.processInfo.environment["TOWER_UI_TEST_SCENARIO"] else { return nil }
        guard let scenario = Scenario(rawValue: name) else { fatalError("Unknown UI-test scenario: \(name)") }
        return scenario
    }()

    private static let endpoint = "https://tower-ui-tests.example.com"
    private static let contactEndpoint = endpoint + "/contact"
    private static let userID = "11111111-1111-4111-8111-111111111111"
    private static let lock = NSLock()
    private static var indexRequests = 0
    private static var registrationRequests = 0
    private static var shouldReset: Bool {
        ProcessInfo.processInfo.environment["TOWER_UI_TEST_RESET"] == "1"
    }

    /// Validated requests exposed to XCTest through the home button's accessibility value.
    static let requests = UITestRequestLog()

    /// Whether this Debug process was explicitly launched with a mock scenario.
    static var isEnabled: Bool { scenario != nil }

    /// Creates isolated services after resetting preferences, before any app state is constructed.
    static func makeDependencies() -> AppDependencies {
        prepare()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UITestURLProtocol.self]
        let transport = APITransport(
            session: URLSession(configuration: configuration),
            towerEndpoint: { endpoint }
        )
        return AppDependencies(
            towerApi: TowerApi(transport: transport),
            newsletterApi: NewsletterApi(
                transport: transport,
                endpoint: endpoint + "/newsletter",
                contactEndpoint: contactEndpoint
            ),
            requiresOnboarding: { false },
            entitlements: SubscriptionEntitlements(
                load: { .init(activeTier: nil, hasLoadedEntitlements: true) },
                observe: { _ in nil }
            )
        )
    }

    /// Resets only this app's preferences before any view or subscription state is created.
    ///
    /// Omit the reset flag on relaunch to test real preference persistence.
    private static func prepare() {
        guard isEnabled, shouldReset else { return }
        guard let bundleID = Bundle.main.bundleIdentifier else { fatalError("Missing app bundle identifier") }
        UserDefaults.standard.removePersistentDomain(forName: bundleID)
        WhatsNewEntry.markAsSeen()
        if scenario != .signup && scenario != .updateRequired {
            Settings.userIdPreference = userID
            Settings.firstNamePreference = "Alex"
            Settings.lastNamePreference = "Test"
            Settings.emailPreference = "alex@example.com"
        }
    }

    /// Returns a fixture only for a recognized method, URL, and request body.
    ///
    /// Request counters are protected because URLSession may call the protocol concurrently.
    fileprivate static func response(for request: URLRequest) -> (status: Int, body: [String: Any]) {
        lock.lock()
        defer { lock.unlock() }
        guard let scenario, let url = request.url else { fatalError("Mock request without a scenario or URL") }

        if url.absoluteString == contactEndpoint && request.httpMethod == "POST" && scenario == .signup {
            validateContact(request)
            requests.record("contact")
            return (200, [:])
        }
        guard url.scheme == "https", url.host == URL(string: endpoint)?.host,
              url.port == nil, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            fatalError("Unexpected UI-test URL: \(url)")
        }
        switch (request.httpMethod, url.path) {
            case ("GET", "/"):
                indexRequests += 1
                requests.record("index")
                if scenario == .unavailableOnce && indexRequests == 1 { return (503, [:]) }
                let majorVersion = Int(Settings.versionPreference.split(separator: ".")[0])!
                return (200, [
                    "message": "Success",
                    "apiVersion": "\(majorVersion + (scenario == .updateRequired ? 1 : 0)).0.0",
                    "openingHours": [
                        "time": "12:00",
                        "status": scenario == .closed ? "closed" : "open",
                        "schedule": [String: String](),
                        "description": "Spontan erreichst du uns Dienstag bis Donnerstag von 12 bis 16 Uhr."
                    ]
                ])
            case ("POST", "/registerUser") where scenario == .signup && shouldReset:
                registrationRequests += 1
                guard registrationRequests == 1, body(of: request).isEmpty else {
                    fatalError("Unexpected repeated registration or registration body")
                }
                requests.record("registerUser")
                return (200, ["userId": userID])
            default:
                // In particular, never return an ACS token or allow assistance requests.
                fatalError("Unexpected UI-test request: \(request.httpMethod ?? "nil") \(url)")
        }
    }

    private static func validateContact(_ request: URLRequest) {
        var components = URLComponents()
        components.percentEncodedQuery = String(data: body(of: request), encoding: .utf8)
        let fields = components.queryItems ?? []
        let expected = ["VORNAME": "Alex", "NACHNAME": "Test", "EMAIL": "alex@example.com"]
        guard request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded",
              fields.count == expected.count,
              expected.allSatisfy({ key, value in fields.contains { $0.name == key && $0.value == value } }) else {
            fatalError("Unexpected UI-test contact payload")
        }
    }

    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        // URLSession can replace httpBody with a stream before invoking a URLProtocol.
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count >= 0 else { fatalError("Cannot read UI-test request body") }
            if count == 0 { return data }
            data.append(contentsOf: buffer.prefix(count))
        }
    }
}

/// Attaches observable request counts without adding visible test-only controls.
struct UITestRequestModifier: ViewModifier {

    @ObservedObject private var requests = UITestBackend.requests

    /// Keeps XCTest's request diagnostics current as responses arrive.
    func body(content: Content) -> some View {
        content.accessibilityValue(requests.summary)
    }
}

/// Publishes validated request counts for UI assertions without adding visible test-only controls.
///
/// Only the main queue reads or mutates the counts and their published JSON representation.
final class UITestRequestLog: ObservableObject {

    /// A JSON dictionary of route names to counts for this app process.
    @Published private(set) var summary = "{}"
    private var counts: [String: Int] = [:]

    fileprivate func record(_ route: String) {
        DispatchQueue.main.async {
            self.counts[route, default: 0] += 1
            do {
                let data = try JSONEncoder().encode(self.counts)
                self.summary = String(decoding: data, as: UTF8.self)
            }
            catch {
                fatalError("Cannot encode UI-test request counts: \(error)")
            }
        }
    }
}

/// Intercepts every request on the test session, with no fallback to a real transport.
private final class UITestURLProtocol: URLProtocol {

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let fixture = UITestBackend.response(for: request)
        do {
            let data = try JSONSerialization.data(withJSONObject: fixture.body)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: fixture.status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
        catch {
            fatalError("Invalid UI-test fixture: \(error)")
        }
    }

    override func stopLoading() {}
}
#endif
