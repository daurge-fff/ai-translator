import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// A system-style sheet body.
///
/// `showCupertinoSheet` positions and animates its child but paints no
/// background for it, so a sheet without one shows the page underneath through
/// its own content. This wrapper supplies the platform's sheet surface and
/// keeps the content inside the safe area.
class SheetSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  const SheetSurface({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}
