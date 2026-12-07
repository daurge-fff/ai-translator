import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';

/// Form building blocks that follow the shape of the system's own forms.
///
/// Grouped rows on a raised surface, a label above each field, no underlines and
/// no outlined boxes: on iOS a text field inside a form is a plain row with a
/// placeholder, and the grouping is what carries the structure.

/// A group of rows on one surface, with dividers between them.
class FormSection extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;

  const FormSection({
    super.key,
    this.header,
    this.footer,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, Tokens.s4, 16, Tokens.s2),
            child: Text(
              header!.toUpperCase(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: Tokens.textSecondary(context),
                letterSpacing: 0.4,
              ),
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: Tokens.surfaceRaised(context),
            borderRadius: BorderRadius.circular(Tokens.radiusContainer),
          ),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i != children.length - 1)
                  Divider(
                    height: 1,
                    indent: 16,
                    color: Tokens.hairline(context),
                  ),
              ],
            ],
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, Tokens.s2, 16, 0),
            child: Text(
              footer!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: Tokens.textTertiary(context)),
            ),
          ),
      ],
    );
  }
}

/// One labelled field inside a [FormSection].
class FormFieldRow extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final int minLines;
  final int maxLines;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final Widget? trailing;

  const FormFieldRow({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.minLines = 1,
    this.maxLines = 1,
    this.keyboardType,
    this.onChanged,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, Tokens.s3, 16, Tokens.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: Tokens.textSecondary(context)),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: minLines,
                  maxLines: maxLines,
                  keyboardType: keyboardType,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: onChanged,
                  style: theme.textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: theme.textTheme.bodyLarge
                        ?.copyWith(color: Tokens.textTertiary(context)),
                    filled: false,
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ],
      ),
    );
  }
}

/// A row of mutually exclusive choices drawn as selectable chips.
class FormChoiceRow<T> extends StatelessWidget {
  final String label;
  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  const FormChoiceRow({
    super.key,
    required this.label,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, Tokens.s3, 16, Tokens.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: Tokens.textSecondary(context)),
          ),
          const SizedBox(height: Tokens.s2),
          Wrap(
            spacing: Tokens.s2,
            runSpacing: Tokens.s2,
            children: [
              for (final value in values)
                _Choice(
                  label: labelOf(value),
                  selected: value == selected,
                  onTap: () => onSelected(value),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : null,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.5)
                : Tokens.hairline(context),
          ),
        ),
        child: Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: selected ? accent : null,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

/// The primary and secondary actions at the bottom of a form sheet.
class FormActions extends StatelessWidget {
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final bool destructive;
  final VoidCallback onCancel;
  final String cancelLabel;

  const FormActions({
    super.key,
    required this.primaryLabel,
    required this.onPrimary,
    required this.onCancel,
    required this.cancelLabel,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 50,
          child: FilledButton(
            onPressed: onPrimary,
            style: FilledButton.styleFrom(
              backgroundColor:
                  destructive ? theme.colorScheme.error : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Tokens.radiusControl),
              ),
            ),
            child: Text(primaryLabel),
          ),
        ),
        const SizedBox(height: Tokens.s2),
        SizedBox(
          height: 50,
          child: TextButton(
            onPressed: onCancel,
            child: Text(cancelLabel),
          ),
        ),
      ],
    );
  }
}
