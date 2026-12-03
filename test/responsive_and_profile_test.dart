import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hecwa/core/ai/cloud_agent_service.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/database/local_db_repository.dart';
import 'package:hecwa/core/localization/hecwa_l10n.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/responsive/responsive_layout.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/router/app_router.dart';
import 'package:hecwa/features/profile/presentation/settings_screen.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/widgets/navigation/appBar/app_bar.dart';
import 'package:hecwa/core/widgets/navigation/bottomBar/bottom_bar.dart';
import 'package:hecwa/core/widgets/navigation/liquid_nav_bar.dart';
import 'package:hecwa/core/widgets/navigation/sideBar/side_bar.dart';
import 'package:hecwa/features/assistant/presentation/assistant_screen.dart';
import 'package:hecwa/features/home/presentation/home_dashboard_screen.dart';
import 'package:hecwa/features/profile/presentation/member_profile_screen.dart';
import 'package:hecwa/features/profile/presentation/profile_settings_screen.dart';
import 'package:hecwa/features/records/presentation/sehat_file_screen.dart';
import 'package:hecwa/features/scan/presentation/scan_hub_screen.dart';
import 'package:hecwa/features/shell/presentation/hecwa_shell_screen.dart';
import 'package:hecwa/features/tracker/presentation/tracker_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _TestProfilesNotifier extends FamilyProfilesNotifier {
  _TestProfilesNotifier(this._items);

  final List<FamilyProfile> _items;

  @override
  Future<List<FamilyProfile>> build() async => _items;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Responsive MobileLayout, TabletLayout & HecwaSideBar', () {
    late LocalDbMobile db;

    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    setUp(() async {
      db = LocalDbMobile(
        customDbPath: inMemoryDatabasePath,
        assetLoader: (p) => File(p).readAsString(),
      );
      await db.init();
    });

    tearDown(() async => db.close());

    testWidgets(
      'HecwaResponsiveLayout selects MobileLayout on 360x780, TabletLayout with HecwaSideBar on 768x1024, and clean desktop scaffold on 1440x900',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const screen = HecwaResponsiveLayout(
          title: 'Custom Page Title',
          selectedNavIndex: 0,
          body: Text('Only Body Content'),
        );

        // 1. Mobile (360x780) -> MobileLayout + HecwaBottomBar + HecwaAiFab
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.light(), home: screen),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(MobileLayout), findsOneWidget);
        expect(find.byType(TabletLayout), findsNothing);
        expect(find.byType(HecwaBottomBar), findsOneWidget);
        expect(find.byType(HecwaSideBar), findsNothing);
        expect(find.byType(HecwaAiFab), findsOneWidget);
        // Compact 3-tab bottom bar (Home, Tracker, Profile — no Scan in nav bar)
        // with circular AI button positioned to the right of the nav bar capsule.
        final navItems = tester
            .widget<HecwaBottomBar>(find.byType(HecwaBottomBar))
            .items;
        expect(navItems.length, 3);
        expect(navItems.any((i) => i.route == '/scan'), isFalse);
        final pillRect = tester.getRect(find.byType(HecwaLiquidNavBar));
        final aiRect = tester.getRect(find.byType(HecwaAiFab));
        expect(aiRect.left, greaterThan(pillRect.right));
        expect((aiRect.center.dy - pillRect.center.dy).abs(), lessThan(4.0));
        expect(find.text('Custom Page Title'), findsOneWidget);
        expect(find.text('Only Body Content'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Tablet (768x1024) -> TabletLayout + HecwaSideBar + HecwaAiFab (no bottom bar)
        tester.view.physicalSize = const Size(768, 1024);
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.light(), home: screen),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(TabletLayout), findsOneWidget);
        expect(find.byType(MobileLayout), findsNothing);
        expect(find.byType(HecwaSideBar), findsOneWidget);
        expect(find.byType(HecwaBottomBar), findsNothing);
        expect(find.byType(HecwaAiFab), findsOneWidget);
        expect(find.text('Custom Page Title'), findsOneWidget);
        expect(find.text('Only Body Content'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 3. Large Desktop (1440x900) -> no MobileLayout, no TabletLayout, no bottom bar, no HecwaSideBar
        tester.view.physicalSize = const Size(1440, 900);
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.light(), home: screen),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(MobileLayout), findsNothing);
        expect(find.byType(TabletLayout), findsNothing);
        expect(find.byType(HecwaBottomBar), findsNothing);
        expect(find.byType(HecwaSideBar), findsNothing);
        expect(find.text('Custom Page Title'), findsOneWidget);
        expect(find.text('Only Body Content'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HecwaShellScreen renders single HecwaSideBar on tablet (768x1024) and single desktop rail on 1440x900 without duplicating inner nav bars',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(768, 1024);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const childPage = HecwaResponsiveLayout(
          title: 'Inside Shell',
          selectedNavIndex: 0,
          body: Text('Body'),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const HecwaShellScreen(location: '/home', child: childPage),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(HecwaSideBar), findsOneWidget);
        expect(find.byType(HecwaBottomBar), findsNothing);
        expect(find.byType(HecwaAiFab), findsOneWidget);
        expect(find.text('Inside Shell'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Large Desktop (1440x900) -> Desktop sidebar rail (with HecwaBrandLogo), zero HecwaSideBar or HecwaBottomBar
        tester.view.physicalSize = const Size(1440, 900);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(HecwaSideBar), findsNothing);
        expect(find.byType(HecwaBottomBar), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Tapping HecwaAiFab on mobile hides HecwaBottomBar and HecwaAiFab on AssistantScreen and Back restores previous tab',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final router = GoRouter(
          initialLocation: '/tracker',
          routes: [
            ShellRoute(
              builder: (context, state, child) =>
                  HecwaShellScreen(location: state.uri.path, child: child),
              routes: [
                GoRoute(
                  path: '/home',
                  builder: (_, _) => const HecwaResponsiveLayout(
                    title: 'Home Tab',
                    body: Text('Home Content'),
                  ),
                ),
                GoRoute(
                  path: '/tracker',
                  builder: (_, _) => const HecwaResponsiveLayout(
                    title: 'Tracker Tab',
                    body: Text('Tracker Content'),
                  ),
                ),
                GoRoute(
                  path: '/assistant',
                  builder: (_, _) => const AssistantScreen(),
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(true),
              ),
              familyProfilesProvider.overrideWith(
                () => _TestProfilesNotifier(const []),
              ),
            ],
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially on /tracker: bottom bar & AI FAB are visible
        expect(find.text('Tracker Content'), findsOneWidget);
        expect(find.byType(HecwaBottomBar), findsOneWidget);
        expect(find.byType(HecwaAiFab), findsOneWidget);

        // Tap AI FAB -> navigates to /assistant with NO bottom bar and NO AI FAB
        await tester.tap(find.byType(HecwaAiFab));
        await tester.pumpAndSettle();

        expect(find.byType(AssistantScreen), findsOneWidget);
        expect(find.byType(HecwaBottomBar), findsNothing);
        expect(find.byType(HecwaAiFab), findsNothing);
        expect(find.byIcon(LucideIcons.arrowLeft), findsOneWidget);

        // Tap Back -> returns cleanly to /tracker with bottom bar restored
        await tester.tap(find.byIcon(LucideIcons.arrowLeft));
        await tester.pumpAndSettle();

        expect(find.text('Tracker Content'), findsOneWidget);
        expect(find.byType(HecwaBottomBar), findsOneWidget);
        expect(find.byType(HecwaAiFab), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HecwaSideBar animates smoothly across tab switches in Dark & RTL modes without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(768, 1024);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        int? selected = 0;
        final items = hecwaDefaultNavItems(HecwaL10n(HecwaLanguage.urdu));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(isRtl: true),
            builder: (ctx, child) => Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(
                data: MediaQuery.of(ctx)
                    .copyWith(textScaler: const TextScaler.linear(1.28)),
                child: child!,
              ),
            ),
            home: StatefulBuilder(
              builder: (context, setState) {
                return TabletLayout(
                  title: 'Tablet RTL',
                  navigationItems: items,
                  selectedNavIndex: selected,
                  onNavSelected: (i) => setState(() => selected = i),
                  onAiFabTap: () {},
                  body: const Text('Tablet Body'),
                );
              },
            ),
          ),
        );

        await tester.tap(find.text(items[1].label));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 160));
        await tester.tap(find.text(items[2].label));
        await tester.pumpAndSettle();

        expect(selected, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'All primary app screens render cleanly on Tablet 768x1024 in Pashto RTL + Bara Text with zero AppBar theme icons',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'hecwa_lang': 'ps',
          'hecwa_bara_text': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final now = DateTime.now().millisecondsSinceEpoch;

        tester.view.physicalSize = const Size(768, 1024);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final profiles = [
          FamilyProfile(
            id: 'tab_ammi',
            name: 'Ammi (Fatima)',
            relation: 'Mother',
            age: 62,
            gender: 'Female',
            preferredLanguage: 'ps',
            updatedAt: now,
          ),
        ];

        final screens = <Widget>[
          const HomeDashboardScreen(),
          const ScanHubScreen(),
          const TrackerScreen(),
          const AssistantScreen(),
          const SehatFileScreen(),
          const ProfileSettingsScreen(),
        ];

        for (final screen in screens) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sharedPrefsProvider.overrideWithValue(prefs),
                localDbProvider.overrideWithValue(db),
                connectivityOnlineProvider.overrideWith(
                  (ref) => Stream.value(true),
                ),
                familyProfilesProvider.overrideWith(
                  () => _TestProfilesNotifier(profiles),
                ),
                activeProfileMedicationsProvider.overrideWith(
                  (ref) async => const [],
                ),
                activeProfileDoseLogsProvider.overrideWith(
                  (ref) async => const [],
                ),
                activeProfileVitalsProvider.overrideWith(
                  (ref) async => const [],
                ),
                activeProfileScansProvider.overrideWith(
                  (ref) async => const [],
                ),
                totalEstimatedPkrSavingsProvider.overrideWith((ref) async => 0),
                unsyncedCountProvider.overrideWith((ref) async => 0),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  final settings = ref.watch(appSettingsProvider);
                  return MaterialApp(
                    theme: AppTheme.light(isRtl: settings.language.isRtl),
                    builder: (ctx, child) => Directionality(
                      textDirection: settings.language.textDirection,
                      child: MediaQuery(
                        data: MediaQuery.of(ctx).copyWith(
                          textScaler: TextScaler.linear(
                            settings.textScaleFactor,
                          ),
                        ),
                        child: child!,
                      ),
                    ),
                    home: screen,
                  );
                },
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));

          expect(
            tester.takeException(),
            isNull,
            reason: 'Tablet overflow or exception on ${screen.runtimeType}',
          );
          expect(find.byType(HecwaSideBar), screen is AssistantScreen ? findsNothing : findsOneWidget);
          expect(find.byType(HecwaBottomBar), findsNothing);

          // Verify zero theme toggle icons inside any screen AppBar
          final appBarFinder = find.byType(HecwaAppBar);
          if (screen is HomeDashboardScreen) {
            // Home has its own greeting header in the current dashboard design.
            expect(appBarFinder, findsNothing);
            expect(
              find.textContaining('how are you feeling today?'),
              findsOneWidget,
            );
          } else {
            expect(appBarFinder, findsOneWidget);
          }
          expect(
            find.descendant(
              of: appBarFinder,
              matching: find.byIcon(LucideIcons.sun),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: appBarFinder,
              matching: find.byIcon(LucideIcons.moon),
            ),
            findsNothing,
          );
        }
      },
    );
  });

  group('Profile Screen AppBar & Instagram-Story Profile Strip', () {
    testWidgets(
      'ProfileSettingsScreen shows Settings icon (no theme/userPlus icon) in AppBar and Add Profile first in circular strip',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
        final prefs = await SharedPreferences.getInstance();
        final now = DateTime.now().millisecondsSinceEpoch;

        final profiles = [
          FamilyProfile(
            id: 'p_ammi',
            name: 'Ammi',
            relation: 'Mother',
            age: 62,
            gender: 'Female',
            preferredLanguage: 'ur',
            updatedAt: now,
          ),
          FamilyProfile(
            id: 'p_abbu',
            name: 'Abbu',
            relation: 'Father',
            age: 67,
            gender: 'Male',
            preferredLanguage: 'ur',
            updatedAt: now,
          ),
        ];

        final router = GoRouter(
          initialLocation: '/profile',
          routes: [
            GoRoute(
              path: '/profile',
              builder: (_, _) => const ProfileSettingsScreen(),
            ),
            GoRoute(
              path: '/profile/member/:id',
              pageBuilder: (_, state) => settingsPage(
                state,
                MemberProfileScreen(profileId: state.pathParameters['id']),
              ),
            ),
            GoRoute(
              path: '/settings',
              pageBuilder: (_, state) =>
                  settingsPage(state, const SettingsScreen()),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(
                () => _TestProfilesNotifier(profiles),
              ),
            ],
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        final appBarFinder = find.byType(HecwaAppBar);
        expect(appBarFinder, findsOneWidget);
        expect(
          find.descendant(
            of: appBarFinder,
            matching: find.byIcon(LucideIcons.settings),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: appBarFinder,
            matching: find.byIcon(LucideIcons.userPlus),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: appBarFinder,
            matching: find.byIcon(LucideIcons.sun),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: appBarFinder,
            matching: find.byIcon(LucideIcons.moon),
          ),
          findsNothing,
        );

        // Verify Add Profile circle comes first (to the left of Ammi in LTR)
        final addProfileFinder = find.text('Add Profile');
        final ammiCircleFinder = find.text('Ammi').first;
        expect(addProfileFinder, findsOneWidget);
        expect(
          tester.getTopLeft(addProfileFinder).dx,
          lessThan(tester.getTopLeft(ammiCircleFinder).dx),
        );

        // Card indicators and tilted Family Members card stack are removed
        expect(find.byTooltip('Previous'), findsNothing);
        expect(find.byTooltip('Next'), findsNothing);
        expect(find.text('Household Health Vault'), findsOneWidget);

        // Tapping Add Profile opens dedicated MemberProfileScreen (only Name required)
        await tester.tap(addProfileFinder);
        await tester.pumpAndSettle();
        expect(find.byType(MemberProfileScreen), findsOneWidget);
        expect(find.text('Add Family Member'), findsOneWidget);
        expect(find.text('Member Name *'), findsOneWidget);
        expect(find.text('Phone (optional)'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();

        // Tapping a family member avatar opens their MemberProfileScreen
        await tester.tap(find.text('Ammi').first);
        await tester.pumpAndSettle();
        expect(find.byType(MemberProfileScreen), findsOneWidget);
        expect(find.text('Tap photo to upload member picture'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();

        // Settings uses a full-screen route, preserving the profile underneath.
        await tester.tap(
          find.descendant(
            of: appBarFinder,
            matching: find.byIcon(LucideIcons.settings),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Settings'), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        expect(router.canPop(), isTrue);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.byType(ProfileSettingsScreen), findsOneWidget);
        expect(
          tester.widget<HecwaAppBar>(find.byType(HecwaAppBar)).showBackButton,
          isFalse,
        );
        expect(find.textContaining('Personalized'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProfileSettingsScreen still renders Add Profile circle first even when profiles list is empty',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(
                () => _TestProfilesNotifier(const []),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ProfileSettingsScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Add Profile'), findsOneWidget);
        expect(find.byIcon(LucideIcons.plus), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
