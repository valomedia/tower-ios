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

final class SubscriptionStatusTests: XCTestCase {

    private let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
    private let day: TimeInterval = 86_400

    func testFreshInstallAndRelaunchDoNotStartTrial() throws {
        let (defaults, domainName) = try makeDefaults()
        let status = SubscriptionStatus(defaults: defaults, domainName: domainName)

        XCTAssertEqual(status.trial(at: startedAt), .notStarted)
        XCTAssertNil(status.startDate)
        XCTAssertNil(status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true))
        XCTAssertTrue(defaults.bool(forKey: "subscription_trial_tracking_initialized"))
        XCTAssertFalse(defaults.bool(forKey: "subscription_legacy_trial_expired"))
        XCTAssertNil(defaults.object(forKey: "subscription_trial_start_date"))

        // App startup writes metadata only after the initial migration.
        defaults.set("1.0", forKey: "version_preference")
        defaults.set("123", forKey: "build_preference")
        let reloaded = try reloadStatus(domainName: domainName)
        let later = startedAt.addingTimeInterval(20 * day)

        XCTAssertEqual(reloaded.trial(at: later), .notStarted)
        XCTAssertNil(reloaded.startDate)
        XCTAssertNil(reloaded.pricingPrompt(at: later, hasPaidSubscription: false, hasLoadedEntitlements: true))
        XCTAssertNil(defaults.object(forKey: "subscription_trial_start_date"))
    }

    func testPersistedMetadataMigratesToExpiredTrial() throws {
        let metadata: [(key: String, value: Any)] = [
            ("version_preference", "1.0"),
            ("build_preference", 123),
            ("user_id_preference", ""),
        ]

        for entry in metadata {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(entry.value, forKey: entry.key)
            var status = SubscriptionStatus(defaults: defaults, domainName: domainName)

            XCTAssertEqual(status.trial(at: startedAt), .expired, entry.key)
            XCTAssertNil(status.startDate, entry.key)
            XCTAssertFalse(status.startTrialIfNeeded(at: startedAt), entry.key)
            XCTAssertEqual(
                status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired,
                entry.key
            )
            XCTAssertTrue(defaults.bool(forKey: "subscription_legacy_trial_expired"), entry.key)
            XCTAssertEqual(try reloadStatus(domainName: domainName).trial(at: startedAt), .expired, entry.key)
        }
    }

    func testLegacyTrialFlagMigratesEvenWhenFalse() throws {
        for flag in [true, false] {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(flag, forKey: "subscription_trial_started")
            var status = SubscriptionStatus(defaults: defaults, domainName: domainName)

            XCTAssertEqual(status.trial(at: startedAt), .expired, "Legacy flag: \(flag)")
            XCTAssertFalse(status.startTrialIfNeeded(at: startedAt))
            XCTAssertNil(status.startDate)
            XCTAssertEqual(
                status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )
            XCTAssertEqual(try reloadStatus(domainName: domainName).trial(at: startedAt), .expired)
        }
    }

    func testLegacySeenPricingFlagDoesNotSuppressExpiration() throws {
        for flag in [true, false] {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(flag, forKey: "subscription_trial_pricing_seen")
            let status = SubscriptionStatus(defaults: defaults, domainName: domainName)

            XCTAssertEqual(status.trial(at: startedAt), .expired, "Legacy seen flag: \(flag)")
            XCTAssertEqual(status.hasSeenTrialPricing, flag)
            XCTAssertFalse(status.hasSeenExpirationPricing)
            XCTAssertEqual(
                status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )
            let reloaded = try reloadStatus(domainName: domainName)
            XCTAssertEqual(
                reloaded.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )
        }
    }

    func testRegisteredVersionDoesNotMakeFreshInstallLegacy() throws {
        let (defaults, domainName) = try makeDefaults()
        let registration = defaults.volatileDomain(forName: UserDefaults.registrationDomain)
        addTeardownBlock {
            defaults.setVolatileDomain(registration, forName: UserDefaults.registrationDomain)
        }
        defaults.register(defaults: ["version_preference": "1.0"])

        XCTAssertEqual(defaults.string(forKey: "version_preference"), "1.0")
        XCTAssertNil(defaults.persistentDomain(forName: domainName)?["version_preference"])
        var status = SubscriptionStatus(defaults: defaults, domainName: domainName)

        XCTAssertEqual(status.trial(at: startedAt), .notStarted)
        XCTAssertNil(status.startDate)
        XCTAssertFalse(defaults.bool(forKey: "subscription_legacy_trial_expired"))
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))
        XCTAssertEqual(status.trial(at: startedAt), .active(daysRemaining: 10))
    }

    func testTrialUsesTenElapsedDaysAndRoundsRemainingDaysUp() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        let cases: [(elapsed: TimeInterval, expected: SubscriptionStatus.Trial)] = [
            (0, .active(daysRemaining: 10)),
            (1, .active(daysRemaining: 10)),
            (day - 1, .active(daysRemaining: 10)),
            (day, .active(daysRemaining: 9)),
            (day + 1, .active(daysRemaining: 9)),
            (1.5 * day, .active(daysRemaining: 9)),
            (9 * day - 1, .active(daysRemaining: 2)),
            (9 * day, .active(daysRemaining: 1)),
            (10 * day - 0.5, .active(daysRemaining: 1)),
            (10 * day, .expired),
            (10 * day + 0.5, .expired),
            (20 * day, .expired),
        ]

        for entry in cases {
            XCTAssertEqual(
                status.trial(at: startedAt.addingTimeInterval(entry.elapsed)),
                entry.expected,
                "Elapsed seconds: \(entry.elapsed)"
            )
        }
    }

    func testClockBeforeStartClampsRemainingDaysToTen() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        for offset in [-1, -day, -30 * day] {
            let earlier = startedAt.addingTimeInterval(offset)
            XCTAssertEqual(status.trial(at: earlier), .active(daysRemaining: 10))
            XCTAssertFalse(status.startTrialIfNeeded(at: earlier))
            XCTAssertEqual(status.startDate, startedAt)
        }
    }

    func testStartingTrialIsIdempotentAndPersistsAcrossRelaunch() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        for elapsed in [0, day, 10 * day, 20 * day] {
            XCTAssertFalse(status.startTrialIfNeeded(at: startedAt.addingTimeInterval(elapsed)))
            XCTAssertEqual(status.startDate, startedAt)
            XCTAssertEqual(defaults.object(forKey: "subscription_trial_start_date") as? Date, startedAt)
        }

        defaults.set("1.0", forKey: "version_preference")
        var reloaded = try reloadStatus(domainName: domainName)
        let later = startedAt.addingTimeInterval(3 * day)

        XCTAssertEqual(reloaded.startDate, startedAt)
        XCTAssertEqual(reloaded.trial(at: later), .active(daysRemaining: 7))
        XCTAssertFalse(reloaded.startTrialIfNeeded(at: later))
        XCTAssertEqual(reloaded.startDate, startedAt)
        XCTAssertEqual(defaults.object(forKey: "subscription_trial_start_date") as? Date, startedAt)
    }

    func testMigrationPreservesPersistedStartDate() throws {
        for isLegacy in [false, true] {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(startedAt, forKey: "subscription_trial_start_date")
            if isLegacy {
                defaults.set("1.0", forKey: "version_preference")
            }
            var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
            let later = startedAt.addingTimeInterval(4 * day)
            let expected: SubscriptionStatus.Trial = isLegacy ? .expired : .active(daysRemaining: 6)

            XCTAssertEqual(status.startDate, startedAt)
            XCTAssertEqual(status.trial(at: later), expected)
            XCTAssertFalse(status.startTrialIfNeeded(at: later))
            XCTAssertEqual(defaults.object(forKey: "subscription_trial_start_date") as? Date, startedAt)

            defaults.set("2.0", forKey: "version_preference")
            let reloaded = try reloadStatus(domainName: domainName)
            XCTAssertEqual(reloaded.startDate, startedAt)
            XCTAssertEqual(reloaded.trial(at: later), expected)
        }
    }

    func testAcknowledgingTrialStartedPersistsWithoutAcknowledgingExpiration() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))
        XCTAssertEqual(
            status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
            .trialStarted
        )

        status.acknowledge(.trialStarted)

        XCTAssertTrue(status.hasSeenTrialPricing)
        XCTAssertFalse(status.hasSeenExpirationPricing)
        XCTAssertTrue(defaults.bool(forKey: "subscription_trial_pricing_seen"))
        XCTAssertFalse(defaults.bool(forKey: "subscription_expiration_pricing_seen"))
        XCTAssertNil(status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true))
        let reloaded = try reloadStatus(domainName: domainName)
        XCTAssertTrue(reloaded.hasSeenTrialPricing)
        XCTAssertFalse(reloaded.hasSeenExpirationPricing)
        XCTAssertNil(reloaded.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true))
        XCTAssertEqual(
            reloaded.pricingPrompt(
                at: startedAt.addingTimeInterval(10 * day),
                hasPaidSubscription: false,
                hasLoadedEntitlements: true
            ),
            .trialExpired
        )
    }

    func testAcknowledgingExpirationPersistsWithoutAcknowledgingTrialStarted() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        status.acknowledge(.trialExpired)

        XCTAssertFalse(status.hasSeenTrialPricing)
        XCTAssertTrue(status.hasSeenExpirationPricing)
        XCTAssertFalse(defaults.bool(forKey: "subscription_trial_pricing_seen"))
        XCTAssertTrue(defaults.bool(forKey: "subscription_expiration_pricing_seen"))
        let reloaded = try reloadStatus(domainName: domainName)
        XCTAssertFalse(reloaded.hasSeenTrialPricing)
        XCTAssertTrue(reloaded.hasSeenExpirationPricing)
        XCTAssertEqual(
            reloaded.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
            .trialStarted
        )
        XCTAssertNil(reloaded.pricingPrompt(
            at: startedAt.addingTimeInterval(10 * day),
            hasPaidSubscription: false,
            hasLoadedEntitlements: true
        ))
    }

    func testPaidSubscriptionSuppressesActiveAndExpiredPrompts() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        for elapsed in [0, 10 * day] {
            let now = startedAt.addingTimeInterval(elapsed)
            XCTAssertNil(status.pricingPrompt(at: now, hasPaidSubscription: true, hasLoadedEntitlements: true))
            XCTAssertEqual(
                status.pricingPrompt(at: now, hasPaidSubscription: false, hasLoadedEntitlements: true),
                elapsed == 0 ? .trialStarted : .trialExpired
            )
        }
        XCTAssertFalse(status.hasSeenTrialPricing)
        XCTAssertFalse(status.hasSeenExpirationPricing)
    }

    func testUnhydratedEntitlementsSuppressActiveAndExpiredPrompts() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        for elapsed in [0, 10 * day] {
            let now = startedAt.addingTimeInterval(elapsed)
            for hasPaidSubscription in [false, true] {
                XCTAssertNil(status.pricingPrompt(
                    at: now,
                    hasPaidSubscription: hasPaidSubscription,
                    hasLoadedEntitlements: false
                ))
            }
            XCTAssertEqual(
                status.pricingPrompt(at: now, hasPaidSubscription: false, hasLoadedEntitlements: true),
                elapsed == 0 ? .trialStarted : .trialExpired
            )
        }
        XCTAssertFalse(status.hasSeenTrialPricing)
        XCTAssertFalse(status.hasSeenExpirationPricing)
    }

    func testExpirationAcknowledgementSurvivesRelaunch() throws {
        for isLegacy in [false, true] {
            let (defaults, domainName) = try makeDefaults()
            if isLegacy {
                defaults.set(true, forKey: "subscription_trial_started")
            }
            var status = SubscriptionStatus(defaults: defaults, domainName: domainName)
            XCTAssertEqual(status.startTrialIfNeeded(at: startedAt), !isLegacy)
            let expiredAt = startedAt.addingTimeInterval(10 * day)
            XCTAssertEqual(
                status.pricingPrompt(at: expiredAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )

            status.acknowledge(.trialExpired)

            XCTAssertNil(status.pricingPrompt(at: expiredAt, hasPaidSubscription: false, hasLoadedEntitlements: true))
            let reloaded = try reloadStatus(domainName: domainName)
            XCTAssertEqual(reloaded.trial(at: expiredAt), .expired)
            XCTAssertTrue(reloaded.hasSeenExpirationPricing)
            XCTAssertNil(reloaded.pricingPrompt(
                at: expiredAt.addingTimeInterval(day),
                hasPaidSubscription: false,
                hasLoadedEntitlements: true
            ))
        }
    }

    private func makeDefaults() throws -> (defaults: UserDefaults, domainName: String) {
        let domainName = "SubscriptionStatusTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domainName))
        defaults.removePersistentDomain(forName: domainName)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: domainName)
        }
        return (defaults, domainName)
    }

    private func reloadStatus(domainName: String) throws -> SubscriptionStatus {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domainName))
        return SubscriptionStatus(defaults: defaults, domainName: domainName)
    }

}
