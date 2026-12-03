import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../localization/hecwa_l10n.dart';
import '../theme/hecwa_colors.dart';
import '../widgets/navigation/appBar/app_bar.dart';
import '../widgets/navigation/bottomBar/bottom_bar.dart';
import 'mobile_layout.dart';
import 'tablet_layout.dart';

export 'mobile_layout.dart';
export 'tablet_layout.dart';

/// Responsive device form factors used across Hecwa.
enum HecwaDeviceSize { mobile, tablet, desktop }

/// Centralized breakpoints separating Mobile, Small Tablet, Big Tablet, and Desktop.
class HecwaBreakpoints {
  HecwaBreakpoints._();

  static const double compactMobileMaxWidth = 360;
  static const double tabletMinWidth = 600;
  static const double largeTabletMinWidth = 840;
  static const double mobileMaxHeight = 480;
  static const double webDesktopMinWidth = 1024;
  static const double desktopMinWidth = 1100;

  static HecwaDeviceSize resolve(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (size.width < tabletMinWidth || size.height < mobileMaxHeight) {
      return HecwaDeviceSize.mobile;
    }
    final desktopCutoff = kIsWeb ? webDesktopMinWidth : desktopMinWidth;
    if (size.width >= desktopCutoff) {
      return HecwaDeviceSize.desktop;
    }
    return HecwaDeviceSize.tablet;
  }

  static bool isMobile(BuildContext context) =>
      resolve(context) == HecwaDeviceSize.mobile;

  static bool isCompactMobile(BuildContext context) =>
      MediaQuery.sizeOf(context).width <= compactMobileMaxWidth;

  static bool isTablet(BuildContext context) =>
      resolve(context) == HecwaDeviceSize.tablet;

  /// Small tablets (600–839px, e.g. 7–8" portrait tablets & iPad Mini).
  static bool isSmallTablet(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return resolve(context) == HecwaDeviceSize.tablet &&
        w < largeTabletMinWidth;
  }

  /// Big tablets (840–1099px, e.g. 10–12.9" iPad Air/Pro, Galaxy Tab).
  static bool isLargeTablet(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return resolve(context) == HecwaDeviceSize.tablet &&
        w >= largeTabletMinWidth;
  }

  static bool isDesktopOrWeb(BuildContext context) =>
      resolve(context) == HecwaDeviceSize.desktop;

  /// Horizontal page padding scaled smoothly across mobile, small tablet, big tablet & desktop.
  static double horizontalPadding(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w <= compactMobileMaxWidth) return 16;
    if (w < tabletMinWidth) return 20;
    if (w < largeTabletMinWidth) return 22;
    if (w < desktopMinWidth) return 28;
    return 32;
  }

  /// Optimal readable content max-width per viewport class.
  static double contentMaxWidth(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w < tabletMinWidth) return double.infinity;
    if (w < largeTabletMinWidth) return 660;
    if (w < desktopMinWidth) return 960;
    return 1080;
  }
}

/// Coordinates outer [HecwaShellScreen] navigation chrome with inner pages
/// built using [HecwaResponsiveLayout], preventing duplicate bottom/side bars
/// while preserving automatic bottom clearance on mobile.
class HecwaShellScope extends InheritedWidget {
  const HecwaShellScope({
    super.key,
    required this.deviceSize,
    required this.shellOwnsNavigation,
    required this.hasBottomBarClearance,
    required super.child,
  });

  final HecwaDeviceSize deviceSize;
  final bool shellOwnsNavigation;
  final bool hasBottomBarClearance;

  static HecwaShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<HecwaShellScope>();
  }

  @override
  bool updateShouldNotify(covariant HecwaShellScope oldWidget) {
    return deviceSize != oldWidget.deviceSize ||
        shellOwnsNavigation != oldWidget.shellOwnsNavigation ||
        hasBottomBarClearance != oldWidget.hasBottomBarClearance;
  }
}

/// Default 3 primary Hecwa tabs shared by [MobileLayout] and [TabletLayout]
/// when mounted standalone without an outer [HecwaShellScreen].
/// Scan lives directly on the Home screen below the quick actions.
List<HecwaBottomBarItem> hecwaDefaultNavItems([HecwaL10n? l10n]) {
  return [
    HecwaBottomBarItem(
      icon: LucideIcons.house,
      label: l10n?.t('nav_home') ?? 'Home',
      route: '/home',
    ),
    HecwaBottomBarItem(
      icon: LucideIcons.calendarCheck,
      label: l10n?.t('nav_tracker') ?? 'Tracker',
      route: '/tracker',
    ),
    HecwaBottomBarItem(
      icon: LucideIcons.userRound,
      label: l10n?.t('nav_profile') ?? 'Profile',
      route: '/profile',
    ),
  ];
}

/// Shared AppBar builder used by [MobileLayout], [TabletLayout], and desktop pages.
PreferredSizeWidget? buildHecwaResponsiveAppBar({
  required bool showAppBar,
  PreferredSizeWidget? customAppBar,
  required String title,
  String? subtitle,
  Widget? subtitleWidget,
  Widget? leading,
  bool showBrandLogo = false,
  bool? showBackButton,
  VoidCallback? onBack,
  List<Widget>? actions,
  bool centerTitle = false,
}) {
  if (!showAppBar) return null;
  if (customAppBar != null) return customAppBar;
  return HecwaAppBar(
    title: title,
    subtitle: subtitle,
    subtitleWidget: subtitleWidget,
    leading: leading,
    showBrandLogo: showBrandLogo,
    showBackButton: showBackButton,
    onBack: onBack,
    actions: actions,
    centerTitle: centerTitle,
  );
}

/// Shared body wrapper handling [SafeArea], responsive [Padding], optional
/// scrolling, and pull-to-refresh uniformly across layouts.
class HecwaPageBody extends StatelessWidget {
  const HecwaPageBody({
    super.key,
    required this.body,
    required this.defaultPadding,
    this.padding,
    this.useSafeArea = true,
    this.safeTop = false,
    this.safeBottom = false,
    this.scrollable = false,
    this.scrollController,
    this.onRefresh,
  });

  final Widget body;
  final EdgeInsetsGeometry defaultPadding;
  final EdgeInsetsGeometry? padding;
  final bool useSafeArea;
  final bool safeTop;
  final bool safeBottom;
  final bool scrollable;
  final ScrollController? scrollController;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final resolvedPadding = padding ?? defaultPadding;

    Widget content;
    if (scrollable) {
      final bottomInset = useSafeArea && safeBottom
          ? MediaQuery.paddingOf(context).bottom
          : 0.0;
      final scrollPadding = resolvedPadding.add(
        EdgeInsets.only(bottom: bottomInset),
      );
      Widget scrollView = SingleChildScrollView(
        controller: scrollController,
        physics: onRefresh != null
            ? const AlwaysScrollableScrollPhysics()
            : null,
        padding: scrollPadding,
        child: body,
      );
      if (onRefresh != null) {
        scrollView = RefreshIndicator(
          color: context.colors.primary,
          onRefresh: onRefresh!,
          child: scrollView,
        );
      }
      content = useSafeArea && safeTop
          ? SafeArea(top: true, bottom: false, child: scrollView)
          : scrollView;
    } else {
      final padded = resolvedPadding == EdgeInsets.zero
          ? body
          : Padding(padding: resolvedPadding, child: body);
      content = useSafeArea
          ? SafeArea(top: safeTop, bottom: safeBottom, child: padded)
          : padded;
    }

    return content;
  }
}

/// Default navigation handler when [onNavSelected] is omitted on standalone pages.
void defaultHecwaNavTap(
  BuildContext context,
  List<HecwaBottomBarItem> items,
  int index,
) {
  if (index < 0 || index >= items.length) return;
  GoRouter.maybeOf(context)?.go(items[index].route);
}

/// Adaptive page scaffold for Hecwa screens:
/// - **Mobile** (`< 600px` or short landscape): renders [MobileLayout] with
///   [HecwaAppBar], [SafeArea], default padding, [body], and [HecwaBottomBar].
/// - **Tablet** (`600px..< 1100px` native / `< 860px` web): renders [TabletLayout]
///   with [HecwaSideBar] (matching the liquid-dome bottom bar design) + [HecwaAppBar] + [body].
/// - **Web view & Large Desktop**: omits mobile/tablet bottom/side bars and
///   renders clean scaffold content inside the desktop shell canvas.
///
/// Screens using this widget only provide their [body] and optional AppBar
/// properties ([title], [actions], etc.) without duplicating [Scaffold],
/// [HecwaAppBar], [SafeArea], or boilerplate [Padding].
class HecwaResponsiveLayout extends StatelessWidget {
  const HecwaResponsiveLayout({
    super.key,
    required this.body,
    this.title = '',
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.showBrandLogo = false,
    this.showBackButton,
    this.onBack,
    this.actions,
    this.centerTitle = false,
    this.showAppBar = true,
    this.appBar,
    this.padding,
    this.useSafeArea = true,
    this.safeTop = true,
    this.safeBottom = true,
    this.scrollable = false,
    this.scrollController,
    this.onRefresh,
    this.backgroundColor,
    this.showNavigation = true,
    this.navigationItems,
    this.selectedNavIndex,
    this.onNavSelected,
    this.bottomBar,
    this.showAiFab = true,
    this.onAiFabTap,
    this.aiFabTooltip = 'Hecwa Assistant',
    this.isAiFabActive = false,
    this.floatingActionButton,
    this.floatingActionButtonLocation = FloatingActionButtonLocation.endFloat,
  });

  final Widget body;
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? leading;
  final bool showBrandLogo;
  final bool? showBackButton;
  final VoidCallback? onBack;
  final List<Widget>? actions;
  final bool centerTitle;
  final bool showAppBar;
  final PreferredSizeWidget? appBar;
  final EdgeInsetsGeometry? padding;
  final bool useSafeArea;
  final bool safeTop;
  final bool safeBottom;
  final bool scrollable;
  final ScrollController? scrollController;
  final Future<void> Function()? onRefresh;
  final Color? backgroundColor;
  final bool showNavigation;
  final List<HecwaBottomBarItem>? navigationItems;
  final int? selectedNavIndex;
  final ValueChanged<int>? onNavSelected;
  final Widget? bottomBar;
  final bool showAiFab;
  final VoidCallback? onAiFabTap;
  final String aiFabTooltip;
  final bool isAiFabActive;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation floatingActionButtonLocation;

  @override
  Widget build(BuildContext context) {
    final shellScope = HecwaShellScope.maybeOf(context);
    final deviceSize =
        shellScope?.deviceSize ?? HecwaBreakpoints.resolve(context);
    final shellOwnsNav = shellScope?.shellOwnsNavigation ?? false;
    final effectiveShowNav = showNavigation && !shellOwnsNav;

    switch (deviceSize) {
      case HecwaDeviceSize.mobile:
        return MobileLayout(
          body: body,
          title: title,
          subtitle: subtitle,
          subtitleWidget: subtitleWidget,
          leading: leading,
          showBrandLogo: showBrandLogo,
          showBackButton: showBackButton,
          onBack: onBack,
          actions: actions,
          centerTitle: centerTitle,
          showAppBar: showAppBar,
          appBar: appBar,
          padding: padding,
          useSafeArea: useSafeArea,
          safeTop: safeTop,
          safeBottom: safeBottom,
          scrollable: scrollable,
          scrollController: scrollController,
          onRefresh: onRefresh,
          backgroundColor: backgroundColor,
          showBottomBar: effectiveShowNav,
          navigationItems: navigationItems,
          selectedNavIndex: selectedNavIndex,
          onNavSelected: onNavSelected,
          bottomBar: bottomBar,
          showAiFab: showAiFab,
          onAiFabTap: onAiFabTap,
          aiFabTooltip: aiFabTooltip,
          isAiFabActive: isAiFabActive,
          floatingActionButton: floatingActionButton,
          floatingActionButtonLocation: floatingActionButtonLocation,
        );
      case HecwaDeviceSize.tablet:
        return TabletLayout(
          body: body,
          title: title,
          subtitle: subtitle,
          subtitleWidget: subtitleWidget,
          leading: leading,
          showBrandLogo: showBrandLogo,
          showBackButton: showBackButton,
          onBack: onBack,
          actions: actions,
          centerTitle: centerTitle,
          showAppBar: showAppBar,
          appBar: appBar,
          padding: padding,
          useSafeArea: useSafeArea,
          safeTop: safeTop,
          safeBottom: safeBottom,
          scrollable: scrollable,
          scrollController: scrollController,
          onRefresh: onRefresh,
          backgroundColor: backgroundColor,
          showSidebar: effectiveShowNav,
          navigationItems: navigationItems,
          selectedNavIndex: selectedNavIndex,
          onNavSelected: onNavSelected,
          bottomBar: bottomBar,
          showAiFab: showAiFab,
          onAiFabTap: onAiFabTap,
          aiFabTooltip: aiFabTooltip,
          isAiFabActive: isAiFabActive,
          floatingActionButton: floatingActionButton,
          floatingActionButtonLocation: floatingActionButtonLocation,
        );
      case HecwaDeviceSize.desktop:
        // Web view & large desktop screens keep the desktop canvas without mobile
        // bottom bar or tablet bottom-bar-styled sidebar.
        final tokens = context.hecwaColors;
        final resolvedAppBar = buildHecwaResponsiveAppBar(
          showAppBar: showAppBar,
          customAppBar: appBar,
          title: title,
          subtitle: subtitle,
          subtitleWidget: subtitleWidget,
          leading: leading,
          showBrandLogo: showBrandLogo,
          showBackButton: showBackButton,
          onBack: onBack,
          actions: actions,
          centerTitle: centerTitle,
        );
        return Scaffold(
          backgroundColor: backgroundColor ?? tokens.canvas,
          appBar: resolvedAppBar,
          floatingActionButton: floatingActionButton,
          floatingActionButtonLocation: floatingActionButtonLocation,
          bottomNavigationBar: bottomBar == null
              ? null
              : SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: bottomBar,
                  ),
                ),
          body: HecwaPageBody(
            body: body,
            defaultPadding: const EdgeInsets.symmetric(horizontal: 16),
            padding: padding,
            useSafeArea: useSafeArea,
            safeTop: safeTop && !showAppBar,
            safeBottom: safeBottom && bottomBar == null,
            scrollable: scrollable,
            scrollController: scrollController,
            onRefresh: onRefresh,
          ),
        );
    }
  }
}

/// Alias matching common responsive-widget naming conventions.
typedef ResponsiveLayout = HecwaResponsiveLayout;
