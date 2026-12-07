import 'package:flutter/material.dart';

/// Tracks how many routes sit above the app shell.
///
/// The native tab bar is a platform view, composited by the engine in its own
/// layer. During a route push it kept drawing for a frame after Flutter had
/// moved the page, which showed as a sliver of the bar hanging over the new
/// screen. Counting routes lets the shell remove the bar from the tree entirely
/// while a full-screen page is on top, instead of masking it.
class ShellRouteObserver extends NavigatorObserver {
  final ValueNotifier<int> depth = ValueNotifier<int>(0);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) depth.value = depth.value + 1;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && depth.value > 0) {
      depth.value = depth.value - 1;
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && depth.value > 0) {
      depth.value = depth.value - 1;
    }
  }
}
