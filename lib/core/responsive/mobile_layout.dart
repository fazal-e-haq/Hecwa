import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/hecwa_colors.dart';
import '../widgets/navigation/bottomBar/bottom_bar.dart';
import 'responsive_layout.dart';

/// Mobile app layout widget providing [Scaffold], [HecwaAppBar], [SafeArea],
/// default responsive [Padding], optional scrolling/pull-to-refresh,
/// [HecwaBottomBar], and [HecwaAiFab].
class MobileLayout extends StatelessWidget {
  const MobileLayout({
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
    this.extendBody = true,
    this.showBottomBar = true,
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
  final bool extendBody;
  final bool showBottomBar;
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
    final tokens = context.hecwaColors;
    final shellScope = HecwaShellScope.maybeOf(context);
    final items = navigationItems ?? hecwaDefaultNavItems();

    Widget? resolvedAiButton;
    if (bottomBar == null && showBottomBar && showAiFab && !isAiFabActive) {
      final aiTap =
          onAiFabTap ?? () => GoRouter.maybeOf(context)?.push('/assistant');
      resolvedAiButton = HecwaAiFab(
        onTap: aiTap,
        tooltip: aiFabTooltip,
        isActive: isAiFabActive,
      );
    }

    Widget? resolvedBottomBar;
    if (bottomBar != null) {
      resolvedBottomBar = SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 8, 26, 16),
          child: bottomBar,
        ),
      );
    } else if (showBottomBar && items.isNotEmpty) {
      resolvedBottomBar = HecwaBottomBar(
        items: items,
        selectedIndex: selectedNavIndex,
        onSelected:
            onNavSelected ?? (idx) => defaultHecwaNavTap(context, items, idx),
        trailing: resolvedAiButton,
      );
    }

    final hasFloatingBottomNav =
        resolvedBottomBar is HecwaBottomBar ||
        (shellScope?.hasBottomBarClearance ?? false);

    final resolvedFab = floatingActionButton;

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

    final bottomClearance = hasFloatingBottomNav ? 98.0 : 24.0;
    final horizontalPad = HecwaBreakpoints.horizontalPadding(context);

    return Scaffold(
      backgroundColor: backgroundColor ?? tokens.canvas,
      extendBody: extendBody && resolvedBottomBar is HecwaBottomBar,
      appBar: resolvedAppBar,
      floatingActionButton: resolvedFab,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: resolvedBottomBar,
      body: HecwaPageBody(
        body: body,
        defaultPadding: EdgeInsets.fromLTRB(
          horizontalPad,
          10,
          horizontalPad,
          bottomClearance,
        ),
        padding: padding,
        useSafeArea: useSafeArea,
        safeTop: safeTop && !showAppBar,
        safeBottom: safeBottom && resolvedBottomBar == null,
        scrollable: scrollable,
        scrollController: scrollController,
        onRefresh: onRefresh,
      ),
    );
  }
}
