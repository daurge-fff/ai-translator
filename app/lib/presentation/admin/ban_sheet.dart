import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/tokens.dart';
import '../../data/remote/api_client.dart';
import '../../providers/admin_provider.dart';
import '../widgets/form_kit.dart';
import '../widgets/sheet_surface.dart';

/// The ban form, rebuilt from scratch.
///
/// There is no key/value list with underlines: the subject, the reason and the
/// duration are three grouped sections, the destructive action is red, and the
/// submit button stays disabled until the form is valid. That is how a form of
/// this weight is expected to behave on iOS.
class BanSheet extends ConsumerStatefulWidget {
  final SecurityIncident? fromIncident;
  final List<String> suggestions;

  const BanSheet({
    super.key,
    this.fromIncident,
    required this.suggestions,
  });

  static Future<void> show(
    BuildContext context, {
    SecurityIncident? fromIncident,
    required List<String> suggestions,
  }) {
    return showCupertinoSheet<void>(
      context: context,
      topGap: 0.06,
      scrollableBuilder: (context, scrollController) => BanSheet(
        fromIncident: fromIncident,
        suggestions: suggestions,
      ),
    );
  }

  @override
  ConsumerState<BanSheet> createState() => _BanSheetState();
}

enum _BanTarget { user, device, ip }

class _BanSheetState extends ConsumerState<BanSheet> {
  late final TextEditingController _subject;
  late final TextEditingController _reason;
  late final TextEditingController _warning;

  _BanTarget _target = _BanTarget.user;
  Duration? _duration = const Duration(days: 7);
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final incident = widget.fromIncident;
    _subject = TextEditingController(
      text: incident == null
          ? ''
          : (incident.user.contains('@')
              ? incident.user
              : incident.deviceId),
    );
    _reason = TextEditingController();
    _warning = TextEditingController();
  }

  @override
  void dispose() {
    _subject.dispose();
    _reason.dispose();
    _warning.dispose();
    super.dispose();
  }

  String get _labelForTarget => switch (_target) {
        _BanTarget.user => context.l.emailLabel,
        _BanTarget.device => context.l.deviceIdLabel,
        _BanTarget.ip => context.l.ipField,
      };

  String get _hintForTarget => switch (_target) {
        _BanTarget.user => 'name@example.com',
        _BanTarget.device => 'device uuid',
        _BanTarget.ip => '203.0.113.10',
      };

  bool get _valid =>
      _subject.text.trim().isNotEmpty && _reason.text.trim().isNotEmpty;

  String? get _expiresAt {
    if (_duration == null) return null;
    return DateTime.now().add(_duration!).toIso8601String();
  }

  Future<void> _submit() async {
    if (!_valid || _submitting) return;
    setState(() => _submitting = true);

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final l = context.l;

    final ok = await ref.read(adminProvider.notifier).addBan(
          _subject.text.trim(),
          _target.name,
          _reason.text.trim(),
          warningMessage: _warning.text.trim(),
          expiresAt: _expiresAt,
        );

    if (!mounted) return;
    setState(() => _submitting = false);
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '${l.blocked}${_subject.text.trim()}'
              : ref.read(adminProvider).error ?? l.serverUnavailable,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SheetSurface(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, Tokens.s2, 20, Tokens.s8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.l.banDialogTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Tokens.s2),
            Text(
              'Blocks translation for the chosen subject. Admin pages stay '
              'reachable.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: Tokens.textSecondary(context)),
            ),
            const SizedBox(height: Tokens.s4),

            FormSection(
              header: 'Subject',
              children: [
                FormChoiceRow<_BanTarget>(
                  label: 'Applies to',
                  values: _BanTarget.values,
                  selected: _target,
                  labelOf: (v) => switch (v) {
                    _BanTarget.user => 'User',
                    _BanTarget.device => 'Device',
                    _BanTarget.ip => 'IP address',
                  },
                  onSelected: (v) => setState(() => _target = v),
                ),
                FormFieldRow(
                  label: _labelForTarget,
                  controller: _subject,
                  hint: _hintForTarget,
                  keyboardType: _target == _BanTarget.user
                      ? TextInputType.emailAddress
                      : TextInputType.text,
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),

            FormSection(
              header: 'Reason',
              children: [
                FormFieldRow(
                  label: 'What they did',
                  controller: _reason,
                  hint: 'shown to the user',
                  minLines: 1,
                  maxLines: 3,
                  onChanged: (_) => setState(() {}),
                ),
                FormFieldRow(
                  label: 'Note for the user (optional)',
                  controller: _warning,
                  hint: 'how to get unblocked',
                  maxLines: 2,
                ),
              ],
            ),

            FormSection(
              header: 'Duration',
              footer: 'A permanent ban has no expiry date.',
              children: [
                FormChoiceRow<int>(
                  label: 'Ends after',
                  values: const [0, 1, 7, 30, -1],
                  selected: _duration == null
                      ? -1
                      : (_duration!.inDays >= 30
                          ? 30
                          : _duration!.inHours <= 1
                              ? 0
                              : _duration!.inDays),
                  labelOf: (days) => switch (days) {
                    -1 => 'Permanent',
                    0 => '1 hour',
                    1 => '1 day',
                    7 => '7 days',
                    _ => '30 days',
                  },
                  onSelected: (days) => setState(() {
                    _duration = switch (days) {
                      -1 => null,
                      0 => const Duration(hours: 1),
                      _ => Duration(days: days),
                    };
                  }),
                ),
              ],
            ),

            const SizedBox(height: Tokens.s6),
            FormActions(
              primaryLabel: context.l.block,
              destructive: true,
              onPrimary: _valid && !_submitting ? _submit : null,
              cancelLabel: context.l.cancel,
              onCancel: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
