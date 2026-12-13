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
CI publishes the same result bundle and test log in the `ui-test-diagnostics` artifact
for seven days,
including when tests fail.

## Installing

In order for the app to function, it needs credentials.

You can supply credentials by choosing one of these two methods:

* Before building and installing, you can put them into Tower_iOS/Settings.bundle/Root.plist
* After building and installing, you can enter them in the iOS settings app in the settings for Tower
