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

final class VoucherRedemptionTests: XCTestCase {

    func testDecodesBackendReceiptWithFractionalSeconds() throws {
        let voucher = try receipt(expiry: "2027-02-03T12:34:56.000Z")

        XCTAssertEqual(voucher.name, "Winterpaket")
        XCTAssertEqual(voucher.minutes, 60)
        XCTAssertEqual(voucher.validUntil, try expiryDate())
    }

    func testDecodesExpiryWithoutFractionalSeconds() throws {
        XCTAssertEqual(try receipt(expiry: "2027-02-03T12:34:56Z").validUntil, try expiryDate())
    }

    func testMalformedOrMissingExpiryIsNotAReceipt() {
        XCTAssertThrowsError(try receipt(expiry: "not-a-date"))
        let data = Data(#"{"name":"Winterpaket","minutes":60}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder.shared.decode(RedeemVoucherResponse.self, from: data))
    }

    @MainActor
    func testEmptyInputDoesNotSubmit() async {
        let model = VoucherRedemptionViewModel { _ in
            XCTFail("Empty input must not reach the backend")
            throw TowerError.unexpectedError
        }
        for code in ["", "   ", "\n\t"] {
            model.code = code
            XCTAssertFalse(model.canSubmit)
            await model.redeem()
            XCTAssertEqual(model.phase, .idle)
        }
    }

    @MainActor
    func testMalformedCodesDoNotSubmit() async {
        let model = VoucherRedemptionViewModel { _ in
            XCTFail("Malformed input must not reach the backend")
            throw TowerError.unexpectedError
        }
        for code in ["ABCD2345", "ABCD-234", "ABCD-23456", "ABCD 2345", "ABCI-2345", "ABCO-2345", "ABCD-2015"] {
            model.code = code
            await model.redeem()
            XCTAssertEqual(model.code, code)
            XCTAssertFalse(model.isSubmitting)
            XCTAssertEqual(model.message, NSLocalizedString("Bitte gib einen gültigen Gutscheincode im Format ABCD-2345 ein.", comment: "Voucher validation"))
        }
    }

    @MainActor
    func testEnglishVoucherValidationMessage() async {
        XCTAssertEqual(Bundle.main.preferredLocalizations.first, "en")
        let model = VoucherRedemptionViewModel { _ in
            XCTFail("Invalid input must not reach the backend")
            throw TowerError.unexpectedError
        }
        model.code = "INVALID"
        await model.redeem()

        XCTAssertEqual(model.message, "Enter a valid voucher code in the format ABCD-2345.")
    }

    @MainActor
    func testNormalizesInputAndShowsReturnedNameAndExpiry() async throws {
        let voucher = try receipt()
        var submittedCodes: [String] = []
        let model = VoucherRedemptionViewModel { code in
            submittedCodes.append(code)
            return voucher
        }
        model.code = "  abcd-2345\n"

        await model.redeem()

        XCTAssertEqual(submittedCodes, ["ABCD-2345"])
        XCTAssertEqual(model.phase, .succeeded(voucher))
        XCTAssertEqual(model.code, "")
        XCTAssertFalse(model.canSubmit)
        XCTAssertTrue(model.message?.contains(voucher.name) == true)
        XCTAssertTrue(model.message?.contains(voucher.validUntil.formatted(date: .long, time: .shortened)) == true)
        XCTAssertFalse(model.message?.contains("60 Minuten") == true)
        await model.redeem()
        XCTAssertEqual(submittedCodes.count, 1)
        XCTAssertEqual(model.phase, .succeeded(voucher))
    }

    @MainActor
    func testOverlappingSubmissionsSendExactlyOneRequest() async throws {
        let voucher = try receipt()
        let started = expectation(description: "Redemption started")
        var continuation: CheckedContinuation<RedeemVoucherResponse, Never>?
        var requests = 0
        let model = VoucherRedemptionViewModel { _ in
            requests += 1
            // Let a duplicate return so the assertion fails instead of suspending this test indefinitely.
            guard requests == 1 else { return voucher }
            return await withCheckedContinuation {
                continuation = $0
                started.fulfill()
            }
        }
        model.code = "ABCD-2345"
        let first = Task { await model.redeem() }
        await fulfillment(of: [started], timeout: 2)

        XCTAssertTrue(model.isSubmitting)
        XCTAssertFalse(model.canSubmit)
        XCTAssertNil(model.message)
        await model.redeem()
        XCTAssertEqual(requests, 1)

        continuation?.resume(returning: voucher)
        await first.value
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(model.phase, .succeeded(voucher))
    }

    @MainActor
    func testRejectionPreservesInputAndAllowsExplicitRetry() async throws {
        let voucher = try receipt()
        var requests = 0
        let model = VoucherRedemptionViewModel { _ in
            requests += 1
            if requests == 1 { throw TowerError.notFound }
            return voucher
        }
        model.code = "ABCD-2345"
        await model.redeem()

        XCTAssertEqual(requests, 1)
        XCTAssertEqual(model.code, "ABCD-2345")
        XCTAssertTrue(model.canSubmit)
        XCTAssertEqual(model.message, NSLocalizedString("Dieser Gutschein wurde nicht gefunden, ist abgelaufen oder wurde bereits eingelöst.", comment: "Voucher error"))

        await model.redeem()
        XCTAssertEqual(requests, 2)
        XCTAssertEqual(model.phase, .succeeded(voucher))
    }

    @MainActor
    func testMissingIdentityAndBadRequestHaveActionableMessages() async {
        let cases: [(TowerError, String)] = [
            (.missingCredentials, "Deine Anmeldung ist noch nicht abgeschlossen. Bitte starte die App neu."),
            (.badRequest, "Der Gutscheincode wurde nicht akzeptiert. Bitte prüfe deine Eingabe.")
        ]
        for (error, expectedMessage) in cases {
            let model = VoucherRedemptionViewModel { _ in throw error }
            model.code = "ABCD-2345"
            await model.redeem()

            XCTAssertEqual(model.message, NSLocalizedString(expectedMessage, comment: "Voucher error"))
            XCTAssertFalse(model.isSubmitting)
            XCTAssertEqual(model.code, "ABCD-2345")
        }
    }

    @MainActor
    func testUncertainFailuresAndCancellationDoNotRetryOrClaimRejection() async {
        let errors: [Error] = [
            URLError(.notConnectedToInternet), URLError(.timedOut), URLError(.cancelled), CancellationError(),
            TowerError.serverError,
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid response"))
        ]
        for error in errors {
            var requests = 0
            let model = VoucherRedemptionViewModel { _ in
                requests += 1
                throw error
            }
            model.code = "ABCD-2345"
            await model.redeem()

            XCTAssertEqual(requests, 1)
            XCTAssertTrue(model.canSubmit)
            XCTAssertEqual(model.code, "ABCD-2345")
            XCTAssertEqual(
                model.message,
                NSLocalizedString(
                    "Die Einlösung konnte nicht bestätigt werden. "
                        + "Der Gutschein wurde möglicherweise bereits eingelöst. "
                        + "Bitte wende dich bei Unklarheiten an den Support.",
                    comment: "Uncertain voucher outcome"))
        }
    }

    private func receipt(expiry: String = "2027-02-03T12:34:56.000Z") throws -> RedeemVoucherResponse {
        let data = Data("""
        {"name":"Winterpaket","minutes":60,"validUntil":"\(expiry)"}
        """.utf8)
        return try JSONDecoder.shared.decode(RedeemVoucherResponse.self, from: data)
    }

    private func expiryDate() throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-02-03T12:34:56Z"))
    }

}
