import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/languages.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/flag_cache.dart';
import '../../core/theme/tokens.dart';
import '../../providers/theme_provider.dart';
import 'sheet_surface.dart';

/// Language picker, presented from the bottom edge.
///
/// A searchable list on the platform's own material: no blur, no gradient, no
/// icon tile. Each row is the English name with the language's own name under
/// it, which is the only pair that is unambiguous for all 119 entries.
class LanguageSelectorSheet extends ConsumerStatefulWidget {
  final String currentLanguage;
  final bool isTarget;
  final ValueChanged<LanguageItem> onSelected;

  /// Provided by [showCupertinoSheet] so the sheet can be dragged closed from
  /// the list inside it.
  final ScrollController? scrollController;

  const LanguageSelectorSheet({
    super.key,
    required this.currentLanguage,
    this.isTarget = false,
    required this.onSelected,
    this.scrollController,
  });

  static Future<void> show(
    BuildContext context,
    String currentLanguage,
    bool isTarget,
    ValueChanged<LanguageItem> onSelected,
  ) {
    // The system sheet: on iOS it scales the page behind, adds the grabber and
    // hands the drag-to-dismiss gesture to the platform. A Material bottom
    // sheet looks foreign next to a native tab bar.
    return showCupertinoSheet<void>(
      context: context,
      topGap: 0.06,
      scrollableBuilder: (context, scrollController) => LanguageSelectorSheet(
        currentLanguage: currentLanguage,
        isTarget: isTarget,
        onSelected: onSelected,
        scrollController: scrollController,
      ),
    );
  }

  @override
  ConsumerState<LanguageSelectorSheet> createState() =>
      _LanguageSelectorSheetState();
}

class _LanguageSelectorSheetState extends ConsumerState<LanguageSelectorSheet> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(themeProvider).effectiveAccent;
    final theme = Theme.of(context);

    final available = widget.isTarget
        ? WorldLanguages.list.where((lang) => lang.code != 'Auto')
        : WorldLanguages.list;

    final filtered = _query.isEmpty
        ? available.toList()
        : available.where((lang) => lang.matches(_query)).toList();

    return SheetSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              Tokens.pageInset(context),
              Tokens.s2,
              Tokens.pageInset(context),
              Tokens.s3,
            ),
            child: Text(
              widget.isTarget
                  ? context.l.targetLanguageTitle
                  : context.l.sourceLanguageTitle,
              style: theme.textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: Tokens.pageInset(context)),
            child: CupertinoSearchTextField(
              controller: _search,
              placeholder: context.l.searchLanguagesHint,
              onChanged: (value) => setState(() => _query = value.trim()),
              onSubmitted: (_) {},
            ),
          ),
          const SizedBox(height: Tokens.s2),
          Expanded(
            child: ListView.builder(
              controller: widget.scrollController,
              // Virtualised: 119 rows never all exist at once, and each flag is
              // only requested when its row is built.
              padding: EdgeInsets.only(
                top: Tokens.s2,
                bottom: MediaQuery.paddingOf(context).bottom + Tokens.s6,
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: filtered.length,
              itemBuilder: (context, index) {
                final item = filtered[index];
                final selected = widget.currentLanguage == item.name ||
                    item.answersTo(widget.currentLanguage);

                return _LanguageRow(
                  item: item,
                  selected: selected,
                  accent: accent,
                  onTap: () {
                    widget.onSelected(item);
                    Navigator.of(context).pop();
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageRow extends StatelessWidget {
  final LanguageItem item;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _LanguageRow({
    required this.item,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      selected: selected,
      button: true,
      label: '${item.name}. ${item.nativeName}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: Tokens.pageInset(context),
            vertical: Tokens.s3,
          ),
          child: Row(
            children: [
              _flag(context),
              const SizedBox(width: Tokens.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.name,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? accent : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      item.nativeName,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Tokens.textSecondary(context),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(CupertinoIcons.checkmark_alt, size: 20, color: accent),
            ],
          ),
        ),
      ),
    );
  }

  Widget _flag(BuildContext context) {
    if (item.code == 'Auto') {
      // "Detect language" is not a country: a globe names the action without
      // pretending to be a flag.
      return SizedBox(
        width: 24,
        height: 24,
        child: Icon(
          CupertinoIcons.globe,
          size: 20,
          color: Tokens.textSecondary(context),
        ),
      );
    }
    return LanguageFlag(emoji: item.flag, size: 24);
  }
}
