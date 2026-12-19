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

import AVFoundation
import SwiftUI

/// Immutable services shared through SwiftUI's environment and injected into controllers at construction.
struct AppDependencies {

    /// Tower requests, including voucher redemption and signed photo uploads.
    let towerApi: TowerApi
    /// Newsletter subscription and contact submission.
    let newsletterApi: NewsletterApi
    /// Checks current microphone/camera authorization each time login runs.
    let requiresOnboarding: () -> Bool
    /// Subscription ownership loading and transaction observation.
    let entitlements: SubscriptionEntitlements

    /// Production services, also used by previews unless explicitly overridden.
    static let live = AppDependencies(
        towerApi: TowerApi(),
        newsletterApi: NewsletterApi(),
        requiresOnboarding: {
            AVAudioSession.sharedInstance().recordPermission != .granted
                || AVCaptureDevice.authorizationStatus(for: .video) != .authorized
        },
        entitlements: .live
    )
}

private struct AppDependenciesKey: EnvironmentKey {
    static let defaultValue = AppDependencies.live
}

extension EnvironmentValues {

    /// The services selected by the app's composition root.
    var appDependencies: AppDependencies {
        get { self[AppDependenciesKey.self] }
        set { self[AppDependenciesKey.self] = newValue }
    }
}
