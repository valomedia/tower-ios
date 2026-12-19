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

// MARK: TowerApi

/// Backend request encoding and response validation using an injected HTTP transport.
struct TowerApi {

    private let transport: APITransport

    /// Creates a client without starting requests or reading persisted settings.
    init(transport: APITransport = .live) {
        self.transport = transport
    }

    // MARK: - Methods

    /// Make a request to the index endpoint.
    ///
    /// The index endpoint will return return a JSON-Object with a single field called message, that contains the
    /// string “success”, if the request is successful.  It is useful to verify that the credentials and api endpoint
    /// are set correctly in the settings.  Since the return value isn't used for anything, this function doesn't
    /// bother with parsing it and instead just returns Void.
    ///
    /// - Throws:
    ///
    func index() async throws -> IndexResponse {
        try await request("GET", "/", as: IndexResponse.self)
    }

    /// Make a request to create an identity for this instance of the app.
    ///
    /// This will create an identity on the tower backend under a random UUID, along with an asssociated identity in
    /// Azure Communication Services. The UUID of this lightweight user will be supplied with all following requests
    /// to allow the backend to associate all requests coming from the same instance of the app.
    ///
    /// - Returns: The RegisterUserResponse with the UUID.
    /// - Throws:
    ///
    func registerUser() async throws -> RegisterUserResponse {
        try await request(
            "POST",
            "/registerUser",
            as: RegisterUserResponse.self)
    }

    /// Redeems a voucher for this app's existing registered identity.
    /// The response contains the voucher name, allowance and server-calculated benefit expiry.
    /// Do not automatically retry this mutation: redemption may succeed even if its response is lost.
    /// - Throws: `TowerError` for missing identity or HTTP errors, or a transport/decoding error.
    func redeemVoucher(
        code: String,
        userId: String = Settings.userIdPreference
    ) async throws -> RedeemVoucherResponse {
        guard UUID(uuidString: userId) != nil else { throw TowerError.missingCredentials }
        return try await request(
            "POST",
            "/redeemVoucher",
            ["userId": userId, "code": code],
            as: RedeemVoucherResponse.self
        )
    }

    /// Make a request for an assistance session.
    /// 
    /// This will retrieve an access token for Azure Communication Services from the backend and add the user to the
    /// queue of users waiting for an assistant.
    ///
    /// - Returns: The RequestAssistanceResponse with the UserToken.
    /// - Throws:
    /// 
    func requestAssistance() async throws -> RequestAssistanceResponse {
        try await request(
            "POST",
            "/requestAssistance",
            ["userId": Settings.userIdPreference],
            as: RequestAssistanceResponse.self)
    }

    /// Signal to the backend, that the caller is still waiting.
    /// 
    /// This will inform the backend, that the caller is still on the line, so the assistance request doesn't time out.
    /// 
    /// - Throws:
    /// 
    func awaitAssistance() async throws -> AwaitAssistanceResponse {
        try await request(
            "POST",
            "/awaitAssistance",
            ["userId": Settings.userIdPreference],
            as: AwaitAssistanceResponse.self)
    }
    
    /// Upload raw JPEG data to a signed URL via HTTP PUT.
    ///
    /// - Parameters:
    ///   - data: JPEG image bytes.
    ///   - uploadUrl: Pre-signed URL to PUT data to.
    /// - Throws: `URLError` on network failure or `TowerError` on invalid endpoint or non-2xx response.
    ///
    func uploadPhotoData(
        _ data: Data,
        to uploadUrl: URL
    ) async throws {
        var request = URLRequest(url: uploadUrl)
        request.httpMethod = "PUT"
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.httpBody = data

        let (_, response) = try await transport.session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw TowerError.invalidEndpoint
        }
        try validateResponse(response)
    }

    /// Signal to the backend, that the caller has given up on waiting.
    /// 
    /// This will inform the backend, that the caller has cancelled the assistance request and no assistant needs to
    /// respond anymore.
    /// 
    /// - Throws:
    /// 
    func cancelAssistance() async throws -> Void {
        try await request(
            "POST",
            "/cancelAssistance",
            ["userId": Settings.userIdPreference])
    }

    @discardableResult
    private func request<T>(
        _ method: String,
        _ path: String,
        _ body: Codable? = nil,
        as type: T.Type = [String: String].self
    ) async throws -> T where T: Decodable {
        let url = URL(string: transport.towerEndpoint() + path)
        guard let url else { throw TowerError.invalidEndpoint }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let body {
            request.httpBody = try JSONEncoder.shared.encode(body)
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await transport.session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw TowerError.invalidEndpoint
        }
        try validateResponse(response)
        return try JSONDecoder.shared.decode(type, from: data)
    }

    /// Throws a specific TowerError based on HTTP status code.
    ///
    private func validateResponse(_ response: HTTPURLResponse) throws {
        switch response.statusCode {
        case 200..<300:return
        case 400:throw TowerError.badRequest
        case 401:throw TowerError.badCredentials
        case 404:throw TowerError.notFound
        case 500...599:throw TowerError.serverError
        default:throw TowerError.unexpectedError
        }
    }
    
}
