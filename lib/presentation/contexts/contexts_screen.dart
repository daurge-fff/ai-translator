import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/layout.dart';
import '../../core/theme/tokens.dart';
import '../../providers/contexts_provider.dart';
import '../../providers/tab_provider.dart';
import '../../providers/translation_provider.dart';
import '../widgets/glass_control_bar.dart';
import '../widgets/system_empty_state.dart';
import '../widgets/top_scroll_dim.dart';
import 'context_editor_sheet.dart';

/// Saved situations.
///
/// Tapping a card edits it. The round button on each card applies the situation
/// and takes the user to the translator, which is the only reason to apply one.
/// Edit mode adds selection and a delete action; it is the only time a delete
/// button exists.
class ContextsScreen extends ConsumerStatefulWidget {
  const ContextsScreen({super.key});

  @override
  ConsumerState<ContextsScreen> createState() => _ContextsScreenState();
}

class _ContextsScreenState extends ConsumerState<ContextsScreen> {
  final ValueNotifier<bool> _scrolled = ValueNotifier<bool>(false);
  bool _selecting = false;
  final Set<int> _selected = {};

  @override
  void dispose() {
    _scrolled.dispose();
    super.dispose();
  }

  void _apply(String contextText) {
    HapticFeedback.lightImpact();
    ref.read(translationProvider.notifier).setUserContext(contextText);
    ref.read(tabIndexProvider.notifier).state = translateTab;
  }

  void _toggleEdit() {
    setState(() {
      _selecting = !_selecting;
      _selected.clear();
    });
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) return;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('Delete situations?'),
        content: Text(
          _selected.length == 1
              ? 'This situation will be removed.'
              : '${_selected.length} situations will be removed.',
        ),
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

    final notifier = ref.read(contextsProvider.notifier);
    for (final id in _selected) {
      await notifier.deleteTemplate(id);
    }
    if (mounted) {
      setState(() {
        _selected.clear();
        _selecting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(contextsProvider);
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);
    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      body: Stack(
        children: [
          ScrollOffsetReporter(
            onScrolledChanged: (value) {
              if (_scrolled.value != value) _scrolled.value = value;
            },
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(height: topInset + 58),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, 0, inset, 0),
                    child: Text(
                      context.l.contextsTitle,
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                      ),
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, 0, inset, Tokens.s3),
                    child: Text(
                      _selecting
                          ? (_selected.isEmpty
                              ? 'Select situations to delete'
                              : '${_selected.length} selected')
                          : 'Tap to edit. Use the round button to translate '
                              'with it.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: _selecting
                            ? theme.colorScheme.primary
                            : Tokens.textTertiary(context),
                      ),
                    ),
                  ),
                ),

                if (templates.isEmpty)
                  SliverToBoxAdapter(
                    child: SystemEmptyState(
                      symbol: 'text.bubble',
                      title: 'No situations yet',
                      message: 'A situation changes who a translation is for. '
                          'Save the ones you write in most.',
                      actionTitle: 'Add a situation',
                      onAction: () => ContextEditorSheet.show(context),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final item = templates[index];
                        final card = _SituationCard(
                          title: item.title,
                          detail: item.contextText,
                          selecting: _selecting,
                          selected:
                              item.id != null && _selected.contains(item.id),
                          onTap: () {
                            if (_selecting) {
                              if (item.id == null) return;
                              HapticFeedback.selectionClick();
                              setState(() {
                                if (!_selected.remove(item.id)) {
                                  _selected.add(item.id!);
                                }
                              });
                              return;
                            }
                            // A tap opens the editor; applying is the round
                            // button's job.
                            ContextEditorSheet.show(context, existingItem: item);
                          },
                          onUse: () => _apply(item.contextText),
                        );

                        if (_selecting) return card;

                        return Dismissible(
                          key: ValueKey('context-${item.id}-${item.title}'),
                          direction: DismissDirection.endToStart,
                          confirmDismiss: (_) async => item.id != null,
                          onDismissed: (_) {
                            if (item.id != null) {
                              ref
                                  .read(contextsProvider.notifier)
                                  .deleteTemplate(item.id!);
                            }
                          },
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: Tokens.s6),
                            color: Theme.of(context)
                                .colorScheme
                                .error
                                .withValues(alpha: 0.14),
                            child: Icon(
                              CupertinoIcons.trash,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                          child: card,
                        );
                      },
                      childCount: templates.length,
                    ),
                  ),

                SliverToBoxAdapter(
                  child:
                      SizedBox(height: Tokens.s8 + floatingBarInset(context)),
                ),
              ],
            ),
          ),

          // Pinned actions. The delete button exists only while editing, and the
          // add button is replaced by it.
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
                    onAction: (_) => _toggleEdit(),
                  ),
                  const Spacer(),
                  if (_selecting && _selected.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GlassControlBar(
                        controls: const [
                          GlassControl(
                            action: 'delete',
                            symbol: 'trash',
                            selected: true,
                          ),
                        ],
                        onAction: (_) => _deleteSelected(),
                      ),
                    ),
                  if (!_selecting)
                    GlassControlBar(
                      controls: const [
                        GlassControl(action: 'add', symbol: 'plus'),
                      ],
                      onAction: (_) => ContextEditorSheet.show(context),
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
}

/// One saved situation.
class _SituationCard extends StatelessWidget {
  final String title;
  final String detail;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onUse;

  const _SituationCard({
    required this.title,
    required this.detail,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onUse,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);
    final accent = theme.colorScheme.primary;

    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 0, inset, Tokens.s2),
      child: Material(
        color: Tokens.surfaceRaised(context),
        borderRadius: BorderRadius.circular(Tokens.radiusContainer),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Tokens.s4, Tokens.s3, Tokens.s3,
                Tokens.s3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (selecting)
                  Padding(
                    padding: const EdgeInsets.only(right: Tokens.s3),
                    child: Icon(
                      selected
                          ? CupertinoIcons.checkmark_circle_fill
                          : CupertinoIcons.circle,
                      size: 21,
                      color: selected ? accent : Tokens.textTertiary(context),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: Tokens.textSecondary(context)),
                      ),
                    ],
                  ),
                ),
                if (!selecting) ...[
                  const SizedBox(width: Tokens.s3),
                  // The apply control: a filled circle, so it reads as the one
                  // action on the card rather than as a second edit affordance.
                  Semantics(
                    button: true,
                    label: 'Use this situation',
                    child: GestureDetector(
                      onTap: onUse,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          CupertinoIcons.arrow_turn_up_right,
                          size: 18,
                          color: accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyRow extends StatelessWidget {
  final VoidCallback onAdd;

  const _EmptyRow({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        Tokens.pageInset(context),
        Tokens.s6,
        Tokens.pageInset(context),
        Tokens.s6,
      ),
      child: Container(
        padding: const EdgeInsets.all(Tokens.s5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Tokens.radiusContainer),
          border: Border.all(color: Tokens.hairline(context)),
        ),
        child: Column(
          children: [
            Icon(
              CupertinoIcons.chat_bubble_2,
              size: 24,
              color: Tokens.textTertiary(context),
            ),
            const SizedBox(height: Tokens.s3),
            Text(
              'A situation changes who a translation is for, not what it says. '
              'Save the ones you write in most.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: Tokens.textTertiary(context)),
            ),
            const SizedBox(height: Tokens.s3),
            TextButton(onPressed: onAdd, child: const Text('Add one')),
          ],
        ),
      ),
    );
  }
}
