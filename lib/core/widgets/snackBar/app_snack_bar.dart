import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';
import '../text/app_text.dart';

/// Semantic tones for [AppSnackBar].
enum AppSnackBarTone { info, success, warning, error }

/// Unified Hecwa floating SnackBar widget & helper (`lib/core/widgets/snackBar/app_snack_bar.dart`).
///
/// Renders a crisp clinical floating banner using bundled `IBMPlexSans`,
/// semantic Lucide icons, Light/Dark adaptive high contrast, and optional action.
class AppSnackBar {
  AppSnackBar._();

  /// Builds a styled Material [SnackBar] for custom display or testing.
  static SnackBar build(
    BuildContext context, {
    required String message,
    AppSnackBarTone tone = AppSnackBarTone.info,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
  }) {
    final tokens = context.hecwaColors;
    final dark = context.isDark;

    final (defaultIcon, accentColor, bgColor, fgColor) = switch (tone) {
      AppSnackBarTone.success => (
        LucideIcons.circleCheck,
        const Color(0xFF34D399),
        dark ? const Color(0xFF102A24) : const Color(0xFF0F2F28),
        Colors.white,
      ),
      AppSnackBarTone.warning => (
        LucideIcons.triangleAlert,
        const Color(0xFFFBBF24),
        dark ? const Color(0xFF2B2111) : const Color(0xFF292114),
        Colors.white,
      ),
      AppSnackBarTone.error => (
        LucideIcons.circleAlert,
        const Color(0xFFF87171),
        dark ? const Color(0xFF331419) : const Color(0xFF3B1318),
        Colors.white,
      ),
      AppSnackBarTone.info => (
        LucideIcons.info,
        dark ? const Color(0xFF5EEAD4) : const Color(0xFF2DD4BF),
        dark ? const Color(0xFF1A2830) : tokens.textPrimary,
        Colors.white,
      ),
    };

    return SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: duration,
      backgroundColor: bgColor,
      elevation: 0,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: accentColor.withValues(alpha: dark ? 0.35 : 0.22),
          width: 1,
        ),
      ),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(
              label: actionLabel,
              textColor: accentColor,
              onPressed: onAction,
            )
          : null,
      content: Row(
        children: [
          Icon(icon ?? defaultIcon, size: 18, color: accentColor),
          const SizedBox(width: 10),
          Expanded(
            child: AppText(
              message,
              variant: AppTextVariant.bodyMedium,
              color: fgColor,
              fontWeight: FontWeight.w500,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// Displays a floating [AppSnackBar] cleanly, replacing any previous toast by default.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? show(
    BuildContext context,
    String message, {
    AppSnackBarTone tone = AppSnackBarTone.info,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
    bool clearPrevious = true,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return null;
    if (clearPrevious) {
      messenger.hideCurrentSnackBar();
    }
    return messenger.showSnackBar(
      build(
        context,
        message: message,
        tone: tone,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      ),
    );
  }

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? success(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) => show(context, message, tone: AppSnackBarTone.success, duration: duration);

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? error(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) => show(context, message, tone: AppSnackBarTone.error, duration: duration);

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? warning(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) => show(context, message, tone: AppSnackBarTone.warning, duration: duration);
}
