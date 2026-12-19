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

import SwiftUI

/// Voucher entry and the latest redemption receipt at the bottom of the subscription screen.
struct VoucherRedemptionView: View {

    @StateObject private var model: VoucherRedemptionViewModel
    @FocusState private var isCodeFocused: Bool

    /// Binds redemption to the app-selected backend while keeping form state local.
    init(towerApi: TowerApi) {
        _model = StateObject(wrappedValue: VoucherRedemptionViewModel {
            try await towerApi.redeemVoucher(code: $0)
        })
    }

    /// An accessible form with inline progress, confirmation and failure feedback.
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Gutschein einlösen")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TextField("Gutscheincode", text: $model.code, prompt: Text("ABCD-2345"))
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.go)
                .focused($isCodeFocused)
                .disabled(model.isSubmitting)
                .accessibilityLabel("Gutscheincode")
                .onSubmit { submit() }
            Button("Gutschein einlösen", action: submit)
                .buttonStyle(.darkModeAwareProminent)
                .disabled(!model.canSubmit)
            if model.isSubmitting {
                ProgressView("Gutschein wird eingelöst…")
            }
            if let message = model.message {
                Text(message)
                    .foregroundStyle(feedbackColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("voucherRedemptionFeedback")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var feedbackColor: Color {
        if case .failed = model.phase { return .red }
        return .primary
    }

    private func submit() {
        isCodeFocused = false
        Task {
            guard model.canSubmit else { return }
            await model.redeem()
            guard let message = model.message else { return }
            // Announce each attempt, even if consecutive validation errors have identical text.
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

}
