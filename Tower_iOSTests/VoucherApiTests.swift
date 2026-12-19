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

final class VoucherApiTests: XCTestCase {

    private let userId = "00000000-0000-4000-8000-000000000001"
    private var previousEndpoint = ""

    override func setUp() {
        super.setUp()
        previousEndpoint = Settings.endpointPreference
        Settings.endpointPreference = "https://tower-api-tests.example.com"
    }

    override func tearDown() {
        VoucherURLProtocol.handler = nil
        Settings.endpointPreference = previousEndpoint
        super.tearDown()
    }

    func testPostsCodeAndExistingUserIdentityAndDecodesReceipt() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let expectedUserId = userId
        VoucherURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://tower-api-tests.example.com/redeemVoucher")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
            let payload = try JSONDecoder().decode([String: String].self, from: Self.body(of: request))
            XCTAssertEqual(payload, ["code": "ABCD-2345", "userId": expectedUserId])
            let data = Data("""
            {"name":"Winterpaket","minutes":60,"validUntil":"2027-02-03T12:34:56.000Z"}
            """.utf8)
            return (200, data)
        }

        let receipt = try await makeClient(session: session).redeemVoucher(code: "ABCD-2345", userId: userId)

        XCTAssertEqual(receipt.name, "Winterpaket")
        XCTAssertEqual(receipt.minutes, 60)
        XCTAssertEqual(receipt.validUntil, ISO8601DateFormatter().date(from: "2027-02-03T12:34:56Z"))
    }

    func testMissingOrInvalidIdentityNeverSendsRequest() async {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        VoucherURLProtocol.handler = { _ in
            XCTFail("Redemption must not create or send an invalid identity")
            throw TowerError.unexpectedError
        }

        for identity in ["", "not-a-uuid"] {
            do {
                _ = try await makeClient(session: session).redeemVoucher(code: "ABCD-2345", userId: identity)
                XCTFail("Expected missing identity error")
            }
            catch TowerError.missingCredentials { }
            catch { XCTFail("Unexpected error: \(error)") }
        }
    }

    func testHttpErrorsAreMappedWithoutRetrying() async {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let cases: [(Int, TowerError)] = [(400, .badRequest), (404, .notFound), (503, .serverError)]
        for (statusCode, expectedError) in cases {
            var requests = 0
            VoucherURLProtocol.handler = { _ in
                requests += 1
                return (statusCode, Data())
            }
            do {
                _ = try await makeClient(session: session).redeemVoucher(code: "ABCD-2345", userId: userId)
                XCTFail("Expected HTTP error")
            }
            catch {
                XCTAssertEqual(error as? TowerError, expectedError)
            }
            XCTAssertEqual(requests, 1)
        }
    }

    private func makeClient(session: URLSession) -> TowerApi {
        TowerApi(transport: APITransport(session: session, towerEndpoint: { Settings.endpointPreference }))
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [VoucherURLProtocol.self]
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

private final class VoucherURLProtocol: URLProtocol {

    static var handler: ((URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let handler = try XCTUnwrap(Self.handler)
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
