import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../theme/hecwa_colors.dart';
import '../../hecwa_common_widgets.dart';
import '../../text/app_text.dart';

/// Unified AppBar alias matching Hecwa's `App*` widget naming convention.
typedef AppAppBar = HecwaAppBar;

/// Unified, responsive Hecwa AppBar widget (`lib/core/widgets/navigation/appBar/app_bar.dart`).
/// Adapts smoothly across mobile, tablet, desktop, RTL/LTR, Bara Text, and
/// Light/Dark clinical emerald themes using IBM Plex Sans exclusively.
class HecwaAppBar extends StatelessWidget implements PreferredSizeWidget {
  const HecwaAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.showBrandLogo = false,
    this.showBackButton,
    this.onBack,
    this.actions,
    this.centerTitle = false,
  });

  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? leading;
  final bool showBrandLogo;
  final bool? showBackButton;
  final VoidCallback? onBack;
  final List<Widget>? actions;
  final bool centerTitle;

  @override
  Size get preferredSize =>
      Size.fromHeight((subtitle != null || subtitleWidget != null) ? 68 : 60);

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final canPop = Navigator.of(context).canPop();
    final shouldShowBack =
        showBackButton ?? (leading == null && !showBrandLogo && canPop);

    Widget? resolvedLeading = leading;
    if (resolvedLeading == null && shouldShowBack) {
      final isRtl = Directionality.of(context) == TextDirection.rtl;
      resolvedLeading = Padding(
        padding: const EdgeInsetsDirectional.only(start: 12),
        child: Center(
          child: BouncyTap(
            scale: 0.9,
            onTap: onBack ?? () => Navigator.of(context).maybePop(),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: tokens.surfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(color: tokens.subtleBorder, width: 1),
              ),
              child: Icon(
                isRtl ? LucideIcons.arrowRight : LucideIcons.arrowLeft,
                size: 18,
                color: tokens.textPrimary,
              ),
            ),
          ),
        ),
      );
    }

    final resolvedActions = <Widget>[...?actions, const SizedBox(width: 8)];

    final titleColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centerTitle
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        AppText(
          title,
          variant: AppTextVariant.headlineSmall,
          fontWeight: FontWeight.w700,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (subtitleWidget != null) ...[
          const SizedBox(height: 2),
          subtitleWidget!,
        ] else if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 1),
          AppText(
            subtitle!,
            variant: AppTextVariant.labelSmall,
            color: tokens.textSecondary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );

    return AppBar(
      automaticallyImplyLeading: false,
      leading: resolvedLeading,
      leadingWidth: resolvedLeading != null ? 56 : null,
      centerTitle: centerTitle,
      titleSpacing: resolvedLeading != null ? 8 : 20,
      backgroundColor: tokens.canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      title: showBrandLogo
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HecwaBrandLogo(preset: HecwaLogoSize.header),
                const SizedBox(width: 10),
                Flexible(child: titleColumn),
              ],
            )
          : titleColumn,
      actions: resolvedActions,
    );
  }
}
