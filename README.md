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

## Languages

The app supports German and English through `Tower_iOS/{de,en}.lproj/Localizable.strings`,
`InfoPlist.strings`, and the Settings bundle's `Root.strings`.
German text in SwiftUI literals and `NSLocalizedString` is the lookup key;
add the same key to both `Localizable.strings` files when adding UI copy.
Run `scripts/check-localizations` to check table coverage and format placeholders.
On macOS, run `scripts/test` to check localization coverage and execute the unit tests in English;
CI runs the same script, so localization failures stop the test job.
English string assertions fail if the app is not using English.
The API supplies its opening-hours description in German.
Both the German and English apps show that description unchanged,
while the surrounding UI is translated.
The local StoreKit test configuration has German and English product copy.
Production StoreKit product names and descriptions are supplied by App Store Connect;
add and verify English localizations there for Mini, Basic, and Power separately.

## Installing

In order for the app to function, it needs credentials.

You can supply credentials by choosing one of these two methods:

* Before building and installing, you can put them into Tower_iOS/Settings.bundle/Root.plist
* After building and installing, you can enter them in the iOS settings app in the settings for Tower
