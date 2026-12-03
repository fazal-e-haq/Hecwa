import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hecwa/core/database/local_db_repository.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/responsive/responsive_layout.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/widgets/hecwa_ai_orb.dart';
import 'package:hecwa/core/widgets/navigation/bottomBar/bottom_bar.dart';
import 'package:hecwa/features/home/presentation/home_dashboard_screen.dart';
import 'package:hecwa/features/profile/presentation/profile_settings_screen.dart';
import 'package:hecwa/features/scan/presentation/scan_hub_screen.dart';
import 'package:hecwa/features/shell/presentation/hecwa_shell_screen.dart';
import 'package:hecwa/features/tracker/presentation/tracker_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _WheelProfilesNotifier extends FamilyProfilesNotifier {
  _WheelProfilesNotifier(this._items);
  final List<FamilyProfile> _items;

  @override
  Future<List<FamilyProfile>> build() async => _items;
}

class _InMemoryLocalDb implements LocalDbRepository {
  final List<FamilyProfile> profiles = [];
  final List<MedicationRecord> medications = [];
  final List<DoseLogRecord> doseLogs = [];
  final List<VitalRecord> vitals = [];
  final List<ScanRecord> scans = [];

  @override
  Future<void> init() async {}

  @override
  Future<List<FamilyProfile>> getProfiles() async => List.of(profiles);

  @override
  Future<void> upsertProfile(FamilyProfile profile) async {
    profiles.removeWhere((p) => p.id == profile.id);
    profiles.add(profile);
  }

  @override
  Future<void> deleteProfile(String profileId) async {
    profiles.removeWhere((p) => p.id == profileId);
  }

  @override
  Future<List<MedicationRecord>> getMedications(String profileId) async =>
      medications.where((m) => m.profileId == profileId).toList();

  @override
  Future<List<MedicationRecord>> getAllMedications() async =>
      List.of(medications);

  @override
  Future<void> upsertMedication(MedicationRecord medication) async {
    medications.removeWhere((m) => m.id == medication.id);
    medications.add(medication);
  }

  @override
  Future<void> deleteMedication(String medId) async {
    medications.removeWhere((m) => m.id == medId);
  }

  @override
  Future<List<DoseLogRecord>> getDoseLogs(String profileId) async =>
      doseLogs.where((d) => d.profileId == profileId).toList();

  @override
  Future<void> upsertDoseLog(DoseLogRecord log) async {
    doseLogs.removeWhere((d) => d.id == log.id);
    doseLogs.add(log);
  }

  @override
  Future<List<VitalRecord>> getVitals(String profileId, {String? type}) async =>
      vitals
          .where(
            (v) => v.profileId == profileId && (type == null || v.type == type),
          )
          .toList();

  @override
  Future<void> upsertVital(VitalRecord vital) async {
    vitals.removeWhere((v) => v.id == vital.id);
    vitals.add(vital);
  }

  @override
  Future<List<ScanRecord>> getScans(String profileId) async =>
      scans.where((s) => s.profileId == profileId).toList();

  @override
  Future<void> upsertScan(ScanRecord scan) async {
    scans.removeWhere((s) => s.id == scan.id);
    scans.add(scan);
  }

  @override
  Future<void> deleteScan(String scanId) async {
    scans.removeWhere((s) => s.id == scanId);
  }

  final List<HealthMemoryRecord> memories = [];
  final List<LocalChatThreadRecord> chatThreads = [];

  @override
  Future<List<HealthMemoryRecord>> getHealthMemories(String profileId) async =>
      memories.where((m) => m.profileId == profileId).toList();

  @override
  Future<void> upsertHealthMemory(HealthMemoryRecord memory) async {
    memories.removeWhere((m) => m.id == memory.id);
    memories.add(memory);
  }

  @override
  Future<void> deleteHealthMemory(String memoryId) async {
    memories.removeWhere((m) => m.id == memoryId);
  }

  @override
  Future<List<LocalChatThreadRecord>> getChatThreads(String profileId) async =>
      chatThreads.where((t) => t.profileId == profileId).toList();

  @override
  Future<void> upsertChatThread(LocalChatThreadRecord thread) async {
    chatThreads.removeWhere((t) => t.id == thread.id);
    chatThreads.add(thread);
  }

  @override
  Future<void> deleteChatThread(String threadId) async {
    chatThreads.removeWhere((t) => t.id == threadId);
  }

  @override
  Future<List<HealthMemoryRecord>> getUnsyncedHealthMemories() async =>
      const [];

  Future<List<MedicineCatalogItem>> findSameSaltAlternatives({
    required String salt,
    String? strength,
    String? form,
  }) async => const [];

  @override
  Future<List<MedicineCatalogItem>> searchMedicines(String query) async =>
      const [];

  @override
  Future<List<DrugInteractionPair>> getAllInteractions() async => const [];

  @override
  Future<int> getMedicineCount() async => 0;

  @override
  Future<int> getInteractionCount() async => 0;

  @override
  Future<int> getUnsyncedCount() async => 0;

  @override
  Future<List<FamilyProfile>> getUnsyncedProfiles() async => const [];

  @override
  Future<List<MedicationRecord>> getUnsyncedMedications() async => const [];

  @override
  Future<List<DoseLogRecord>> getUnsyncedDoseLogs() async => const [];

  @override
  Future<List<VitalRecord>> getUnsyncedVitals() async => const [];

  @override
  Future<List<ScanRecord>> getUnsyncedScans() async => const [];

  @override
  Future<void> markRecordSynced(String table, String id) async {}

  @override
  Future<void> clearUserData() async {
    profiles.clear();
    medications.clear();
    doseLogs.clear();
    vitals.clear();
    scans.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Tracker 3D Horizontal Wheel Date Picker', () {
    testWidgets(
      'renders 3D horizontal wheel centered on Today, scrolls smoothly & returns with Today pill',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
        final prefs = await SharedPreferences.getInstance();
        final now = DateTime.now().millisecondsSinceEpoch;

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final ammi = FamilyProfile(
          id: 'p_wheel',
          name: 'Ammi',
          relation: 'Mother',
          age: 62,
          gender: 'Female',
          preferredLanguage: 'en',
          updatedAt: now,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(
                () => _WheelProfilesNotifier([ammi]),
              ),
              activeProfileMedicationsProvider.overrideWith(
                (ref) async => [
                  MedicationRecord(
                    id: 'm1',
                    profileId: ammi.id,
                    brand: 'Glucophage',
                    salt: 'Metformin',
                    strength: '500mg',
                    form: 'Tablet',
                    doseCode: '1+0+1',
                    times: const ['08:00', '20:00'],
                    withFood: 'after_food',
                    startDate: now,
                    stock: 20,
                    active: true,
                    updatedAt: now,
                  ),
                ],
              ),
              activeProfileDoseLogsProvider.overrideWith(
                (ref) async => const [],
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const TrackerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PageView), findsOneWidget);
        expect(find.text("Today's Timeline"), findsOneWidget);
        expect(find.text('Today'), findsNothing);

        // Scroll horizontally like a 3D wheel -> moves off Today & shows Today return pill
        await tester.drag(find.byType(PageView), const Offset(-140, 0));
        await tester.pumpAndSettle();
        expect(find.text('Today'), findsOneWidget);

        // Tap Today pill -> smoothly rolls wheel back to Today
        await tester.tap(find.text('Today'));
        await tester.pumpAndSettle();
        expect(find.text("Today's Timeline"), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group(
    'Bespoke Hecwa AI Emblem & Long-Press In-Screen Quick Command Overlay',
    () {
      testWidgets(
        'HecwaAiFab renders unique HecwaAiMark and long-pressing opens in-screen overlay & executes commands live',
        (tester) async {
          SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
          final prefs = await SharedPreferences.getInstance();
          final now = DateTime.now().millisecondsSinceEpoch;
          final db = _InMemoryLocalDb();

          final ammi = FamilyProfile(
            id: 'p_quick',
            name: 'Ammi',
            relation: 'Mother',
            age: 62,
            gender: 'Female',
            preferredLanguage: 'en',
            updatedAt: now,
          );
          await db.upsertProfile(ammi);
          await db.upsertMedication(
            MedicationRecord(
              id: 'med_quick_1',
              profileId: ammi.id,
              brand: 'Glucophage',
              salt: 'Metformin',
              strength: '500mg',
              form: 'Tablet',
              doseCode: 'OD',
              times: const ['08:00'],
              withFood: 'after_food',
              startDate: now,
              stock: 20,
              active: true,
              updatedAt: now,
            ),
          );

          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final container = ProviderContainer(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              localDbProvider.overrideWithValue(db),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(false),
              ),
              familyProfilesProvider.overrideWith(
                () => _WheelProfilesNotifier([ammi]),
              ),
            ],
          );
          addTearDown(container.dispose);

          final router = GoRouter(
            initialLocation: '/tracker',
            routes: [
              ShellRoute(
                builder: (context, state, child) =>
                    HecwaShellScreen(location: state.uri.path, child: child),
                routes: [
                  GoRoute(
                    path: '/tracker',
                    builder: (_, _) => const HecwaResponsiveLayout(
                      title: 'Tracker Tab',
                      body: Text('Tracker Live Screen'),
                    ),
                  ),
                  GoRoute(
                    path: '/assistant',
                    builder: (_, _) => const Scaffold(
                      body: Center(child: Text('Full Assistant Route')),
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
              child: Consumer(
                builder: (context, ref, _) {
                  final settings = ref.watch(appSettingsProvider);
                  return MaterialApp.router(
                    theme: AppTheme.light(),
                    darkTheme: AppTheme.dark(),
                    themeMode: settings.themeMode,
                    routerConfig: router,
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Unique HecwaAiMark is rendered inside HecwaAiFab (NOT generic sparkles)
          final fabFinder = find.byType(HecwaAiFab);
          expect(fabFinder, findsOneWidget);
          expect(
            find.descendant(of: fabFinder, matching: find.byType(HecwaAiMark)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: fabFinder,
              matching: find.byIcon(LucideIcons.sparkles),
            ),
            findsNothing,
          );

          // 2. Long press FAB -> opens Siri/Google-style overlay IN THE SAME SCREEN
          await tester.longPress(fabFinder);
          await tester.pumpAndSettle();

          expect(find.text('Hecwa Quick AI'), findsOneWidget);
          expect(find.byType(HecwaAiWakeEdgeGlow), findsOneWidget);
          expect(find.byType(HecwaAiOrb), findsOneWidget);
          expect(find.text('Full Assistant Route'), findsNothing);
          expect(find.text('Tracker Live Screen'), findsOneWidget);

          // 3. Execute live command #1: Dark Mode right on this screen
          await tester.enterText(find.byType(TextField), 'dark mode');
          await tester.testTextInput.receiveAction(TextInputAction.send);
          await tester.pumpAndSettle();
          expect(
            container.read(appSettingsProvider).themeMode,
            ThemeMode.dark,
          );
          expect(find.text('Dark Mode Enabled'), findsOneWidget);

          // 4. Execute live command #2: Log BP 128/82 -> persisted live
          await tester.enterText(find.byType(TextField), 'log bp 128/82');
          await tester.testTextInput.receiveAction(TextInputAction.send);
          await tester.pumpAndSettle();
          expect(find.text('Logged BP 128/82 mmHg'), findsOneWidget);
          expect(
            db.vitals.any(
              (v) => v.type == 'bp' && v.value == 128 && v.secondaryValue == 82,
            ),
            isTrue,
          );

          // 5. Execute live command #3: Mark next dose taken -> persisted live
          await tester.enterText(
            find.byType(TextField),
            'mark next dose taken',
          );
          await tester.testTextInput.receiveAction(TextInputAction.send);
          await tester.pumpAndSettle();
          expect(find.text('Marked Glucophage Taken'), findsOneWidget);
          expect(db.doseLogs.any((d) => d.status == 'taken'), isTrue);

          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('Multi-Viewport Responsive Matrix (Mobile, Small Tablet & Big Tablet)', () {
    for (final entry in const [
      ('Compact Mobile 360x780', Size(360, 780)),
      ('Small Tablet 680x960', Size(680, 960)),
      ('Big Tablet 1024x1366', Size(1024, 1366)),
    ]) {
      testWidgets(
        'Home, Scan, Tracker & Profile render cleanly with zero overflows on ${entry.$1}',
        (tester) async {
          SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
          final prefs = await SharedPreferences.getInstance();
          final now = DateTime.now().millisecondsSinceEpoch;
          final db = _InMemoryLocalDb();

          final ammi = FamilyProfile(
            id: 'p_resp',
            name: 'Ammi (Fatima)',
            relation: 'Mother',
            age: 62,
            gender: 'Female',
            preferredLanguage: 'en',
            conditions: const ['Type 2 Diabetes'],
            allergies: const ['Penicillin'],
            updatedAt: now,
          );
          await db.upsertProfile(ammi);

          tester.view.physicalSize = entry.$2;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          for (final screen in const <Widget>[
            HomeDashboardScreen(),
            ScanHubScreen(),
            TrackerScreen(),
            ProfileSettingsScreen(),
          ]) {
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  sharedPrefsProvider.overrideWithValue(prefs),
                  localDbProvider.overrideWithValue(db),
                  connectivityOnlineProvider.overrideWith(
                    (ref) => Stream.value(true),
                  ),
                  familyProfilesProvider.overrideWith(
                    () => _WheelProfilesNotifier([ammi]),
                  ),
                  activeProfileMedicationsProvider.overrideWith(
                    (ref) async => [
                      MedicationRecord(
                        id: 'm_resp',
                        profileId: ammi.id,
                        brand: 'Glucophage',
                        salt: 'Metformin',
                        strength: '500mg',
                        form: 'Tablet',
                        doseCode: '1+0+1',
                        times: const ['08:00', '20:00'],
                        withFood: 'after_food',
                        startDate: now,
                        stock: 14,
                        active: true,
                        updatedAt: now,
                      ),
                    ],
                  ),
                  activeProfileDoseLogsProvider.overrideWith(
                    (ref) async => const [],
                  ),
                ],
                child: MaterialApp(theme: AppTheme.light(), home: screen),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Overflow or error on ${screen.runtimeType} at ${entry.$1}',
            );
          }
        },
      );
    }
  });
}
