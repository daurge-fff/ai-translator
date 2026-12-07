import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/layout.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/l10n/locale_provider.dart';
import '../../core/theme/flag_cache.dart';
import '../../core/theme/tokens.dart';
import '../../data/remote/api_client.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../admin/admin_screen.dart';
import '../widgets/glass_control_bar.dart';
import '../widgets/top_scroll_dim.dart';
import 'changelog_screen.dart';

/// Settings.
///
/// A pinned row of platform controls, a large title that scrolls, then the
/// account card and three groups: appearance, language and about. Everything
/// that can be a system control is one; nothing is drawn from scratch.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final ValueNotifier<bool> _scrolled = ValueNotifier<bool>(false);
  String _version = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _version = '${info.version} (${info.buildNumber})');
    } catch (_) {
      // A missing version label is not worth an error.
    }
  }

  @override
  void dispose() {
    _scrolled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider);
    final themeState = ref.watch(themeProvider);
    final theme = Theme.of(context);
    final inset = Tokens.pageInset(context);
    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      body: Stack(
        children: [
          ScrollOffsetReporter(
            onScrolledChanged: (value) {
              if (_scrolled.value != value) _scrolled.value = value;
            },
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: topInset + 58)),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, 0, inset, 0),
                    child: Text(
                      context.l.navProfile,
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                      ),
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s3, inset, 0),
                    child: _AccountCard(user: user),
                  ),
                ),

                if (user.ban != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(inset, Tokens.s3, inset, 0),
                      child: _BanLine(ban: user.ban!),
                    ),
                  ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s5, inset, 0),
                    child: Text(
                      'Appearance',
                      style: _sectionStyle(context),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s2, inset, 0),
                    child: Row(
                      children: [
                        for (final mode in ThemeMode.values) ...[
                          Expanded(
                            child: _ThemeTile(
                              mode: mode,
                              selected: themeState.themeMode == mode,
                            ),
                          ),
                          if (mode != ThemeMode.dark)
                            const SizedBox(width: Tokens.s2),
                        ],
                      ],
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s4, inset, 0),
                    child: _AccentRow(current: themeState.accentColor),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s5, inset, 0),
                    child: Text(
                      'Language',
                      style: _sectionStyle(context),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s2, inset, 0),
                    child: _LanguageTiles(),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s5, inset, 0),
                    child: Text(
                      'About',
                      style: _sectionStyle(context),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s2, inset, 0),
                    child: _AboutCard(version: _version, isAdmin: user.isAdmin),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, Tokens.s5, inset, 0),
                    child: SizedBox(
                      height: 50,
                      child: TextButton(
                        onPressed: () =>
                            ref.read(authProvider.notifier).signOut(),
                        child: Text(
                          'Sign out',
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child:
                      SizedBox(height: Tokens.s8 + floatingBarInset(context)),
                ),
              ],
            ),
          ),

          // Pinned platform controls, matching every other page.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                inset,
                topInset + Tokens.s2,
                inset,
                Tokens.s2,
              ),
              child: Row(
                children: [
                  GlassControlBar(
                    controls: [
                      GlassControl(
                        action: 'theme',
                        symbol: themeState.themeMode == ThemeMode.dark
                            ? 'moon.fill'
                            : themeState.themeMode == ThemeMode.light
                                ? 'sun.max.fill'
                                : 'circle.lefthalf.filled',
                      ),
                    ],
                    onAction: (_) {
                      final next = switch (themeState.themeMode) {
                        ThemeMode.system => ThemeMode.light,
                        ThemeMode.light => ThemeMode.dark,
                        ThemeMode.dark => ThemeMode.system,
                      };
                      ref.read(themeProvider.notifier).setThemeMode(next);
                    },
                  ),
                  const Spacer(),
                  if (user.isAdmin)
                    GlassControlBar(
                      controls: const [
                        GlassControl(action: 'admin', symbol: 'shield.lefthalf.filled'),
                      ],
                      onAction: (_) => Navigator.of(context).push(
                        CupertinoPageRoute(
                          builder: (_) => const AdminScreen(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _scrolled,
              builder: (context, scrolled, _) => TopScrollDim(
                visible: scrolled,
                height: topInset + 64,
              ),
            ),
          ),
        ],
      ),
    );
  }

  TextStyle? _sectionStyle(BuildContext context) {
    return Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: Tokens.textSecondary(context),
        );
  }
}

/// The account, on its own surface with the avatar large enough to be the
/// anchor of the screen.
class _AccountCard extends StatelessWidget {
  final UserProfile user;

  const _AccountCard({required this.user});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Container(
      padding: const EdgeInsets.all(Tokens.s4),
      decoration: BoxDecoration(
        color: Tokens.surfaceRaised(context),
        borderRadius: BorderRadius.circular(Tokens.radiusContainer),
      ),
      child: Row(
        children: [
          ClipOval(
            child: SizedBox(
              width: 60,
              height: 60,
              child: user.avatarUrl.isNotEmpty
                  ? Image.network(
                      user.avatarUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _initial(accent),
                    )
                  : _initial(accent),
            ),
          ),
          const SizedBox(width: Tokens.s4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.displayName,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  user.email,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: Tokens.textSecondary(context)),
                ),
                if (user.isAdmin) ...[
                  const SizedBox(height: Tokens.s2),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.error.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'ADMIN',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.error,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _initial(Color accent) => Container(
        color: accent.withValues(alpha: 0.18),
        alignment: Alignment.center,
        child: Text(
          user.displayName.isNotEmpty
              ? user.displayName[0].toUpperCase()
              : '?',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w600,
            color: accent,
          ),
        ),
      );
}

class _BanLine extends StatelessWidget {
  final BanInfo ban;

  const _BanLine({required this.ban});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      ban.reason.isEmpty
          ? 'Your account is suspended.'
          : 'Your account is suspended: ${ban.reason}',
      style:
          theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
    );
  }
}

/// One of three appearance choices, drawn as a selectable tile.
class _ThemeTile extends ConsumerWidget {
  final ThemeMode mode;
  final bool selected;

  const _ThemeTile({required this.mode, required this.selected});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    final (icon, label, preview) = switch (mode) {
      ThemeMode.system => (
          CupertinoIcons.device_phone_portrait,
          'System',
          null,
        ),
      ThemeMode.light => (CupertinoIcons.sun_max_fill, 'Light', Colors.white),
      ThemeMode.dark => (CupertinoIcons.moon_fill, 'Dark', const Color(0xFF141416)),
    };

    return GestureDetector(
      onTap: () => ref.read(themeProvider.notifier).setThemeMode(mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: Tokens.s4),
        decoration: BoxDecoration(
          color: Tokens.surfaceRaised(context),
          borderRadius: BorderRadius.circular(Tokens.radiusControl),
          border: Border.all(
            color: selected ? accent : Colors.transparent,
            width: 2,
          ),
        ),
        child: Column(
          children: [
            if (preview != null)
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: preview,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Tokens.hairline(context),
                  ),
                ),
              )
            else
              Icon(icon, size: 24, color: accent),
            const SizedBox(height: Tokens.s2),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: selected ? accent : null,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The accent chooser: a row of tappable swatches on one surface.
class _AccentRow extends ConsumerWidget {
  final BrandAccentColor current;

  const _AccentRow({required this.current});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(Tokens.s4),
      decoration: BoxDecoration(
        color: Tokens.surfaceRaised(context),
        borderRadius: BorderRadius.circular(Tokens.radiusContainer),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.paintbrush_fill,
                size: 15,
                color: current.color,
              ),
              const SizedBox(width: 6),
              Text(
                'Accent colour',
                style: theme.textTheme.bodyMedium,
              ),
              const Spacer(),
              Text(
                current.label,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: Tokens.textSecondary(context)),
              ),
            ],
          ),
          const SizedBox(height: Tokens.s3),
          Wrap(
            spacing: Tokens.s3,
            runSpacing: Tokens.s3,
            children: [
              for (final accent in BrandAccentColor.values)
                GestureDetector(
                  onTap: () =>
                      ref.read(themeProvider.notifier).setAccentColor(accent),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: current == accent ? 34 : 30,
                    height: current == accent ? 34 : 30,
                    decoration: BoxDecoration(
                      color: accent.color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: current == accent
                            ? theme.scaffoldBackgroundColor
                            : Colors.transparent,
                        width: 3,
                      ),
                      boxShadow: current == accent
                          ? [
                              BoxShadow(
                                color: accent.color.withValues(alpha: 0.4),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ]
                          : null,
                    ),
                    child: current == accent
                        ? const Icon(CupertinoIcons.checkmark_alt,
                            size: 15, color: Colors.white)
                        : null,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Two language cards.
class _LanguageTiles extends ConsumerWidget {
  const _LanguageTiles();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = Localizations.localeOf(context).languageCode;

    return Row(
      children: [
        Expanded(
          child: _LanguageTile(
            emoji: '🇺🇸',
            title: 'English',
            subtitle: 'Default',
            selected: code == 'en',
            onTap: () =>
                ref.read(localeProvider.notifier).setLocale(const Locale('en')),
          ),
        ),
        const SizedBox(width: Tokens.s2),
        Expanded(
          child: _LanguageTile(
            emoji: '🇷🇺',
            title: 'Русский',
            subtitle: 'Русский',
            selected: code == 'ru',
            onTap: () =>
                ref.read(localeProvider.notifier).setLocale(const Locale('ru')),
          ),
        ),
      ],
    );
  }
}

class _LanguageTile extends StatelessWidget {
  final String emoji;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _LanguageTile({
    required this.emoji,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(Tokens.s3),
        decoration: BoxDecoration(
          color: Tokens.surfaceRaised(context),
          borderRadius: BorderRadius.circular(Tokens.radiusControl),
          border: Border.all(
            color: selected ? accent : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          children: [
            LanguageFlag(emoji: emoji, size: 26),
            const SizedBox(width: Tokens.s2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: selected ? accent : null,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: Tokens.textTertiary(context)),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(CupertinoIcons.checkmark_alt, size: 16, color: accent),
          ],
        ),
      ),
    );
  }
}

/// Version, changelog, privacy.
class _AboutCard extends StatelessWidget {
  final String version;
  final bool isAdmin;

  const _AboutCard({required this.version, required this.isAdmin});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: Tokens.surfaceRaised(context),
        borderRadius: BorderRadius.circular(Tokens.radiusContainer),
      ),
      child: Column(
        children: [
          _AboutRow(
            icon: CupertinoIcons.info_circle_fill,
            color: const Color(0xFF8E8E93),
            title: 'Version',
            trailing: Text(
              version,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: Tokens.textSecondary(context)),
            ),
          ),
          Divider(height: 1, indent: 52, color: Tokens.hairline(context)),
          _AboutRow(
            icon: CupertinoIcons.news,
            color: const Color(0xFF007AFF),
            title: 'What’s new',
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute(builder: (_) => const ChangelogScreen()),
            ),
          ),
          Divider(height: 1, indent: 52, color: Tokens.hairline(context)),
          _AboutRow(
            icon: CupertinoIcons.hand_raised_fill,
            color: const Color(0xFF34C759),
            title: 'Privacy',
            onTap: () => launchUrl(
              Uri.parse('https://translator.clearn.top/privacy'),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _AboutRow({
    required this.icon,
    required this.color,
    required this.title,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Tokens.s4,
          vertical: Tokens.s3,
        ),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(icon, size: 15, color: Colors.white),
            ),
            const SizedBox(width: Tokens.s3),
            Expanded(
              child: Text(title, style: theme.textTheme.bodyLarge),
            ),
            if (trailing != null)
              trailing!
            else
              Icon(
                CupertinoIcons.chevron_forward,
                size: 13,
                color: Tokens.textTertiary(context),
              ),
          ],
        ),
      ),
    );
  }
}
