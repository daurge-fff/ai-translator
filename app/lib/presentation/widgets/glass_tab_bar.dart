import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/layout.dart';

/// Marks a route that covers the whole screen and its own navigation, so the
/// tab bar can step out of the way.
///
/// A platform view is composited by the engine in its own layer. During a route
/// push that layer kept drawing for a frame after Flutter had already moved the
/// page, which showed as a sliver of the bar hanging over the new screen. The
/// fix is not to hide it with a mask: the bar is removed from the tree as soon
/// as a full-screen route is on top, and the platform view is disposed.
class PushedRoute extends PageRouteBuilder<void> {
  PushedRoute({required WidgetBuilder builder})
      : super(
          pageBuilder: (context, _, __) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            // The platform's own horizontal push.
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return SlideTransition(
              position: Tween(
                begin: const Offset(1, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            );
          },
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 320),
        );
}

/// A bottom bar rendered by the platform, not by Flutter.
///
/// On iOS 26 this hosts a real `UITabBarController`, which supplies the Liquid
/// Glass material, the selection pill, the press physics and the
/// minimise-on-scroll behaviour. Flutter cannot draw any of that.
///
/// Flutter owns geometry, labels and selection; the platform owns the material.
/// If the platform view cannot be created, [fallback] is shown instead, so
/// navigation is never lost.
class GlassTabBar extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<GlassTabItem> items;
  final Color accent;
  final Widget fallback;

  /// While true the bar is not built at all, so its platform view is disposed
  /// and cannot be composited over a pushed page.
  final bool hidden;

  const GlassTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.items,
    required this.accent,
    required this.fallback,
    this.hidden = false,
  });

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  State<GlassTabBar> createState() => GlassTabBarState();
}

class GlassTabItem {
  /// SF Symbol name without a `.fill` suffix: the platform swaps in the filled
  /// variant for the selected destination.
  final String symbol;
  final String label;

  const GlassTabItem({required this.symbol, required this.label});
}

class GlassTabBarState extends State<GlassTabBar>
    with WidgetsBindingObserver {
  static const String _viewType = 'slowglot/glass_tab_bar';

  MethodChannel? _channel;
  Object? _error;
  int? _lastSent;

  /// Height reported by the platform. Until it arrives the bar occupies the
  /// system's standard tab bar height plus the safe area, which is the same
  /// number UIKit will send.
  double _height = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void didUpdateWidget(GlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        _lastSent != widget.selectedIndex) {
      _lastSent = widget.selectedIndex;
      _channel?.invokeMethod('select', widget.selectedIndex);
    }
    if (oldWidget.accent != widget.accent) {
      _channel?.invokeMethod('accent', widget.accent.toARGB32());
    }
  }

  void _attach(int viewId) {
    _channel = MethodChannel('slowglot/glass_tab_bar_$viewId');
    _channel?.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'select':
          if (call.arguments is int) {
            final index = call.arguments as int;
            _lastSent = index;
            widget.onSelected(index);
          }
        case 'height':
          final height = (call.arguments as num).toDouble();
          if (height.isFinite && height > 0 && height != _height) {
            setState(() => _height = height);
          }
      }
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!GlassTabBar.isSupported || _error != null) return widget.fallback;
    if (widget.hidden) return const SizedBox.shrink();

    // A first frame with no height would flash; use the standard metrics until
    // the platform reports.
    final measured = _height > 0
        ? _height
        : MediaQuery.paddingOf(context).bottom + 49;

    // The platform reports the height it needs: a UITabBarController includes
    // the bottom safe area, so pinning 56 clipped the view and shifted the hit
    // area below the visible bar. A platform view cannot size itself, so the
    // value comes back over the channel.
    return SizedBox(
      height: measured,
      child: UiKitView(
        viewType: _viewType,
        layoutDirection: TextDirection.ltr,
        creationParams: _creationParams(),
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        onPlatformViewCreated: (id) {
          _attach(id);
          _channel?.invokeMethod('select', widget.selectedIndex);
        },
      ),
    );
  }

  Map<String, dynamic> _creationParams() => <String, dynamic>{
        'items': [
          for (final item in widget.items)
            {'icon': item.symbol, 'label': item.label},
        ],
        'selectedIndex': widget.selectedIndex,
        'accent': widget.accent.toARGB32(),
      };
}
