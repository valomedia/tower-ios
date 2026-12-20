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

/// Selects services once at app startup, before constructing preference-backed state.
/// Only this composition root knows how to select Debug UI-test support.
@MainActor
struct AppComposition: View {

    private let dependencies: AppDependencies
    @StateObject private var subscriptions: SubscriptionStore

    /// A normal Debug launch and every Release launch use live services.
    init() {
        #if DEBUG
        let dependencies = UITestBackend.isEnabled ? UITestBackend.makeDependencies() : AppDependencies.live
        #else
        let dependencies = AppDependencies.live
        #endif
        self.dependencies = dependencies
        _subscriptions = StateObject(wrappedValue: SubscriptionStore(entitlements: dependencies.entitlements))
    }

    /// Injects services into the entire view hierarchy, including presented sheets.
    var body: some View {
        root
            .environment(\.appDependencies, dependencies)
            .environmentObject(subscriptions)
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if UITestBackend.isEnabled {
            ContentView(callButtonModifier: UITestRequestModifier())
        } else {
            ContentView(callButtonModifier: EmptyModifier())
        }
        #else
        ContentView(callButtonModifier: EmptyModifier())
        #endif
    }
}
