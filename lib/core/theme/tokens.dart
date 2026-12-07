import 'package:flutter/material.dart';

/// Design tokens for Slowglot.
///
/// Two surfaces only: [surface] for content and [surfaceRaised] for the one
/// interactive layer that sits on top of it (the tab bar, a sheet header).
/// Nothing here is translucent wallpaper - the interface is legible paper, and
/// depth comes from a hairline and one soft shadow.
class Tokens {
  Tokens._();

  // ── Radius ────────────────────────────────────────────────────────────────
  /// Controls: buttons, fields, chips.
  static const double radiusControl = 14;

  /// Containers: cards, sheets, grouped sections.
  static const double radiusContainer = 20;

  /// Sheets presented from the bottom edge.
  static const double radiusSheet = 28;

  // ── Spacing ───────────────────────────────────────────────────────────────
  /// 4-point scale. Every gap on screen comes from one of these.
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s7 = 28;
  static const double s8 = 32;
  static const double s10 = 40;

  /// Horizontal page inset. Wider on tablets and desktop.
  static double pageInset(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 900) return 48;
    if (width >= 600) return 32;
    return 20;
  }

  // ── Type ──────────────────────────────────────────────────────────────────
  /// The type scale is the platform's own, so text follows the user's text
  /// size setting instead of fighting it. Weight carries hierarchy, colour
  /// stays for one job only.
  static TextTheme textTheme(BuildContext context) {
    final base = Theme.of(context).textTheme;
    return base.copyWith(
      displaySmall: base.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.8),
      headlineSmall: base.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
      titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: base.bodyLarge?.copyWith(height: 1.45),
      bodyMedium: base.bodyMedium?.copyWith(height: 1.45),
      labelLarge: base.labelLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0),
    );
  }

  // ── Colour ────────────────────────────────────────────────────────────────
  static Color surface(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF141416)
          : Colors.white;

  static Color surfaceRaised(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF1D1D20)
          : const Color(0xFFF7F7F9);

  static Color hairline(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF2C2C30)
          : const Color(0xFFE6E6EA);

  /// Secondary text: captions, metadata. Contrast checked against both
  /// surfaces in both modes.
  static Color textSecondary(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFA0A0A8)
          : const Color(0xFF6E6E76);

  static Color textTertiary(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF71717A)
          : const Color(0xFF9A9AA2);

  /// The one elevation shadow in the app. Neutral, never coloured.
  static List<BoxShadow> cardShadow(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const []
          : const [
              BoxShadow(
                color: Color(0x0D000000),
                blurRadius: 12,
                offset: Offset(0, 3),
              ),
            ];
}
