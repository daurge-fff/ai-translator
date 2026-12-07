# Slowglot — Apple client

SwiftUI, one project, two destinations: iOS 26 and macOS 26. No Flutter, no
method channels, no bridging layer.

```
apple/
├── project.yml              XcodeGen spec — the project file is generated, not edited
├── Slowglot.xcodeproj       generated: `xcodegen generate`
├── Slowglot/                app target
├── SlowglotKit/             Swift package: models, API, keychain, SwiftData
│   ├── Package.swift
│   ├── Sources/SlowglotKit
│   └── Tests/SlowglotKitTests
├── SlowglotTests/           app-level tests (preferences, handoff, colour)
├── tool/                    icon generator, window screenshot helpers
└── shots/                   screenshots from the device and the Mac
```

## Build and run

```bash
cd apple
xcodegen generate
xcodebuild -project Slowglot.xcodeproj -scheme Slowglot -destination 'platform=macOS' build
```

Device, without uninstalling (uninstalling drops the trust prompt):

```bash
xcodebuild -project Slowglot.xcodeproj -scheme Slowglot \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates build
xcrun devicectl device install app --device <UDID> \
  "$(find ~/Library/Developer/Xcode/DerivedData -name 'Slowglot.app' -path '*Debug-iphoneos*' | head -1)"
xcrun devicectl device process launch --device <UDID> top.clearn.slowglot
```

`CURRENT_PROJECT_VERSION` in `project.yml` is the build number. Raise it per
install so Profile → About identifies the build on the phone.

## Layout rules

These are enforced by review, not by a linter, and they are the reason the app
reads as native:

- Tabs and navigation: `TabView` + `NavigationStack` only. No custom bars.
  `.tabViewStyle(.sidebarAdaptable)` on macOS; the plain style on iPhone, where
  the floating glass bar is what the platform shows.
- Lists: `List` with `.insetGrouped` (`slowglotListChrome()` picks `.inset` on
  macOS, where inset-grouped does not exist). Never `ScrollView` + `LazyVStack`
  for anything with rows, separators or swipe actions.
- Every row icon is an SF Symbol in a tinted rounded square, like Settings.
- Type is always a text style (`.title`, `.body`, `.subheadline`). Dynamic Type
  has to work, so no fixed point sizes on text.
- Colour comes from `.primary` / `.secondary` / `.tertiary` and the tint. No hex
  in views; the accent is a `Color` the user picks.
- Blur and glass are the system's: `.regularMaterial`, `.glassProminent`,
  `.presentationDetents`. Nothing paints its own blur.
- Empty states are `ContentUnavailableView`, including `.search(text:)`.
- Sheets use `.presentationDetents([.medium, .large])`; on iOS 26 they float as
  glass without extra work.
- No `frame(height:)` on controls. If a control needs a size, the system style is
  wrong.

## SlowglotKit

| File | What it owns |
|------|--------------|
| `Models.swift` | Wire types: `TranslationResult`, `BanStatus`, `AppNotification`, `Incident`, `Ban`, `TranslateRequest` |
| `APIClient.swift` | `URLSession` + async/await, one actor. Adds `x-device-id` and the bearer token, maps status codes to `APIError`, renews a token once on 401 and replays |
| `APIError.swift` | The failures the UI reasons about: `unauthorized`, `banned`, `server`, `transport`, `decoding` |
| `AuthSession.swift` | Google restore, sign-in, silent renewal, sign-out. Owns the SDK so the app never imports it |
| `Keychain.swift` | `kSecClassGenericPassword`. `clearSession()` keeps `device.id` |
| `Store.swift` | SwiftData: `TranslationRecord`, `ContextTemplate` |
| `Language.swift` | The 119 languages, with lookup by code, English name or native name |

`APIClient.unauthenticated` renewal: a 401 calls the handler the app installed
(`AuthSession.renewedToken`), which asks the Google SDK for a fresh ID token and
replays the request. The user sees nothing.

## Debug helpers

Launch arguments, compiled out of release builds (`DemoFlags.swift`):

| Flag | Effect |
|------|--------|
| `-demoSession` | Signed in with a fixed profile, no Google |
| `-seedSamples` | Fills an empty store with a week of realistic history and two situations |
| `-tab profile\|history\|contexts\|translate` | Opens that tab |
| `-appearance light\|dark\|system` | Forces the theme |
| `-interface ru\|en` | Forces the interface language |
| `-accent orange` | Forces the accent preset |

Through `devicectl`, put `--` before the flags:

```bash
xcrun devicectl device process launch --device <UDID> top.clearn.slowglot \
  -- -demoSession -seedSamples -tab profile
```

## Tests

```bash
cd apple/SlowglotKit && swift test          # 21 tests: wire format, store, keychain, languages
cd apple && xcodebuild -project Slowglot.xcodeproj -scheme Slowglot \
  -destination 'platform=macOS' test        # 8 app tests: preferences, handoff, colour
```

The API tests run against a stubbed `URLProtocol`, so they pin the JSON the Rust
server actually sends without touching the network.

## Sign-in

The only third-party dependency is `GoogleSignIn-iOS` 10.1.0, and it is linked
into `SlowglotKit`, not the app. The redirect scheme lives in `Info.plist`; the
client identifiers are the two constants in `AuthSession.Google`.

The backend validates `aud` against the **web** client id, so the iOS client id
is used for the redirect and the web id is passed as `serverClientID`.
