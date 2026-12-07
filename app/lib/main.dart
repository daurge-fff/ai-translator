import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/l10n/app_strings.dart';
import 'core/navigation/shell_route_observer.dart';
import 'core/l10n/locale_provider.dart';
import 'core/theme/app_theme.dart';
import 'presentation/auth/auth_screen.dart';
import 'presentation/contexts/contexts_screen.dart';
import 'presentation/history/history_screen.dart';
import 'presentation/profile/profile_screen.dart';
import 'presentation/translate/translate_screen.dart';
import 'presentation/widgets/glass_tab_bar.dart';
import 'providers/auth_provider.dart';
import 'providers/tab_provider.dart';
import 'providers/theme_provider.dart';

/// Notifies the shell when a page is pushed above it.
final shellRoutes = ShellRouteObserver();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const ProviderScope(
      child: ContextualTranslatorApp(),
    ),
  );
}

class _NoScrollbarBehavior extends ScrollBehavior {
  @override
  Widget buildScrollbar(
      BuildContext context, Widget child, ScrollableDetails details) {
    return child;
  }
}

class ContextualTranslatorApp extends ConsumerWidget {
  const ContextualTranslatorApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeState = ref.watch(themeProvider);
    final locale = ref.watch(localeProvider);
    // The chosen accent reaches every control through ColorScheme.primary.
    final accent = themeState.effectiveAccent;

    return MaterialApp(
      title: 'Slowglot',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(accent),
      darkTheme: AppTheme.darkTheme(accent),
      themeMode: themeState.themeMode,
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ru')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      scrollBehavior: _NoScrollbarBehavior(),
      navigatorObservers: [shellRoutes],
      home: const RootAuthRouter(),
    );
  }
}

class RootAuthRouter extends ConsumerStatefulWidget {
  const RootAuthRouter({super.key});

  @override
  ConsumerState<RootAuthRouter> createState() => _RootAuthRouterState();
}

class _RootAuthRouterState extends ConsumerState<RootAuthRouter> {
  bool _restoring = true;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    await ref.read(authProvider.notifier).restoreSession();
    if (mounted) setState(() => _restoring = false);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider);

    // While the keychain is read, show the background only: flashing the
    // sign-in screen at a returning user is worse than a blank frame.
    if (_restoring) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      );
    }
    if (!user.isAuthenticated) return const AuthScreen();
    return const MainNavigationShell();
  }
}

/// The app shell.
///
/// Each platform gets its own bottom bar, because they are genuinely different
/// controls: `CupertinoTabBar` on Apple platforms (translucent, hairline
/// separator, SF Symbols, the platform's own press behaviour) and Material 3
/// `NavigationBar` on Android (pill indicator, tonal surface, ripple). A
/// hand-drawn bar imitating one of them reads as foreign on both.
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell>
    with WidgetsBindingObserver {

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A ban may have been lifted or added elsewhere; reflect it on return.
    if (state == AppLifecycleState.resumed) {
      ref.read(authProvider.notifier).refreshBanStatus();
    }
  }

  void _select(int index) {
    if (index == ref.read(tabIndexProvider)) return;
    ref.read(tabIndexProvider.notifier).state = index;
    if (index == 3) {
      ref.read(authProvider.notifier).refreshBanStatus();
    }
  }

  List<Widget> get _screens => const [
        TranslateScreen(),
        ContextsScreen(),
        HistoryScreen(),
        ProfileScreen(),
      ];

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(tabIndexProvider);
    final isApple = Theme.of(context).platform == TargetPlatform.iOS;
    final l = context.l;
    final accent = Theme.of(context).colorScheme.primary;

    final bodies = IndexedStack(
      index: currentIndex,
      children: _screens,
    );

    if (isApple) {
      // The native bar floats over the content: content extends underneath so
      // the glass has something to refract, exactly like a system tab bar.
      return Scaffold(
        extendBody: true,
        body: bodies,
        bottomNavigationBar: ValueListenableBuilder<int>(
          valueListenable: shellRoutes.depth,
          builder: (context, depth, _) => GlassTabBar(
            hidden: depth > 0,
            selectedIndex: currentIndex,
            onSelected: _select,
            accent: accent,
            items: [
              GlassTabItem(symbol: 'text.bubble', label: l.navTranslate),
              GlassTabItem(symbol: 'bookmark', label: l.navContexts),
              GlassTabItem(symbol: 'clock', label: l.navHistory),
              GlassTabItem(symbol: 'person', label: l.navProfile),
            ],
          fallback: CupertinoTabBar(
              currentIndex: currentIndex,
              onTap: _select,
              activeColor: accent,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              items: [
                BottomNavigationBarItem(
                  icon: const Icon(CupertinoIcons.captions_bubble),
                  activeIcon: const Icon(CupertinoIcons.captions_bubble_fill),
                  label: l.navTranslate,
                ),
                BottomNavigationBarItem(
                  icon: const Icon(CupertinoIcons.bookmark),
                  activeIcon: const Icon(CupertinoIcons.bookmark_fill),
                  label: l.navContexts,
                ),
                BottomNavigationBarItem(
                  icon: const Icon(CupertinoIcons.clock),
                  activeIcon: const Icon(CupertinoIcons.clock_fill),
                  label: l.navHistory,
                ),
                BottomNavigationBarItem(
                  icon: const Icon(CupertinoIcons.person),
                  activeIcon: const Icon(CupertinoIcons.person_fill),
                  label: l.navProfile,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: bodies,
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: _select,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.translate_outlined),
            selectedIcon: const Icon(Icons.translate),
            label: l.navTranslate,
          ),
          NavigationDestination(
            icon: const Icon(Icons.bookmarks_outlined),
            selectedIcon: const Icon(Icons.bookmarks),
            label: l.navContexts,
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: const Icon(Icons.history),
            label: l.navHistory,
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: const Icon(Icons.person),
            label: l.navProfile,
          ),
        ],
      ),
    );
  }
}
