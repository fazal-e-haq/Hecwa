import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/config/legal_links.dart';
import 'package:hecwa/core/services/auth_service.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/auth/presentation/auth_screen.dart';
import 'package:hecwa/features/profile/presentation/settings_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthService extends Fake implements AuthService {
  int createEmailCalls = 0;
  String? lastFamilyName;

  @override
  Future<UserCredential> createEmailAccount(
    String email,
    String password, {
    String? familyName,
  }) async {
    createEmailCalls++;
    lastFamilyName = familyName;
    return _FakeUserCredential();
  }
}

class _FakeUserCredential extends Fake implements UserCredential {}

void main() {
  tearDown(() {
    HecwaLegalLinks.launchOverride = null;
  });

  testWidgets(
    'Sign Up requires Terms & Privacy checkbox and opens legal website URLs',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeAuth = _FakeAuthService();
      final launched = <Uri>[];
      HecwaLegalLinks.launchOverride = (uri) async {
        launched.add(uri);
        return true;
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            authServiceProvider.overrideWithValue(fakeAuth),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AuthScreen(page: AuthPage.signUp),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Checkbox is visible and starts unchecked on Sign Up.
      final checkboxFinder = find.byKey(const Key('signup_legal_checkbox'));
      expect(checkboxFinder, findsOneWidget);
      expect(tester.widget<Checkbox>(checkboxFinder).value, isFalse);

      // Fill Family Name, valid email, password, and confirm password WITHOUT checking box.
      expect(find.text('Family Name'), findsOneWidget);
      expect(find.text('Continue with Google'), findsNothing);
      await tester.enterText(find.byType(TextFormField).at(0), 'Khan Family');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'ammi@hecwa.app',
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'secret123');
      await tester.enterText(find.byType(TextFormField).at(3), 'secret123');

      final createButton = find.widgetWithText(FilledButton, 'Create account');
      await tester.ensureVisible(createButton);
      await tester.tap(createButton);
      await tester.pumpAndSettle();

      // Account creation must be blocked until legal consent is accepted.
      expect(fakeAuth.createEmailCalls, 0);
      expect(
        find.text(
          'Please accept the Terms of Service and Privacy Policy to create your account.',
        ),
        findsOneWidget,
      );

      // Verify inline Terms of Service and Privacy Policy link spans open URLs.
      final richText = tester.widget<RichText>(
        find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText().startsWith('I agree to the '),
        ),
      );
      final childSpans = <TextSpan>[];
      richText.text.visitChildren((span) {
        if (span is TextSpan) childSpans.add(span);
        return true;
      });
      final termsSpan = childSpans.firstWhere(
        (s) => s.text == 'Terms of Service',
      );
      final privacySpan = childSpans.firstWhere(
        (s) => s.text == 'Privacy Policy',
      );
      (termsSpan.recognizer as dynamic).onTap!();
      (privacySpan.recognizer as dynamic).onTap!();
      await tester.pumpAndSettle();
      expect(launched, [
        Uri.parse(HecwaLegalLinks.termsOfServiceUrl),
        Uri.parse(HecwaLegalLinks.privacyPolicyUrl),
      ]);

      // Check the consent checkbox -> error clears immediately.
      await tester.ensureVisible(checkboxFinder);
      await tester.tap(checkboxFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(checkboxFinder).value, isTrue);
      expect(
        find.text(
          'Please accept the Terms of Service and Privacy Policy to create your account.',
        ),
        findsNothing,
      );

      // Tapping Create account now succeeds and passes Family Name.
      await tester.ensureVisible(createButton);
      await tester.tap(createButton);
      await tester.pumpAndSettle();
      expect(fakeAuth.createEmailCalls, 1);
      expect(fakeAuth.lastFamilyName, 'Khan Family');

      // Sign In does not show the Sign Up consent checkbox.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            authServiceProvider.overrideWithValue(fakeAuth),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AuthScreen(page: AuthPage.signIn),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('signup_legal_checkbox')), findsNothing);
    },
  );

  for (final size in [
    const Size(320, 640),
    const Size(768, 1024),
    const Size(1440, 900),
  ]) {
    testWidgets(
      'SettingsScreen displays and launches Terms of Service and Privacy Policy at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final launched = <Uri>[];
        HecwaLegalLinks.launchOverride = (uri) async {
          launched.add(uri);
          return true;
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              unsyncedCountProvider.overrideWith((ref) async => 0),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: ThemeMode.dark,
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final termsTile = find.text('Terms of Service');
        await tester.ensureVisible(termsTile);
        expect(termsTile, findsOneWidget);
        await tester.tap(termsTile);
        await tester.pumpAndSettle();

        final privacyTile = find.text('Privacy Policy');
        await tester.ensureVisible(privacyTile);
        expect(privacyTile, findsOneWidget);
        await tester.tap(privacyTile);
        await tester.pumpAndSettle();

        expect(launched, [
          Uri.parse(HecwaLegalLinks.termsOfServiceUrl),
          Uri.parse(HecwaLegalLinks.privacyPolicyUrl),
        ]);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('Hosted legal HTML pages exist, have zero 1122 references, and match URLs', () {
    final termsFile = File('web/terms-of-service.html');
    final privacyFile = File('web/privacy-policy.html');
    final firebaseJson = File('firebase.json').readAsStringSync();

    expect(termsFile.existsSync(), isTrue);
    expect(privacyFile.existsSync(), isTrue);

    final termsHtml = termsFile.readAsStringSync();
    final privacyHtml = privacyFile.readAsStringSync();

    expect(termsHtml, contains('Terms of Service'));
    expect(privacyHtml, contains('Privacy Policy'));
    expect(termsHtml.contains('1122'), isFalse);
    expect(privacyHtml.contains('1122'), isFalse);

    expect(firebaseJson, contains('/terms-of-service'));
    expect(firebaseJson, contains('/privacy-policy'));
    expect(
      HecwaLegalLinks.termsOfServiceUrl,
      'https://hecwa-ai.web.app/terms-of-service',
    );
    expect(
      HecwaLegalLinks.privacyPolicyUrl,
      'https://hecwa-ai.web.app/privacy-policy',
    );
  });
}
