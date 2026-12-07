import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Height of the floating navigation bar, excluding the system bottom inset.
const double kNavBarHeight = 56;

/// Gap between the navigation bar and the system bottom edge (home indicator).
double navBarBottomGap(BuildContext context) {
  final platform = Theme.of(context).platform;
  final isApple = platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  return isApple ? 8 : 4;
}

/// Space a floating bottom bar takes from the content, including the system
/// inset. Screens add this as bottom padding so nothing hides underneath.
double floatingBarInset(BuildContext context) {
  final mediaQuery = MediaQuery.of(context);
  // 56 bar + 8 gap above the system inset + the inset itself.
  return 56 + 8 + mediaQuery.padding.bottom;
}

/// Total vertical space the floating navigation bar occupies, including the
/// system inset. Screens use this as bottom padding so their own pinned bars
/// are never hidden underneath the navigation bar.
double navBarSpace(BuildContext context) {
  final mediaQuery = MediaQuery.of(context);
  return kNavBarHeight + navBarBottomGap(context) + mediaQuery.padding.bottom;
}

/// Top inset for page content.
///
/// On mobile the status bar / Dynamic Island inset is used so readable content
/// stays clear of it, while the background remains edge-to-edge (immersive).
/// On desktop there is no system top inset, so a comfortable margin is added
/// instead so pages don't start flush against the window title bar.
double contentTopInset(BuildContext context,
    {double mobileExtra = 8, double desktop = 20}) {
  final top = MediaQuery.of(context).padding.top;
  final isDesktop = kIsWeb
      ? false
      : defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux;
  return top + (isDesktop ? desktop : mobileExtra);
}
