import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';

/// Dedicated Forgot Password screen backed by Firebase Authentication
/// (`AuthService.sendResetEmail`) with full validation, error handling,
/// confirmation state, resend support, and return to Sign In.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail});

  final String? initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailCtrl = TextEditingController(
    text: widget.initialEmail?.trim() ?? '',
  );

  bool _sending = false;
  bool _sent = false;
  String _sentEmail = '';
  String? _emailError;
  String? _generalError;
  String? _resendNotice;

  static final _emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  bool _isValidEmail(String? value) =>
      _emailRegex.hasMatch(value?.trim() ?? '');

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  void _backToSignIn() {
    if (_sending) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/auth/sign-in');
    }
  }

  Future<void> _sendReset({bool isResend = false}) async {
    if (_sending) return;
    final targetEmail = isResend ? _sentEmail : _emailCtrl.text.trim();

    if (!isResend) {
      final valid = _formKey.currentState?.validate() ?? false;
      if (!valid) return;
    } else if (!_isValidEmail(targetEmail)) {
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _emailError = null;
      _generalError = null;
      _resendNotice = null;
    });

    try {
      await ref.read(authServiceProvider).sendResetEmail(targetEmail);
      if (!mounted) return;
      setState(() {
        _sent = true;
        _sentEmail = targetEmail;
        if (isResend) {
          _resendNotice = 'Reset link sent again. Please check your inbox.';
        }
      });
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      // Privacy-safe handling: never leak whether an email is registered.
      if (e.code == 'user-not-found') {
        setState(() {
          _sent = true;
          _sentEmail = targetEmail;
          if (isResend) {
            _resendNotice = 'Reset link sent again. Please check your inbox.';
          }
        });
        return;
      }
      setState(() {
        switch (e.code) {
          case 'invalid-email':
            _emailError = 'Enter a valid email address.';
          case 'network-request-failed':
            _generalError =
                'No internet connection. Please check your network and try again.';
          case 'too-many-requests':
            _generalError =
                'Too many reset attempts. Please wait a minute and try again.';
          case 'operation-not-allowed':
            _generalError =
                'Email password reset is currently unavailable. Please contact support.';
          default:
            _generalError =
                'Could not send password reset email right now. Please try again.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _generalError =
            'Could not send password reset email right now. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    final tokens = context.hecwaColors;

    return PopScope(
      canPop: !_sending,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Clean top-left Back button
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 0),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AppIconButton(
                    icon: LucideIcons.arrowLeft,
                    tooltip: 'Back',
                    iconSize: 22,
                    color: context.colors.onSurface,
                    onPressed: _sending ? null : _backToSignIn,
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: _sent
                          ? _buildSentConfirmation(context, primary, tokens)
                          : _buildEmailForm(context, primary, tokens),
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

  Widget _buildEmailForm(
    BuildContext context,
    Color primary,
    HecwaColors tokens,
  ) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: primary.withValues(alpha: 0.12),
              ),
              child: Icon(
                LucideIcons.keyRound,
                size: 26,
                color: primary,
              ),
            ),
          ),
          const SizedBox(height: 20),
          const AppText(
            'Forgot password?',
            variant: AppTextVariant.displaySmall,
            fontWeight: FontWeight.w600,
            letterSpacing: -1.0,
          ),
          const SizedBox(height: 8),
          AppText(
            'Enter the email address associated with your Hecwa account and we will send you a secure link to reset your password.',
            variant: AppTextVariant.bodyLarge,
            color: tokens.textSecondary,
            height: 1.45,
          ),
          const SizedBox(height: 24),
          AppTextField.form(
            controller: _emailCtrl,
            enabled: !_sending,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            labelText: 'Email',
            hintText: 'you@example.com',
            prefixIcon: LucideIcons.mail,
            errorText: _emailError,
            onChanged: (_) {
              if (_emailError != null || _generalError != null) {
                setState(() {
                  _emailError = null;
                  _generalError = null;
                });
              }
            },
            onSubmitted: (_) => _sendReset(),
            validator: (value) =>
                _isValidEmail(value) ? null : 'Enter a valid email address.',
          ),
          if (_generalError != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: AppText(
                _generalError!,
                variant: AppTextVariant.bodyMedium,
                color: context.colors.error,
              ),
            ),
          ],
          const SizedBox(height: 22),
          AppButton.primary(
            onPressed: _sending ? null : () => _sendReset(),
            isLoading: _sending,
            label: 'Send reset link',
            expand: true,
          ),
          const SizedBox(height: 10),
          AppButton.text(
            onPressed: _sending ? null : _backToSignIn,
            label: 'Back to Sign in',
          ),
        ],
      ),
    );
  }

  Widget _buildSentConfirmation(
    BuildContext context,
    Color primary,
    HecwaColors tokens,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: primary.withValues(alpha: 0.14),
            ),
            child: Icon(
              LucideIcons.mailCheck,
              size: 28,
              color: primary,
            ),
          ),
        ),
        const SizedBox(height: 20),
        const AppText(
          'Check your email',
          variant: AppTextVariant.displaySmall,
          fontWeight: FontWeight.w600,
          letterSpacing: -1.0,
        ),
        const SizedBox(height: 8),
        AppText(
          'If an account exists for $_sentEmail, we sent a password reset link. Open the link in your email to set a new password.',
          variant: AppTextVariant.bodyLarge,
          color: tokens.textSecondary,
          height: 1.48,
        ),
        const SizedBox(height: 12),
        AppCard(
          elevated: false,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.info, size: 18, color: primary),
              const SizedBox(width: 10),
              Expanded(
                child: AppText(
                  'Do not see it after a minute? Check your Spam or Junk folder, or resend the link below.',
                  variant: AppTextVariant.bodySmall,
                  color: tokens.textSecondary,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        if (_resendNotice != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: AppText(
              _resendNotice!,
              variant: AppTextVariant.bodyMedium,
              color: primary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
        if (_generalError != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: AppText(
              _generalError!,
              variant: AppTextVariant.bodyMedium,
              color: context.colors.error,
            ),
          ),
        ],
        const SizedBox(height: 22),
        AppButton.primary(
          onPressed: _sending ? null : _backToSignIn,
          label: 'Back to Sign in',
          expand: true,
        ),
        const SizedBox(height: 10),
        AppButton.outlined(
          onPressed: _sending ? null : () => _sendReset(isResend: true),
          isLoading: _sending,
          label: 'Resend reset link',
          expand: true,
        ),
        const SizedBox(height: 8),
        AppButton.text(
          onPressed: _sending
              ? null
              : () {
                  setState(() {
                    _sent = false;
                    _resendNotice = null;
                    _generalError = null;
                  });
                },
          label: 'Use a different email',
        ),
      ],
    );
  }
}
