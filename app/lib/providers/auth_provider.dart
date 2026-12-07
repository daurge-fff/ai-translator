import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/constants/google_auth.dart';
import '../data/remote/api_client.dart';
import 'api_client_provider.dart';

/// The signed-in account.
class UserProfile {
  final String email;
  final String displayName;
  final String avatarUrl;
  final bool isAdmin;
  final bool isAuthenticated;
  final String idToken;
  final BanInfo? ban;

  const UserProfile({
    this.email = '',
    this.displayName = '',
    this.avatarUrl = '',
    this.isAdmin = false,
    this.isAuthenticated = false,
    this.idToken = '',
    this.ban,
  });

  bool get isBanned => ban != null;

  static const Object _unset = Object();

  UserProfile copyWith({
    String? email,
    String? displayName,
    String? avatarUrl,
    bool? isAdmin,
    bool? isAuthenticated,
    String? idToken,
    Object? ban = _unset,
  }) {
    return UserProfile(
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isAdmin: isAdmin ?? this.isAdmin,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      idToken: idToken ?? this.idToken,
      ban: identical(ban, _unset) ? this.ban : ban as BanInfo?,
    );
  }
}

/// Persisted session.
///
/// Google ID tokens expire after about an hour. Losing the session on every
/// launch was the result of keeping the profile only in memory, so the account
/// details are stored in the platform keychain and restored at startup. The
/// token is refreshed silently on launch; if that fails the profile is kept and
/// the next API call reports the expired token instead of throwing the user out
/// to the sign-in screen for no visible reason.
class SessionStore {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static const _keyEmail = 'session.email';
  static const _keyName = 'session.name';
  static const _keyAvatar = 'session.avatar';
  static const _keyAdmin = 'session.isAdmin';
  static const _keyToken = 'session.idToken';

  Future<UserProfile?> read() async {
    try {
      final email = await _storage.read(key: _keyEmail);
      if (email == null || email.isEmpty) return null;
      return UserProfile(
        email: email,
        displayName: await _storage.read(key: _keyName) ?? email,
        avatarUrl: await _storage.read(key: _keyAvatar) ?? '',
        isAdmin: (await _storage.read(key: _keyAdmin)) == 'true',
        idToken: await _storage.read(key: _keyToken) ?? '',
        isAuthenticated: true,
      );
    } catch (_) {
      // A corrupted or inaccessible keychain entry means "no session", not a
      // crash on launch.
      return null;
    }
  }

  Future<void> write(UserProfile user) async {
    try {
      await _storage.write(key: _keyEmail, value: user.email);
      await _storage.write(key: _keyName, value: user.displayName);
      await _storage.write(key: _keyAvatar, value: user.avatarUrl);
      await _storage.write(key: _keyAdmin, value: user.isAdmin.toString());
      await _storage.write(key: _keyToken, value: user.idToken);
    } catch (_) {
      // Failing to persist is not worth blocking the signed-in session.
    }
  }

  Future<void> clear() async {
    try {
      await _storage.delete(key: _keyEmail);
      await _storage.delete(key: _keyName);
      await _storage.delete(key: _keyAvatar);
      await _storage.delete(key: _keyAdmin);
      await _storage.delete(key: _keyToken);
    } catch (_) {
      // Nothing useful to do if the keychain refuses the delete.
    }
  }
}

class AuthNotifier extends StateNotifier<UserProfile> {
  final ApiClient _api;
  final SessionStore _sessions = SessionStore();

  AuthNotifier(this._api) : super(const UserProfile()) {
    final isApple = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);

    _googleSignIn = GoogleSignIn(
      clientId: isApple ? GoogleAuthConfig.iosClientId : null,
      serverClientId: kIsWeb ? null : GoogleAuthConfig.webClientId,
    );
  }

  late final GoogleSignIn _googleSignIn;

  static const Set<String> adminEmails = {'germangpt3@gmail.com'};

  /// Restores the stored session at startup, then tries to renew the token.
  ///
  /// Called once from the app root. Returns silently when there is no stored
  /// account.
  Future<void> restoreSession() async {
    final stored = await _sessions.read();
    if (stored == null) return;

    _api.setIdToken(stored.idToken.isEmpty ? null : stored.idToken);
    state = stored;

    // A fresh token avoids a 401 on the first request after an hour away.
    await _refreshTokenSilently();
  }

  Future<void> _refreshTokenSilently() async {
    try {
      final account = await _googleSignIn.signInSilently();
      if (account == null) return;
      final auth = await account.authentication;
      final token = auth.idToken ?? '';
      if (token.isEmpty) return;

      _api.setIdToken(token);
      state = state.copyWith(idToken: token);
      await _sessions.write(state);
    } catch (_) {
      // Offline, or Google needs an interactive sign-in. Keep the stored
      // session; the request layer will report an expired token if it matters.
    }
  }

  /// Returns `null` on success or cancel, otherwise a message for the UI.
  Future<String?> signInWithGoogle() async {
    try {
      final account = await _googleSignIn.signIn();
      if (account == null) return null;
      final auth = await account.authentication;
      final idToken = auth.idToken ?? '';

      if (idToken.isEmpty) {
        _api.setIdToken(null);
        return 'Google did not return an identity token. Check that the '
            'Android OAuth client for this app exists in Google Cloud and '
            "includes this build's SHA-1.";
      }

      _api.setIdToken(idToken);
      final user = UserProfile(
        email: account.email,
        displayName: (account.displayName != null &&
                account.displayName!.isNotEmpty)
            ? account.displayName!
            : account.email,
        avatarUrl: account.photoUrl ?? '',
        isAdmin: adminEmails.contains(account.email.toLowerCase()),
        isAuthenticated: true,
        idToken: idToken,
      );
      state = user;
      await _sessions.write(user);
      return null;
    } on PlatformException catch (e) {
      return _explainSignInError(e);
    } catch (e) {
      return e.toString();
    }
  }

  /// Turns Google Sign-In's opaque codes into something actionable.
  String _explainSignInError(PlatformException e) {
    final details = '${e.code} ${e.message ?? ''}';
    if (details.contains('10 ') || details.contains('DEVELOPER_ERROR')) {
      return 'Google rejected this build: no Android OAuth client matches the '
          'applicationId and signing certificate. Add one in Google Cloud '
          'Console with the SHA-1 of the keystore this build was signed with.';
    }
    if (details.contains('12501')) {
      // The user closed the picker; not an error worth reporting.
      return '';
    }
    return '${e.code}: ${e.message ?? 'sign-in failed'}';
  }

  void setBan(BanInfo? ban) {
    state = state.copyWith(ban: ban);
  }

  Future<void> refreshBanStatus() async {
    if (!state.isAuthenticated || state.idToken.isEmpty) return;
    final ban = await _api.fetchBanStatus();
    state = state.copyWith(ban: ban);
  }

  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } catch (_) {
      // Always clear the local session, even if Google's call fails.
    }
    _api.setIdToken(null);
    await _sessions.clear();
    state = const UserProfile();
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, UserProfile>(
  (ref) => AuthNotifier(ref.watch(apiClientProvider)),
);
