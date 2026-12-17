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

import Foundation

/// The backend's confirmation of a single voucher redemption.
/// This is a receipt, not a snapshot of currently active vouchers.
struct RedeemVoucherResponse: Decodable, Equatable {

    /// The voucher's display name, as supplied by the backend.
    let name: String

    /// The granted assistance allowance, not the voucher's validity duration.
    let minutes: Int

    /// The server-calculated expiry of the redeemed benefit.
    let validUntil: Date

    private enum CodingKeys: String, CodingKey {
        case name, minutes, validUntil
    }

    /// Decodes ISO-8601 expiry timestamps without changing the shared decoder's date strategy.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        minutes = try container.decode(Int.self, forKey: .minutes)
        let timestamp = try container.decode(String.self, forKey: .validUntil)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var expiry = formatter.date(from: timestamp)
        if expiry == nil {
            formatter.formatOptions = [.withInternetDateTime]
            expiry = formatter.date(from: timestamp)
        }
        guard let expiry else {
            throw DecodingError.dataCorruptedError(
                forKey: .validUntil,
                in: container,
                debugDescription: "Expected an ISO-8601 voucher expiry timestamp."
            )
        }
        validUntil = expiry
    }

}
