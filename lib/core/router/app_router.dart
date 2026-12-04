import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../state/app_providers.dart';
import '../theme/hecwa_colors.dart';
import '../widgets/navigation/bottomBar/bottom_bar.dart'
    show HecwaAiTransitionOrigin;
import '../../features/assistant/presentation/assistant_screen.dart';
import '../../features/assistant/presentation/live_talk_screen.dart';
import '../../features/assistant/presentation/teach_back_screen.dart';
import '../../features/auth/presentation/auth_screen.dart';
import '../../features/auth/presentation/forgot_password_screen.dart';
import '../../features/home/presentation/home_dashboard_screen.dart';
import '../../features/home/presentation/notifications_screen.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/profile/presentation/member_profile_screen.dart';
import '../../features/profile/presentation/profile_settings_screen.dart';
import '../../features/profile/presentation/privacy_screen.dart';
import '../../features/profile/presentation/settings_screen.dart';
import '../../features/records/presentation/sehat_file_screen.dart';
import '../../features/scan/presentation/scan_hub_screen.dart';
import '../../features/scan/presentation/scan_result_screen.dart';
import '../../features/shell/presentation/hecwa_shell_screen.dart';
import '../../features/splash/presentation/splash_screen.dart';
import '../../features/tracker/presentation/schedule_review_screen.dart';
import '../../features/tracker/presentation/tracker_screen.dart';

CustomTransitionPage<void> _fadePage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 240),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(opacity: animation, child: child);
    },
  );
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh();
  ref.listen(authStateProvider, (_, _) => refresh.refresh());
  ref.listen(onboardingFinishedThisLaunchProvider, (_, _) => refresh.refresh());

  String? requestedPath;
  final router = GoRouter(
    initialLocation: ref.read(onboardingFinishedThisLaunchProvider)
        ? '/splash'
        : '/onboarding',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authStateProvider);
      final location = state.matchedLocation;
      final isSplash = location == '/splash';
      final isOnboarding = location == '/onboarding';
      final isAuth = location == '/auth' || location.startsWith('/auth/');

      if (!ref.read(onboardingFinishedThisLaunchProvider)) {
        if (isOnboarding) return null;
        if (!isAuth && !isSplash && location != '/' && state.error == null) {
          requestedPath = state.uri.toString();
        }
        return '/onboarding';
      }
      if (auth.isLoading) return isSplash ? null : '/splash';
      if (auth.valueOrNull == null) return isAuth ? null : '/auth';
      if (isSplash || isOnboarding || isAuth) {
        final destination = requestedPath ?? '/home';
        requestedPath = null;
        return destination;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        pageBuilder: (context, state) => _fadePage(state, const SplashScreen()),
      ),
      GoRoute(
        path: '/onboarding',
        pageBuilder: (context, state) =>
            _fadePage(state, const OnboardingScreen(showSplashIntro: true)),
      ),
      GoRoute(
        path: '/auth',
        pageBuilder: (context, state) => _fadePage(state, const AuthScreen()),
        routes: [
          for (final page in [AuthPage.signIn, AuthPage.signUp])
            GoRoute(
              path: page.path,
              pageBuilder: (context, state) =>
                  _fadePage(state, AuthScreen(page: page, key: ValueKey(page))),
            ),
          GoRoute(
            path: 'forgot-password',
            pageBuilder: (context, state) => _fadePage(
              state,
              ForgotPasswordScreen(
                initialEmail: state.uri.queryParameters['email'],
              ),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) =>
            settingsPage(state, const SettingsScreen()),
      ),
      GoRoute(
        path: '/privacy',
        pageBuilder: (context, state) =>
            _fadePage(state, const PrivacyScreen()),
      ),
      GoRoute(
        path: '/assistant',
        pageBuilder: (context, state) => circularExpandPage(
          state,
          AssistantScreen(
            initialPrompt: state.uri.queryParameters['q'],
            autoListen: state.uri.queryParameters['autolisten'] == '1',
            speakReplies: state.uri.queryParameters['speak'] == '1',
            voiceSessionNonce: state.uri.queryParameters['ts'],
          ),
        ),
        routes: [
          GoRoute(
            path: 'teach-back',
            pageBuilder: (context, state) => settingsPage(
              state,
              TeachBackScreen(
                medicineId: state.uri.queryParameters['medicine'],
                profileId: state.uri.queryParameters['profile'],
              ),
            ),
          ),
          GoRoute(
            path: 'live',
            pageBuilder: (context, state) =>
                settingsPage(state, const LiveTalkScreen()),
          ),
        ],
      ),
      GoRoute(
        path: '/notifications',
        pageBuilder: (context, state) =>
            settingsPage(state, const NotificationsScreen()),
      ),
      GoRoute(
        path: '/profile/member/:id',
        pageBuilder: (context, state) => settingsPage(
          state,
          MemberProfileScreen(profileId: state.pathParameters['id']),
        ),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            HecwaShellScreen(location: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: '/home',
            pageBuilder: (context, state) =>
                _fadePage(state, const HomeDashboardScreen()),
          ),
          GoRoute(
            path: '/scan',
            pageBuilder: (context, state) =>
                _fadePage(state, const ScanHubScreen()),
          ),
          GoRoute(
            path: '/scan/result',
            pageBuilder: (context, state) =>
                _fadePage(state, const ScanResultScreen()),
          ),
          GoRoute(
            path: '/schedule/review',
            pageBuilder: (context, state) =>
                _fadePage(state, const ScheduleReviewScreen()),
          ),
          GoRoute(
            path: '/tracker',
            pageBuilder: (context, state) =>
                _fadePage(state, const TrackerScreen()),
          ),
          GoRoute(
            path: '/records',
            pageBuilder: (context, state) =>
                _fadePage(state, const SehatFileScreen()),
          ),
          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) =>
                _fadePage(state, const ProfileSettingsScreen()),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

class _RouterRefresh extends ChangeNotifier {
  void refresh() => notifyListeners();
}

/// Full-screen settings entrance; only transforms the composited page.
CustomTransitionPage<void> settingsPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 360),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
        child: child,
      );
    },
  );
}

/// Circular expand & reverse de-expand page transition for the AI Assistant:
/// smoothly glides outward from the right-side circular AI button on open and
/// gently shrinks back into that same circle when closed.
CustomTransitionPage<void> circularExpandPage(
  GoRouterState state,
  Widget child,
) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    opaque: false,
    transitionDuration: const Duration(milliseconds: 640),
    reverseTransitionDuration: const Duration(milliseconds: 540),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      return HecwaCircularRevealTransition(animation: animation, child: child);
    },
  );
}

/// Clips [child] with a smooth expanding/de-expanding circle originating from
/// the circular AI launcher button's exact screen coordinates.
class HecwaCircularRevealTransition extends StatelessWidget {
  const HecwaCircularRevealTransition({
    super.key,
    required this.animation,
    required this.child,
  });

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final primary = context.colors.primary;
    final curved = CurvedAnimation(
      parent: animation,
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      reverseCurve: Curves.easeInOutCubic,
    );

    return AnimatedBuilder(
      animation: curved,
      builder: (context, childWidget) {
        final t = curved.value.clamp(0.0, 1.0);
        if (t >= 0.999) return childWidget!;
        final size = MediaQuery.sizeOf(context);
        final origin = HecwaAiTransitionOrigin.resolve(size, isRtl: isRtl);
        final veilOpacity = (1.0 - (t / 0.34).clamp(0.0, 1.0)) * 0.85;

        return ClipPath(
          clipper: _AiCircularRevealClipper(
            center: origin,
            fraction: t,
            minRadius: 29.0,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              childWidget!,
              if (veilOpacity > 0.01)
                IgnorePointer(
                  child: ColoredBox(
                    color: primary.withValues(alpha: veilOpacity),
                  ),
                ),
            ],
          ),
        );
      },
      child: child,
    );
  }
}

class _AiCircularRevealClipper extends CustomClipper<Path> {
  const _AiCircularRevealClipper({
    required this.center,
    required this.fraction,
    required this.minRadius,
  });

  final Offset center;
  final double fraction;
  final double minRadius;

  @override
  Path getClip(Size size) {
    final corners = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    var maxRadius = 0.0;
    for (final c in corners) {
      maxRadius = math.max(maxRadius, (c - center).distance);
    }
    final radius = minRadius + (maxRadius + 24.0 - minRadius) * fraction;
    return Path()..addOval(Rect.fromCircle(center: center, radius: radius));
  }

  @override
  bool shouldReclip(covariant _AiCircularRevealClipper oldClipper) =>
      oldClipper.fraction != fraction || oldClipper.center != center;
}
