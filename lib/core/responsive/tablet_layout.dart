import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/hecwa_colors.dart';
import '../widgets/navigation/bottomBar/bottom_bar.dart';
import '../widgets/navigation/sideBar/side_bar.dart';
import 'responsive_layout.dart';

/// Tablet app layout widget matching [MobileLayout]'s scaffold/appbar/safe-area/padding
/// ergonomics, replacing the bottom navigation bar with a floating liquid-dome
/// [HecwaSideBar] sharing the exact same design as [HecwaBottomBar].
///
/// Intended for tablet viewports (not web view or large desktop screens).
class TabletLayout extends StatelessWidget {
  const TabletLayout({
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
    this.showSidebar = true,
    this.navigationItems,
    this.selectedNavIndex,
    this.onNavSelected,
    this.sidebar,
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
  final bool showSidebar;
  final List<HecwaBottomBarItem>? navigationItems;
  final int? selectedNavIndex;
  final ValueChanged<int>? onNavSelected;
  final Widget? sidebar;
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
    final items = navigationItems ?? hecwaDefaultNavItems();

    Widget? resolvedSidebar;
    if (sidebar != null) {
      resolvedSidebar = sidebar;
    } else if (showSidebar && items.isNotEmpty) {
      Widget? aiTrailing;
      if (showAiFab && !isAiFabActive) {
        final aiTap =
            onAiFabTap ?? () => GoRouter.maybeOf(context)?.push('/assistant');
        aiTrailing = HecwaAiFab(
          onTap: aiTap,
          tooltip: aiFabTooltip,
          isActive: isAiFabActive,
        );
      }
      resolvedSidebar = HecwaSideBar(
        items: items,
        selectedIndex: selectedNavIndex,
        onSelected:
            onNavSelected ?? (idx) => defaultHecwaNavTap(context, items, idx),
        trailing: aiTrailing,
      );
    }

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

    final horizontalPad = HecwaBreakpoints.horizontalPadding(context);
    final pageBody = HecwaPageBody(
      body: body,
      defaultPadding: EdgeInsets.fromLTRB(
        horizontalPad,
        12,
        horizontalPad,
        28,
      ),
      padding: padding,
      useSafeArea: useSafeArea,
      safeTop: safeTop && !showAppBar,
      safeBottom: safeBottom && bottomBar == null,
      scrollable: scrollable,
      scrollController: scrollController,
      onRefresh: onRefresh,
    );

    final wrappedBottomBar = bottomBar == null
        ? null
        : SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(26, 8, 26, 16),
              child: bottomBar,
            ),
          );

    if (resolvedSidebar == null) {
      return Scaffold(
        backgroundColor: backgroundColor ?? tokens.canvas,
        appBar: resolvedAppBar,
        floatingActionButton: floatingActionButton,
        floatingActionButtonLocation: floatingActionButtonLocation,
        bottomNavigationBar: wrappedBottomBar,
        body: pageBody,
      );
    }

    final contentArea =
        (resolvedAppBar == null &&
            wrappedBottomBar == null &&
            floatingActionButton == null)
        ? pageBody
        : Scaffold(
            backgroundColor: Colors.transparent,
            appBar: resolvedAppBar,
            floatingActionButton: floatingActionButton,
            floatingActionButtonLocation: floatingActionButtonLocation,
            bottomNavigationBar: wrappedBottomBar,
            body: pageBody,
          );

    return Scaffold(
      backgroundColor: backgroundColor ?? tokens.canvas,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          resolvedSidebar,
          Expanded(child: contentArea),
        ],
      ),
    );
  }
}
