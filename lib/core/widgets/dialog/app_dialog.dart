import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';
import '../button/app_button.dart';
import '../text/app_text.dart';

/// Unified Hecwa clinical dialog widget (`lib/core/widgets/dialog/app_dialog.dart`).
///
/// Wraps [AlertDialog] with rounded 24px corners, Light/Dark clinical contrast,
/// bundled `IBMPlexSans` typography via [AppText], and [AppButton] actions.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.icon,
    this.iconColor,
    this.actions,
  });

  final String title;
  final String? message;
  final Widget? content;
  final IconData? icon;
  final Color? iconColor;
  final List<Widget>? actions;

  /// Shows a standard [AppDialog].
  static Future<T?> show<T>({
    required BuildContext context,
    required String title,
    String? message,
    Widget? content,
    IconData? icon,
    Color? iconColor,
    List<Widget>? actions,
    bool barrierDismissible = true,
  }) {
    return showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (_) => AppDialog(
        title: title,
        message: message,
        content: content,
        icon: icon,
        iconColor: iconColor,
        actions: actions,
      ),
    );
  }

  /// Shows a two-button confirmation dialog returning `true` if confirmed.
  static Future<bool> confirm({
    required BuildContext context,
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool destructive = false,
    IconData? icon,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AppDialog(
        title: title,
        message: message,
        icon: icon,
        iconColor: destructive ? dialogCtx.hecwaColors.dangerForeground : null,
        actions: [
          AppButton.text(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            label: cancelLabel,
            compact: true,
          ),
          AppButton(
            variant: destructive
                ? AppButtonVariant.danger
                : AppButtonVariant.primary,
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            label: confirmLabel,
            compact: true,
          ),
        ],
      ),
    );
    return result == true;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final primary = context.colors.primary;

    return AlertDialog(
      backgroundColor: tokens.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: tokens.subtleBorder, width: 1),
      ),
      title: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 22, color: iconColor ?? primary),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: AppText(
              title,
              variant: AppTextVariant.titleLarge,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      content:
          content ??
          (message != null
              ? AppText(
                  message!,
                  variant: AppTextVariant.bodyMedium,
                  color: tokens.textSecondary,
                )
              : null),
      actions: actions,
    );
  }
}
