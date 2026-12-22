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
import SwiftUI

// MARK: SubscriptionStore

/// App-scoped purchase observation and local trial state.
/// Neither subscription state nor StoreKit availability restricts calling.
@MainActor
final class SubscriptionStore: ObservableObject {

    // MARK: - Properties

    @Published private(set) var products: [String: Product] = [:]
    @Published private(set) var productError: String?
    @Published private(set) var hasLoadedProducts = false
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var eligibleIntroductoryOffers: Set<String> = []
    @Published private(set) var activeTier: PricingTier?
    @Published private(set) var hasLoadedEntitlements = false
    @Published private(set) var isProcessingPurchase = false
    @Published private(set) var billingMessage: String?
    @Published private(set) var status: SubscriptionStatus
    @Published private(set) var now = Date()

    var trial: SubscriptionStatus.Trial { status.trial(at: now) }

    var pricingPrompt: SubscriptionStatus.PricingPrompt? {
        status.pricingPrompt(
            at: now,
            hasPaidSubscription: activeTier != nil,
            hasLoadedEntitlements: hasLoadedEntitlements
        )
    }

    var profileDescription: String {
        if let activeTier {
            return product(for: activeTier)?.displayName ?? activeTier.fallbackDisplayName
        }
        switch trial {
            case .notStarted: return ""
            case .active(let days):
                return days == 1
                    ? NSLocalizedString("Testphase: noch 1 Tag", comment: "Trial status")
                    : String(format: NSLocalizedString("Testphase: noch %d Tage", comment: "Trial status"), days)
            case .expired: return NSLocalizedString("Kostenlos", comment: "Free subscription status")
        }
    }

    private let purchaseProduct: @MainActor (Product) async throws -> Product.PurchaseResult
    private var transactionTask: Task<Void, Never>?
    private var refreshGeneration = 0

    // MARK: - Life cycle methods

    init(
        status: SubscriptionStatus = SubscriptionStatus(),
        purchaseProduct: @escaping @MainActor (Product) async throws -> Product.PurchaseResult = { try await $0.purchase() }
    ) {
        self.status = status
        self.purchaseProduct = purchaseProduct
        transactionTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard !Task.isCancelled else { return }
                await self?.process(result)
            }
        }
    }

    deinit {
        transactionTask?.cancel()
    }

    // MARK: - Trial methods

    func startTrialAfterCall() {
        now = Date()
        status.startTrialIfNeeded(at: now)
    }

    func acknowledge(_ prompt: SubscriptionStatus.PricingPrompt) {
        status.acknowledge(prompt)
    }

    // MARK: - StoreKit methods

    func product(for tier: PricingTier) -> Product? {
        products[tier.productID]
    }

    func loadProducts() async {
        guard !isLoadingProducts, !hasLoadedProducts || productError != nil else { return }
        isLoadingProducts = true
        defer {
            isLoadingProducts = false
            hasLoadedProducts = true
        }
        do {
            let loaded = try await Product.products(for: PricingTier.allCases.map(\.productID))
                .filter { $0.type == .autoRenewable }
            products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
            productError = loaded.count == PricingTier.allCases.count
                ? nil : NSLocalizedString("Einige App Store Preise sind gerade nicht verfügbar.", comment: "StoreKit error")
            await refreshIntroductoryEligibility()
        }
        catch {
            productError = NSLocalizedString("Die Preise konnten gerade nicht geladen werden. Bitte versuche es später erneut.", comment: "StoreKit error")
        }
    }

    /// Uses StoreKit's current-entitlement set, including billing grace periods.
    /// Price-loading failures do not affect ownership or trial presentation.
    func refresh() async {
        now = Date()
        refreshGeneration += 1
        let generation = refreshGeneration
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
        // Only the newest snapshot may replace ownership after overlapping refreshes.
        guard generation == refreshGeneration, !Task.isCancelled else { return }
        activeTier = tiers.max { $0.includedMinutes < $1.includedMinutes }
        hasLoadedEntitlements = !verificationFailed
        if verificationFailed {
            billingMessage = NSLocalizedString("Dein Kauf konnte nicht verifiziert werden. Bitte stelle deine Käufe erneut her.", comment: "StoreKit error")
        }
    }

    func purchase(_ tier: PricingTier) async {
        guard !isProcessingPurchase, let product = product(for: tier), activeTier != tier else { return }
        isProcessingPurchase = true
        billingMessage = nil
        defer { isProcessingPurchase = false }
        do {
            switch try await purchaseProduct(product) {
                case .success(let result):
                    await process(result)
                case .userCancelled:
                    break
                case .pending:
                    billingMessage = NSLocalizedString("Der Kauf wartet auf Bestätigung. Du kannst TOWER weiterhin kostenlos nutzen.", comment: "Pending purchase")
                @unknown default:
                    billingMessage = NSLocalizedString("Der Kauf konnte nicht abgeschlossen werden. Bitte versuche es erneut.", comment: "StoreKit error")
            }
        }
        catch StoreKitError.userCancelled { }
        catch {
            billingMessage = NSLocalizedString("Der Kauf ist fehlgeschlagen. Bitte versuche es erneut.", comment: "StoreKit error")
        }
    }

    /// AppStore.sync may request authentication, so it runs only from an explicit user action.
    func restorePurchases() async {
        guard !isProcessingPurchase else { return }
        isProcessingPurchase = true
        billingMessage = nil
        defer { isProcessingPurchase = false }
        do {
            try await AppStore.sync()
            await refresh()
            if hasLoadedEntitlements {
                billingMessage = activeTier == nil
                    ? NSLocalizedString("Es wurde kein aktives Abonnement gefunden.", comment: "Purchase restoration")
                    : NSLocalizedString("Dein Abonnement wurde wiederhergestellt.", comment: "Purchase restoration")
            }
            await refreshIntroductoryEligibility()
        }
        catch StoreKitError.userCancelled { }
        catch {
            billingMessage = NSLocalizedString("Käufe konnten nicht wiederhergestellt werden. Bitte versuche es erneut.", comment: "StoreKit error")
        }
    }

    private func process(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else {
            billingMessage = NSLocalizedString("Dein Kauf konnte nicht verifiziert werden. Bitte stelle deine Käufe erneut her.", comment: "StoreKit error")
            return
        }
        guard PricingTier.allCases.contains(where: { $0.productID == transaction.productID }) else { return }
        await refresh()
        if hasLoadedEntitlements { billingMessage = nil }
        // Finish only verified transactions after reconciling their entitlement effect.
        await transaction.finish()
        await refreshIntroductoryEligibility()
    }

    private func refreshIntroductoryEligibility() async {
        var eligible: Set<String> = []
        for product in products.values {
            guard let subscription = product.subscription else { continue }
            let isEligible = await subscription.isEligibleForIntroOffer
            if isEligible { eligible.insert(product.id) }
        }
        eligibleIntroductoryOffers = eligible
    }

}
