import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/languages.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/layout.dart';
import '../../core/theme/flag_cache.dart';
import '../../core/theme/tokens.dart';
import '../../data/local/database.dart';
import '../../providers/contexts_provider.dart';
import '../../providers/tab_provider.dart';
import '../../providers/translation_provider.dart';
import '../widgets/glass_control_bar.dart';
import '../widgets/system_empty_state.dart';
import '../widgets/system_search_field.dart';
import '../widgets/top_scroll_dim.dart';

/// Past translations.
///
/// Everything scrolls, including the title: on iOS 26 a large title is part of
/// the content, not chrome above it. The list runs edge to edge and passes
/// under the Dynamic Island, and a scroll edge effect keeps the status bar
/// legible while it does.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';

  bool _selecting = false;
  final Set<int> _selected = {};

  /// Drives the top fade without touching the rest of the page.
  final ValueNotifier<bool> _scrolled = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _scrolled.dispose();
    super.dispose();
  }

  Future<void> _confirmClear(AppDatabase db, {Set<int>? ids}) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(context.l.clearHistoryTitle),
        content: Text(context.l.clearHistoryMessage),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l.cancel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l.clear),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (ids == null) {
      await db.deleteAllTranslations();
    } else {
      for (final id in ids) {
        await db.deleteTranslation(id);
      }
    }
    if (mounted) {
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    }
  }

  LanguageItem? _itemFor(String name) {
    for (final item in WorldLanguages.list) {
      if (item.answersTo(name)) return item;
    }
    return null;
  }

  void _open(TranslationItem item) {
    if (_selecting) {
      setState(() {
        if (!_selected.remove(item.id)) _selected.add(item.id);
      });
      HapticFeedback.selectionClick();
      return;
    }
    ref.read(translationProvider.notifier).restore(
          sourceText: item.sourceText,
          translatedText: item.translatedText,
          sourceLang: item.sourceLang,
          targetLang: item.targetLang,
          userContext: item.userContext ?? '',
        );
    _searchFocus.unfocus();
    ref.read(tabIndexProvider.notifier).state = translateTab;
  }

  void _onControl(String action) {
    switch (action) {
      case 'edit':
        setState(() {
          _selecting = !_selecting;
          _selected.clear();
        });
      case 'delete':
        final db = ref.read(databaseProvider);
        if (_selecting && _selected.isNotEmpty) {
          _confirmClear(db, ids: _selected);
        } else {
          _confirmClear(db);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(databaseProvider);
    final contexts = ref.watch(contextsProvider);
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);
    final topInset = MediaQuery.paddingOf(context).top;

    String situationTitle(String? userContext) {
      if (userContext == null || userContext.isEmpty) return '';
      for (final c in contexts) {
        if (c.contextText == userContext) return c.title;
      }
      return userContext;
    }

    return Scaffold(
      body: Stack(
        children: [
          ScrollOffsetReporter(
            onScrolledChanged: (value) {
              if (_scrolled.value != value) _scrolled.value = value;
            },
            child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: SizedBox(height: topInset + 58),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding:
                      EdgeInsets.fromLTRB(inset, 0, inset, Tokens.s3),
                  child: SystemSearchField(
                    placeholder: context.l.historySearchHint,
                    onChanged: (value) =>
                        setState(() => _query = value.trim().toLowerCase()),
                    onSubmitted: () => _searchFocus.unfocus(),
                  ),
                ),
              ),

              SliverToBoxAdapter(
                child: Padding(
                  padding:
                      EdgeInsets.fromLTRB(inset, 0, inset, Tokens.s2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        context.l.historyTitle,
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.8,
                        ),
                      ),
                      if (_selecting) ...[
                        const SizedBox(width: Tokens.s3),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            _selected.isEmpty
                                ? 'Select items'
                                : '${_selected.length} selected',
                            style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.primary),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              SliverToBoxAdapter(
                child: StreamBuilder<List<TranslationItem>>(
                  stream: db.watchAllTranslations(),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(Tokens.s8),
                        child: Center(child: CupertinoActivityIndicator()),
                      );
                    }

                    var items = snapshot.data ?? [];
                    if (_query.isNotEmpty) {
                      items = items.where((item) {
                        return item.sourceText
                                .toLowerCase()
                                .contains(_query) ||
                            item.translatedText
                                .toLowerCase()
                                .contains(_query) ||
                            (item.userContext
                                    ?.toLowerCase()
                                    .contains(_query) ??
                                false);
                      }).toList();
                    }

                    if (items.isEmpty) {
                      return _Empty(
                        searching: _query.isNotEmpty,
                        message: _query.isNotEmpty
                            ? context.l.noResults
                            : context.l.historyEmpty,
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final item in items)
                          Builder(
                            builder: (context) {
                              final row = _buildRow(
                                context: context,
                                item: item,
                                situation: situationTitle(item.userContext),
                              );
                              if (_selecting) return row;
                              return Dismissible(
                                key: ValueKey(item.id),
                                direction: DismissDirection.endToStart,
                                onDismissed: (_) =>
                                    db.deleteTranslation(item.id),
                                background: Container(
                                  alignment: Alignment.centerRight,
                                  padding:
                                      const EdgeInsets.only(right: Tokens.s6),
                                  color: theme.colorScheme.error
                                      .withValues(alpha: 0.14),
                                  child: Icon(CupertinoIcons.trash,
                                      color: theme.colorScheme.error),
                                ),
                                child: row,
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
              ),

              SliverToBoxAdapter(
                child: SizedBox(height: Tokens.s8 + floatingBarInset(context)),
              ),
            ],
          ),
          ),

          // The controls stay put: they are the actions for the whole page, so
          // scrolling them out of reach was wrong.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                inset,
                topInset + Tokens.s2,
                inset,
                Tokens.s2,
              ),
              child: Row(
                children: [
                  GlassControlBar(
                    controls: [
                      GlassControl(
                        action: 'edit',
                        label: _selecting ? 'Done' : 'Edit',
                        selected: _selecting,
                      ),
                    ],
                    onAction: _onControl,
                  ),
                  const Spacer(),
                  GlassControlBar(
                    controls: [
                      GlassControl(
                        action: 'delete',
                        symbol: 'trash',
                        selected: _selecting && _selected.isNotEmpty,
                      ),
                    ],
                    onAction: _onControl,
                  ),
                ],
              ),
            ),
          ),

          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _scrolled,
              builder: (context, scrolled, _) => TopScrollDim(
                visible: scrolled,
                height: topInset + 64,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow({
    required BuildContext context,
    required TranslationItem item,
    required String situation,
  }) {
    return _HistoryCard(
      item: item,
      from: _itemFor(item.sourceLang),
      to: _itemFor(item.targetLang),
      situation: situation,
      selecting: _selecting,
      selected: _selected.contains(item.id),
      onTap: () => _open(item),
    );
  }
}

/// A relative stamp: time today, then yesterday, then the weekday.
String _whenLabel(DateTime created) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(created.year, created.month, created.day);
  final diff = today.difference(day).inDays;

  if (diff == 0) {
    return '${created.hour.toString().padLeft(2, '0')}:'
        '${created.minute.toString().padLeft(2, '0')}';
  }
  if (diff == 1) return 'Yesterday';
  if (diff < 7) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[created.weekday - 1];
  }
  return '${created.day.toString().padLeft(2, '0')}.'
      '${created.month.toString().padLeft(2, '0')}';
}

class _PairLabel extends StatelessWidget {
  final LanguageItem? from;
  final LanguageItem? to;
  final String sourceLang;
  final String targetLang;

  const _PairLabel({
    required this.from,
    required this.to,
    required this.sourceLang,
    required this.targetLang,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (from != null && from!.code != 'Auto') ...[
          LanguageFlag(emoji: from!.flag, size: 12),
          const SizedBox(width: 4),
        ],
        Text(
          from?.name ?? sourceLang,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: Tokens.textTertiary(context)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Icon(CupertinoIcons.arrow_right,
              size: 9, color: Tokens.textTertiary(context)),
        ),
        if (to != null) ...[
          LanguageFlag(emoji: to!.flag, size: 12),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            to?.name ?? targetLang,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: Tokens.textTertiary(context)),
          ),
        ),
      ],
    );
  }
}

/// One entry: its own surface, so a long translation reads as content rather
/// than as a row in a table.
class _HistoryCard extends StatelessWidget {
  final TranslationItem item;
  final LanguageItem? from;
  final LanguageItem? to;
  final String situation;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;

  const _HistoryCard({
    required this.item,
    required this.from,
    required this.to,
    required this.situation,
    required this.selecting,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 0, inset, Tokens.s2),
      child: Material(
        color: Tokens.surfaceRaised(context),
        borderRadius: BorderRadius.circular(Tokens.radiusContainer),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Tokens.s4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selecting)
                  Padding(
                    padding: const EdgeInsets.only(right: Tokens.s3),
                    child: Icon(
                      selected
                          ? CupertinoIcons.checkmark_circle_fill
                          : CupertinoIcons.circle,
                      size: 21,
                      color: selected
                          ? theme.colorScheme.primary
                          : Tokens.textTertiary(context),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _PairLabel(
                              from: from,
                              to: to,
                              sourceLang: item.sourceLang,
                              targetLang: item.targetLang,
                            ),
                          ),
                          Text(
                            _whenLabel(item.createdAt),
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: Tokens.textTertiary(context)),
                          ),
                        ],
                      ),
                      const SizedBox(height: Tokens.s3),
                      Text(
                        item.translatedText,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: Tokens.s2),
                      Text(
                        item.sourceText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: Tokens.textSecondary(context)),
                      ),
                      if (situation.isNotEmpty) ...[
                        const SizedBox(height: Tokens.s3),
                        Row(
                          children: [
                            Icon(CupertinoIcons.chat_bubble_2,
                                size: 10, color: theme.colorScheme.primary),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                situation,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.primary),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Nothing to show, rendered by the platform's own empty-state component.
class _Empty extends StatelessWidget {
  final String message;
  final bool searching;

  const _Empty({required this.message, this.searching = false});

  @override
  Widget build(BuildContext context) {
    return SystemEmptyState(
      symbol: searching ? 'magnifyingglass' : 'clock',
      title: searching ? 'No results' : 'No translations yet',
      message: message,
    );
  }
}
