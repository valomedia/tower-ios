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

final class JSONCodingTests: XCTestCase {

    /// The English sheet preserves the API description even when dated hours are available.
    @MainActor
    func testEnglishOpeningHoursSheetShowsGermanDescriptionWithScheduledHours() throws {
        XCTAssertEqual(Bundle.main.preferredLocalizations.first, "en")
        let data = Data("""
            {"time":"13:37","status":"closed","schedule":{
                "2025-12-24":"08:00-12:00, 13:00-17:00",
                "2025-12-25":""
            },"description":"Montag bis Freitag von 8 bis 12 Uhr."}
            """.utf8)
        let hours = try JSONDecoder().decode(OpeningHoursInfo.self, from: data)

        XCTAssertEqual(OpeningHoursSheet(hours.description).openingHours, "Montag bis Freitag von 8 bis 12 Uhr.")
    }

    /// The English sheet preserves the API description when no upcoming hours are listed.
    @MainActor
    func testEnglishOpeningHoursSheetShowsGermanDescriptionWithoutUpcomingHours() throws {
        XCTAssertEqual(Bundle.main.preferredLocalizations.first, "en")
        let data = Data("""
            {"time":"13:37","status":"closed","schedule":{"2025-12-24":""},
             "description":"Montag bis Freitag von 8 bis 12 Uhr."}
            """.utf8)
        let hours = try JSONDecoder().decode(OpeningHoursInfo.self, from: data)

        XCTAssertEqual(OpeningHoursSheet(hours.description).openingHours, "Montag bis Freitag von 8 bis 12 Uhr.")
    }

    func testSharedJSONEncoderDoesNotEscapeSlashes() throws {
        struct Payload: Encodable {
            let url: String
        }

        let data = try JSONEncoder.shared.encode(Payload(url: "https://example.com/tower/path"))
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))

        XCTAssertTrue(json.contains("https://example.com/tower/path"))
        XCTAssertFalse(json.contains(#"\/"#))
    }

}
