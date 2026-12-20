# Slowglot — App Store release runbook

Everything below is specific to this repository: `apple/` (iOS 26 / macOS 26,
SwiftUI), bundle id `top.clearn.slowglot`, backend `https://translator.clearn.top`.
Commands assume the current directory is `apple/` unless stated otherwise.

The project file is generated, so **the build owner runs `xcodegen generate`**
before archiving. The privacy manifest and the localized `InfoPlist.strings` are
picked up from `Slowglot/` automatically; `project.yml` needs no extra entry
(see “How the new files reach the bundle” at the end).

## 1. Current state

| Item | Value | Source |
|------|-------|--------|
| Marketing version | `4.0.0` | `project.yml` → `MARKETING_VERSION` |
| Build number | `17` | `project.yml` → `CURRENT_PROJECT_VERSION` |
| Bundle identifier | `top.clearn.slowglot` | `project.yml` → `PRODUCT_BUNDLE_IDENTIFIER` |
| Tests bundle | `top.clearn.slowglot.tests` | `project.yml` |
| Team | `JY5KS2PKK2` | `project.yml` → `DEVELOPMENT_TEAM` |
| Minimum OS | iOS 26.0, macOS 26.0 | `project.yml` → `deploymentTarget` |
| Device family | iPhone (`1`); iPad runs the iPhone app in compatibility | `project.yml` → `TARGETED_DEVICE_FAMILY` |
| Localizations | English, Russian | `Info.plist` → `CFBundleLocalizations`, `StringsCatalog.swift` |
| Backend | `https://translator.clearn.top` | `APIClient.productionBaseURL` |
| Sign-in | Google only (GoogleSignIn-iOS 10.1.0) | `AuthSession.Google` |
| Dictation | iOS only; Speech + `AVAudioEngine`, on-device when the recognizer supports it | `DictationController.swift`, `TranslateScreen.swift` |
| Privacy policy (in code) | `https://vitiaz.dev/privacy.html` | `LegalDocument.link` |
| Terms | `https://vitiaz.dev/terms.html` | `LegalDocument.link` |
| Contact address | `daurge@duck.com` | `Legal.controller` |
| Export compliance | `ITSAppUsesNonExemptEncryption = false` | `Info.plist` |

The privacy and terms pages both answered `200`, and the health endpoint
answered `200` with a valid certificate when checked on 2026-12-20. Re-check
before submitting; that fact has a shelf life.

## 2. Before you archive

Each line is something that can fail review or upload. “Verified” means the
repository state on 2026-12-20.

- [x] **Privacy manifest present.** `Slowglot/PrivacyInfo.xcprivacy`, valid
      (`plutil -lint` → OK). Contents in §3.
- [x] **Permission strings localized.** `Slowglot/en.lproj/InfoPlist.strings` and
      `Slowglot/ru.lproj/InfoPlist.strings` cover `NSMicrophoneUsageDescription`
      and `NSSpeechRecognitionUsageDescription`. English matches `Info.plist`
      byte for byte.
- [x] **No unused permission keys.** The mic button on the Translate screen is
      wired to `DictationController` (`Speech` + `AVFoundation`), so both keys
      are used on iOS: the prompts appear the first time the mic is tapped, and
      the Russian copy says exactly that. macOS never offers dictation, so on
      the Mac the keys are inert but harmless. If you archive a build without
      the dictation screen, remove both keys and the two `.strings` files first.
- [x] **Export compliance.** `ITSAppUsesNonExemptEncryption` is already `false`.
      That is correct while the app only uses system TLS (`URLSession`, the
      Google SDK). If custom cryptography is ever added, change the key and
      file the documentation.
- [x] **App icon.** `icon-1024.png` was flattened with ImageMagick
      (`-alpha off`, pixels unchanged, `sips -g hasAlpha` now `no`) and the
      macOS slots were filled from the same source at 16, 32, 64, 128, 256, 512
      and 1024. Re-check the archive if the artwork changes.
- [x] **Launch screen.** `UILaunchScreen` with `UIColorName = LaunchBackground`;
      the colour set exists (white / black).
- [x] **Orientations.** iPhone: portrait + both landscapes. The app is
      iPhone-only for 1.0, so iPad reports the compatibility layout instead of
      its own.
- [x] **Google Sign-In URL scheme.** `CFBundleURLSchemes` contains
      `com.googleusercontent.apps.841057078666-7ro3biov52o9sspkr5p7v1mkaejsbu2l`,
      identical to `AuthSession.Google.redirectScheme`. Do not change one
      without the other.
- [x] **Backend over TLS.** No `NSAppTransportSecurity` exceptions in
      `Info.plist`; every URL in the app is `https://`. Verify:

      ```bash
      curl -sS -o /dev/null -w '%{http_code} verify=%{ssl_verify_result}\n' \
        https://translator.clearn.top/health
      # expected: 200 verify=0
      ```
- [ ] **Build number raised.** App Store Connect rejects a `CFBundleVersion`
      the app record has already received; the value must increase with every
      upload. Bump `CURRENT_PROJECT_VERSION` (15 → 16) in `project.yml`, then
      regenerate.
- [ ] **A first-run path a reviewer can complete.** Sign in with Google, type a
      sentence, translate, open History. No onboarding gate, no hidden tab.

## 3. Privacy manifest — what is declared and why

File: `apple/Slowglot/PrivacyInfo.xcprivacy` (app bundle root; do not also add
it to `SlowglotKit` — that target never touches `UserDefaults`).

**Tracking.** `NSPrivacyTracking = false`, `NSPrivacyTrackingDomains = []`.
There is no advertising SDK, no attribution SDK, no analytics SDK, and no
cross-app identifier.

**Collected data** (all linked, all for app functionality, none used for
tracking). This is the same set the App Store Connect questionnaire must use:

| Manifest value | Why it is true | Where in the code |
|----------------|----------------|-------------------|
| `NSPrivacyCollectedDataTypeEmailAddress` | The backend identifies the account by the email inside the Google ID token and keys server-side history on it. | `AuthSession` → token; `server-rust/src/auth.rs` |
| `NSPrivacyCollectedDataTypeOtherUserContent` | Source text, translation, language pair and the situation text are sent to `/api/translate` and stored in server-side history when signed in. | `TranslateRequest`, `HistorySync`, `APIClient.saveHistory` |
| `NSPrivacyCollectedDataTypeDeviceID` | A random per-install UUID is generated once, kept in the keychain and sent as `x-device-id` on every request; it is used for bans and per-install notifications and is retained server-side. | `Keychain.deviceID()`, `APIClient.send` |

The third row is easy to miss. It is declared because the identifier is
persistent and retained, which is Apple's definition of collected. If you would
rather not declare it, stop sending `x-device-id` — do not simply delete the
row.

Not declared, deliberately: Name and Photos (the Google display name and avatar
are kept locally in the keychain and are not persisted by the backend), Audio
Data (dictation is streamed to the system recognizer — on-device where possible —
and never to `translator.clearn.top` or to disk; the developer never holds the
audio), Diagnostics (no crash/analytics SDK), Advertising Data (none), Purchase
History (no purchases). If audio ever goes to your own server, add Audio Data.

**Required-reason APIs.** Only one category is used:

| API category | Reason | Justification |
|--------------|--------|---------------|
| `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1` | `Preferences.swift` stores theme, accent, language pair and toggles; `ChangelogView.swift` caches the commit list under `changelog.cache.v2`. All of it is app-specific and readable only by the app. |

Audited and **not** present, so not declared: file timestamp APIs
(`attributesOfItem`, `contentModificationDate`, `stat`), disk space
(`volumeAvailableCapacity*`, `statfs`), system boot time (`systemUptime`,
`mach_absolute_time`), active keyboard (`activeInputModes`). `Date()` and
`timeIntervalSince1970` in `Store.quarantineStore()` are wall-clock time, not
boot time.

**GoogleSignIn-iOS** ships its own `PrivacyInfo.xcprivacy` inside its
binary targets and Apple merges it. Do not copy Google's declarations into this
file; doing so double-counts.

**Keep three places in sync** whenever data handling changes: this manifest,
App Store Connect → App Privacy, and the privacy text in
`Slowglot/Legal.swift`.

## 4. Screenshots

App Store Connect accepts 1–10 images per slot, PNG or JPEG, no transparency,
sRGB. Sizes are fixed; anything else is rejected or scaled.

| Slot | Required when | Exact accepted sizes |
|------|---------------|----------------------|
| iPhone 6.9" (Dynamic Island, large) | App runs on iPhone — **required** | 1320×2868 or 1290×2796 portrait; 2868×1320 or 2796×1290 landscape |
| iPhone 6.5" (Face ID, large) | Only if no 6.9" set is supplied | 1284×2778 or 1242×2688 portrait; 2778×1284 or 2688×1242 landscape |
| iPad 13" | Not required: the app is iPhone-only (`TARGETED_DEVICE_FAMILY = 1`) | — |
| Mac | Shipping a macOS build | One of 1280×800, 1440×900, 2560×1600, 2880×1800 (16:10) |

The existing captures in `apple/shots/` cannot be uploaded as they are:
`ios-*.png` are 1179×2556 (the 6.1" slot, which is not a required slot and does
not satisfy 6.9"), and `macos-*.png` are 2080×1440 (13:9, not an accepted
16:10 size). Recapture, or produce the Mac set at 2880×1800.

Capture the iPhone set on a 6.9" simulator (iPhone 17 Pro Max / 16 Pro Max):

```bash
xcrun simctl boot "iPhone 17 Pro Max"
# install and launch the Debug build, then:
xcrun simctl io booted screenshot ~/Desktop/ios-1-translate.png
```

Debug launch flags make a clean, reproducible set without a real account:
`-demoSession -seedSamples -tab translate` (see `docs/APPLE-CLIENT.md`). Do not
put the Profile screen in a screenshot while `-demoSession` is on: the demo
profile uses a real personal email address.

Suggested order: translate → history → contexts → appearance. Provide both
English and Russian metadata if you localize the product page (the app ships
both languages, so it is worth it).

## 5. App Store Connect

1. **Prerequisites.** Paid Apps agreement in force, tax and banking filled in,
   and the bundle id `top.clearn.slowglot` registered in Certificates,
   Identifiers & Profiles. Automatic signing creates the macOS App ID on the
   first Mac archive if it is missing.
2. **Create the record.** My Apps → **+** → New App.
   - Platform: iOS.
   - Name: `Slowglot` (must be unique on the store; if taken, use a
     qualifier in the store name, not in `CFBundleDisplayName`).
   - Primary language: English (U.S.).
   - Bundle ID: `top.clearn.slowglot`.
   - SKU: **TODO** — any internal string, e.g. `slowglot-1`. It cannot be
     changed later.
   - User access: Full Access.
3. **Add macOS** (only when shipping there): App Information → “Add Platform”
   → macOS with the same bundle id. That makes it a universal purchase record
   (one price, one review per version). If you want separate pricing, use a
   separate record and a different bundle id — which would require a new target
   setting, not just a checkbox.
4. **App Information.**
   - Category: **Productivity** (matches
     `LSApplicationCategoryType = public.app-category.productivity`).
     Secondary: Reference, optional.
   - Content rights: the app does not contain third-party content libraries;
     user text is processed, not published.
   - Age rating: **4+**. No violence, no public user-generated content, no
     unrestricted web access, no ads, no purchases. Translated text is private
     to the user, so the UGC questions are “no”.
5. **Pricing:** Free, all territories (or restrict as you like).
6. **App Privacy** — must match §3 exactly:
   - “Do you or your third-party partners collect data?” **Yes**.
   - Email Address → linked **Yes**, tracking **No**, purpose **App
     Functionality**.
   - Other User Content → linked **Yes**, tracking **No**, purpose **App
     Functionality**.
   - Device ID → linked **Yes**, tracking **No**, purpose **App
     Functionality**.
   - Nothing under “Data used to track you”. No ATT prompt is shown, which is
     consistent with `NSPrivacyTracking = false`.
7. **Version information.**
   - Support URL: **TODO** — a public page that works without login. A bare
     `mailto:` is not accepted. The policy lists `daurge@duck.com` as contact;
     the support page can be a short page on `vitiaz.dev` with that address.
   - Privacy Policy URL: `https://vitiaz.dev/privacy.html` (live, verified
     2026-12-20). Confirm it still describes the shipping build, especially the
     account-deletion sentence — see §8.
   - Marketing URL: optional.
   - Copyright: **TODO** — e.g. `2026 German Vitiaz`.
   - Description, keywords, promotional text: use the product copy, not this
     file.
   - Build: select the processed build.

**Export compliance.** With `ITSAppUsesNonExemptEncryption = false` in the
bundle, App Store Connect normally skips the question. If it asks, the answer is
that the app uses only standard TLS and contains no non-exempt encryption.

## 6. TestFlight

```bash
cd apple
xcodegen generate                     # build owner
# bump CURRENT_PROJECT_VERSION first

xcodebuild -project Slowglot.xcodeproj -scheme Slowglot -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/Slowglot-4.0.0-16.xcarchive \
  archive -allowProvisioningUpdates
```

`ExportOptions.plist` (keep it out of the repo or in `build/`):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>upload</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>JY5KS2PKK2</string>
	<key>uploadSymbols</key>
	<true/>
</dict>
</plist>
```

```bash
xcodebuild -exportArchive \
  -archivePath build/Slowglot-4.0.0-16.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export -allowProvisioningUpdates
```

`destination = upload` sends the build straight to App Store Connect using the
Xcode account. If that step is unavailable, export the `.ipa` instead and use
Xcode Organizer (Distribute App → App Store Connect → Upload) or Transporter.
For macOS, archive with `-destination 'generic/platform=macOS'` and the same
export options.

- Processing takes minutes to an hour. Missing export compliance is the usual
  reason a build sits in “Processing”.
- **TestFlight internal testing** needs no Beta App Review: App Store Connect →
  TestFlight → Internal Testing → add the team members. External testing needs
  Beta App Review; add “What to test” and a demo account first.
- **Build numbers.** TestFlight rejects a duplicate `CFBundleVersion` even for
  a different marketing version. `CURRENT_PROJECT_VERSION` is 15 now; the next
  upload is 16.
- **Device trust.** Installing a development build over the existing one with
  `devicectl` keeps the “Trust this developer” association. Uninstalling the app
  drops it, and the next launch is blocked until Settings → General → VPN &
  Device Management → Developer App → Trust. TestFlight builds are signed for
  distribution and never show that prompt. This is why `docs/APPLE-CLIENT.md`
  says to install without uninstalling.
- TestFlight builds must be Release. `DemoFlags` is compiled out of Release, so
  `-demoSession`, `-seedSamples` and `-interface` do nothing there.

## 7. Known gaps that are post-1.0, not blockers

Nothing below has an entitlement, capability, target or plist key in the
project today, so their absence cannot fail validation.

- Push notifications over APNs (no `aps-environment`, no `UNUserNotificationCenter`
  registration; notifications currently appear only inside the app).
- Widgets and Live Activity (no extension targets, no `NSSupportsLiveActivities`).
- App Intents / Shortcuts (no `AppIntents` package, no `AppShortcutsProvider`).
- Share extension (no share target; text arrives by typing or paste).

Ship these as 4.1+ with their own review notes. None of them is needed for a
complete first release: translation, history sync, situations, appearance and
sign-in all work today.

## 8. What review will ask about

**Microphone and speech recognition.** The Translate screen has a mic button on
iOS. The first tap shows the system prompt for the microphone, then for speech
recognition; `DictationController` asks only when the person actually starts
dictation, not at launch. Say in Review Notes that dictation exists, that it is
iOS-only, and that the audio is not sent to your backend. If the build you
submit has no dictation screen, remove the keys and the two `.strings` files.

**Google sign-in.** Sign-in is the only way into the app, and it is Google-only.
Review notes must say so and how to test it. Two rules matter:

- *Guideline 4.8 (Login Services).* Apps that use a third-party login for the
  primary account must also offer an equivalent option — in practice, Sign in
  with Apple — that limits data to name and email, lets the user hide the email,
  and does not use the login for advertising. Slowglot does not qualify for the
  enterprise/education exemptions. Expect a 4.8 rejection with Google as the
  only option. The reliable fix is adding Sign in with Apple (and validating
  Apple identity tokens on the backend); the alternative is to argue an
  exemption, which historically has not worked for consumer apps. **Decision
  needed before submission.**
- *Guideline 2.1 (App Completeness).* Provide a working demo Google account in
  Review Notes, or state clearly that any Google account works and that no
  separate registration exists. Accounts with 2FA are a common cause of
  “could not sign in”.

**Data collection.** Answer with the manifest: email, user content, device ID;
linked; app functionality; no tracking; no ads; no analytics SDK. The backend is
the developer's own server, not a third-party processor the reviewer can
recognise, so say that explicitly.

**Account deletion — Guideline 5.1.1(v).** The app has sign-out only. Apple's
rule: if an app supports account creation, it must also offer account deletion
inside the app. Signing in with Google creates a server-side account (history
keyed by email), so sign-out does not satisfy the rule, and “Google deletes the
Google account” does not either — the history lives on the developer's server.
The in-app privacy policy already promises “Deleting your account deletes all
of it”, which the app cannot currently do.

Two honest paths:

1. **Recommended before 1.0:** add Profile → “Delete account” that calls a
   backend endpoint which removes the account's history, notifications and
   account record, then signs out. The server store already has the pieces
   (`clear_history`, per-account history); it needs an authenticated route and a
   UI row with a confirmation dialog. Review notes then say: “Profile → Delete
   account removes the account's history and notifications from our server and
   signs out. The Google account itself is managed by Google.”
2. **If shipping sign-out only:** say exactly that in Review Notes, and explain
   that history can be deleted per item or with “Delete all”, and that data
   removal can be requested at `daurge@duck.com`. This is a 5.1.1(v) rejection
   risk; do not claim deletion exists.

**Backend ownership and TLS.** Review notes should name
`https://translator.clearn.top` as the developer's own service, state that
Google ID tokens are validated server-side, and that ATS has no exceptions.

**Admin area.** The Profile screen shows a moderation section only for the
developer's Google account (`UserProfile.adminEmails`, mirrored by the server's
`ADMIN_EMAILS`). It is not hidden functionality for users, but if a reviewer
signs in with the demo account it will not appear; mention it in one line only
if asked.

### Review notes draft

Replace the bracketed parts; delete the option that does not apply.

```text
Slowglot translates text with the situation around it (who you are writing to,
how formal). Google is the only sign-in: tap “Continue with Google” and use any
Google account — there is no separate registration form.

Demo account: [EMAIL] / [PASSWORD]. (Or: any Google account works; the app has no
separate credentials of its own.)

The backend at https://translator.clearn.top is operated by the developer, not
a third party. It validates the Google ID token, calls a translation model and
stores the signed-in user's history so it follows them to another device. All
traffic is HTTPS (TLS 1.2+); App Transport Security has no exceptions in the
app. No advertising, no analytics SDK, no tracking across apps or websites.

Data: Google account email, the text being translated, the language pair, the
situation text and a random per-install identifier used for rate limiting and
moderation. Privacy policy: https://vitiaz.dev/privacy.html

To test: sign in, type a sentence, press Translate, then open History. Profile
has appearance, language and history settings. The mic button on the Translate
screen dictates on iOS (microphone and speech recognition prompts appear on the
first tap); audio is recognized by the system and is not sent to our backend.

[Account deletion: Profile → Delete account removes the account's history and
notifications from our server and signs out. The Google account is managed by
Google.]
```

## 9. Manual TODOs — what only the developer can supply

| # | Item | Exact value needed |
|---|------|--------------------|
| 1 | App Store Connect access | Apple ID with Admin or App Manager role on team `JY5KS2PKK2`; for CLI uploads, an App Store Connect API key (Issuer ID, Key ID, `.p8`) |
| 2 | SKU | Permanent internal string, e.g. `slowglot-1` |
| 3 | Support URL | Public, login-free page; TODO |
| 4 | Copyright | e.g. `2026 German Vitiaz`; confirm |
| 5 | Demo Google account | Email + password for Review Notes, 2FA off or a note explaining it |
| 6 | Screenshots | 6.9" set (1320×2868); Mac set at 2880×1800 if shipping macOS |
| 7 | App icon | Done: alpha removed, macOS slots filled; re-check if artwork changes |
| 8 | Sign in with Apple decision | Guideline 4.8 risk — add it, or accept a likely rejection |
| 9 | Account deletion decision | Guideline 5.1.1(v) — add the endpoint + Profile row, or answer honestly and accept the risk |
| 10 | Privacy policy check | Confirm `https://vitiaz.dev/privacy.html` matches the shipping build (account deletion, analytics, retention) |
| 11 | Mac App Store | Decide whether to ship macOS in this submission; the sandbox entitlement and category are already in place |

## 10. How the new files reach the bundle

- `Slowglot/PrivacyInfo.xcprivacy` sits inside `sources: [path: Slowglot]`, so
  XcodeGen assigns it to **Copy Bundle Resources** (unknown extensions default
  to resources) and it lands at `Slowglot.app/PrivacyInfo.xcprivacy`.
- `en.lproj` is the development language, so XcodeGen builds an
  `InfoPlist.strings` variant group from `en.lproj` and attaches
  `ru.lproj/InfoPlist.strings`. `knownRegions` picks up `ru` from the folder.
- No `project.yml` change was needed. If a future XcodeGen version stops adding
  unknown extensions as resources, add explicitly:

  ```yaml
  resources:
    - path: Slowglot/PrivacyInfo.xcprivacy
    - path: Slowglot/en.lproj
    - path: Slowglot/ru.lproj
  ```

Verify inside the archive before uploading:

```bash
plutil -lint Slowglot/PrivacyInfo.xcprivacy
unzip -l build/export/Slowglot.ipa | grep -E 'PrivacyInfo|InfoPlist.strings'
# Payload/Slowglot.app/PrivacyInfo.xcprivacy
# Payload/Slowglot.app/en.lproj/InfoPlist.strings
# Payload/Slowglot.app/ru.lproj/InfoPlist.strings
```
