import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// Unified Hecwa text input widget (`lib/core/widgets/textField/app_text_field.dart`).
///
/// Uses the bundled `IBMPlexSans` font family across text, labels, hints, and
/// validation messages. Use [AppTextField] for standard inputs and
/// [AppTextField.form] when inside a [Form] with validation.
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.labelText,
    this.hintText,
    this.helperText,
    this.errorText,
    this.errorMaxLines = 3,
    this.prefixIcon,
    this.prefix,
    this.suffixIcon,
    this.suffix,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.readOnly = false,
    this.enabled = true,
    this.autofocus = false,
    this.textDirection,
    this.autofillHints,
    this.borderless = false,
    this.fillColor,
    this.borderRadius,
    this.contentPadding,
    this.style,
    this.hintStyle,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
  }) : _isForm = false,
       initialValue = null,
       validator = null,
       autovalidateMode = null;

  const AppTextField.form({
    super.key,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.labelText,
    this.hintText,
    this.helperText,
    this.errorText,
    this.errorMaxLines = 3,
    this.prefixIcon,
    this.prefix,
    this.suffixIcon,
    this.suffix,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.readOnly = false,
    this.enabled = true,
    this.autofocus = false,
    this.textDirection,
    this.autofillHints,
    this.borderless = false,
    this.fillColor,
    this.borderRadius,
    this.contentPadding,
    this.style,
    this.hintStyle,
    this.inputFormatters,
    this.validator,
    this.autovalidateMode,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
  }) : _isForm = true;

  final bool _isForm;
  final TextEditingController? controller;
  final String? initialValue;
  final FocusNode? focusNode;
  final String? labelText;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final int errorMaxLines;
  final IconData? prefixIcon;
  final Widget? prefix;
  final Widget? suffixIcon;
  final Widget? suffix;
  final bool obscureText;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final bool readOnly;
  final bool enabled;
  final bool autofocus;
  final TextDirection? textDirection;
  final Iterable<String>? autofillHints;
  final bool borderless;
  final Color? fillColor;
  final double? borderRadius;
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? style;
  final TextStyle? hintStyle;
  final List<TextInputFormatter>? inputFormatters;
  final FormFieldValidator<String>? validator;
  final AutovalidateMode? autovalidateMode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;

  InputDecoration _buildDecoration(BuildContext context) {
    final tokens = context.hecwaColors;
    final resolvedPrefix =
        prefix ??
        (prefixIcon != null
            ? Icon(prefixIcon, size: 19, color: tokens.textSecondary)
            : null);

    if (borderless) {
      return InputDecoration(
        labelText: labelText,
        hintText: hintText,
        helperText: helperText,
        errorText: errorText,
        prefixIcon: resolvedPrefix,
        suffixIcon: suffixIcon ?? suffix,
        filled: fillColor != null,
        fillColor: fillColor ?? Colors.transparent,
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        contentPadding:
            contentPadding ??
            const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        hintStyle: (hintStyle ?? context.textStyles.bodyMedium)?.copyWith(
          fontFamily: AppTheme.fontFamily,
          color: hintStyle?.color ?? tokens.textMuted,
        ),
        labelStyle: context.textStyles.bodyMedium?.copyWith(
          fontFamily: AppTheme.fontFamily,
        ),
      );
    }

    final radius = borderRadius != null
        ? BorderRadius.circular(borderRadius!)
        : null;

    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      helperText: helperText,
      errorText: errorText,
      errorMaxLines: errorMaxLines,
      prefixIcon: resolvedPrefix,
      suffixIcon: suffixIcon ?? suffix,
      filled: true,
      fillColor: fillColor,
      contentPadding: contentPadding,
      border: radius != null
          ? OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none)
          : null,
      enabledBorder: radius != null
          ? OutlineInputBorder(
              borderRadius: radius,
              borderSide: BorderSide(color: tokens.subtleBorder, width: 1),
            )
          : null,
      focusedBorder: radius != null
          ? OutlineInputBorder(
              borderRadius: radius,
              borderSide: BorderSide(
                color: context.colors.primary,
                width: 1.6,
              ),
            )
          : null,
      labelStyle: context.textStyles.bodyMedium?.copyWith(
        fontFamily: AppTheme.fontFamily,
      ),
      hintStyle: (hintStyle ?? context.textStyles.bodyMedium)?.copyWith(
        fontFamily: AppTheme.fontFamily,
        color: hintStyle?.color ?? tokens.textMuted,
      ),
      helperStyle: context.textStyles.bodySmall?.copyWith(
        fontFamily: AppTheme.fontFamily,
      ),
      errorStyle: context.textStyles.bodySmall?.copyWith(
        fontFamily: AppTheme.fontFamily,
        color: tokens.dangerForeground,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = (style ?? context.textStyles.bodyLarge)?.copyWith(
      fontFamily: AppTheme.fontFamily,
    );
    final decoration = _buildDecoration(context);

    if (_isForm) {
      return TextFormField(
        controller: controller,
        initialValue: initialValue,
        focusNode: focusNode,
        decoration: decoration,
        style: textStyle,
        obscureText: obscureText,
        autocorrect: autocorrect,
        enableSuggestions: enableSuggestions,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        textCapitalization: textCapitalization,
        minLines: minLines,
        maxLines: obscureText ? 1 : maxLines,
        maxLength: maxLength,
        readOnly: readOnly,
        enabled: enabled,
        autofocus: autofocus,
        textDirection: textDirection,
        autofillHints: autofillHints,
        inputFormatters: inputFormatters,
        validator: validator,
        autovalidateMode: autovalidateMode,
        onChanged: onChanged,
        onFieldSubmitted: onSubmitted,
        onTap: onTap,
      );
    }

    return TextField(
      controller: controller,
      focusNode: focusNode,
      decoration: decoration,
      style: textStyle,
      obscureText: obscureText,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      minLines: minLines,
      maxLines: obscureText ? 1 : maxLines,
      maxLength: maxLength,
      readOnly: readOnly,
      enabled: enabled,
      autofocus: autofocus,
      textDirection: textDirection,
      autofillHints: autofillHints,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      onTap: onTap,
    );
  }
}
