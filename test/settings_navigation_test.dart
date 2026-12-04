import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/router/app_router.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/services/auth_service.dart';
import 'package:hecwa/features/auth/presentation/auth_screen.dart';
import 'package:hecwa/core/widgets/card/app_card.dart';
import 'package:hecwa/core/widgets/navigation/appBar/app_bar.dart';
import 'package:hecwa/core/widgets/navigation/bottomBar/bottom_bar.dart';
import 'package:hecwa/features/profile/presentation/profile_settings_screen.dart';
import 'package:hecwa/features/profile/presentation/settings_screen.dart';
import 'package:hecwa/features/onboarding/presentation/onboarding_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'qa-account';

  @override
  String? get displayName => 'Ayesha Khan';

  @override
  String? get email => 'ayesha@hecwa.test';
}

class _RejectedAuth extends Fake implements AuthService {
  int attempts = 0;
  final resetEmails = <String>[];
  @override
  Future<UserCredential> signInWithEmail(String email, String password) async {
    attempts++;
    throw FirebaseAuthException(code: 'invalid-credential');
  }

  @override
  Future<void> sendResetEmail(String email) async {
    resetEmails.add(email);
  }
}

class _Profiles extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async => [];
}

class _SelectableProfiles extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async {
    const primary = FamilyProfile(
      id: 'a',
      name: 'Ayesha Khan',
      relation: 'Self',
      age: 30,
      gender: 'Female',
      preferredLanguage: 'en',
      updatedAt: 0,
    );
    return [
      primary,
      primary.copyWith(id: 'b', name: 'Sana Khan', relation: 'Sister'),
    ];
  }
}

void main() {
  testWidgets('family member first tap selects, second tap opens details', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authStateProvider.overrideWith((ref) => Stream.value(_User())),
        familyProfilesProvider.overrideWith(_SelectableProfiles.new),
        unsyncedCountProvider.overrideWith((ref) async => 0),
        totalEstimatedPkrSavingsProvider.overrideWith((ref) async => 0),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        GoRoute(
          path: '/profile',
          builder: (_, _) => const ProfileSettingsScreen(),
          routes: [
            GoRoute(
              path: 'member/:id',
              builder: (_, state) => Scaffold(
                body: Text('Details for ${state.pathParameters['id']}'),
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final member = find.bySemanticsLabel('Sana Khan, Sister');
    expect(member, findsOneWidget);
    expect(container.read(activeProfileProvider)?.id, 'a');

    await tester.tap(member);
    await tester.pumpAndSettle();
    expect(container.read(activeProfileProvider)?.id, 'b');
    expect(router.routerDelegate.currentConfiguration.uri.path, '/profile');
    expect(find.text('Details for b'), findsNothing);

    await tester.tap(member);
    await tester.pumpAndSettle();
    expect(find.text('Details for b'), findsOneWidget);
    expect(container.read(activeProfileProvider)?.id, 'b');
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  testWidgets(
    'Firebase rejects credentials at the password field and editing clears the error',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final auth = _RejectedAuth();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            authServiceProvider.overrideWithValue(auth),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AuthScreen(page: AuthPage.signIn),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, 'person@example.test');
      await tester.enterText(fields.last, 'example-password');
      final submit = find.widgetWithText(FilledButton, 'Sign in');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(auth.attempts, 1);
      expect(
        find.descendant(
          of: fields.last,
          matching: find.text('Check your email and password and try again.'),
        ),
        findsOneWidget,
      );
      await tester.enterText(fields.last, 'another-password');
      await tester.pumpAndSettle();
      expect(
        find.text('Check your email and password and try again.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Forgot Password flow validates email, sends reset link, supports resend, and returns to Sign in',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final auth = _RejectedAuth();
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          authServiceProvider.overrideWithValue(auth),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          onboardingFinishedThisLaunchProvider.overrideWith((ref) => true),
        ],
      );
      addTearDown(container.dispose);
      final router = container.read(appRouterProvider);
      router.go('/auth/sign-in');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Pre-fill email on Sign in and tap Forgot password?
      await tester.enterText(
        find.byType(TextFormField).first,
        'family@hecwa.test',
      );
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();

      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.text('Send reset link'), findsOneWidget);
      expect(find.text('family@hecwa.test'), findsOneWidget);

      // Send reset link
      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();
      expect(auth.resetEmails, ['family@hecwa.test']);
      expect(find.text('Check your email'), findsOneWidget);

      // Resend reset link
      await tester.tap(find.text('Resend reset link'));
      await tester.pumpAndSettle();
      expect(auth.resetEmails, ['family@hecwa.test', 'family@hecwa.test']);
      expect(find.textContaining('Reset link sent again'), findsOneWidget);

      // Return to Sign in
      await tester.tap(find.text('Back to Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back.'), findsOneWidget);
    },
  );

  testWidgets(
    'Completing the tour opens sign-in, and a fresh launch shows page one again',
    (tester) async {
      SharedPreferences.setMockInitialValues({'hecwa_onboarded': true});
      final prefs = await SharedPreferences.getInstance();
      for (var launch = 0; launch < 2; launch++) {
        final container = ProviderContainer(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
          ],
        );
        final router = container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Read your\nreport.', findRichText: true),
          findsOneWidget,
        );
        if (launch == 0) {
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
          expect(
            find.text('Spot a medicine\noverlap.', findRichText: true),
            findsOneWidget,
          );
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
          expect(
            find.text('Talk live\nwith AI.', findRichText: true),
            findsOneWidget,
          );
          // Final tap dissolves onboarding cleanly into the Welcome (/auth) screen.
          await tester.tap(find.text('Get Started'));
          await tester.pump();
          await tester.pumpAndSettle();
          expect(router.routerDelegate.currentConfiguration.uri.path, '/auth');
          await tester.pumpAndSettle();
          await tester.tap(find.text('Sign in'));
          await tester.pumpAndSettle();
          expect(find.text('Welcome back.'), findsOneWidget);
          await tester.tap(find.text('Sign in').last);
          await tester.pumpAndSettle();
          expect(find.text('Enter a valid email address.'), findsOneWidget);
          expect(find.text('Enter your password.'), findsOneWidget);
          await tester.ensureVisible(find.text('Create account'));
          await tester.tap(find.text('Create account'));
          await tester.pumpAndSettle();
          expect(find.text('Confirm password'), findsOneWidget);
          await tester.enterText(
            find.byType(TextFormField).at(0),
            'tester@example.com',
          );
          await tester.enterText(
            find.byType(TextFormField).at(1),
            'example-password',
          );
          await tester.enterText(find.byType(TextFormField).at(2), 'different');
          await tester.ensureVisible(
            find.widgetWithText(FilledButton, 'Create account'),
          );
          await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
          await tester.pumpAndSettle();
          expect(find.text('Your passwords don’t match.'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
        container.dispose();
      }
    },
  );

  for (final size in [
    const Size(320, 640),
    const Size(768, 1024),
    const Size(1440, 900),
  ]) {
    testWidgets(
      'Launch onboarding and signed-in settings navigation at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        SharedPreferences.setMockInitialValues({'hecwa_onboarded': true});
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            authStateProvider.overrideWith((ref) => Stream.value(_User())),
            familyProfilesProvider.overrideWith(_Profiles.new),
            unsyncedCountProvider.overrideWith((ref) async => 0),
          ],
        );
        addTearDown(container.dispose);
        final router = container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        // Splash branding appears first before the opening circle expands.
        expect(find.text('Hecwa'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingScreen), findsOneWidget);
        await tester.tap(find.text('Skip'));
        await tester.pumpAndSettle();
        expect(router.routerDelegate.currentConfiguration.uri.path, '/home');
        await tester.tap(find.byTooltip('Notifications'));
        await tester.pumpAndSettle();
        expect(find.text('Recent dose activity'), findsOneWidget);
        expect(
          find.text('No device reminders scheduled for this profile.'),
          findsOneWidget,
        );
        router.pop();
        await tester.pumpAndSettle();
        final aiFab = find.byTooltip('Hecwa Assistant');
        if (aiFab.evaluate().isNotEmpty) {
          await tester.tap(aiFab.first);
        } else {
          router.push('/assistant');
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        expect(find.byType(HecwaCircularRevealTransition), findsOneWidget);
        await tester.pumpAndSettle();
        // Check redesigned Chat screen: ChatGPT drawer menu, "Ask Hecwa", no "Check my understanding"
        expect(find.byTooltip('Chat menu'), findsOneWidget);
        expect(find.text('Ask Hecwa'), findsOneWidget);
        expect(find.text('Check my understanding'), findsNothing);
        router.push('/assistant/teach-back');
        await tester.pumpAndSettle();
        expect(
          GoRouterState.of(tester.element(find.text('Start practice')))
              .uri
              .path,
          '/assistant/teach-back',
        );
        expect(find.text('Start practice'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        router.pop();
        await tester.pump(const Duration(milliseconds: 140));
        expect(find.byType(HecwaCircularRevealTransition), findsOneWidget);
        await tester.pumpAndSettle();
        router.go('/profile');
        await tester.pumpAndSettle();
        expect(
          tester.widget<HecwaAppBar>(find.byType(HecwaAppBar)).showBackButton,
          isFalse,
        );
        await tester.tap(find.byIcon(LucideIcons.settings));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byType(SettingsScreen), findsOneWidget);
        final slides = tester.widgetList<SlideTransition>(
          find.byType(SlideTransition),
        );
        expect(
          slides.any(
            (slide) =>
                slide.position.value.dy > 0 && slide.position.value.dy < 1,
          ),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(HecwaBottomBar), findsNothing);

        // Theme toggle works directly in Settings
        expect(find.text('Dark Mode'), findsOneWidget);
        await tester.tap(find.text('Dark Mode'));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(identical(router, container.read(appRouterProvider)), isTrue);

        // Offline AI was completely removed from Settings
        expect(find.text('Offline Edge AI (Gemma 3)'), findsNothing);
        expect(find.textContaining('Offline Gemma'), findsNothing);

        // Privacy & Data was removed from Settings (Privacy Policy lives under Legal)
        expect(
          find.text(container.read(l10nProvider).t('privacy_title')),
          findsNothing,
        );
        expect(find.text('Cloud Sync'), findsNothing);
        expect(find.text('Hands-Free System Assistant'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(AppCard),
          ),
          findsNothing,
        );
        expect(find.text('Privacy Policy'), findsOneWidget);

        // Sign Out shows confirmation dialog first before signing out
        final signOutRow = find.text('Sign Out');
        await tester.ensureVisible(signOutRow);
        await tester.tap(signOutRow);
        await tester.pumpAndSettle();
        expect(find.text('Sign out of Hecwa?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);

        expect(find.text('Replay onboarding'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
