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

import StoreKit

// MARK: SubscriptionEntitlements

/// Loads subscription ownership and observes transaction changes.
struct SubscriptionEntitlements {

    // MARK: - Types

    /// Verified ownership and the completeness of an entitlement refresh.
    struct Snapshot {
        /// The verified tier with the most included minutes, if any.
        let activeTier: PricingTier?
        /// False when any current entitlement failed verification.
        let hasLoadedEntitlements: Bool
    }

    // MARK: - Properties

    /// Reads the current entitlement snapshot on the main actor.
    let load: @MainActor () async -> Snapshot
    /// Starts observation and returns a task for the caller to cancel,
    /// or nil when observation is disabled.
    let observe: @MainActor (
        @escaping @MainActor (VerificationResult<StoreKit.Transaction>) async -> Void
    ) -> Task<Void, Never>?

    /// Uses StoreKit's current entitlements, including billing grace periods, and transaction updates.
    static let live = SubscriptionEntitlements(
        load: {
            var tiers: [PricingTier] = []
            var verificationFailed = false
            for await result in StoreKit.Transaction.currentEntitlements {
                switch result {
                    case .verified(let transaction):
                        if transaction.productType == .autoRenewable,
                           transaction.revocationDate == nil, !transaction.isUpgraded,
                           let tier = PricingTier.allCases.first(where: { $0.productID == transaction.productID }) {
                            tiers.append(tier)
                        }
                    case .unverified:
                        verificationFailed = true
                }
            }
            return Snapshot(
                activeTier: tiers.max { $0.includedMinutes < $1.includedMinutes },
                hasLoadedEntitlements: !verificationFailed
            )
        },
        observe: { onTransaction in
            Task {
                for await result in StoreKit.Transaction.updates {
                    guard !Task.isCancelled else { return }
                    await onTransaction(result)
                }
            }
        }
    )

}
