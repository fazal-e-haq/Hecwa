import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/widgets/hecwa_illustration.dart';
import 'package:hecwa/features/onboarding/presentation/onboarding_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('IBMPlexSans')
      ..addFont(
        rootBundle.load('assets/fonts/ibm_plex_sans/IBMPlexSans-Regular.ttf'),
      )
      ..addFont(
        rootBundle.load('assets/fonts/ibm_plex_sans/IBMPlexSans-SemiBold.ttf'),
      );
    await fonts.load();
  });
  for (final dark in [false, true]) {
    testWidgets(
      'Bundled artwork loads in the ${dark ? 'dark' : 'light'} theme',
      (tester) async {
        tester.view.physicalSize = const Size(960, 880);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final capture = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              home: Builder(
                builder: (context) => RepaintBoundary(
                  key: capture,
                  child: Scaffold(
                    backgroundColor: context.hecwaColors.canvas,
                    body: Padding(
                      padding: const EdgeInsets.all(30),
                      child: Column(
                        children: [
                          Text(
                            'Hecwa · Care made clear',
                            style: context.textStyles.headlineMedium,
                          ),
                          const SizedBox(height: 20),
                          Expanded(
                            child: GridView.count(
                              crossAxisCount: 2,
                              childAspectRatio: 1.3,
                              crossAxisSpacing: 28,
                              mainAxisSpacing: 20,
                              children: [
                                for (final artwork in HecwaArtwork.values)
                                  Column(
                                    children: [
                                      Expanded(
                                        child: HecwaIllustration(
                                          artwork: artwork,
                                          height: 260,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(switch (artwork) {
                                        HecwaArtwork.scan =>
                                          'Scan and understand',
                                        HecwaArtwork.safety =>
                                          'Compare medicines',
                                        HecwaArtwork.live =>
                                          'Talk about your health',
                                        HecwaArtwork.welcome => 'Welcome',
                                        HecwaArtwork.family =>
                                          'Care for your family',
                                      }, style: context.textStyles.titleLarge),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          final context = capture.currentContext!;
          for (final artwork in HecwaArtwork.values) {
            Object? failure;
            await precacheImage(
              ResizeImage(
                AssetImage('assets/illustrations/${artwork.fileName}'),
                width: 390,
              ),
              context,
              onError: (error, stack) => failure = error,
            );
            expect(failure, isNull, reason: artwork.fileName);
          }
        });
        await tester.pumpAndSettle();
        expect(find.byType(Image), findsNWidgets(HecwaArtwork.values.length));
        expect(tester.takeException(), isNull);
        if (const bool.fromEnvironment('WRITE_ART_PREVIEWS')) {
          await tester.runAsync(() async {
            final boundary =
                capture.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File(
              'build/artwork-preview-${dark ? 'dark' : 'light'}.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      },
    );
  }

  testWidgets(
    'Editorial illustrated onboarding fits a small phone and landscape with reduced motion',
    (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1;
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      for (final size in [const Size(320, 568), const Size(640, 360)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              theme: AppTheme.light(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const OnboardingScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(HecwaIllustration), findsOneWidget);
        expect(
          find.text('Read your\nreport.', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('Skip'), findsOneWidget);
        expect(find.text('Next'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
}
