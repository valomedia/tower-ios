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
import StoreKitTest
import XCTest

@testable import Tower_iOS

final class SubscriptionStoreTests: XCTestCase {

    private enum SessionError: Error {
        case localCatalogUnavailable
    }

    @MainActor
    func testPurchasesAndUpgradesAllThreeTiers() async throws {
        let session = try await makeSession()
        defer { session.clearTransactions() }
        let store = try makeStore()
        await store.loadProducts()
        XCTAssertEqual(store.products.count, 3)
        XCTAssertNil(store.productError)
        XCTAssertTrue(store.products.values.allSatisfy { $0.subscription?.introductoryOffer == nil })

        for tier in PricingTier.allCases {
            await store.purchase(tier)
            try await waitForTier(tier, in: store)
            XCTAssertFalse(store.isProcessingPurchase)
            XCTAssertNil(store.pricingPrompt)
        }
    }

    @MainActor
    func testRestoreDoesNotRequireProductPrices() async throws {
        let session = try await makeSession()
        defer { session.clearTransactions() }
        try session.buyProduct(productIdentifier: PricingTier.basic.productID)
        let store = try makeStore()

        await store.restorePurchases()
        try await waitForTier(.basic, in: store)

        XCTAssertTrue(store.products.isEmpty)
        XCTAssertEqual(store.profileDescription, "Basic")
        XCTAssertFalse(store.isProcessingPurchase)
        XCTAssertNil(store.pricingPrompt)
    }

    @MainActor
    func testRefundUpdatesOwnershipWithoutPricingScreen() async throws {
        let session = try await makeSession()
        defer { session.clearTransactions() }
        let store = try makeStore()
        await store.loadProducts()
        await store.purchase(.mini)
        try await waitForTier(.mini, in: store)
        let transaction = try XCTUnwrap(session.allTransactions().last)

        try session.refundTransaction(identifier: transaction.identifier)
        try await waitForTier(nil, in: store)

        XCTAssertEqual(store.profileDescription, "Kostenlos")
        XCTAssertEqual(store.pricingPrompt, .trialExpired)
    }

    @MainActor
    func testDisablingRenewalKeepsEntitlementUntilExpiration() async throws {
        let session = try await makeSession()
        defer { session.clearTransactions() }
        let store = try makeStore()
        await store.loadProducts()
        await store.purchase(.mini)
        try await waitForTier(.mini, in: store)
        let transaction = try XCTUnwrap(session.allTransactions().last)

        logStep("Disabling renewal")
        try session.disableAutoRenewForTransaction(identifier: transaction.identifier)
        await store.refresh()
        XCTAssertEqual(store.activeTier, .mini)

        logStep("Expiring subscription")
        try session.expireSubscription(productIdentifier: PricingTier.mini.productID)
        logStep("Refreshing expired subscription")
        try await refreshUntilTier(nil, in: store)
        XCTAssertNil(store.billingMessage)
        XCTAssertEqual(store.pricingPrompt, .trialExpired)
    }

    @MainActor
    func testPendingApprovalUpdatesAfterDismissingTrialEndedOffer() async throws {
        let session = try await makeSession()
        defer { session.clearTransactions() }
        session.askToBuyEnabled = true
        let store = try makeStore()
        await store.loadProducts()
        await store.refresh()

        await store.purchase(.mini)
        XCTAssertNil(store.activeTier)
        XCTAssertNotNil(store.billingMessage)
        XCTAssertFalse(store.isProcessingPurchase)
        store.acknowledge(.trialExpired)
        XCTAssertNil(store.pricingPrompt)

        let transaction = try XCTUnwrap(session.allTransactions().last)
        try session.approveAskToBuyTransaction(identifier: transaction.identifier)
        try await waitForTier(.mini, in: store)
    }

    // iOS 27 StoreKitTest can deliver .unknown for a simulated .userCancelled.
    // Exercise both documented cancellation forms at the purchase boundary instead.
    // See https://github.com/RevenueCat/purchases-ios/pull/7717.
    @MainActor
    func testCancelledPurchaseDoesNotGrantEntitlementOrShowError() async throws {
        try await assertPurchaseOutcome(.success(.userCancelled), expectsMessage: false)
    }

    @MainActor
    func testThrownCancellationDoesNotGrantEntitlementOrShowError() async throws {
        try await assertPurchaseOutcome(.failure(.userCancelled), expectsMessage: false)
    }

    @MainActor
    func testUnknownPurchaseErrorIsNotTreatedAsCancellation() async throws {
        try await assertPurchaseOutcome(.failure(.unknown), expectsMessage: true)
    }

    @MainActor
    func testFailedPurchaseCanBeRetried() async throws {
        let session = try await makeSession()
        defer { session.clearTransactions() }
        try await session.setSimulatedError(.purchase(.purchaseNotAllowed), forAPI: .purchase)
        let store = try makeStore()
        await store.loadProducts()
        _ = try XCTUnwrap(store.product(for: .mini))

        await store.purchase(.mini)
        XCTAssertNil(store.activeTier)
        XCTAssertNotNil(store.billingMessage)
        XCTAssertFalse(store.isProcessingPurchase)

        try await session.setSimulatedError(nil, forAPI: .purchase)
        await store.purchase(.mini)
        try await waitForTier(.mini, in: store)
        XCTAssertNil(store.billingMessage)
    }

    @MainActor
    private func makeSession() async throws -> SKTestSession {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Subscriptions", withExtension: "storekit"))
        logStep("Creating StoreKit session")
        let session = try SKTestSession(contentsOf: url)
        logStep("Resetting StoreKit session")
        session.resetToDefaultState()
        logStep("Clearing StoreKit transactions")
        session.clearTransactions()
        session.disableDialogs = true
        addTeardownBlock { [self] in
            logStep("Clearing simulated purchase error")
            try await session.setSimulatedError(nil, forAPI: .purchase)
            session.clearTransactions()
            logStep("Cleared simulated purchase error")
        }
        // Session configuration reaches storekitd asynchronously.
        // Do not purchase while product requests still use the real sandbox catalog.
        logStep("Waiting for local StoreKit catalog")
        let productIDs = Set(PricingTier.allCases.map(\.productID))
        let deadline = Date().addingTimeInterval(10)
        repeat {
            let products = try await Product.products(for: productIDs)
            if Set(products.map(\.id)) == productIDs,
               products.allSatisfy({ $0.subscription?.subscriptionGroupID == "16300002" }) {
                logStep("Local StoreKit catalog ready")
                return session
            }
            try await Task.sleep(for: .milliseconds(50))
        } while Date() < deadline
        XCTFail("StoreKit did not activate the test-only subscription group from Subscriptions.storekit.")
        throw SessionError.localCatalogUnavailable
    }

    /// Flush stage markers even if a StoreKit operation never returns.
    private func logStep(_ message: String) {
        FileHandle.standardError.write(Data("[StoreKit test] \(name): \(message)\n".utf8))
    }

    @MainActor
    private func makeStore(
        purchaseProduct: @escaping @MainActor (Product) async throws -> Product.PurchaseResult = { try await $0.purchase() }
    ) throws -> SubscriptionStore {
        let domainName = "SubscriptionStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domainName))
        defaults.set(true, forKey: "subscription_trial_started")
        addTeardownBlock { defaults.removePersistentDomain(forName: domainName) }
        return SubscriptionStore(status: SubscriptionStatus(defaults: defaults), purchaseProduct: purchaseProduct)
    }

    @MainActor
    private func assertPurchaseOutcome(
        _ outcome: Result<Product.PurchaseResult, StoreKitError>,
        expectsMessage: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let session = try await makeSession()
        defer { session.clearTransactions() }
        var purchaseCount = 0
        let store = try makeStore { product in
            XCTAssertEqual(product.id, PricingTier.mini.productID, file: file, line: line)
            purchaseCount += 1
            return try outcome.get()
        }
        await store.loadProducts()
        _ = try XCTUnwrap(store.product(for: .mini), file: file, line: line)

        await store.purchase(.mini)

        XCTAssertEqual(purchaseCount, 1, file: file, line: line)
        XCTAssertNil(store.activeTier, file: file, line: line)
        XCTAssertEqual(store.billingMessage != nil, expectsMessage, file: file, line: line)
        XCTAssertFalse(store.isProcessingPurchase, file: file, line: line)
        XCTAssertTrue(session.allTransactions().isEmpty, file: file, line: line)
    }

    /// Forced expiration may propagate after expireSubscription returns.
    /// Test explicit refresh separately from transaction-listener delivery.
    @MainActor
    private func refreshUntilTier(_ tier: PricingTier?, in store: SubscriptionStore) async throws {
        let deadline = Date().addingTimeInterval(5)
        repeat {
            await store.refresh()
            if store.hasLoadedEntitlements && store.activeTier == tier { return }
            try await Task.sleep(for: .milliseconds(50))
        } while Date() < deadline

        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                logStep("Remaining entitlement: \(transaction.productID), expires: \(String(describing: transaction.expirationDate))")
            }
        }
        XCTAssertTrue(store.hasLoadedEntitlements)
        XCTAssertEqual(store.activeTier, tier)
    }

    /// Wait for StoreKit's asynchronous listener, without refreshing ownership on its behalf.
    @MainActor
    private func waitForTier(_ tier: PricingTier?, in store: SubscriptionStore) async throws {
        let deadline = Date().addingTimeInterval(5)
        while store.activeTier != tier && Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(store.activeTier, tier)
    }

}
