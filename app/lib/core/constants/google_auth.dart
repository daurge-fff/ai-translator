/// Google OAuth client identifiers.
///
/// One Google Cloud project owns the app. Its web client is used as
/// `serverClientId` on Android (it sets the audience of the ID token the
/// backend verifies) and the iOS client is used on Apple platforms.
///
/// These are public identifiers, not secrets. They are overridable at build
/// time so a different project can be used without editing code:
///
///   flutter build apk --dart-define=GOOGLE_WEB_CLIENT_ID=... \
///                     --dart-define=GOOGLE_IOS_CLIENT_ID=...
class GoogleAuthConfig {
  GoogleAuthConfig._();

  /// Web client of the project that owns the app. Android sends its ID token
  /// to this audience, and the backend validates the same value.
  static const String webClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue:
        '841057078666-fmstis3g9qm2tlp7bisf0reh69q2173l.apps.googleusercontent.com',
  );

  /// iOS / macOS client of the same project.
  static const String iosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue:
        '841057078666-7ro3biov52o9sspkr5p7v1mkaejsbu2l.apps.googleusercontent.com',
  );
}
