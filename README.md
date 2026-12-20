# Tower iOS

iOS app for Tower.

## Build dependencies

To build this App, you will need to have [cocoapods](https://cocoapods.org) installed in your PATH.

## Building

Before you can build the app,
you need to install the runtime dependencies using `$ pod install`.
Once dependencies are installed,
you can build the project like normal.

## Linting

Run `$ scripts/lint` from the repository root
to execute SwiftLint through the CocoaPods-installed binary.

## Tests

On macOS with Xcode and CocoaPods dependencies installed,
run `scripts/test` for unit tests.
Run the instrumented UI suite with:

```sh
TEST_TARGET=Tower_iOSUITests scripts/test -resultBundlePath /tmp/TowerUITests.xcresult
```

Set `SIMULATOR_ID` to select a different iPhone simulator.
The script uses the workspace's Debug configuration.
You can also run the `Tower_iOSUITests` target from Xcode.

The UI suite covers signup and profile persistence,
closed-service opening hours,
backend failure and retry,
and the required-update screen.
Each scenario resets the app's preferences and uses synthetic data.
Use a dedicated test simulator;
these launches erase any manually configured app settings.
A Debug-only `URLProtocol` supplies HTTP responses inside the app process,
including the signup contact request.
Unexpected requests fail immediately instead of contacting a real service.
OS permission prompts and StoreKit entitlement lookups are bypassed for these scenarios;
purchases and connected Azure calls are not covered.
Normal launches and Release builds keep the normal backend and permission behavior.

Screenshots at named checkpoints are retained even when tests pass.
Open `/tmp/TowerUITests.xcresult` in Xcode,
select a UI test in the test report,
and inspect its activity attachments.
To export PNGs locally:

```sh
mkdir -p /tmp/TowerScreenshots
xcrun xcresulttool export attachments \
  --path /tmp/TowerUITests.xcresult \
  --output-path /tmp/TowerScreenshots | tee /tmp/TowerScreenshots/export.log
python3 scripts/rename-xcresult-attachments.py /tmp/TowerScreenshots
```

CI uses the shared iOS workflow to publish the exported PNGs
in the `instrumented-test-screenshots` artifact,
with readable scenario/checkpoint names.
The `instrumented-test-results` artifact retains the result bundle for diagnostics,
including when tests fail.

### Dependency architecture

`AppComposition` is the composition root:
it selects services once at startup,
then owns the `SubscriptionStore` with SwiftUI's `@StateObject`.
`AppDependencies` supplies immutable clients and narrow operations through a custom
[`Environment`](https://developer.apple.com/documentation/swiftui/environment) value.
Views read `@Environment(\.appDependencies)`;
controllers and view models receive their dependencies through initializers.
This uses SwiftUI's built-in dependency injection rather than a DI framework or mutable global transport.

`TowerApi` and `NewsletterApi` share an injected `APITransport`.
The live endpoint is resolved on every request so changes in Settings remain effective.
The permission check and `SubscriptionEntitlements` provide separate seams
for onboarding and StoreKit ownership;
they are not responsibilities of the HTTP mock.

All fixtures, launch flags, preference seeding, HTTP interception,
and the observable screenshot-test request modifier live in
`Tower_iOS/DebugSupport/UITestBackend.swift`, compiled only in Debug.
Only `AppComposition` selects that support;
application screens and controllers have no test-mode branches.
Preferences are reset before constructing any preference-backed state.
The fixture clients use `tower-ui-tests.example.com` for both Tower and contact routes,
and their session intercepts **every** host,
including signed upload URLs, without network fallback.
The same injected Tower client also handles voucher redemption;
unsupported fixture routes fail rather than using a live client.

When adding a request, use the client from `AppDependencies` and its injected session.
When adding a scenario, extend `DebugSupport` instead of adding launch-flag checks to a screen.
Keep ordinary accessibility identifiers on the production views;
the request-count accessibility value is an injected Debug-only modifier.
CI builds both Debug and Release to check this boundary,
and unit tests cover transport routing and entitlement injection.

## Installing

In order for the app to function, it needs credentials.

You can supply credentials by choosing one of these two methods:

* Before building and installing, you can put them into Tower_iOS/Settings.bundle/Root.plist
* After building and installing, you can enter them in the iOS settings app in the settings for Tower
