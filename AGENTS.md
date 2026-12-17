# AGENTS.md – Tower iOS

## Commands

- `pod install` - install or refresh CocoaPods dependencies.
- `scripts/lint` - run SwiftLint through the CocoaPods-installed binary.

## Testing

- `scripts/test` - run unit tests on an iPhone simulator;
  set `SIMULATOR_ID` to choose the simulator.
- `TEST_TARGET=Tower_iOSUITests scripts/test -resultBundlePath /tmp/TowerUITests.xcresult` -
  run mocked-backend UI tests and retain reviewer screenshots.
- Configure UI-test launches with `XCUIApplication.useMockBackend`.
  Preferences reset by default; use a dedicated simulator.
  The Debug-only fixtures run inside the app process,
  bypassing permission prompts and StoreKit entitlements.
- Route application-owned HTTP requests through `APITransport.session`
  so UI-test requests cannot escape to live services.
  Unexpected requests fail immediately.

## Structure

- `Tower_iOS/` - app source, resources, settings bundle, SwiftGen config, and SwiftUI views.
- `Tower_iOS/Controllers/` - API, camera, calling, and environment controllers.
- `Tower_iOS/Models/` - Codable models, errors, generated SwiftGen outputs, and app state types.
- `Tower_iOS/Views/` - SwiftUI views and view helpers.
- `Tower_iOSTests/` - unit tests for models, extensions, and coding helpers.
- `Tower_iOSUITests/` - UI test target.
- `Tower_iOS/Settings.bundle/` - iOS Settings definitions and public defaults.

## Working rules

- Generated files match `*+Generated.swift`
  and are ignored by Git.
  Do not hand-edit or commit them.
- Update the SwiftGen templates and inputs instead:
  `Tower_iOS/Templates/`, `Tower_iOS/Assets.xcassets/`,
  and `Tower_iOS/Settings.bundle/`.
