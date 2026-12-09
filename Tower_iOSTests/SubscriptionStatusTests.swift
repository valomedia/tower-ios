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
        let status = SubscriptionStatus(defaults: defaults)

        XCTAssertEqual(status.trial(at: startedAt), .notStarted)
        XCTAssertFalse(status.hasStartedTrial)
        XCTAssertNil(status.startDate)
        XCTAssertNil(status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true))
        XCTAssertEqual(defaults.persistentDomain(forName: domainName)?.count ?? 0, 0)

        defaults.set("1.0", forKey: "version_preference")
        defaults.set("123", forKey: "build_preference")
        let reloaded = try reloadStatus(domainName: domainName)
        let later = startedAt.addingTimeInterval(20 * day)

        XCTAssertEqual(reloaded.trial(at: later), .notStarted)
        XCTAssertNil(reloaded.startDate)
        XCTAssertNil(reloaded.pricingPrompt(at: later, hasPaidSubscription: false, hasLoadedEntitlements: true))
        XCTAssertNil(defaults.object(forKey: "subscription_trial_start_time"))
    }

    func testAppMetadataDoesNotStartOrExpireTrial() throws {
        let (defaults, domainName) = try makeDefaults()
        defaults.set("1.0", forKey: "version_preference")
        defaults.set(123, forKey: "build_preference")
        defaults.set(UUID().uuidString, forKey: "user_id_preference")
        defaults.set(true, forKey: "subscription_trial_pricing_seen")
        var status = SubscriptionStatus(defaults: defaults)

        XCTAssertEqual(status.trial(at: startedAt), .notStarted)
        XCTAssertEqual(try reloadStatus(domainName: domainName).trial(at: startedAt), .notStarted)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))
        XCTAssertEqual(status.trial(at: startedAt), .active(daysRemaining: 10))
    }

    func testMissingOrFalseStartedFlagMeansTrialHasNotStarted() throws {
        for flag: Bool? in [nil, false] {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(flag, forKey: "subscription_trial_started")
            // A timestamp alone must not override the existing started flag.
            defaults.set(startedAt.addingTimeInterval(-day), forKey: "subscription_trial_start_time")
            var status = SubscriptionStatus(defaults: defaults)

            XCTAssertEqual(status.trial(at: startedAt), .notStarted)
            XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))
            XCTAssertTrue(defaults.bool(forKey: "subscription_trial_started"))
            XCTAssertEqual(defaults.object(forKey: "subscription_trial_start_time") as? Date, startedAt)
            XCTAssertEqual(try reloadStatus(domainName: domainName).trial(at: startedAt), .active(daysRemaining: 10))
        }
    }

    func testStartedTrialWithoutValidStartTimeIsExpired() throws {
        for startTime: Any? in [nil, "not a date"] {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(true, forKey: "subscription_trial_started")
            defaults.set(startTime, forKey: "subscription_trial_start_time")
            var status = SubscriptionStatus(defaults: defaults)

            XCTAssertEqual(status.trial(at: startedAt), .expired)
            XCTAssertTrue(status.hasStartedTrial)
            XCTAssertNil(status.startDate)
            XCTAssertFalse(status.startTrialIfNeeded(at: startedAt))
            XCTAssertEqual(
                status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )
            XCTAssertEqual(try reloadStatus(domainName: domainName).trial(at: startedAt), .expired)
        }
    }

    func testExistingSeenPricingFlagDoesNotSuppressExpiration() throws {
        for flag in [true, false] {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(true, forKey: "subscription_trial_started")
            defaults.set(flag, forKey: "subscription_trial_pricing_seen")
            let status = SubscriptionStatus(defaults: defaults)

            XCTAssertEqual(status.trial(at: startedAt), .expired)
            XCTAssertEqual(status.hasSeenTrialPricing, flag)
            XCTAssertFalse(status.hasSeenExpirationPricing)
            XCTAssertEqual(
                status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )
            let reloaded = try reloadStatus(domainName: domainName)
            XCTAssertEqual(reloaded.hasSeenTrialPricing, flag)
            XCTAssertEqual(
                reloaded.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )
        }
    }

    func testTrialUsesTenElapsedDaysAndRoundsRemainingDaysUp() throws {
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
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
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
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
        var status = SubscriptionStatus(defaults: defaults)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        for elapsed in [0, day, 10 * day, 20 * day] {
            XCTAssertFalse(status.startTrialIfNeeded(at: startedAt.addingTimeInterval(elapsed)))
            XCTAssertTrue(status.hasStartedTrial)
            XCTAssertEqual(status.startDate, startedAt)
            XCTAssertTrue(defaults.bool(forKey: "subscription_trial_started"))
            XCTAssertEqual(defaults.object(forKey: "subscription_trial_start_time") as? Date, startedAt)
        }

        var reloaded = try reloadStatus(domainName: domainName)
        let later = startedAt.addingTimeInterval(3 * day)

        XCTAssertTrue(reloaded.hasStartedTrial)
        XCTAssertEqual(reloaded.startDate, startedAt)
        XCTAssertEqual(reloaded.trial(at: later), .active(daysRemaining: 7))
        XCTAssertFalse(reloaded.startTrialIfNeeded(at: later))
        XCTAssertEqual(reloaded.startDate, startedAt)
        XCTAssertEqual(defaults.object(forKey: "subscription_trial_start_time") as? Date, startedAt)
    }

    func testPersistedStartTimeDeterminesRemainingTrialRegardlessOfMetadata() throws {
        let (defaults, domainName) = try makeDefaults()
        defaults.set(true, forKey: "subscription_trial_started")
        defaults.set(startedAt, forKey: "subscription_trial_start_time")
        defaults.set("1.0", forKey: "version_preference")
        var status = SubscriptionStatus(defaults: defaults)
        let later = startedAt.addingTimeInterval(4 * day)

        XCTAssertEqual(status.startDate, startedAt)
        XCTAssertEqual(status.trial(at: later), .active(daysRemaining: 6))
        XCTAssertFalse(status.startTrialIfNeeded(at: later))
        XCTAssertEqual(defaults.object(forKey: "subscription_trial_start_time") as? Date, startedAt)

        defaults.set("2.0", forKey: "version_preference")
        let reloaded = try reloadStatus(domainName: domainName)
        XCTAssertEqual(reloaded.startDate, startedAt)
        XCTAssertEqual(reloaded.trial(at: later), .active(daysRemaining: 6))
    }

    func testAcknowledgingTrialStartedPersistsWithoutAcknowledgingExpiration() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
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
        var status = SubscriptionStatus(defaults: defaults)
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
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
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
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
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
        for hasStartTime in [false, true] {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(true, forKey: "subscription_trial_started")
            if hasStartTime {
                defaults.set(startedAt, forKey: "subscription_trial_start_time")
            }
            var status = SubscriptionStatus(defaults: defaults)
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
        return SubscriptionStatus(defaults: defaults)
    }

}
