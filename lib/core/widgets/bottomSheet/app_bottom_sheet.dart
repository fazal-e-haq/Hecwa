import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';
import '../text/app_text.dart';

/// Unified Hecwa bottom sheet container & presenter
/// (`lib/core/widgets/bottomSheet/app_bottom_sheet.dart`).
///
/// Renders a rounded 28px clinical surface with drag handle, optional header
/// title/subtitle/trailing action, SafeArea padding, and keyboard inset handling.
class AppBottomSheet extends StatelessWidget {
  const AppBottomSheet({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.subtitleWidget,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 24),
    this.maxHeightFactor,
    this.backgroundColor,
    this.showDragHandle = true,
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final double? maxHeightFactor;
  final Color? backgroundColor;
  final bool showDragHandle;

  /// Presents a modal bottom sheet wrapped in [AppBottomSheet].
  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool isScrollControlled = true,
    bool useSafeArea = false,
    bool isDismissible = true,
    bool enableDrag = true,
    BoxConstraints? constraints,
    Color? backgroundColor = Colors.transparent,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      constraints: constraints,
      backgroundColor: backgroundColor,
      builder: builder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = maxHeightFactor != null
        ? MediaQuery.sizeOf(context).height * maxHeightFactor!
        : null;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: Container(
        constraints: maxH != null ? BoxConstraints(maxHeight: maxH) : null,
        decoration: BoxDecoration(
          color: backgroundColor ?? tokens.surfaceElevated,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: tokens.subtleBorder, width: 1)),
        ),
        padding: padding,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showDragHandle)
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: tokens.subtleBorder,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              if (title != null || trailing != null) ...[
                Row(
                  children: [
                    if (title != null)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppText(
                              title!,
                              variant: AppTextVariant.titleLarge,
                              fontWeight: FontWeight.w700,
                            ),
                            if (subtitleWidget != null) ...[
                              const SizedBox(height: 3),
                              subtitleWidget!,
                            ] else if (subtitle != null &&
                                subtitle!.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              AppText(
                                subtitle!,
                                variant: AppTextVariant.bodySmall,
                                color: tokens.textSecondary,
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (trailing != null) ...[
                      const SizedBox(width: 8),
                      trailing!,
                    ],
                  ],
                ),
                const SizedBox(height: 14),
              ],
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}
