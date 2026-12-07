import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../widgets/sheet_surface.dart';
import '../../core/theme/app_colors.dart';
import '../../providers/admin_provider.dart';
import '../../providers/theme_provider.dart';
import 'ban_sheet.dart';
import 'notifications_screen.dart';

class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_onTabChanged);
    Future.microtask(() {
      ref.read(adminProvider.notifier).fetchIncidents();
      ref.read(adminProvider.notifier).fetchBans();
    });
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _showIncidentDetail(BuildContext context, SecurityIncident inc) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // The same system sheet as everywhere else: grabber, scaled background,
    // drag to dismiss, and the platform's own material.
    showCupertinoSheet<void>(
      context: context,
      scrollableBuilder: (context, scrollController) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: SingleChildScrollView(
          controller: scrollController,
          child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 5,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white30 : Colors.black26,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        const Icon(CupertinoIcons.exclamationmark_shield_fill,
                            color: AppColors.danger, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(context.l.incidentTitle,
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _detail(context.l.userField, inc.user, isDark),
                    _detail(context.l.ipField, inc.ip, isDark),
                    _detail(context.l.deviceField, inc.deviceId, isDark),
                    _detail(context.l.patternField, inc.pattern, isDark),
                    _detail(context.l.timeField, inc.timestamp, isDark),
                    _detail(context.l.levelField, inc.severity.toUpperCase(), isDark),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text('"${inc.snippet}"',
                          style: const TextStyle(
                              fontSize: 13, fontStyle: FontStyle.italic)),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _detail(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.lightTextSecondary)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }

  void _showBanDialog(BuildContext context, {SecurityIncident? fromIncident}) {
    final adminState = ref.read(adminProvider);
    final knownEmails = <String>{
      ...adminState.incidents.map((i) => i.user).where((e) => e.contains('@')),
      ...adminState.bans.where((b) => b.type == 'user').map((b) => b.value),
    }.toList();

    BanSheet.show(
      context,
      fromIncident: fromIncident,
      suggestions: knownEmails,
    );
  }

  @override
  Widget build(BuildContext context) {
    final adminState = ref.watch(adminProvider);
    final themeState = ref.watch(themeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = themeState.effectiveAccent;

    return Scaffold(
      body: Column(
        children: [
          _buildHeader(context, isDark, accent),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: _PlainChip(isSelected: _tabController.index == 0,
                    onTap: () => _tabController.animateTo(0),
                    child: Center(
                      child: Text(
                        '${context.l.alerts} (${adminState.incidents.length})',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _tabController.index == 0
                              ? Colors.white
                              : (isDark ? Colors.white54 : Colors.black45),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _PlainChip(isSelected: _tabController.index == 1,
                    onTap: () => _tabController.animateTo(1),
                    child: Center(
                      child: Text(
                        '${context.l.bans} (${adminState.bans.length})',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _tabController.index == 1
                              ? Colors.white
                              : (isDark ? Colors.white54 : Colors.black45),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildIncidents(adminState, isDark, accent),
                _buildBans(adminState, isDark, accent),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark, Color accent) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _PlainIconButton(
              icon: CupertinoIcons.back,
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l.adminBadge,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.danger,
                        letterSpacing: 0.8,
                        height: 1.2),
                  ),
                  Text(
                    context.l.security,
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        height: 1.2,
                        color: isDark
                            ? AppColors.darkTextPrimary
                            : AppColors.lightTextPrimary),
                  ),
                ],
              ),
            ),
            _PlainIconButton(
              icon: CupertinoIcons.hand_raised,
              color: AppColors.danger,
              onPressed: () => _showBanDialog(context),
            ),
            const SizedBox(width: 6),
            _PlainIconButton(
              icon: CupertinoIcons.bell,
              color: AppColors.primaryBlue,
              onPressed: () => Navigator.push(context, CupertinoPageRoute(builder: (_) => const NotificationsScreen())),
            ),
            const SizedBox(width: 6),
            _PlainIconButton(
              icon: CupertinoIcons.refresh,
              color: accent,
              onPressed: () => ref.read(adminProvider.notifier).refreshAll(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncidents(AdminState s, bool isDark, Color accent) {
    if (s.isLoading) return const Center(child: CircularProgressIndicator());

    if (s.incidents.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(CupertinoIcons.checkmark_shield_fill,
                color: AppColors.success, size: 44),
            const SizedBox(height: 12),
            Text(context.l.noIncidents,
                style: TextStyle(
                    color: isDark ? Colors.white54 : Colors.black54,
                    fontSize: 16)),
          ],
        ),
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
      itemCount: s.incidents.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final inc = s.incidents[i];
        final sevColor = inc.severity == 'high'
            ? AppColors.danger
            : inc.severity == 'medium'
                ? AppColors.warning
                : Colors.grey;

        return GestureDetector(
          onTap: () => _showIncidentDetail(context, inc),
          child: Container(
                    decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(20)),
                    padding: const EdgeInsets.all(16),
                    
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.exclamationmark_triangle_fill,
                              color: sevColor, size: 14),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(inc.user,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14),
                                overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: sevColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(inc.severity.toUpperCase(),
                          style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: sevColor)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('"${inc.snippet}"',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white70 : Colors.black87)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Flexible(
                      child: Text('${inc.pattern} · ${inc.ip}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white38 : Colors.black38)),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => _showBanDialog(context, fromIncident: inc),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(context.l.ban,
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.danger)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBans(AdminState s, bool isDark, Color accent) {
    if (s.bans.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(CupertinoIcons.person_badge_minus,
                color: isDark ? Colors.white30 : Colors.black26, size: 44),
            const SizedBox(height: 12),
            Text(context.l.empty,
                style: TextStyle(
                    color: isDark ? Colors.white54 : Colors.black54,
                    fontSize: 16)),
            if (s.error != null) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  s.error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: AppColors.danger, fontSize: 12),
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(CupertinoIcons.hand_raised_fill, size: 16),
              label: Text(context.l.add),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () => _showBanDialog(context),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
      itemCount: s.bans.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final ban = s.bans[i];
        final icon = ban.type == 'user'
            ? CupertinoIcons.person_fill
            : ban.type == 'device'
                ? CupertinoIcons.device_phone_portrait
                : CupertinoIcons.wifi;

        return Container(
                    decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(20)),
                    padding: const EdgeInsets.all(16),
                    
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppColors.danger, size: 16),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ban.value,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14),
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(ban.reason,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.lightTextSecondary)),
                  ],
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  final ok = await ref
                      .read(adminProvider.notifier)
                      .removeBan(ban.value, ban.type);
                  if (!context.mounted) return;
                  final messenger = ScaffoldMessenger.of(context);
                  final msg = ok ? 'Бан снят: ${ban.value}' : ref.read(adminProvider).error ?? 'Не удалось снять бан';
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(msg),
                      backgroundColor: ok ? AppColors.success : AppColors.danger,
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(CupertinoIcons.xmark_circle_fill,
                      color: Colors.grey, size: 22),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}



/// A flat icon button for admin toolbars. Replaces the former glass variant:
/// in a settings-density screen a tinted square behind every icon is noise.
class _PlainIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final Color? color;

  const _PlainIconButton({
    required this.icon,
    this.onPressed,
    this.size = 20,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      icon: Icon(icon, size: size),
      color: color ?? Theme.of(context).colorScheme.primary,
      style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
    );
  }
}

/// A selectable chip: outlined at rest, tinted when selected.
class _PlainChip extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool isSelected;

  const _PlainChip({
    required this.child,
    this.onTap,
    this.isSelected = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? accent.withValues(alpha: 0.14) : null,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? accent.withValues(alpha: 0.5) : Colors.grey.shade600.withValues(alpha: 0.4),
          ),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: isSelected ? accent : null),
          child: child,
        ),
      ),
    );
  }
}
