import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Responsive Hecwa 2.0 shell:
/// - Mobile (< 860px): Floating stadium-pill bottom bar with elevated center Scan FAB.
/// - Desktop / Web (>= 860px): Airy white left sidebar rail + centered 1200px canvas.
class HecwaShellScreen extends ConsumerWidget {
  const HecwaShellScreen({
    super.key,
    required this.child,
    required this.location,
  });

  final Widget child;
  final String location;

  static const _desktopRoutes = [
    '/home',
    '/scan',
    '/tracker',
    '/assistant',
    '/records',
    '/profile',
  ];

  int _desktopIndex() {
    for (var i = 0; i < _desktopRoutes.length; i++) {
      if (location.startsWith(_desktopRoutes[i])) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final tokens = context.hecwaColors;
    final colors = context.colors;

    final desktopItems = [
      (LucideIcons.house, l10n.t('nav_home'), '/home'),
      (LucideIcons.scanLine, l10n.t('nav_scan'), '/scan'),
      (LucideIcons.calendarCheck, l10n.t('nav_tracker'), '/tracker'),
      (LucideIcons.sparkles, l10n.t('nav_assistant'), '/assistant'),
      (LucideIcons.activity, l10n.t('nav_records'), '/records'),
      (LucideIcons.userRound, l10n.t('nav_profile'), '/profile'),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 860;

        if (isDesktop) {
          // On Desktop Web Home, the full-bleed Pendulum Hero provides its own
          // floating dark stadium-pill top navigation bar across all 6 routes.
          if (location == '/home') {
            return Scaffold(backgroundColor: tokens.canvas, body: child);
          }

          final extended = constraints.maxWidth >= 1120;
          final activeIdx = _desktopIndex();

          return Scaffold(
            backgroundColor: tokens.canvas,
            body: Row(
              children: [
                Container(
                  width: extended ? 252 : 84,
                  decoration: BoxDecoration(
                    color: tokens.surfaceElevated,
                    border: Border(
                      right: BorderSide(color: tokens.dividerSubtle, width: 1),
                    ),
                  ),
                  child: SafeArea(
                    child: Column(
                      crossAxisAlignment: extended
                          ? CrossAxisAlignment.start
                          : CrossAxisAlignment.center,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            extended ? 22 : 14,
                            24,
                            extended ? 20 : 14,
                            28,
                          ),
                          child: Row(
                            mainAxisSize: extended
                                ? MainAxisSize.max
                                : MainAxisSize.min,
                            children: [
                              HecwaBrandLogo(
                                preset: HecwaLogoSize.sidebar,
                                sizeOverride: extended ? 44 : 40,
                              ),
                              if (extended) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.t('app_name'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.textStyles.titleLarge
                                            ?.copyWith(
                                              color: colors.primary,
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      Text(
                                        l10n.t('tagline'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.textStyles.labelSmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: desktopItems.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, idx) {
                              final item = desktopItems[idx];
                              final selected = idx == activeIdx;
                              return BouncyTap(
                                onTap: () => context.go(item.$3),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: extended ? 16 : 0,
                                    vertical: 13,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? tokens.primarySoftTint
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: extended
                                        ? MainAxisAlignment.start
                                        : MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        item.$1,
                                        size: 21,
                                        color: selected
                                            ? colors.primary
                                            : tokens.textSecondary,
                                      ),
                                      if (extended) ...[
                                        const SizedBox(width: 13),
                                        Expanded(
                                          child: Text(
                                            item.$2,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.textStyles.labelLarge
                                                ?.copyWith(
                                                  color: selected
                                                      ? colors.primary
                                                      : tokens.textSecondary,
                                                  fontWeight: selected
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1160),
                      child: child,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        // Hide floating nav on pushed detail screens (/scan/result, /schedule/review)
        final hideNav =
            location.startsWith('/scan/result') ||
            location.startsWith('/schedule/review');

        return Scaffold(
          backgroundColor: tokens.canvas,
          extendBody: true,
          body: child,
          bottomNavigationBar: hideNav
              ? null
              : _FloatingPillNavBar(
                  location: location,
                  onNavigate: (route) => context.go(route),
                ),
        );
      },
    );
  }
}

class _FloatingPillNavBar extends StatelessWidget {
  const _FloatingPillNavBar({
    required this.location,
    required this.onNavigate,
  });

  final String location;
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: SizedBox(
          height: 70,
          child: Stack(
            alignment: Alignment.bottomCenter,
            clipBehavior: Clip.none,
            children: [
              // Floating White Pill Container
              Container(
                height: 62,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: tokens.surfaceElevated,
                  borderRadius: BorderRadius.circular(32),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _NavIconBtn(
                      icon: LucideIcons.house,
                      active: location.startsWith('/home'),
                      tooltip: 'Home',
                      onTap: () => onNavigate('/home'),
                    ),
                    _NavIconBtn(
                      icon: LucideIcons.calendarCheck,
                      active: location.startsWith('/tracker'),
                      tooltip: 'Tracker',
                      onTap: () => onNavigate('/tracker'),
                    ),
                    const SizedBox(width: 58), // Center FAB breathing space
                    _NavIconBtn(
                      icon: LucideIcons.sparkles,
                      active: location.startsWith('/assistant'),
                      tooltip: 'Assistant',
                      onTap: () => onNavigate('/assistant'),
                    ),
                    _NavIconBtn(
                      icon: LucideIcons.userRound,
                      active: location.startsWith('/profile'),
                      tooltip: 'Profile',
                      onTap: () => onNavigate('/profile'),
                    ),
                  ],
                ),
              ),

              // Elevated Center Emerald Scan CTA
              Positioned(
                top: 0,
                child: BouncyTap(
                  scale: 0.92,
                  onTap: () => onNavigate('/scan'),
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [colors.primary, tokens.primaryGradientEnd],
                      ),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: colors.primary.withValues(alpha: 0.34),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const Icon(
                      LucideIcons.scanLine,
                      color: Colors.white,
                      size: 25,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavIconBtn extends StatelessWidget {
  const _NavIconBtn({
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Tooltip(
      message: tooltip,
      child: BouncyTap(
        scale: 0.9,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 22,
                color: active ? colors.primary : tokens.textMuted,
              ),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: active ? 5 : 0,
                height: active ? 5 : 0,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
