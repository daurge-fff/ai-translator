import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/tokens.dart';
import '../../providers/contexts_provider.dart';
import '../widgets/sheet_surface.dart';

class ContextEditorSheet extends ConsumerStatefulWidget {
  final ContextTemplateModel? existingItem;
  final ScrollController? scrollController;

  const ContextEditorSheet({
    super.key,
    this.existingItem,
    this.scrollController,
  });

  static void show(BuildContext context, {ContextTemplateModel? existingItem}) {
    showCupertinoSheet<void>(
      context: context,
      topGap: 0.06,
      scrollableBuilder: (context, scrollController) => ContextEditorSheet(
        existingItem: existingItem,
        scrollController: scrollController,
      ),
    );
  }

  @override
  ConsumerState<ContextEditorSheet> createState() => _ContextEditorSheetState();
}

class _ContextEditorSheetState extends ConsumerState<ContextEditorSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.existingItem?.title ?? '');
    _textController = TextEditingController(text: widget.existingItem?.contextText ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);

    return SheetSurface(
      child: SingleChildScrollView(
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(inset, Tokens.s2, inset, Tokens.s5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.existingItem == null
                    ? context.l.newContextTemplate
                    : context.l.editContextTemplate,
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: Tokens.s4),
              Text(
                context.l.templateNameLabel,
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: Tokens.s2),
              TextField(
                controller: _titleController,
                textCapitalization: TextCapitalization.sentences,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(hintText: context.l.templateNameHint),
              ),
              const SizedBox(height: Tokens.s5),
              Text(
                context.l.templateDescLabel,
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: Tokens.s2),
              TextField(
                controller: _textController,
                minLines: 4,
                maxLines: 8,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                decoration: InputDecoration(hintText: context.l.templateDescHint),
              ),
              const SizedBox(height: Tokens.s3),
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: () {
                    if (_titleController.text.trim().isEmpty ||
                        _textController.text.trim().isEmpty) {
                      return;
                    }
                    final notifier = ref.read(contextsProvider.notifier);
                    if (widget.existingItem?.id != null) {
                      notifier.updateTemplate(
                        widget.existingItem!.id!,
                        _titleController.text,
                        _textController.text,
                      );
                    } else {
                      notifier.addTemplate(
                        _titleController.text,
                        _textController.text,
                      );
                    }
                    Navigator.pop(context);
                  },
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(Tokens.radiusControl),
                    ),
                  ),
                  child: Text(context.l.saveTemplate),
                ),
              ),
            ],
          ),
      ),
    );
  }
}
