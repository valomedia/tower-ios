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
        static let trialStarted = "subscription_trial_started"
        static let startDate = "subscription_trial_start_time"
        static let trialStartAcknowledged = "subscription_trial_pricing_seen"
        static let trialEnded = "subscription_expiration_pricing_seen"
    }

    // MARK: - Properties

    static let trialDays = 10

    private(set) var hasStartedTrial: Bool
    private(set) var startDate: Date?
    private(set) var hasAcknowledgedTrialStart: Bool
    /// Dismissing the trial-ended offer chooses the free tier; paid ownership comes only from StoreKit.
    private(set) var hasChosenSubscriptionTier: Bool
    private let defaults: UserDefaults

    // MARK: - Life cycle methods

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasStartedTrial = defaults.bool(forKey: Key.trialStarted)
        startDate = defaults.object(forKey: Key.startDate) as? Date
        hasAcknowledgedTrialStart = defaults.bool(forKey: Key.trialStartAcknowledged)
        hasChosenSubscriptionTier = defaults.bool(forKey: Key.trialEnded)
    }

    // MARK: - Methods

    func trial(at now: Date, calendar: Calendar = .current) -> Trial {
        guard hasStartedTrial else { return .notStarted }
        guard let startDate,
              let expirationDate = calendar.date(byAdding: .day, value: Self.trialDays, to: startDate),
              now < expirationDate else { return .expired }
        // Count complete calendar days, keeping a partial final day visible as one day.
        let elapsedDays = calendar.dateComponents([.day], from: startDate, to: max(startDate, now)).day ?? 0
        return .active(daysRemaining: max(1, Self.trialDays - elapsedDays))
    }

    /// Starts only after a call that connected, preserving the existing activation event.
    @discardableResult
    mutating func startTrialIfNeeded(at now: Date) -> Bool {
        guard !hasStartedTrial else { return false }
        startDate = now
        hasStartedTrial = true
        defaults.set(now, forKey: Key.startDate)
        defaults.set(true, forKey: Key.trialStarted)
        return true
    }

    func pricingPrompt(at now: Date, hasPaidSubscription: Bool, hasLoadedEntitlements: Bool) -> PricingPrompt? {
        switch trial(at: now) {
            case .notStarted: return nil
            case .active: return hasAcknowledgedTrialStart ? nil : .trialStarted
            case .expired:
                guard hasLoadedEntitlements, !hasPaidSubscription else { return nil }
                return hasChosenSubscriptionTier ? nil : .trialExpired
        }
    }

    /// Dismissing an offer keeps calling available and avoids prompting on every launch.
    mutating func acknowledge(_ prompt: PricingPrompt) {
        switch prompt {
            case .trialStarted:
                hasAcknowledgedTrialStart = true
                defaults.set(true, forKey: Key.trialStartAcknowledged)
            case .trialExpired:
                hasChosenSubscriptionTier = true
                defaults.set(true, forKey: Key.trialEnded)
        }
    }

}
