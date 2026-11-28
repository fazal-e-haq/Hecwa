import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/assistant/presentation/assistant_screen.dart';
import '../../features/auth/presentation/auth_screen.dart';
import '../../features/home/presentation/home_dashboard_screen.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/profile/presentation/profile_settings_screen.dart';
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
  return GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(
        path: '/splash',
        pageBuilder: (context, state) => _fadePage(state, const SplashScreen()),
      ),
      GoRoute(
        path: '/onboarding',
        pageBuilder: (context, state) =>
            _fadePage(state, const OnboardingScreen()),
      ),
      GoRoute(
        path: '/auth',
        pageBuilder: (context, state) => _fadePage(state, const AuthScreen()),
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
            path: '/assistant',
            pageBuilder: (context, state) =>
                _fadePage(state, const AssistantScreen()),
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
});
