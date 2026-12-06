import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/flag_cache.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/google_logo.dart';
import '../../providers/auth_provider.dart';

/// First screen: one promise, three facts, one button.
///
/// The button is always visible. Everything above it scrolls if the window is
/// short or the text size is large; nothing is positioned off-screen and left
/// unreachable.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _isSigningIn = false;

  Future<void> _signIn() async {
    setState(() => _isSigningIn = true);
    final error = await ref.read(authProvider.notifier).signInWithGoogle();
    if (!mounted) return;
    setState(() => _isSigningIn = false);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${context.l.signInFailed}\n$error'),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Everything that can be tall lives here and scrolls.
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(inset, Tokens.s8, inset, Tokens.s6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(
                        CupertinoIcons.bubble_left_bubble_right,
                        size: 34,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: Tokens.s6),
                    Text(
                      context.l.appTagline,
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: Tokens.s8),
                    const _Facts(),
                  ],
                ),
              ),
            ),

            // The one action. Pinned to the bottom edge of the safe area so it
            // never scrolls away, whatever the window height is.
            Padding(
              padding: EdgeInsets.fromLTRB(inset, Tokens.s3, inset, Tokens.s4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: _isSigningIn ? null : _signIn,
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(Tokens.radiusControl),
                        ),
                      ),
                      child: _isSigningIn
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CupertinoActivityIndicator(
                                color: Colors.white,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const GoogleLogo(size: 20),
                                const SizedBox(width: Tokens.s3),
                                Text(context.l.signInWithGoogle),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: Tokens.s3),
                  Text(
                    context.l.authFooter,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Tokens.textTertiary(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three facts, stated as rows. No carousel, no cards, no page dots.
class _Facts extends StatelessWidget {
  const _Facts();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = Tokens.textSecondary(context);

    final facts = <({IconData icon, String title, String detail})>[
      (
        icon: CupertinoIcons.globe,
        title: 'Translates into 100+ languages',
        detail: 'Regional variants included: US, UK, AU, CA.',
      ),
      (
        icon: CupertinoIcons.person_crop_circle,
        title: 'Reads the situation, not just the words',
        detail: '“Football” becomes “soccer” when you write to an American.',
      ),
      (
        icon: CupertinoIcons.lock,
        title: 'Translates only',
        detail: 'Prompts that try to turn it into a chatbot are refused.',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final fact in facts)
          Padding(
            padding: const EdgeInsets.only(bottom: Tokens.s5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(fact.icon, size: 20, color: secondary),
                const SizedBox(width: Tokens.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fact.title, style: theme.textTheme.bodyLarge),
                      const SizedBox(height: 2),
                      Text(
                        fact.detail,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: secondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        // A quiet mark of what the app is, using the same flag renderer as the
        // language list so the first screen already shows its source.
        Row(
          children: [
            const LanguageFlag(emoji: '🇷🇺', size: 18),
            const SizedBox(width: Tokens.s2),
            Icon(CupertinoIcons.arrow_right, size: 14, color: secondary),
            const SizedBox(width: Tokens.s2),
            const LanguageFlag(emoji: '🇺🇸', size: 18),
          ],
        ),
      ],
    );
  }
}
