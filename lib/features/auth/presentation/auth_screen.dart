import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show AutofillHints, TextInput;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/legal_links.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/services/member_profile_extras_store.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_illustration.dart';

enum AuthPage {
  welcome(''),
  signIn('sign-in'),
  signUp('sign-up');

  const AuthPage(this.path);
  final String path;
}

enum _Action { email, demo, reset }

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.page = AuthPage.welcome});
  final AuthPage page;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _familyName = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late final TapGestureRecognizer _termsRecognizer;
  late final TapGestureRecognizer _privacyRecognizer;
  bool _hidden = true;
  bool _acceptedLegal = false;
  _Action? _working;
  String? _error, _notice, _emailError, _passwordError, _legalError;

  @override
  void initState() {
    super.initState();
    _termsRecognizer = TapGestureRecognizer()
      ..onTap = () => HecwaLegalLinks.open(
        context,
        HecwaLegalLinks.termsOfServiceUrl,
        errorMessage: ref.read(l10nProvider).t('legal_open_error'),
      );
    _privacyRecognizer = TapGestureRecognizer()
      ..onTap = () => HecwaLegalLinks.open(
        context,
        HecwaLegalLinks.privacyPolicyUrl,
        errorMessage: ref.read(l10nProvider).t('legal_open_error'),
      );
  }

  void _clearFieldErrors(String _) {
    if (_emailError != null || _passwordError != null || _notice != null) {
      setState(() {
        _emailError = null;
        _passwordError = null;
        _notice = null;
      });
    }
  }

  bool get _register => widget.page == AuthPage.signUp;
  bool _validEmail(String? value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value?.trim() ?? '');

  @override
  void dispose() {
    _termsRecognizer.dispose();
    _privacyRecognizer.dispose();
    _familyName.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit(_Action action) async {
    if (_working != null) return;
    if (action == _Action.email) {
      final formValid = _form.currentState?.validate() ?? false;
      final legalMissing = _register && !_acceptedLegal;
      if (legalMissing) {
        setState(() => _legalError = 'auth_legal_required');
      } else if (_legalError != null) {
        setState(() => _legalError = null);
      }
      if (!formValid || legalMissing) {
        return;
      }
    }
    if (action == _Action.reset && !_validEmail(_email.text)) {
      setState(() {
        _emailError = 'auth_email_invalid';
        _notice = null;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final settings = ref.read(appSettingsProvider.notifier);
    final oldMode = ref.read(appSettingsProvider).isDemoMode;
    final familyName = _familyName.text.trim();
    final email = _email.text.trim(), password = _password.text;
    setState(() {
      _working = action;
      _emailError = null;
      _passwordError = null;
      _legalError = null;
      _error = null;
      _notice = null;
    });
    try {
      final auth = ref.read(authServiceProvider);
      if (action == _Action.reset) {
        await auth.sendResetEmail(email);
        if (mounted) setState(() => _notice = 'auth_reset_sent');
        return;
      }
      // The auth stream can navigate immediately upon success. Set the mode
      // before that event so the profile provider loads the right household.
      await settings.setDemoMode(action == _Action.demo);
      switch (action) {
        case _Action.email:
          if (_register) {
            if (familyName.isNotEmpty) {
              try {
                await ref
                    .read(memberProfileExtrasProvider.notifier)
                    .setFamilyName(familyName);
              } catch (_) {}
            }
            await auth.createEmailAccount(
              email,
              password,
              familyName: familyName,
            );
          } else {
            await auth.signInWithEmail(email, password);
          }
          TextInput.finishAutofillContext();
        case _Action.demo:
          await auth.signInAnonymously();
        case _Action.reset:
          break;
      }
    } catch (error) {
      if (action != _Action.reset) await settings.setDemoMode(oldMode);
      if (!mounted) return;
      if (action == _Action.reset &&
          error is FirebaseAuthException &&
          error.code == 'user-not-found') {
        setState(() => _notice = 'auth_reset_sent');
      } else {
        final key = _errorKey(error, action);
        setState(() {
          if (action == _Action.reset ||
              (action == _Action.email &&
                  (key == 'auth_email_used' || key == 'auth_email_invalid'))) {
            _emailError = key;
          } else if (action == _Action.email) {
            _passwordError = key;
          } else {
            _error = key;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  String _errorKey(Object error, _Action action) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'network-request-failed':
          return 'auth_network';
        case 'too-many-requests':
          return 'auth_rate_limited';
        case 'invalid-email':
          return 'auth_email_invalid';
        case 'weak-password':
          return 'auth_password_short';
        case 'email-already-in-use':
          return 'auth_email_used';
        case 'wrong-password':
        case 'invalid-credential':
        case 'user-not-found':
          return 'auth_invalid_credentials';
        case 'operation-not-allowed':
          if (action == _Action.email || action == _Action.reset) {
            return 'auth_email_disabled';
          }
      }
    }
    return switch (action) {
      _Action.demo => 'auth_demo_error',
      _ => 'auth_form_error',
    };
  }

  void _open(AuthPage next) {
    if (_working != null) return;
    final route = '/auth/${next.path}';
    if (widget.page == AuthPage.welcome) {
      context.push(route);
    } else {
      context.pushReplacement(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final welcome = widget.page == AuthPage.welcome;
    return PopScope(
      canPop: _working == null,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final wide = welcome && bounds.maxWidth >= 760;
                    final art = _WelcomeArt(
                      height: wide
                          ? 370
                          : (bounds.maxHeight * .44).clamp(165.0, 360.0),
                    );
                    final actions = _welcomeActions(context, l10n);
                    final content = welcome
                        ? (wide
                              ? Row(
                                  children: [
                                    Expanded(child: art),
                                    const SizedBox(width: 42),
                                    Expanded(child: actions),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    art,
                                    const SizedBox(height: 22),
                                    actions,
                                  ],
                                ))
                        : _credentials(context, l10n);
                    return Center(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.all(16),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: wide ? 1000 : 460,
                          ),
                          child: content,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _welcomeActions(BuildContext context, HecwaL10n l10n) => _Reveal(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AccentHeading(l10n.t('welcome_title')),
        const SizedBox(height: 8),
        AppText(l10n.t('welcome_body'), variant: AppTextVariant.bodyLarge),
        const SizedBox(height: 22),
        BouncyTap(
          child: AppButton.primary(
            onPressed: _working == null ? () => _open(AuthPage.signIn) : null,
            label: l10n.t('auth_login'),
            trailingIcon: LucideIcons.arrowRight,
            expand: true,
          ),
        ),
        const SizedBox(height: 10),
        BouncyTap(
          child: AppButton.outlined(
            onPressed: _working == null ? () => _open(AuthPage.signUp) : null,
            label: l10n.t('auth_register'),
            expand: true,
          ),
        ),
        const SizedBox(height: 8),
        AppButton.text(
          onPressed: _working == null ? () => _submit(_Action.demo) : null,
          isLoading: _working == _Action.demo,
          icon: LucideIcons.play,
          label: l10n.t('auth_demo_short'),
        ),
        ..._feedback(context, l10n),
      ],
    ),
  );

  Widget _credentials(BuildContext context, HecwaL10n l10n) {
    final enabled = _working == null;
    return AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Reveal(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    l10n.t(_register ? 'register_title' : 'login_title'),
                    variant: AppTextVariant.displaySmall,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -1.2,
                  ),
                  const SizedBox(height: 6),
                  AppText(
                    l10n.t(_register ? 'register_body' : 'login_body'),
                    variant: AppTextVariant.bodyLarge,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _Reveal(
              delay: .12,
              child: Column(
                children: [
                  if (_register) ...[
                    AppTextField.form(
                      controller: _familyName,
                      enabled: enabled,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.familyName],
                      labelText: 'Family Name',
                      hintText: 'e.g. Khan Family',
                      prefixIcon: LucideIcons.users,
                      validator: (value) =>
                          (value == null || value.trim().isEmpty)
                          ? 'Please enter your family name'
                          : null,
                    ),
                    const SizedBox(height: 14),
                  ],
                  AppTextField.form(
                    controller: _email,
                    onChanged: _clearFieldErrors,
                    enabled: enabled,
                    autocorrect: false,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    labelText: l10n.t('auth_email'),
                    errorText: _emailError == null
                        ? null
                        : l10n.t(_emailError!),
                    prefixIcon: LucideIcons.mail,
                    validator: (value) => _validEmail(value)
                        ? null
                        : l10n.t('auth_email_invalid'),
                  ),
                  const SizedBox(height: 14),
                  AppTextField.form(
                    controller: _password,
                    onChanged: _clearFieldErrors,
                    enabled: enabled,
                    obscureText: _hidden,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: [
                      _register
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    textInputAction: _register
                        ? TextInputAction.next
                        : TextInputAction.done,
                    onSubmitted: _register
                        ? null
                        : (_) => _submit(_Action.email),
                    labelText: l10n.t('auth_password'),
                    errorText: _passwordError == null
                        ? null
                        : l10n.t(_passwordError!),
                    prefixIcon: LucideIcons.lockKeyhole,
                    suffixIcon: AppIconButton(
                      tooltip: l10n.t(
                        _hidden ? 'auth_show_password' : 'auth_hide_password',
                      ),
                      onPressed: () => setState(() => _hidden = !_hidden),
                      icon: _hidden ? LucideIcons.eye : LucideIcons.eyeOff,
                      iconSize: 18,
                      compact: true,
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return l10n.t('auth_password_required');
                      }
                      if (_register && value.length < 6) {
                        return l10n.t('auth_password_short');
                      }
                      return null;
                    },
                  ),
                  if (_register) ...[
                    const SizedBox(height: 14),
                    AppTextField.form(
                      controller: _confirm,
                      enabled: enabled,
                      obscureText: _hidden,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(_Action.email),
                      labelText: l10n.t('auth_confirm'),
                      prefixIcon: LucideIcons.lockKeyhole,
                      validator: (value) => value == _password.text
                          ? null
                          : l10n.t('auth_password_match'),
                    ),
                    const SizedBox(height: 12),
                    _legalConsent(context, l10n, enabled),
                  ] else
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: AppButton.text(
                        onPressed: enabled
                            ? () => _submit(_Action.reset)
                            : null,
                        isLoading: _working == _Action.reset,
                        label: l10n.t('auth_forgot'),
                      ),
                    ),
                ],
              ),
            ),
            ..._feedback(context, l10n),
            const SizedBox(height: 14),
            _Reveal(
              delay: .24,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BouncyTap(
                    child: AppButton.primary(
                      onPressed: enabled ? () => _submit(_Action.email) : null,
                      isLoading: _working == _Action.email,
                      label: l10n.t(
                        _register ? 'auth_register' : 'auth_login',
                      ),
                      expand: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  BouncyTap(
                    child: AppButton.text(
                      onPressed: enabled ? () => _submit(_Action.demo) : null,
                      isLoading: _working == _Action.demo,
                      icon: LucideIcons.play,
                      label: l10n.t('auth_demo_short'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppText(
                        l10n.t(_register ? 'auth_returning' : 'auth_new'),
                        variant: AppTextVariant.bodyMedium,
                      ),
                      AppButton.text(
                        onPressed: enabled
                            ? () => _open(
                                _register ? AuthPage.signIn : AuthPage.signUp,
                              )
                            : null,
                        label: l10n.t(
                          _register ? 'auth_login' : 'auth_register',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legalConsent(
    BuildContext context,
    HecwaL10n l10n,
    bool enabled,
  ) {
    final tokens = context.hecwaColors;
    final baseStyle = context.textStyles.bodySmall?.copyWith(
      color: tokens.textSecondary,
      height: 1.45,
    );
    final linkStyle = baseStyle?.copyWith(
      color: context.colors.primary,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: context.colors.primary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Checkbox(
              key: const Key('signup_legal_checkbox'),
              value: _acceptedLegal,
              activeColor: context.colors.primary,
              checkColor: context.colors.onPrimary,
              side: BorderSide(
                color: _legalError != null
                    ? context.colors.error
                    : tokens.textMuted,
                width: 1.5,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              visualDensity: VisualDensity.compact,
              onChanged: enabled
                  ? (value) {
                      setState(() {
                        _acceptedLegal = value ?? false;
                        if (_acceptedLegal) _legalError = null;
                      });
                    }
                  : null,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: baseStyle,
                  children: [
                    TextSpan(text: l10n.t('auth_legal_prefix')),
                    TextSpan(
                      text: l10n.t('terms_of_service'),
                      style: linkStyle,
                      recognizer: _termsRecognizer,
                    ),
                    TextSpan(text: l10n.t('auth_legal_and')),
                    TextSpan(
                      text: l10n.t('privacy_policy'),
                      style: linkStyle,
                      recognizer: _privacyRecognizer,
                    ),
                    TextSpan(text: l10n.t('auth_legal_suffix')),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_legalError != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 40, top: 2),
            child: Semantics(
              liveRegion: true,
              child: AppText(
                l10n.t(_legalError!),
                variant: AppTextVariant.bodySmall,
                color: context.colors.error,
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _feedback(BuildContext context, HecwaL10n l10n) {
    final key = _error ?? _notice;
    if (key == null) return [];
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Semantics(
          liveRegion: true,
          child: AppText(
            l10n.t(key),
            variant: AppTextVariant.bodyMedium,
            color: _error == null
                ? context.colors.primary
                : context.colors.error,
          ),
        ),
      ),
    ];
  }
}

class _Reveal extends StatelessWidget {
  const _Reveal({required this.child, this.delay = 0});
  final Widget child;
  final double delay;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 470),
      child: child,
      builder: (context, value, child) {
        final t = Interval(
          delay,
          1,
          curve: Curves.easeOutCubic,
        ).transform(value);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

class _WelcomeArt extends StatelessWidget {
  const _WelcomeArt({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) {
    final artwork = HecwaIllustration(
      artwork: HecwaArtwork.welcome,
      height: height,
    );
    if (MediaQuery.disableAnimationsOf(context)) return artwork;
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 540),
      tween: Tween(begin: .92, end: 1),
      curve: Curves.easeOutCubic,
      child: artwork,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
    );
  }
}
