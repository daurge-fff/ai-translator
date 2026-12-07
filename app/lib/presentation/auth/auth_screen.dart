import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/google_sign_in_button.dart';
import '../../providers/auth_provider.dart';

/// First screen.
///
/// The demonstration is the pitch: one sentence is rewritten three ways as the
/// reader changes. Nothing is in Russian, so the screen reads the same to any
/// audience.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen>
    with SingleTickerProviderStateMixin {
  bool _isSigningIn = false;
  String? _error;

  /// Index into [_DemoStep.steps].
  int _step = 0;
  Timer? _cycle;
  late final AnimationController _fade;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: 1,
    );
    _opacity = CurvedAnimation(parent: _fade, curve: Curves.easeOut);

    _cycle = Timer.periodic(const Duration(milliseconds: 4000), (_) {
      if (!mounted) return;
      _advance();
    });
  }

  Future<void> _advance() async {
    await _fade.reverse();
    if (!mounted) return;
    setState(() => _step = (_step + 1) % _DemoStep.steps.length);
    await _fade.forward();
  }

  @override
  void dispose() {
    _cycle?.cancel();
    _fade.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      _isSigningIn = true;
      _error = null;
    });
    final error = await ref.read(authProvider.notifier).signInWithGoogle();
    if (!mounted) return;
    setState(() {
      _isSigningIn = false;
      _error = (error == null || error.isEmpty) ? null : error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);
    final secondary = Tokens.textSecondary(context);
    final step = _DemoStep.steps[_step];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding:
                    EdgeInsets.fromLTRB(inset, Tokens.s6, inset, Tokens.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SLOWGLOT',
                      style: theme.textTheme.labelMedium?.copyWith(
                        letterSpacing: 2.6,
                        fontWeight: FontWeight.w600,
                        color: secondary,
                      ),
                    ),
                    const SizedBox(height: Tokens.s6),
                    Text(
                      'The same sentence,\nthree readers.',
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: 46,
                        height: 1.02,
                        letterSpacing: -1.4,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: Tokens.s3),
                    Text(
                      'A translation is a decision about who is reading it.',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: secondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: Tokens.s7),

                    // The demonstration.
                    GestureDetector(
                      onTap: () {
                        _cycle?.cancel();
                        _advance();
                      },
                      child: _DemoCard(step: step, opacity: _opacity),
                    ),
                    const SizedBox(height: Tokens.s3),
                    Row(
                      children: [
                        for (var i = 0; i < _DemoStep.steps.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: i == _step ? 18 : 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: i == _step
                                    ? theme.colorScheme.primary
                                    : Tokens.hairline(context),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        const Spacer(),
                        Text(
                          'Tap to change the reader',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: Tokens.textTertiary(context)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // The way in. One control, full width, the platform's own button.
            Padding(
              padding: EdgeInsets.fromLTRB(inset, Tokens.s3, inset, Tokens.s3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    Text(
                      _error!,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.error),
                    ),
                    const SizedBox(height: Tokens.s2),
                  ],
                  GoogleSignInButton(
                    label: context.l.signInWithGoogle,
                    busy: _isSigningIn,
                    onPressed: _signIn,
                  ),
                  const SizedBox(height: Tokens.s2),
                  Text(
                    'History stays on this device.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: Tokens.textTertiary(context)),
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

/// One step of the demonstration: the reader, and what the sentence becomes.
///
/// The source is deliberately terse and a little blunt. Each reader softens it
/// differently, which is the point the screen has to make.
class _DemoStep {
  final String reader;
  final String result;
  final String note;

  const _DemoStep({
    required this.reader,
    required this.result,
    required this.note,
  });

  static const String source = 'Send me the report.';

  static const List<_DemoStep> steps = [
    _DemoStep(
      reader: 'Your manager',
      result: 'Could you share the report when you have a moment?',
      note: 'A request, not an order.',
    ),
    _DemoStep(
      reader: 'A teammate',
      result: 'Can you send the report over?',
      note: 'Direct, because you work together daily.',
    ),
    _DemoStep(
      reader: 'A client',
      result: 'Please find the report attached.',
      note: 'No request at all: the demand becomes a delivery.',
    ),
  ];
}

/// Two panes: what you typed, and what the reader gets.
class _DemoCard extends StatelessWidget {
  final _DemoStep step;
  final Animation<double> opacity;

  const _DemoCard({required this.step, required this.opacity});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final secondary = Tokens.textSecondary(context);

    return Container(
      padding: const EdgeInsets.all(Tokens.s4),
      decoration: BoxDecoration(
        color: Tokens.surfaceRaised(context),
        borderRadius: BorderRadius.circular(Tokens.radiusContainer),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Upper pane: the sentence as written, and for whom.
          Row(
            children: [
              Text(
                'ENGLISH',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Tokens.textTertiary(context),
                  letterSpacing: 1.2,
                ),
              ),
              const Spacer(),
              Icon(
                CupertinoIcons.person_crop_circle_fill,
                size: 13,
                color: accent,
              ),
              const SizedBox(width: 5),
              Text(
                step.reader,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: Tokens.s2),
          Text(
            _DemoStep.source,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w400,
            ),
          ),

          const SizedBox(height: Tokens.s4),
          Divider(height: 1, color: Tokens.hairline(context)),
          const SizedBox(height: Tokens.s4),

          // Lower pane: what that reader receives.
          FadeTransition(
            opacity: opacity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.result,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: accent,
                  ),
                ),
                const SizedBox(height: Tokens.s2),
                Text(
                  step.note,
                  style: theme.textTheme.bodySmall?.copyWith(color: secondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
