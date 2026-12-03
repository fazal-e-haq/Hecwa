import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/responsive/responsive_layout.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_ai_orb.dart';
import '../../assistant/presentation/hecwa_quick_command_overlay.dart';

/// Responsive Hecwa 2.0 shell:
/// - Mobile (`< 600px`): [MobileLayout] with 4-tab liquid-dome [HecwaBottomBar] + [HecwaAiFab].
/// - Tablet (`600px..< 1100px` native / `< 860px` web): [TabletLayout] with
///   liquid-dome [HecwaSideBar] + [HecwaAiFab].
/// - Web view & Large Desktop: Clean sidebar rail with Light/Dark theme switch + 1160px canvas.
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
    if (location.startsWith('/privacy')) {
      return _desktopRoutes.indexOf('/profile');
    }
    for (var i = 0; i < _desktopRoutes.length; i++) {
      if (location.startsWith(_desktopRoutes[i])) return i;
    }
    return 0;
  }

  /// Resolves active index for the 4 primary tabs, or `null` on AI/Records.
  int? _primaryTabIndex(List<HecwaBottomBarItem> tabs) {
    for (var i = 0; i < tabs.length; i++) {
      if (location.startsWith(tabs[i].route)) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final tokens = context.hecwaColors;
    final colors = context.colors;
    final isDark = context.isDark;
    final deviceSize = HecwaBreakpoints.resolve(context);

    final primaryTabs = hecwaDefaultNavItems(l10n);

    // Hide primary nav & AI FAB on pushed detail screens (/scan/result, /schedule/review).
    // On mobile, also hide the bottom bar & AI FAB on /assistant so the chat composer
    // sits cleanly at the bottom of a full-screen chat view.
    final hideNav =
        location.startsWith('/scan/result') ||
        location.startsWith('/schedule/review');
    final onAssistant = location.startsWith('/assistant');
    final showMobileBottomNav = !hideNav && !onAssistant;
    final activePrimaryTab = _primaryTabIndex(primaryTabs);

    final scopedChild = HecwaShellScope(
      deviceSize: deviceSize,
      shellOwnsNavigation: true,
      hasBottomBarClearance:
          deviceSize == HecwaDeviceSize.mobile && showMobileBottomNav,
      child: child,
    );

    if (deviceSize == HecwaDeviceSize.desktop) {
      final desktopItems = [
        (LucideIcons.house, l10n.t('nav_home'), '/home'),
        (LucideIcons.scanLine, l10n.t('nav_scan'), '/scan'),
        (LucideIcons.calendarCheck, l10n.t('nav_tracker'), '/tracker'),
        (LucideIcons.sparkles, l10n.t('nav_assistant'), '/assistant'),
        (LucideIcons.activity, l10n.t('nav_records'), '/records'),
        (LucideIcons.userRound, l10n.t('nav_profile'), '/profile'),
      ];
      final extended = MediaQuery.sizeOf(context).width >= 1120;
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
                                  AppText(
                                    l10n.t('app_name'),
                                    variant: AppTextVariant.titleLarge,
                                    color: colors.primary,
                                    fontWeight: FontWeight.w700,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  AppText(
                                    l10n.t('tagline'),
                                    variant: AppTextVariant.labelSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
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
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final item = desktopItems[idx];
                          final selected = idx == activeIdx;
                          final isAssistantItem = item.$3 == '/assistant';
                          return GestureDetector(
                            onLongPress: isAssistantItem
                                ? () => showHecwaQuickCommandOverlay(context)
                                : null,
                            child: BouncyTap(
                              onTap: () => isAssistantItem
                                  ? context.push('/assistant')
                                  : context.go(item.$3),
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
                                    if (isAssistantItem)
                                      HecwaAiMark(
                                        size: 22,
                                        color: selected
                                            ? colors.primary
                                            : tokens.textSecondary,
                                        accentColor: colors.primary,
                                      )
                                    else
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
                                        child: AppText(
                                          item.$2,
                                          variant: AppTextVariant.labelLarge,
                                          color: selected
                                              ? colors.primary
                                              : tokens.textSecondary,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    // Quiet Light/Dark Theme Switch at bottom of desktop sidebar rail
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                      child: BouncyTap(
                        onTap: () => ref
                            .read(appSettingsProvider.notifier)
                            .toggleDarkMode(currentlyDark: isDark),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: extended ? 16 : 0,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.slotBackground,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: tokens.subtleBorder),
                          ),
                          child: Row(
                            mainAxisAlignment: extended
                                ? MainAxisAlignment.start
                                : MainAxisAlignment.center,
                            children: [
                              Icon(
                                isDark ? LucideIcons.sun : LucideIcons.moon,
                                size: 19,
                                color: isDark
                                    ? colors.secondary
                                    : colors.primary,
                              ),
                              if (extended) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                  child: AppText(
                                    isDark ? 'Light Mode' : 'Dark Mode',
                                    variant: AppTextVariant.labelLarge,
                                    color: tokens.textPrimary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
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
                  child: scopedChild,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (deviceSize == HecwaDeviceSize.tablet) {
      return TabletLayout(
        showAppBar: false,
        padding: EdgeInsets.zero,
        useSafeArea: false,
        showSidebar: !hideNav,
        navigationItems: primaryTabs,
        selectedNavIndex: activePrimaryTab,
        onNavSelected: (idx) => context.go(primaryTabs[idx].route),
        showAiFab: !hideNav,
        onAiFabTap: () => context.push('/assistant'),
        aiFabTooltip: l10n.t('sehat_assistant'),
        isAiFabActive: onAssistant,
        body: scopedChild,
      );
    }

    return MobileLayout(
      showAppBar: false,
      padding: EdgeInsets.zero,
      useSafeArea: false,
      showBottomBar: showMobileBottomNav,
      navigationItems: primaryTabs,
      selectedNavIndex: activePrimaryTab,
      onNavSelected: (idx) => context.go(primaryTabs[idx].route),
      showAiFab: showMobileBottomNav,
      onAiFabTap: () => context.push('/assistant'),
      aiFabTooltip: l10n.t('sehat_assistant'),
      isAiFabActive: onAssistant,
      body: scopedChild,
    );
  }
}
