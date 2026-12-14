# AGENTS.md – Tower iOS

## Commands

- `pod install` - install or refresh CocoaPods dependencies.
- `scripts/lint` - run SwiftLint through the CocoaPods-installed binary.

## Testing

- `scripts/test` - run unit tests on an iPhone simulator;
  set `SIMULATOR_ID` to choose the simulator.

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
