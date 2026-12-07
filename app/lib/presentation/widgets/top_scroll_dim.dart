import 'package:flutter/material.dart';

/// The scroll edge treatment at the top of a scrolling page.
///
/// On iOS 26 content passing under the status bar is dimmed so the clock and
/// indicators stay readable. Flutter renders its own scroll views, so the
/// platform cannot apply that to them and it has to be drawn here.
///
/// This is a fade only: no blur, no glass. It is transparent at rest and fades
/// in once the list moves.
class TopScrollDim extends StatelessWidget {
  final bool visible;
  final double height;

  const TopScrollDim({
    super.key,
    required this.visible,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                background.withValues(alpha: 0.95),
                background.withValues(alpha: 0.70),
                background.withValues(alpha: 0.25),
                background.withValues(alpha: 0),
              ],
              stops: const [0.0, 0.35, 0.70, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows [TopScrollDim] while a scrollable is away from its top edge.
///
/// The fade state lives in a [ValueNotifier] that only the overlay listens to.
/// Rebuilding the page on every scroll notification is what made scrolling
/// stutter: the list, its stream and every card were rebuilt for a change that
/// only affects one thin strip of pixels.
class TopScrollDimOverlay extends StatefulWidget {
  final double height;

  const TopScrollDimOverlay({super.key, required this.height});

  @override
  State<TopScrollDimOverlay> createState() => _TopScrollDimOverlayState();
}

class _TopScrollDimOverlayState extends State<TopScrollDimOverlay> {
  final ValueNotifier<bool> _visible = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _visible.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<bool>(
        valueListenable: _visible,
        builder: (context, visible, child) =>
            TopScrollDim(visible: visible, height: widget.height),
      ),
    );
  }
}

/// Wraps a scrollable and reports its offset without rebuilding it.
///
/// The callback receives a plain bool, so the caller can update a notifier
/// instead of calling `setState`.
class ScrollOffsetReporter extends StatelessWidget {
  final Widget child;
  final ValueChanged<bool> onScrolledChanged;

  const ScrollOffsetReporter({
    super.key,
    required this.child,
    required this.onScrolledChanged,
  });

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        // Only depth changes matter; a threshold keeps rounding noise out.
        onScrolledChanged(notification.metrics.pixels > 3);
        return false;
      },
      child: child,
    );
  }
}
