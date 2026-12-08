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

// MARK: SubscriptionStatus

/// Local trial and pricing-presentation state, independent of paid StoreKit entitlements.
struct SubscriptionStatus {

    // MARK: - Types

    enum Trial: Equatable {
        case notStarted
        case active(daysRemaining: Int)
        case expired
    }

    enum PricingPrompt: String, Identifiable {
        case trialStarted, trialExpired

        var id: String { rawValue }
    }

    private enum Key {
        static let trackingInitialized = "subscription_trial_tracking_initialized"
        static let startDate = "subscription_trial_start_date"
        static let legacyExpired = "subscription_legacy_trial_expired"
        static let trialPricingSeen = "subscription_trial_pricing_seen"
        static let expirationPricingSeen = "subscription_expiration_pricing_seen"
    }

    // MARK: - Properties

    static let trialDays = 10
    static let secondsPerDay: TimeInterval = 24 * 60 * 60

    private(set) var startDate: Date?
    private(set) var hasSeenTrialPricing: Bool
    private(set) var hasSeenExpirationPricing: Bool
    private let legacyExpired: Bool
    private let defaults: UserDefaults

    // MARK: - Life cycle methods

    /// Must run before app startup writes the current version/build into preferences.
    /// A persisted version/build also identifies older installs that never made a call.
    init(defaults: UserDefaults = .standard, domainName: String? = Bundle.main.bundleIdentifier) {
        self.defaults = defaults
        let persisted = domainName.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        if !defaults.bool(forKey: Key.trackingInitialized) {
            let legacyKeys = [
                "version_preference", "build_preference", "user_id_preference",
                "subscription_trial_started", Key.trialPricingSeen,
            ]
            defaults.set(legacyKeys.contains { persisted[$0] != nil }, forKey: Key.legacyExpired)
            defaults.set(true, forKey: Key.trackingInitialized)
        }
        startDate = defaults.object(forKey: Key.startDate) as? Date
        legacyExpired = defaults.bool(forKey: Key.legacyExpired)
        hasSeenTrialPricing = defaults.bool(forKey: Key.trialPricingSeen)
        hasSeenExpirationPricing = defaults.bool(forKey: Key.expirationPricingSeen)
    }

    // MARK: - Methods

    func trial(at now: Date) -> Trial {
        guard !legacyExpired else { return .expired }
        guard let startDate else { return .notStarted }
        let remaining = startDate.addingTimeInterval(Double(Self.trialDays) * Self.secondsPerDay)
            .timeIntervalSince(now)
        guard remaining > 0 else { return .expired }
        let days = min(Double(Self.trialDays), ceil(remaining / Self.secondsPerDay))
        return .active(daysRemaining: Int(days))
    }

    /// Starts only after a call that connected, preserving the existing activation event.
    @discardableResult
    mutating func startTrialIfNeeded(at now: Date) -> Bool {
        guard trial(at: now) == .notStarted else { return false }
        startDate = now
        defaults.set(now, forKey: Key.startDate)
        return true
    }

    func pricingPrompt(at now: Date, hasPaidSubscription: Bool, hasLoadedEntitlements: Bool) -> PricingPrompt? {
        guard hasLoadedEntitlements, !hasPaidSubscription else { return nil }
        switch trial(at: now) {
            case .notStarted: return nil
            case .active: return hasSeenTrialPricing ? nil : .trialStarted
            case .expired: return hasSeenExpirationPricing ? nil : .trialExpired
        }
    }

    /// Dismissing an offer keeps calling available and avoids prompting on every launch.
    mutating func acknowledge(_ prompt: PricingPrompt) {
        switch prompt {
            case .trialStarted:
                hasSeenTrialPricing = true
                defaults.set(true, forKey: Key.trialPricingSeen)
            case .trialExpired:
                hasSeenExpirationPricing = true
                defaults.set(true, forKey: Key.expirationPricingSeen)
        }
    }

}
