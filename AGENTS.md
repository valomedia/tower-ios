# AGENTS.md – Tower iOS

## Project

- `valomedia/tower-ios` is a SwiftUI iOS app for Tower.
- The project uses CocoaPods.
  Open, build, and test the app through `Tower_iOS.xcworkspace`,
  not the bare `.xcodeproj` after dependencies are installed.

## Commands

- `pod install` - install or refresh CocoaPods dependencies.
- `scripts/lint` - run SwiftLint through the CocoaPods-installed binary.
- `xcodebuild test -workspace Tower_iOS.xcworkspace -scheme Tower_iOS -destination "platform=iOS Simulator,name=<iPhone simulator>,OS=latest" -only-testing:Tower_iOSTests CODE_SIGNING_ALLOWED=NO` - run unit tests on macOS with Xcode.
- `.github/workflows/ios-tests.yml` contains the CI lint,
  build,
  and unit-test jobs,
  including simulator discovery for unit tests.

## Structure

- `Tower_iOS/` - app source, resources, settings bundle, SwiftGen config, and SwiftUI views.
- `Tower_iOS/Controllers/` - API, camera, calling, and environment controllers.
- `Tower_iOS/Models/` - Codable models, errors, generated SwiftGen outputs, and app state types.
- `Tower_iOS/Views/` - SwiftUI views and view helpers.
- `Tower_iOSTests/` - unit tests for models, extensions, and coding helpers.
- `Tower_iOSUITests/` - UI test target.
- `Tower_iOS/Settings.bundle/` - iOS Settings definitions and public defaults.

## Dependency rules

- Keep dependency changes in `Podfile` and `Podfile.lock` together.
- Do not edit or commit `Pods/`;
  it is ignored and recreated by `pod install`.
- `SwiftGen` and `SwiftLint` are provided by CocoaPods.
  If either tool is missing, run `pod install --repo-update`.
- Do not add SwiftLint as an Xcode build phase;
  linting is intentionally kept as a separate command and CI job.

## Generated files

- SwiftGen is configured by `Tower_iOS/swiftgen.yml`
  and executed by `Tower_iOS/swiftgen.sh` during Xcode builds.
- Generated files match `*+Generated.swift`
  and are ignored by Git.
  Do not hand-edit or commit them.
- Update the SwiftGen templates and inputs instead:
  `Tower_iOS/Templates/`, `Tower_iOS/Assets.xcassets/`,
  and `Tower_iOS/Settings.bundle/`.

## Swift and Xcode conventions

- Preserve the existing Swift file style:
  file headers, `// MARK:` sections, explicit access where already used,
  and SwiftUI view code under `Tower_iOS/Views/`.
- Keep user-facing app copy in German unless the surrounding feature is already English.
- Prefer small model and extension tests in `Tower_iOSTests/`
  for logic that can run without launching the app.
- When adding image or color assets,
  update the asset files and their `Contents.json` together.

## Settings and secrets

- `Tower_iOS/Settings.bundle/Root.plist` may contain preference keys
  and public non-secret defaults such as `https://api.tower-assist.de`.
- Do not commit runtime credentials,
  personal test values,
  private endpoints,
  or environment-specific secrets.
- If local testing requires temporary settings or credentials,
  keep them in the installed app's preferences or iOS Settings after installation,
  not in source-controlled files.

## Subscriptions

- Calls must remain available on the free tier;
  pricing offers never gate calling or count minutes.
- Initialize `SubscriptionStatus` before writing version/build preferences in app startup.
  Those persisted keys distinguish legacy installs (expired trial) from fresh installs.
- `SubscriptionStore` owns app-lifetime StoreKit observation.
  Derive paid status only from verified current entitlements,
  not from local trial or pricing-dismissal flags.
- `Tower_iOSTests/Subscriptions.storekit` contains test-only prices and subscription grouping.
  It is bundled only with unit tests and is not the production App Store catalog.
  `SubscriptionStoreTests` activates it explicitly with `SKTestSession`;
  do not enable it in the shared app launch scheme.
- Before release, verify sandbox purchases/restoration for the real catalog,
  introductory-offer eligibility,
  VoiceOver purchase/free-continuation controls,
  and expiry while a call or another sheet is open.
  Confirm calls remain usable after free selection, purchase failure, and pending approval.

## Verification

- For code changes, run the Xcode unit-test command above on macOS when Xcode is available.
- If Xcode is not available,
  at least verify affected files directly and mention that the iOS test suite could not be run.
