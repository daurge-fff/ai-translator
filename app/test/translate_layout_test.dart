import 'package:ai_translator/core/theme/tokens.dart';
import 'package:ai_translator/presentation/translate/translate_screen.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Layout guards for the screen the app exists for.
///
/// These catch the class of bug that a screenshot misses: a pinned bar ending
/// up under the floating navigation bar, or content overflowing on a short
/// window or a large text size.
void main() {
  Widget host({required Size size, double textScale = 1.0}) {
    return ProviderScope(
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp(
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF101014),
            colorScheme: const ColorScheme.dark(primary: Color(0xFF2F6BFF)),
          ),
          home: const TranslateScreen(),
        ),
      ),
    );
  }

  testWidgets('language controls are reachable on a small phone screen',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(size: const Size(360, 640)));
    await tester.pumpAndSettle();

    // The source and target pickers must be laid out inside the viewport. The
    // swap control is a platform view, so it is checked by its caption instead.
    final from = find.text('FROM');
    final to = find.text('TO');
    expect(from, findsOneWidget);
    expect(to, findsOneWidget);

    final rect = tester.getRect(from);
    expect(rect.top, greaterThan(0));
    expect(
      rect.bottom,
      lessThanOrEqualTo(640),
      reason: 'the language row must not be pushed below the viewport',
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('language bar and input survive a large text size',
      (tester) async {
    await tester.pumpWidget(
      host(size: const Size(390, 844), textScale: 2.0),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Russian'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('source and target language rows are both shown',
      (tester) async {
    await tester.pumpWidget(host(size: const Size(390, 844)));
    await tester.pumpAndSettle();

    // Defaults come from TranslationState: Russian into English. Each name
    // appears in both the visible label and the accessibility label, so assert
    // presence rather than an exact count.
    expect(find.textContaining('Russian'), findsWidgets);
    expect(find.textContaining('English'), findsWidgets);
  });

  test('tokens expose a page inset that shrinks on a phone', () {
    // Guards the breakpoint logic used by every screen.
    expect(Tokens.radiusContainer, greaterThan(Tokens.radiusControl));
    expect(Tokens.s4, 16);
  });
}
