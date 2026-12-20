# Slowglot — Apple client

SwiftUI, one project, two destinations: iOS 26 and macOS 26. No Flutter, no
method channels, no bridging layer.

```
apple/
├── project.yml              XcodeGen spec — the project file is generated, not edited
├── Slowglot.xcodeproj       generated: `xcodegen generate`
├── Slowglot/                app target
├── SlowglotShare/           share extension: “Translate” in the share sheet
├── SlowglotWidgets/         WidgetKit extension: dictation Live Activity
├── Shared/                  types compiled into the app and the widget
├── SlowglotKit/             Swift package: models, API, keychain, SwiftData
│   ├── Package.swift
│   ├── Sources/SlowglotKit
│   └── Tests/SlowglotKitTests
├── SlowglotTests/           app-level tests (state, preferences, dictation math)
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
  The iPhone tab bar is the plain system one; the Mac window uses
  `.sidebarAdaptable`. The 1.0 iOS target is iPhone-only (`TARGETED_DEVICE_FAMILY`
  is `1`), so iPad runs the compatibility layout rather than half-tested split
  views.
- Lists: `List` with `.insetGrouped` (`slowglotListChrome()` picks `.inset` on
  macOS, where inset-grouped does not exist). Never `ScrollView` + `LazyVStack`
  for anything with rows, separators or swipe actions.
- Every row icon is an SF Symbol in a tinted rounded square, like Settings.
- Type is always a text style (`.title`, `.body`, `.subheadline`). Dynamic Type
  has to work, so no fixed point sizes on text.
- Colour comes from `.primary` / `.secondary` / `.tertiary` and the tint. No hex
  in views; the accent is a `Color` the user picks.
- Blur and glass are the system's: `.buttonStyle(.glass)` for icon and text
  actions, `.buttonStyle(.glassProminent)` for the one primary action, and
  `.glassEffect(.regular.interactive(), in: .circle)` for the microphone, which
  owns a drag gesture and cannot be a plain `Button`. Never paint a capsule,
  circle or fill behind a control by hand.
- The composer is a vertical `TextField` with `.textFieldStyle(.plain)`, not a
  `UIViewRepresentable`. It grows with its own text, so a wrapped paragraph
  cannot run under the action row and the top inset is the same for one line or
  five. `lineLimit(1...12)` bounds it; beyond that the field scrolls internally.
- Glass control labels use `.primary` and `.tint(.primary)`: white on dark,
  black on light. The accent belongs to the brand surfaces, not to a button's
  text, and a secondary label inside glass is too faint on a phone.
- The language pair is three glass buttons — from, swap, to — not one material
  bar with invisible halves. Keep their heights aligned; the two-language
  capsule is naturally taller because it carries the From/To caption.
- Empty states are `ContentUnavailableView`, including `.search(text:)`.
- Sheets use `.presentationDetents([.medium, .large])`; on iOS 26 they float as
  glass without extra work.
- No `frame(height:)` on controls. If a control needs a size, the system style is
  wrong. Every icon button still gets a 44-point minimum hit target, even when
  the glyph itself is smaller; on a phone that is the difference between a
  control and a decoration.
- Language labels use `displayName` / `nativeDisplayName`, not the raw stored
  name. The canonical variant of a language leads its group and drops the
  region from the label — "Portuguese" with the Portuguese flag, then
  "Portuguese (Angola)", "Portuguese (Brazil)"; the same for English. The raw
  `name` stays unchanged so history labels written by older builds still
  resolve.

## SlowglotKit

| File | What it owns |
|------|--------------|
| `Models.swift` | Wire types: `TranslationResult`, `BanStatus`, `AppNotification`, `Incident`, `Ban`, `TranslateRequest` |
| `APIClient.swift` | `URLSession` + async/await, one actor. Adds `x-device-id` and the bearer token, maps status codes to `APIError`, renews a token once on 401 and replays |
| `APIError.swift` | The failures the UI reasons about: `unauthorized`, `banned`, `server`, `transport`, `decoding` |
| `AuthSession.swift` | Google restore, sign-in, silent renewal, sign-out. Owns the SDK so the app never imports it |
| `Keychain.swift` | `kSecClassGenericPassword`. `clearSession()` keeps `device.id` |
| `Store.swift` | SwiftData: `TranslationRecord`, `ContextTemplate` |
| `Language.swift` | 218 languages plus Auto, with lookup by code, English name or native name; canonical variants lead their group |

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
| `-dictationDemo` | Shows the recording bar with synthetic levels |
| `-dictationStart` | Opens the microphone a second after launch, for testing the audio path |

Through `devicectl`, put `--` before the flags:

```bash
xcrun devicectl device process launch --device <UDID> top.clearn.slowglot \
  -- -demoSession -seedSamples -tab profile
```

## Tests

```bash
cd apple/SlowglotKit && swift test          # 27 tests: wire format, store, keychain, languages, notifications
cd apple && xcodebuild -project Slowglot.xcodeproj -scheme Slowglot \
  -destination 'platform=macOS' test        # 25 tests: app state, preferences, dictation math
```

The API tests run against a stubbed `URLProtocol`, so they pin the JSON the Rust
server actually sends without touching the network.

## Sign-in

The only third-party dependency is `GoogleSignIn-iOS` 10.1.0, and it is linked
into `SlowglotKit`, not the app. The redirect scheme lives in `Info.plist`; the
client identifiers are the two constants in `AuthSession.Google`.

The backend validates `aud` against the **web** client id, so the iOS client id
is used for the redirect and the web id is passed as `serverClientID`.

### When the token cannot be renewed

`APIClient` renews once on a 401 and replays the request. If the Google session
is gone (`hasPreviousSignIn()` is false or the SDK has no user), `AuthSession`
sets `needsSignIn`; the profile stays visible but `RootView` shows a session
banner whose action runs the Google sheet in place. A network blip does not
raise the banner: `restoreFromSDK` still returns the stored profile and lets the
next request decide. The app refreshes the ban and the inbox when it becomes
active, so a warning that arrived in the background is not missed.

## Notifications

`AppModel.notifications` is the account's inbox, newest first, and
`unreadNotifications` drives the badge on the Profile tab and the row in
Profile → Account. `NotificationsScreen` pushes from that row:

- a `List` of messages, unread in a heavier title with a tint dot;
- opening a message marks it read optimistically, then calls the server;
- "Mark all read" in the toolbar, pull to refresh, `ContentUnavailableView`
  when empty, an inline banner with Retry when a refresh fails but rows exist;
- the full body opens in a detail view with selectable text.

`AdminNotificationsView`, linked from Admin, is the sent log: every message,
its target (everyone / account / device) and sender. Deleting calls the admin
route and removes it from the local log; it deliberately does not touch the
signed-in admin's own inbox.

## Dictation

`DictationController` owns the session: microphone and speech permissions, the
audio session (`.record` / `.measurement`), the input tap, level metering and
the recognizer. It publishes a typed `DictationPhase` and `DictationFailure`,
so the screen never reasons about `SFSpeechRecognizer` status codes.

- Levels are RMS → dBFS → a −55…−5 dB map, with fast attack and slow release.
  The waveform is drawn from those values, not from a repeating animation.
- The tap closure is explicitly `@Sendable`. Without that, Swift 6 inherits the
  main-actor isolation of the method that installs it and inserts a dynamic
  actor check at the closure's entry; Core Audio runs the tap on a real-time
  thread, so the check traps on the first buffer and the app dies as soon as the
  microphone opens.
- Apple closes a recognition request after about a minute; the controller
  rotates the request at 50 seconds and on a final result, keeping the
  committed transcript.
- `DictationBar` replaces the composer's action row while there is something to
  say. The bar morphs out of the microphone corner with a spring, shows the red
  dot, `mm:ss`, a lock state, 32 capsules in the accent, and cancel / confirm.
  Reduce Motion drops the scale and the dot's halo.
- The mic in the composer is press-and-hold, like Telegram: touch down starts,
  sliding up past 44 pt locks the recording so the finger can leave, a release
  without a lock inserts the text, and a quick tap locks immediately for
  hands-free use. The composer keeps the mic mounted (faded) under the bar, so
  the running drag receives its release instead of being cancelled when the bar
  takes over the row. VoiceOver gets a double-tap action that starts locked.
- The screen appends partial transcripts to the text that was already there and
  translates once when recording stops, so speech does not fire a request per
  word. Any failure leaves the original text untouched.

The microphone and speech usage strings are localized in `en.lproj` and
`ru.lproj` `InfoPlist.strings`; the permission prompts appear on the first tap.
Dictation is iOS-only (`isAvailable` is false on the Mac).

## Share extension

`SlowglotShare` declares `com.apple.share-services` and accepts plain text, a
web page and a URL. It shows a spinner, reads the selected text (or the page
address from Safari), and opens `slowglot://translate?text=…`; the sheet then
closes. `AppModel.open(_:)` turns that URL into a `TranslateHandoff`, so the
translator opens with the text already in the field. If the person is signed
out, the handoff waits and `applyDefaults()` restores it after sign-in.

The selection is capped at 8 000 characters (the server's limit is 10 000) so
the URL stays a reasonable size. The app's `CFBundleURLTypes` contains the
`slowglot` scheme; the Google redirect scheme is separate.

## Live Activity

`Shared/DictationActivityAttributes.swift` is compiled into both the app and
`SlowglotWidgets.appex`. `DictationActivityController` requests an activity when
dictation starts, updates the lock state, and ends it on stop/cancel or on the
next launch. `SlowglotWidgets` renders the compact Dynamic Island as a mic and a
system-driven timer; the expanded and Lock Screen views add “Listening” and the
lock state. The activity has a five-minute stale date so a killed app cannot
leave it on screen forever.

The widget deliberately does not animate a waveform: that would require an
update per frame and drain the battery. `NSSupportsLiveActivities` is in the app
`Info.plist`; on macOS the controller is a no-op. The app declares the `audio`
background mode so a locked-screen dictation keeps recording and the timer keeps
running; the microphone is only opened by an explicit press and the system
indicator stays visible. A session is capped at five minutes so a locked phone
left in the background cannot record indefinitely.

## Admin

`AdminView` now opens with an overview and an accounts list before the incident
and ban sections. It reads `GET /api/admin/users` and `GET /api/admin/stats`
(server code in `server-rust`, deployment required). Until that server is
deployed it derives the same list from incidents and bans and shows “—” for
translations, so the screen is usable rather than empty.

An account row opens `AdminUserSheet`: block the account or the device with a
reason, optional expiry and optional notification; send a one-off message; lift
an existing ban. The overview uses `GroupBox` tiles and a Swift Charts bar chart
for the last 14 days. The existing incident triage and ban list stay below.

The overview now includes input and output tokens, estimated cost (only when the
server has `DEPLOY_INPUT_USD_PER_MTOK` / `DEPLOY_OUTPUT_USD_PER_MTOK` rates),
and a metric picker for translations, input, output and blocked attempts. Each
tile and chart has a share button: `ImageRenderer` draws a 1080×1350 dark card
and the system share sheet sends it as an image. The blocked-attempts section
has its own 14-day chart, severity chips, a family distribution and a shareable
card for each incident. Blocked attempts never reach the model, so token cost
there is zero by definition and the UI says “Refused before the model”.

Usage is a rolling in-memory window of 50 000 calls and resets on a server
restart; it is not a billing ledger.

## Inbox and situations

The inbox has the same selection language as History: Edit, Select all, a
destructive bar with a count, and delete-all confirmation. Bulk deletion uses
the new server routes and falls back to one request per row on an older server.

The situation chip shows the saved situation's **title**; the full text is what
the model receives. History stores only the text, so reopening a row resolves
the title from the user's saved situations. Free text with no title shows as
itself.

## Security

The server enforces field limits (`sourceText` 10 000, `userContext` 2 000,
language tags 64), a 256 KiB body limit, control-character rejection and
per-field injection scoring that covers both the text and the situation.
Google ID tokens are pinned to `accounts.google.com` with audience and expiry
validation; admin routes require an admin token; rate limiting is global. The
Swift client only ever sees server error messages and never holds the model
provider key. `server-rust` has 70 tests covering these paths.

## Privacy

`Slowglot/PrivacyInfo.xcprivacy` declares no tracking, the UserDefaults
required-reason API (CA92.1), and the collected types the backend actually
receives (email, user content, device id). `docs/APP-STORE.md` is the release
runbook: pre-flight checks, App Store Connect fields, screenshot sizes, review
notes and the two open policy decisions (Sign in with Apple and account
deletion).
