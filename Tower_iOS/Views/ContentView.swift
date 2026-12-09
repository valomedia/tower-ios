//
// Copyright (c) 2023-2026 valo.media GmbH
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
import SwiftUI
import AVFoundation


// MARK: ContentView

struct ContentView: View {

    // MARK: - Properties

    var body: some View {
        TabView(selection: $selectedTab) {
            VStack {
                Spacer()
                Image(uiImage: Asset.Assets.logo.image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding()
                    .accessibility(hidden: true)
                Text(
                    UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory
                        ? "Verbinden…"
                        : "Verbindung wird hergestellt…")
                    .opacity(isConnected ? 0 : 1)
                    .accessibilityHidden(isConnected)
                Button {
                    isPresentingCallSheet = true
                } label: {
                    Label("Jetzt anrufen", systemImage: "phone.fill")
                }
                    .buttonStyle(.darkModeAwareProminent)
                    .disabled(!isConnected)
                    .accessibilityHidden(!isConnected)
                    .padding()
                Spacer()
            }
                .padding()
                .tag(Tab.home)
                .tabItem {
                    Label("Start", systemImage: "house")
                }

            NavigationView {
                ProfileEditView()
            }
                .navigationViewStyle(.stack)
                .tag(Tab.profile)
                .tabItem {
                    Label("Profil", systemImage: "person.crop.circle")
                }

            NavigationView {
                ContactView()
            }
                .navigationViewStyle(.stack)
                .tag(Tab.contact)
                .tabItem {
                    Label("Kontakt", systemImage: "envelope")
                }

            NavigationView {
                WhatsNewView()
            }
                .navigationViewStyle(.stack)
                .tag(Tab.whatsNew)
                .tabItem {
                    Label("Neuigkeiten", systemImage: "sparkles")
                }
        }
            .sheet(item: $env.errorWrapper, onDismiss: login) { errorWrapper in
                ErrorView(errorWrapper: errorWrapper)
            }
            .sheet(isPresented: $isPresentingCallSheet, onDismiss: presentPricingIfNeeded) {
                CallSheet(onCallEnd: subscriptions.startTrialAfterCall)
                    .interactiveDismissDisabled()
            }
            .sheet(isPresented: $isPresentingPricingSheet, onDismiss: acknowledgePricing) {
                PricingSheet(prompt: presentedPricingPrompt)
            }
            .sheet(isPresented: $isPresentingOnboardingSheet, onDismiss: login) {
                OnboardingSheet().interactiveDismissDisabled()
            }
            .sheet(isPresented: $isPresentingSignupSheet, onDismiss: login) {
                SignupSheet().interactiveDismissDisabled()
            }
            .sheet(isPresented: $isPresentingOpeningHours, onDismiss: presentPricingIfNeeded) {
                OpeningHoursSheet(openingHours)
            }
            .sheet(isPresented: $isPresentingUpdatePrompt, onDismiss: login) {
                UpdatePrompt().interactiveDismissDisabled()
            }
            .onChange(of: subscriptions.pricingPrompt) { _ in presentPricingIfNeeded() }
            .task(id: phase) {
                guard phase == .active else { return }
                login()
                // Refresh local entitlements and trial days while open, as well as on foreground.
                while !Task.isCancelled {
                    await subscriptions.refresh()
                    presentPricingIfNeeded()
                    do { try await Task.sleep(for: .seconds(60)) }
                    catch { return }
                }
            }
            .environmentObject(env)
    }

    @StateObject private var env = TowerEnvironment()

    @EnvironmentObject private var subscriptions: SubscriptionStore

    @State private var isLoggingIn = false

    @State private var loginDeferredByPricing = false

    @State private var isPresentingCallSheet = false

    @State private var isPresentingSignupSheet = false

    @State private var isPresentingOnboardingSheet = false

    @State private var isConnected = false

    @State private var isPresentingOpeningHours = false

    @State private var isPresentingPricingSheet = false

    @State private var presentedPricingPrompt: SubscriptionStatus.PricingPrompt = .trialStarted

    @State private var openingHours: String = ""

    @State private var isPresentingUpdatePrompt = false

    @State private var selectedTab: Tab = .home

    @Environment(\.scenePhase)
    private var phase

    // MARK: - Types

    private enum Tab {
        case home, profile, contact, whatsNew
    }

    // MARK: - Methods

    private var isPresentingModal: Bool {
        isPresentingCallSheet || isPresentingSignupSheet || isPresentingOnboardingSheet
            || isPresentingPricingSheet || isPresentingUpdatePrompt || isPresentingOpeningHours
            || env.errorWrapper != nil
    }

    private func presentPricingIfNeeded() {
        guard phase == .active, !isLoggingIn, !isPresentingModal, !subscriptions.isProcessingPurchase,
              let prompt = subscriptions.pricingPrompt else { return }
        presentedPricingPrompt = prompt
        isPresentingPricingSheet = true
    }

    private func acknowledgePricing() {
        subscriptions.acknowledge(presentedPricingPrompt)
        // The welcome sheet may have updated to the expired offer while it was open.
        if subscriptions.trial == .expired { subscriptions.acknowledge(.trialExpired) }
        // Resume only a startup/foreground request that pricing actually interrupted.
        if loginDeferredByPricing { login() }
    }

    private func login() {
        Task { @MainActor in
            guard !isLoggingIn else { return }
            guard !isPresentingModal else {
                if isPresentingPricingSheet { loginDeferredByPricing = true }
                return
            }
            loginDeferredByPricing = false
            isLoggingIn = true
            defer {
                isLoggingIn = false
                presentPricingIfNeeded()
            }
            isConnected = false
            isPresentingOpeningHours = false

            do {
                // First make sure we can talk to the server.
                let indexResponse = try await TowerApi.index()
                guard !isPresentingModal else { return }

                // We can talk to the server, check whether the user needs to update before making a call.
                let apiMajorVersion = indexResponse.apiVersion.split(separator: ".").first.flatMap { Int($0) }
                let appMajorVersion = Settings.versionPreference.split(separator: ".").first.flatMap { Int($0) }
                isPresentingUpdatePrompt = apiMajorVersion ?? Int.max > appMajorVersion ?? 0
                guard !isPresentingUpdatePrompt else { return }

                // If we don't have an anonymous account yet, create one, so it has time to propagate.
                if UUID(uuidString: Settings.userIdPreference) == nil {
                    Settings.userIdPreference = (try await TowerApi.registerUser()).userId.uuidString
                }
                guard !isPresentingModal else { return }
                isConnected = true

                // If we don't have permissions prompt the user for permissions (and welcome them if they are new).
                isPresentingOnboardingSheet
                    = AVAudioSession.sharedInstance().recordPermission != .granted
                    || AVCaptureDevice.authorizationStatus(for: .video) != .authorized

                guard !isPresentingOnboardingSheet else { return }

                // If we don't know the name or e-mail of the user prompt them to sign up (first name and e-mail are
                // only required fields).
                isPresentingSignupSheet = Settings.firstNamePreference.isEmpty || Settings.emailPreference.isEmpty

                // If the user is just signing up, mark the current WhatsNewEntry as seen (it makes no sense to show
                // these on the very first use.
                if isPresentingSignupSheet {
                    WhatsNewEntry.markAsSeen()
                }

                guard !isPresentingSignupSheet else { return }

                // Show What's New tab once per version if there are new entries.
                if WhatsNewEntry.isUnread {
                    selectedTab = .whatsNew
                }

                // We have everything we need to make a call, check to see if the service is actually open.
                openingHours = indexResponse.openingHours.description
                isPresentingOpeningHours = indexResponse.openingHours.status == .closed
                guard !isPresentingOpeningHours else { return }
            }
            catch {
                Task { @MainActor in
                    env.errorWrapper = ErrorWrapper(
                        error: error,
                        guidance: """
                            Bitte überprüfe, ob du mit dem Internet verbunden bist. Wenn das Problem nicht an deiner \
                            Internetverbindung liegt, gibt es möglicherweise ein vorrübergehendes Problem mit dem \
                            Fernassistenz-Service. In diesem Fall versuche es bitte später noch einmal.
                            """)
                }
            }
        }
    }

}

// MARK: ContentView_Previews

class ContentView_Previews: PreviewProvider {

    // MARK: - Static properties

    static var previews: some View {
        ContentView()
            .environmentObject(SubscriptionStore())
    }

}
