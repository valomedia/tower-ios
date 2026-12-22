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

import Combine
import Foundation

/// Screen-local voucher entry and redemption feedback, independent of StoreKit subscriptions.
@MainActor
final class VoucherRedemptionViewModel: ObservableObject {

    /// The state of the most recent redemption attempt.
    enum Phase: Equatable {
        /// No redemption has been attempted.
        case idle
        /// One request is in flight; further submissions must be ignored.
        case submitting
        /// The backend confirmed redemption with these terms.
        case succeeded(RedeemVoucherResponse)
        /// Validation failed, the backend rejected the code, or the outcome is unknown.
        case failed(String)
    }

    /// The user's input; editing is disabled by the view while a request is running.
    @Published var code = ""

    /// Feedback retained until the next attempt or until this screen is closed.
    @Published private(set) var phase: Phase = .idle

    /// Whether a redemption request is currently running.
    var isSubmitting: Bool { phase == .submitting }

    /// Whether the form has input and is ready for an explicit submission.
    var canSubmit: Bool { !isSubmitting && !normalizedCode.isEmpty }

    /// The confirmation or error text to display and announce to VoiceOver.
    var message: String? {
        switch phase {
            case .idle, .submitting:
                return nil
            case .succeeded(let voucher):
                let expiry = voucher.validUntil.formatted(date: .long, time: .shortened)
                return String(format: NSLocalizedString("Gutschein „%@“ eingelöst. Gültig bis %@.", comment: "Voucher success"), voucher.name, expiry)
            case .failed(let message):
                return message
        }
    }

    private var normalizedCode: String { code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
    private let redeemVoucher: @MainActor (String) async throws -> RedeemVoucherResponse

    /// Creates a form model with an injectable backend operation.
    init(
        redeemVoucher: @escaping @MainActor (String) async throws -> RedeemVoucherResponse = {
            try await TowerApi.redeemVoucher(code: $0)
        }
    ) {
        self.redeemVoucher = redeemVoucher
    }

    /// Redeems the entered code once, ignoring empty input and overlapping submissions.
    /// There are no automatic retries: a lost response can conceal a successful redemption.
    func redeem() async {
        guard canSubmit else { return }
        let submittedCode = normalizedCode
        guard submittedCode.range(of: #"^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$"#, options: .regularExpression) != nil else {
            phase = .failed(NSLocalizedString("Bitte gib einen gültigen Gutscheincode im Format ABCD-2345 ein.", comment: "Voucher validation"))
            return
        }
        phase = .submitting
        do {
            let voucher = try await redeemVoucher(submittedCode)
            code = ""
            phase = .succeeded(voucher)
        }
        catch TowerError.missingCredentials {
            phase = .failed(NSLocalizedString("Deine Anmeldung ist noch nicht abgeschlossen. Bitte starte die App neu.", comment: "Voucher error"))
        }
        catch TowerError.badRequest {
            phase = .failed(NSLocalizedString("Der Gutscheincode wurde nicht akzeptiert. Bitte prüfe deine Eingabe.", comment: "Voucher error"))
        }
        catch TowerError.notFound {
            phase = .failed(NSLocalizedString("Dieser Gutschein wurde nicht gefunden, ist abgelaufen oder wurde bereits eingelöst.", comment: "Voucher error"))
        }
        catch {
            // Cancellation, decoding errors and transport failures all leave the outcome uncertain.
            phase = .failed(
                NSLocalizedString(
                    "Die Einlösung konnte nicht bestätigt werden. "
                        + "Der Gutschein wurde möglicherweise bereits eingelöst. "
                        + "Bitte wende dich bei Unklarheiten an den Support.",
                    comment: "Uncertain voucher outcome")
            )
        }
    }

}
