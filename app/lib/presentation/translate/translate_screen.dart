import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/constants/languages.dart';
import '../../core/layout.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/flag_cache.dart';
import '../../core/theme/tokens.dart';
import '../../data/remote/api_client.dart';
import '../../providers/contexts_provider.dart';
import '../../providers/tab_provider.dart';
import '../../providers/translation_provider.dart';
import '../widgets/glass_control_bar.dart';
import '../widgets/language_selector_sheet.dart';

/// The translator.
///
/// One card with two panes: what you typed, and what the reader gets. The answer
/// is the largest thing on screen. Translation starts on its own after a pause,
/// so there is no submit button; the actions that only make sense once there is
/// a result appear underneath it.
class TranslateScreen extends ConsumerStatefulWidget {
  const TranslateScreen({super.key});

  @override
  ConsumerState<TranslateScreen> createState() => _TranslateScreenState();
}

class _TranslateScreenState extends ConsumerState<TranslateScreen>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _source;
  late final TextEditingController _context;
  final FlutterTts _tts = FlutterTts();
  final FocusNode _focus = FocusNode();

  late final AnimationController _reveal;
  late final Animation<double> _revealFade;
  bool _showContextField = false;

  @override
  void initState() {
    super.initState();
    _source = TextEditingController();
    _context = TextEditingController();
    _reveal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1,
    );
    _revealFade = CurvedAnimation(parent: _reveal, curve: Curves.easeOut);

    ref.listenManual(translationProvider, (previous, next) {
      if (_source.text != next.sourceText) {
        _source.text = next.sourceText;
        _source.selection =
            TextSelection.collapsed(offset: next.sourceText.length);
      }
      if (previous?.translatedText != next.translatedText &&
          next.translatedText.isNotEmpty) {
        _reveal
          ..value = 0
          ..forward();
      }
    });
  }

  @override
  void dispose() {
    _source.dispose();
    _context.dispose();
    _focus.dispose();
    _reveal.dispose();
    _tts.stop();
    super.dispose();
  }

  /// The bare language name: the region is visible in the picker, and above a
  /// paragraph it is noise.
  String _shortName(String name) {
    final item = _itemFor(name);
    if (item == null) return name;
    final space = item.name.indexOf(' (');
    return space == -1 ? item.name : item.name.substring(0, space);
  }

  LanguageItem? _itemFor(String name) {
    for (final item in WorldLanguages.list) {
      if (item.answersTo(name)) return item;
    }
    return null;
  }

  Future<void> _speak(String text, String languageName) async {
    if (text.isEmpty) return;
    HapticFeedback.selectionClick();
    final item = _itemFor(languageName);
    try {
      if (item != null && item.code != 'Auto') {
        await _tts.setLanguage(_ttsLocale(item.code));
      }
      await _tts.speak(text);
    } catch (_) {
      // A missing voice is not worth an error dialog.
    }
  }

  String _ttsLocale(String code) {
    const map = <String, String>{
      'en-US': 'en-US', 'en-UK': 'en-GB', 'en-AU': 'en-AU',
      'en-CA': 'en-CA', 'en-IN': 'en-IN', 'en-PH': 'en-PH',
      'es': 'es-ES', 'es-MX': 'es-MX', 'es-AR': 'es-AR',
      'es-PR': 'es-PR', 'es-CO': 'es-CO', 'es-CL': 'es-CL',
      'es-CU': 'es-CU', 'es-DO': 'es-DO',
      'fr': 'fr-FR', 'fr-CA': 'fr-CA', 'fr-BE': 'fr-BE', 'fr-CH': 'fr-CH',
      'de': 'de-DE', 'de-AT': 'de-AT', 'de-CH': 'de-CH',
      'pt-PT': 'pt-PT', 'pt-BR': 'pt-BR', 'pt-AO': 'pt-AO',
      'zh-CN': 'zh-CN', 'zh-TW': 'zh-TW', 'zh-HK': 'zh-HK',
      'hi-Latn': 'hi-IN',
    };
    return map[code] ?? code;
  }

  void _pickLanguage(bool isTarget) {
    final state = ref.read(translationProvider);
    final notifier = ref.read(translationProvider.notifier);
    LanguageSelectorSheet.show(
      context,
      isTarget ? state.targetLang : state.sourceLang,
      isTarget,
      (selected) => isTarget
          ? notifier.setLanguages(state.sourceLang, selected.name)
          : notifier.setLanguages(selected.name, state.targetLang),
    );
  }

  void _copy(String text) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l.copied),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _share(String text, BuildContext anchor) async {
    if (text.trim().isEmpty) return;
    final box = anchor.findRenderObject() as RenderBox?;
    final origin =
        box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      await Share.share(text, sharePositionOrigin: origin);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${context.l.errorSharing} ($error)')),
      );
    }
  }

  void _pasteFromClipboard(TranslationNotifier notifier) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    _source.text = text;
    notifier.setSourceText(text);
    HapticFeedback.lightImpact();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(translationProvider);
    final notifier = ref.read(translationProvider.notifier);
    final templates = ref.watch(contextsProvider);
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final accent = theme.colorScheme.primary;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _focus.unfocus(),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            inset,
            topInset + Tokens.s2,
            inset,
            Tokens.s6 + floatingBarInset(context) + Tokens.s4,
          ),
          children: [
            // Language pair, drawn with the same platform controls used on the
            // other pages: a pill on each side and the swap between them.
            Row(
              children: [
                Expanded(
                  child: _LanguagePill(
                    item: _itemFor(state.sourceLang),
                    fallback: state.sourceLang,
                    caption: 'From',
                    onTap: () => _pickLanguage(false),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: GlassControlBar(
                    controls: const [
                      GlassControl(action: 'swap', symbol: 'arrow.left.arrow.right'),
                    ],
                    onAction: (_) => notifier.swapLanguages(),
                  ),
                ),
                Expanded(
                  child: _LanguagePill(
                    item: _itemFor(state.targetLang),
                    fallback: state.targetLang,
                    caption: 'To',
                    onTap: () => _pickLanguage(true),
                    alignEnd: true,
                  ),
                ),
              ],
            ),

            const SizedBox(height: Tokens.s3),

            // The card.
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: Tokens.hairline(context)),
              ),
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Upper pane.
                  Row(
                    children: [
                      LanguageFlag(
                        emoji: _itemFor(state.sourceLang)?.flag ?? '',
                        size: 13,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        (state.sourceLang == 'Auto'
                                ? 'Auto'
                                : _shortName(state.sourceLang))
                            .toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Tokens.textTertiary(context),
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      if (_source.text.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            _source.clear();
                            notifier.setSourceText('');
                          },
                          child: Icon(
                            CupertinoIcons.xmark,
                            size: 13,
                            color: Tokens.textTertiary(context),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _source,
                    focusNode: _focus,
                    maxLines: 6,
                    minLines: 2,
                    textAlignVertical: TextAlignVertical.top,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: notifier.setSourceText,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w400,
                      height: 1.32,
                      letterSpacing: -0.3,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Type or paste',
                      hintStyle: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w400,
                        height: 1.32,
                        letterSpacing: -0.3,
                        color: Tokens.textTertiary(context),
                      ),
                      filled: false,
                      isCollapsed: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      prefixIconConstraints:
                          const BoxConstraints(minWidth: 0, minHeight: 0),
                      suffixIconConstraints:
                          const BoxConstraints(minWidth: 0, minHeight: 0),
                    ),
                  ),

                  const SizedBox(height: 16),
                  Divider(height: 1, color: Tokens.hairline(context)),
                  const SizedBox(height: 14),

                  // Lower pane.
                  Row(
                    children: [
                      LanguageFlag(
                        emoji: _itemFor(state.targetLang)?.flag ?? '',
                        size: 13,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _shortName(state.targetLang).toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Tokens.textTertiary(context),
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      if (state.isLoading)
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CupertinoActivityIndicator(),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _AnswerText(
                    state: state,
                    reveal: _revealFade,
                    accent: accent,
                  ),
                ],
              ),
            ),

            const SizedBox(height: Tokens.s2),

            // Actions. Each is one platform control, so they carry the same
            // material as the rest of the app instead of a second visual language.
            if (state.translatedText.isNotEmpty)
              Row(
                children: [
                  Expanded(
                    child: GlassControlBar(
                      controls: const [
                        GlassControl(
                          action: 'copy',
                          symbol: 'doc.on.doc',
                          label: 'Copy',
                        ),
                      ],
                      onAction: (_) => _copy(state.translatedText),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GlassControlBar(
                    controls: const [
                      GlassControl(action: 'speak', symbol: 'speaker.wave.2'),
                    ],
                    onAction: (_) =>
                        _speak(state.translatedText, state.targetLang),
                  ),
                  const SizedBox(width: 6),
                  Builder(
                    builder: (anchor) => GlassControlBar(
                      controls: const [
                        GlassControl(action: 'share', symbol: 'square.and.arrow.up'),
                      ],
                      onAction: (_) => _share(state.translatedText, anchor),
                    ),
                  ),
                ],
              ),

            if (state.ban != null) ...[
              const SizedBox(height: Tokens.s3),
              _BanNotice(ban: state.ban!),
            ],

            const SizedBox(height: Tokens.s4),

            // Situation, with the shortcut to manage them.
            Row(
              children: [
                Icon(
                  CupertinoIcons.chat_bubble_2,
                  size: 13,
                  color: Tokens.textTertiary(context),
                ),
                const SizedBox(width: 6),
                Text(
                  'SITUATION',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Tokens.textTertiary(context),
                    letterSpacing: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () =>
                      ref.read(tabIndexProvider.notifier).state = 1,
                  child: Text(
                    'Manage',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.primary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Tokens.s2),
            _Situation(
              templates: templates,
              controller: _context,
              expanded: _showContextField,
              selected: state.userContext,
              onToggle: () =>
                  setState(() => _showContextField = !_showContextField),
              onSelect: (text) {
                if (text == state.userContext) {
                  notifier.setUserContext('');
                  _context.clear();
                } else {
                  notifier.setUserContext(text);
                  _context.text = text;
                }
              },
              onChanged: notifier.setUserContext,
            ),

            const SizedBox(height: Tokens.s3),

            // Secondary actions for the field itself.
            Row(
              children: [
                _FieldAction(
                  icon: CupertinoIcons.doc_on_clipboard,
                  label: 'Paste',
                  onTap: () => _pasteFromClipboard(notifier),
                ),
                _FieldAction(
                  icon: CupertinoIcons.xmark_circle,
                  label: 'Clear',
                  onTap: () {
                    _source.clear();
                    notifier.setSourceText('');
                    _focus.unfocus();
                  },
                ),
                _FieldAction(
                  icon: CupertinoIcons.keyboard_chevron_compact_down,
                  label: 'Done',
                  onTap: () => _focus.unfocus(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A language on one side of the pair, with a caption above it.
class _LanguagePill extends StatelessWidget {
  final LanguageItem? item;
  final String fallback;
  final String caption;
  final VoidCallback onTap;
  final bool alignEnd;

  const _LanguagePill({
    required this.item,
    required this.fallback,
    required this.caption,
    required this.onTap,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = item?.name ?? fallback;
    final isAuto = item?.code == 'Auto';

    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Tokens.radiusControl),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            crossAxisAlignment:
                alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Text(
                caption.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Tokens.textTertiary(context),
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisAlignment:
                    alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
                children: [
                  if (!isAuto && item != null) ...[
                    LanguageFlag(emoji: item!.flag, size: 17),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                  Icon(
                    CupertinoIcons.chevron_down,
                    size: 10,
                    color: Tokens.textTertiary(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The translation, set large, with a rule marking it as the answer.
class _AnswerText extends StatelessWidget {
  final TranslationState state;
  final Animation<double> reveal;
  final Color accent;

  const _AnswerText({
    required this.state,
    required this.reveal,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (state.errorMessage != null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(CupertinoIcons.exclamationmark_circle,
              size: 16, color: theme.colorScheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              state.errorMessage!,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.error),
            ),
          ),
        ],
      );
    }

    if (state.translatedText.isEmpty) {
      return Text(
        context.l.resultPlaceholder,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w400,
          color: Tokens.textTertiary(context),
          height: 1.3,
        ),
      );
    }

    return FadeTransition(
      opacity: reveal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 3,
            height: 22,
            margin: const EdgeInsets.only(top: 5, right: 12),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: SelectableText(
              state.translatedText,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w500,
                height: 1.3,
                letterSpacing: -0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Situation extends StatelessWidget {
  final List<dynamic> templates;
  final TextEditingController controller;
  final bool expanded;
  final String selected;
  final VoidCallback onToggle;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onChanged;

  const _Situation({
    required this.templates,
    required this.controller,
    required this.expanded,
    required this.selected,
    required this.onToggle,
    required this.onSelect,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final matchesPreset =
        templates.any((t) => (t.contextText as String) == selected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final template in templates) ...[
                _Pill(
                  label: template.title as String,
                  selected: selected == template.contextText,
                  onTap: () => onSelect(template.contextText as String),
                ),
                const SizedBox(width: 6),
              ],
              _Pill(
                label: expanded || (selected.isNotEmpty && !matchesPreset)
                    ? 'Own words'
                    : 'Add context',
                icon: CupertinoIcons.pencil,
                selected: expanded || (selected.isNotEmpty && !matchesPreset),
                onTap: onToggle,
              ),
            ],
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: Tokens.s2),
          TextField(
            controller: controller,
            onChanged: onChanged,
            minLines: 1,
            maxLines: 3,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            style: theme.textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: 'Who is reading this?',
              hintStyle: theme.textTheme.bodyMedium
                  ?.copyWith(color: Tokens.textTertiary(context)),
              prefixIcon: Icon(CupertinoIcons.chat_bubble_text,
                  size: 14, color: accent),
              prefixIconConstraints:
                  const BoxConstraints(minWidth: 24, minHeight: 0),
            ),
          ),
        ],
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback onTap;

  const _Pill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : null,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.45)
                : Tokens.hairline(context),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon,
                  size: 11,
                  color: selected ? accent : Tokens.textSecondary(context)),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: selected ? accent : Tokens.textSecondary(context),
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A labelled action under the field.
class _FieldAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _FieldAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Tokens.radiusControl),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Icon(icon, size: 18, color: Tokens.textSecondary(context)),
              const SizedBox(height: 3),
              Text(
                label,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: Tokens.textSecondary(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BanNotice extends StatelessWidget {
  final BanInfo ban;

  const _BanNotice({required this.ban});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRu = Localizations.localeOf(context).languageCode == 'ru';
    final expires = ban.expiresAtDate?.toLocal();
    final deadline = expires == null
        ? null
        : '${expires.day.toString().padLeft(2, '0')}.'
            '${expires.month.toString().padLeft(2, '0')}.${expires.year}';

    return Container(
      padding: const EdgeInsets.all(Tokens.s3),
      decoration: BoxDecoration(
        color: theme.colorScheme.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(Tokens.radiusControl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ban.isPermanent
                ? (isRu ? 'Доступ закрыт' : 'Access revoked')
                : (isRu ? 'Доступ приостановлен' : 'Access suspended'),
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.error),
          ),
          if (deadline != null)
            Text('${isRu ? 'До' : 'Until'}: $deadline',
                style: theme.textTheme.bodySmall),
          if (ban.reason.isNotEmpty)
            Text('${isRu ? 'Причина' : 'Reason'}: ${ban.reason}',
                style: theme.textTheme.bodySmall),
          if (ban.warningMessage.isNotEmpty)
            Text(ban.warningMessage, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
