# Slowglot — Contextual AI Translator

A translator that understands the situation, not just the words. Describe who
you are writing to and why; a "football" for an American becomes "soccer", and
the tone fits the reader. It translates — it never chats back.

## Repository

```
ai-translator/
├── app/            the Flutter client, kept as a reference
├── apple/          SwiftUI: iOS 26 + macOS 26, one project
├── android/        Jetpack Compose (not started)
├── server-rust/    the API — axum, deployed at translator.clearn.top
├── shared/api-spec OpenAPI contract every client is written against
└── docs/
```

The Flutter client came first and is still runnable, but every platform feature
needed a Swift bridge, a Dart wrapper and a method channel. The native clients
replace it: `apple/` is the current one.

## Apple client

SwiftUI with no bridging layer. Four system tabs, a Settings-shaped profile, a
translator that debounces as you type, history in SwiftData, and Google sign-in
tokens in the keychain.

- [How it is built, and the layout rules](docs/APPLE-CLIENT.md)
- [Screenshots](apple/shots)
- [API contract](shared/api-spec/openapi.yaml)

```bash
cd apple
xcodegen generate
xcodebuild -project Slowglot.xcodeproj -scheme Slowglot -destination 'platform=macOS' build
```

## Server

`server-rust/` is the deployed API: axum, Google ID token verification against
Google's JWKS, a prompt-injection filter, bans scoped to an account or a device,
and notifications. The model provider key lives only there.

## Status

| Area | State |
|------|-------|
| Apple: navigation, profile, history, contexts, translation | working on iPhone and macOS |
| Apple: tests | 29 (21 package, 8 app) |
| Android | not started |
| Windows / Linux | not started |

The Windows and Linux clients are planned as one .NET app; they are not in this
tree yet.
