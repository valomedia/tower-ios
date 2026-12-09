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
        let later = try date(daysAfterStart: 20)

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
            defaults.set(try date(daysAfterStart: -1), forKey: "subscription_trial_start_time")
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
            XCTAssertEqual(status.hasAcknowledgedTrialStart, flag)
            XCTAssertFalse(status.hasChosenSubscriptionTier)
            XCTAssertEqual(
                status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )
            let reloaded = try reloadStatus(domainName: domainName)
            XCTAssertEqual(reloaded.hasAcknowledgedTrialStart, flag)
            XCTAssertEqual(
                reloaded.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )
        }
    }

    func testTrialUsesTenCalendarDaysAndRoundsRemainingDaysUp() throws {
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        let cases: [(days: Int, seconds: TimeInterval, expected: SubscriptionStatus.Trial)] = [
            (0, 0, .active(daysRemaining: 10)),
            (0, 1, .active(daysRemaining: 10)),
            (1, -1, .active(daysRemaining: 10)),
            (1, 0, .active(daysRemaining: 9)),
            (1, 1, .active(daysRemaining: 9)),
            (9, -1, .active(daysRemaining: 2)),
            (9, 0, .active(daysRemaining: 1)),
            (10, -0.5, .active(daysRemaining: 1)),
            (10, 0, .expired),
            (10, 0.5, .expired),
            (20, 0, .expired),
        ]

        for entry in cases {
            let now = try date(daysAfterStart: entry.days).addingTimeInterval(entry.seconds)
            XCTAssertEqual(status.trial(at: now), entry.expected, "Days: \(entry.days), seconds: \(entry.seconds)")
        }
    }

    func testTrialSpansSpringDaylightSavingTransition() throws {
        try assertTrialAcrossDaylightSaving(month: 3, day: 25, elapsedHours: 239)
    }

    func testTrialSpansAutumnDaylightSavingTransition() throws {
        try assertTrialAcrossDaylightSaving(month: 10, day: 21, elapsedHours: 241)
    }

    func testClockBeforeStartClampsRemainingDaysToTen() throws {
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        for days in [-1, -30] {
            let earlier = try date(daysAfterStart: days)
            XCTAssertEqual(status.trial(at: earlier), .active(daysRemaining: 10))
            XCTAssertFalse(status.startTrialIfNeeded(at: earlier))
            XCTAssertEqual(status.startDate, startedAt)
        }
    }

    func testStartingTrialIsIdempotentAndPersistsAcrossRelaunch() throws {
        let (defaults, domainName) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        for days in [0, 1, 10, 20] {
            XCTAssertFalse(status.startTrialIfNeeded(at: try date(daysAfterStart: days)))
            XCTAssertTrue(status.hasStartedTrial)
            XCTAssertEqual(status.startDate, startedAt)
            XCTAssertTrue(defaults.bool(forKey: "subscription_trial_started"))
            XCTAssertEqual(defaults.object(forKey: "subscription_trial_start_time") as? Date, startedAt)
        }

        var reloaded = try reloadStatus(domainName: domainName)
        let later = try date(daysAfterStart: 3)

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
        let later = try date(daysAfterStart: 4)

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

        XCTAssertTrue(status.hasAcknowledgedTrialStart)
        XCTAssertFalse(status.hasChosenSubscriptionTier)
        XCTAssertTrue(defaults.bool(forKey: "subscription_trial_pricing_seen"))
        XCTAssertFalse(defaults.bool(forKey: "subscription_expiration_pricing_seen"))
        XCTAssertNil(status.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true))
        let reloaded = try reloadStatus(domainName: domainName)
        XCTAssertTrue(reloaded.hasAcknowledgedTrialStart)
        XCTAssertFalse(reloaded.hasChosenSubscriptionTier)
        XCTAssertNil(reloaded.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true))
        XCTAssertEqual(
            reloaded.pricingPrompt(
                at: try date(daysAfterStart: 10),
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

        XCTAssertFalse(status.hasAcknowledgedTrialStart)
        XCTAssertTrue(status.hasChosenSubscriptionTier)
        XCTAssertFalse(defaults.bool(forKey: "subscription_trial_pricing_seen"))
        XCTAssertTrue(defaults.bool(forKey: "subscription_expiration_pricing_seen"))
        let reloaded = try reloadStatus(domainName: domainName)
        XCTAssertFalse(reloaded.hasAcknowledgedTrialStart)
        XCTAssertTrue(reloaded.hasChosenSubscriptionTier)
        XCTAssertEqual(
            reloaded.pricingPrompt(at: startedAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
            .trialStarted
        )
        XCTAssertNil(reloaded.pricingPrompt(
            at: try date(daysAfterStart: 10),
            hasPaidSubscription: false,
            hasLoadedEntitlements: true
        ))
    }

    func testFirstCallShowsTrialStartWithoutStoreKitAndLaterCallsDoNotRepeatIt() throws {
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))

        for hasPaidSubscription in [false, true] {
            for hasLoadedEntitlements in [false, true] {
                XCTAssertEqual(status.pricingPrompt(
                    at: startedAt,
                    hasPaidSubscription: hasPaidSubscription,
                    hasLoadedEntitlements: hasLoadedEntitlements
                ), .trialStarted)
            }
        }
        status.acknowledge(.trialStarted)
        let nextCall = try date(daysAfterStart: 1)
        XCTAssertFalse(status.startTrialIfNeeded(at: nextCall))
        XCTAssertEqual(status.startDate, startedAt)
        XCTAssertNil(status.pricingPrompt(at: nextCall, hasPaidSubscription: false, hasLoadedEntitlements: false))
    }

    func testPaidSubscriptionSuppressesTrialEndedOffer() throws {
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))
        let now = try date(daysAfterStart: 10)

        XCTAssertNil(status.pricingPrompt(at: now, hasPaidSubscription: true, hasLoadedEntitlements: true))
        XCTAssertEqual(
            status.pricingPrompt(at: now, hasPaidSubscription: false, hasLoadedEntitlements: true),
            .trialExpired
        )
        XCTAssertFalse(status.hasChosenSubscriptionTier)
    }

    func testUnhydratedEntitlementsSuppressTrialEndedOffer() throws {
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
        XCTAssertTrue(status.startTrialIfNeeded(at: startedAt))
        let now = try date(daysAfterStart: 10)

        for hasPaidSubscription in [false, true] {
            XCTAssertNil(status.pricingPrompt(
                at: now,
                hasPaidSubscription: hasPaidSubscription,
                hasLoadedEntitlements: false
            ))
        }
        XCTAssertEqual(
            status.pricingPrompt(at: now, hasPaidSubscription: false, hasLoadedEntitlements: true),
            .trialExpired
        )
        XCTAssertFalse(status.hasChosenSubscriptionTier)
    }

    func testExpirationAcknowledgementSurvivesRelaunch() throws {
        for hasStartTime in [false, true] {
            let (defaults, domainName) = try makeDefaults()
            defaults.set(true, forKey: "subscription_trial_started")
            if hasStartTime {
                defaults.set(startedAt, forKey: "subscription_trial_start_time")
            }
            var status = SubscriptionStatus(defaults: defaults)
            let expiredAt = try date(daysAfterStart: 10)
            XCTAssertEqual(
                status.pricingPrompt(at: expiredAt, hasPaidSubscription: false, hasLoadedEntitlements: true),
                .trialExpired
            )

            status.acknowledge(.trialExpired)

            XCTAssertNil(status.pricingPrompt(at: expiredAt, hasPaidSubscription: false, hasLoadedEntitlements: true))
            let reloaded = try reloadStatus(domainName: domainName)
            XCTAssertEqual(reloaded.trial(at: expiredAt), .expired)
            XCTAssertTrue(reloaded.hasChosenSubscriptionTier)
            XCTAssertNil(reloaded.pricingPrompt(
                at: try date(daysAfterStart: 11),
                hasPaidSubscription: false,
                hasLoadedEntitlements: true
            ))
        }
    }

    private func date(daysAfterStart days: Int) throws -> Date {
        try XCTUnwrap(Calendar.current.date(byAdding: .day, value: days, to: startedAt))
    }

    private func assertTrialAcrossDaylightSaving(month: Int, day: Int, elapsedHours: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12)))
        let expiration = try XCTUnwrap(calendar.date(byAdding: .day, value: 10, to: start))
        XCTAssertEqual(calendar.dateComponents([.hour], from: start, to: expiration).hour, elapsedHours)
        let (defaults, _) = try makeDefaults()
        var status = SubscriptionStatus(defaults: defaults)
        XCTAssertTrue(status.startTrialIfNeeded(at: start))

        for days in 0..<10 {
            let anniversary = try XCTUnwrap(calendar.date(byAdding: .day, value: days, to: start))
            XCTAssertEqual(status.trial(at: anniversary, calendar: calendar), .active(daysRemaining: 10 - days))
            XCTAssertEqual(
                status.trial(at: anniversary.addingTimeInterval(1), calendar: calendar),
                .active(daysRemaining: 10 - days)
            )
            XCTAssertEqual(
                status.trial(at: anniversary.addingTimeInterval(-1), calendar: calendar),
                .active(daysRemaining: min(10, 11 - days))
            )
        }
        XCTAssertEqual(
            status.trial(at: expiration.addingTimeInterval(-0.5), calendar: calendar),
            .active(daysRemaining: 1)
        )
        XCTAssertEqual(status.trial(at: expiration, calendar: calendar), .expired)
        XCTAssertEqual(status.trial(at: expiration.addingTimeInterval(0.5), calendar: calendar), .expired)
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
