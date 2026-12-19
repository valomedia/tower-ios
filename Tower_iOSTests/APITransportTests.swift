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

import XCTest

@testable import Tower_iOS

final class APITransportTests: XCTestCase {

    override func tearDown() {
        TransportURLProtocol.handler = nil
        super.tearDown()
    }

    func testLiveTransportResolvesEndpointPreferenceOnEveryAccess() throws {
        let defaults = UserDefaults.standard
        let domainName = try XCTUnwrap(Bundle.main.bundleIdentifier)
        let key = "endpoint_preference"
        let previousValue = defaults.persistentDomain(forName: domainName)?[key]
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            }
            else {
                defaults.removeObject(forKey: key)
            }
        }
        let transport = APITransport.live

        Settings.endpointPreference = "https://first-live-transport.example.com"
        XCTAssertEqual(transport.towerEndpoint(), "https://first-live-transport.example.com")

        Settings.endpointPreference = "https://second-live-transport.example.com"
        XCTAssertEqual(transport.towerEndpoint(), "https://second-live-transport.example.com")
    }

    func testTowerRoutesUseInjectedSessionAndEndpoint() async {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let endpoint = "https://tower-transport-tests.example.com/api"
        let api = TowerApi(transport: APITransport(session: session, towerEndpoint: { endpoint }))
        let routes: [(method: String, path: String, call: () async throws -> Void)] = [
            ("GET", "/", { _ = try await api.index() }),
            ("POST", "/registerUser", { _ = try await api.registerUser() }),
            ("POST", "/requestAssistance", { _ = try await api.requestAssistance() }),
            ("POST", "/awaitAssistance", { _ = try await api.awaitAssistance() }),
            ("POST", "/cancelAssistance", { try await api.cancelAssistance() })
        ]

        for route in routes {
            var requests = 0
            TransportURLProtocol.handler = { request in
                requests += 1
                XCTAssertEqual(request.httpMethod, route.method)
                XCTAssertEqual(request.url?.absoluteString, endpoint + route.path)
                XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
                return (503, Data())
            }

            await assertServerError(route.call)

            XCTAssertEqual(requests, 1, route.path)
        }
    }

    func testPhotoUploadUsesInjectedSessionAndExactSignedURL() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let transport = APITransport(session: session, towerEndpoint: {
            XCTFail("Photo uploads must use the signed URL, not the Tower endpoint")
            return "https://unused-tower-transport.example.com"
        })
        let api = TowerApi(transport: transport)
        let uploadURL = try XCTUnwrap(URL(string: "https://photo-transport-tests.example.com/image.jpg?sig=a%2Bb&sp=w"))
        let photo = Data([0xFF, 0xD8, 0xFF, 0xD9])
        var requests = 0
        TransportURLProtocol.handler = { request in
            requests += 1
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.absoluteString, uploadURL.absoluteString)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "image/jpeg")
            XCTAssertEqual(try Self.body(of: request), photo)
            return (503, Data())
        }

        await assertServerError { try await api.uploadPhotoData(photo, to: uploadURL) }

        XCTAssertEqual(requests, 1)
    }

    func testNewsletterAndContactUseInjectedEndpointsAndPOSTFormEncoding() async {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let transport = APITransport(session: session, towerEndpoint: {
            XCTFail("Newsletter requests must use their own endpoints")
            return "https://unused-tower-transport.example.com"
        })
        let newsletterEndpoint = "https://newsletter-transport-tests.example.com/subscribe"
        let contactEndpoint = "https://contact-transport-tests.example.com/store"
        let api = NewsletterApi(
            transport: transport,
            endpoint: newsletterEndpoint,
            contactEndpoint: contactEndpoint
        )
        let expectedBody = "VORNAME=Ada%20%2B%20Grace&NACHNAME=M%C3%BCller%20%26%20Co"
            + "&EMAIL=ada%2Btest@example.com"

        for (wantsNewsletter, endpoint) in [(false, contactEndpoint), (true, newsletterEndpoint)] {
            var requests = 0
            TransportURLProtocol.handler = { request in
                requests += 1
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(request.url?.absoluteString, endpoint)
                XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
                XCTAssertEqual(try Self.body(of: request), Data(expectedBody.utf8))
                return (204, Data())
            }

            await api.signup(
                firstName: "Ada + Grace",
                lastName: "Müller & Co",
                email: "ada+test@example.com",
                wantsNewsletter: wantsNewsletter
            )

            XCTAssertEqual(requests, 1, endpoint)
        }
    }

    func testIndependentClientsKeepTheirOwnEndpoints() async {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let firstTransport = APITransport(
            session: session, towerEndpoint: { "https://first-tower-transport.example.com" }
        )
        let secondTransport = APITransport(
            session: session, towerEndpoint: { "https://second-tower-transport.example.com" }
        )
        let first = TowerApi(transport: firstTransport)
        let second = TowerApi(transport: secondTransport)
        let clients = [
            (first, "https://first-tower-transport.example.com/"),
            (second, "https://second-tower-transport.example.com/"),
            (first, "https://first-tower-transport.example.com/")
        ]

        for (api, endpoint) in clients {
            var requests = 0
            TransportURLProtocol.handler = { request in
                requests += 1
                XCTAssertEqual(request.httpMethod, "GET")
                XCTAssertEqual(request.url?.absoluteString, endpoint)
                return (503, Data())
            }

            await assertServerError { _ = try await api.index() }

            XCTAssertEqual(requests, 1, endpoint)
        }
        XCTAssertEqual(firstTransport.towerEndpoint(), "https://first-tower-transport.example.com")
        XCTAssertEqual(secondTransport.towerEndpoint(), "https://second-tower-transport.example.com")
    }

    private func assertServerError(
        _ operation: () async throws -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await operation()
            XCTFail("Expected HTTP 503 to produce serverError", file: file, line: line)
        }
        catch {
            XCTAssertEqual(error as? TowerError, .serverError, file: file, line: line)
        }
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TransportURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private static func body(of request: URLRequest) throws -> Data {
        if let body = request.httpBody { return body }
        let stream = try XCTUnwrap(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count < 0 { throw stream.streamError ?? URLError(.cannotDecodeRawData) }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }

}

private final class TransportURLProtocol: URLProtocol {

    static var handler: ((URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let handler = try XCTUnwrap(Self.handler, "Every transport request must have a test handler")
            let (status, data) = try handler(request)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: XCTUnwrap(request.url), statusCode: status, httpVersion: nil, headerFields: nil
            ))
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
        catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() { }

}
