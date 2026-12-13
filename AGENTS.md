# AGENTS.md – Tower iOS

## Project

- `valomedia/tower-ios` is a SwiftUI iOS app for Tower.
- The project uses CocoaPods.
  Open, build, and test the app through `Tower_iOS.xcworkspace`,
  not the bare `.xcodeproj` after dependencies are installed.

## Commands

- `pod install` - install or refresh CocoaPods dependencies.
- `scripts/lint` - run SwiftLint through the CocoaPods-installed binary.
- `scripts/test` - run unit tests on an iPhone simulator;
  set `SIMULATOR_ID` to choose the simulator.
- `TEST_TARGET=Tower_iOSUITests scripts/test -resultBundlePath /tmp/TowerUITests.xcresult` -
  run mocked-backend UI tests and retain screenshots in the result bundle.
- `.github/workflows/ios-tests.yml` contains the CI lint,
  build,
  unit-test,
  and UI-test jobs.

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

## UI tests

- Configure every UI-test launch with `XCUIApplication.useMockBackend`.
  `APITransport.swift` installs Debug-only in-app HTTP fixtures;
  a protocol registered in the UI-test runner cannot intercept the separate app process.
- Use `APITransport.session` for application-owned HTTP requests,
  including newsletter requests and uploads,
  so unexpected requests cannot escape to a live backend during UI tests.
- Test launches reset app preferences unless explicitly preserving them for a relaunch check.
  Use a dedicated simulator.
  Permission prompts and StoreKit entitlements are bypassed in these scenarios;
  real calling and purchase tests need separate fixtures.
- Wait for meaningful UI state before attaching named screenshots with `.keepAlways`.
  CI retains them inside `TowerUITests.xcresult` in `ui-test-diagnostics`.

## Verification

- For code changes, run `scripts/test` on macOS when Xcode is available.
- If Xcode is not available,
  at least verify affected files directly and mention that the iOS test suite could not be run.
