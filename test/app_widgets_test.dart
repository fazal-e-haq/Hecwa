import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/utils/hecwa_id.dart';
import 'package:hecwa/core/widgets/app_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(Widget child, {ThemeMode mode = ThemeMode.light}) {
  return MaterialApp(
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: mode,
    home: Scaffold(body: child),
  );
}

void main() {
  group('Bundled IBM Plex Sans font wiring & AppText', () {
    testWidgets('Light & Dark themes assign IBMPlexSans across all TextTheme slots',
        (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final tt = theme.textTheme;
        final styles = [
          tt.displayLarge,
          tt.displayMedium,
          tt.displaySmall,
          tt.headlineLarge,
          tt.headlineMedium,
          tt.headlineSmall,
          tt.titleLarge,
          tt.titleMedium,
          tt.titleSmall,
          tt.bodyLarge,
          tt.bodyMedium,
          tt.bodySmall,
          tt.labelLarge,
          tt.labelMedium,
          tt.labelSmall,
        ];
        for (final style in styles) {
          expect(style, isNotNull);
          expect(style!.fontFamily, AppTheme.fontFamily);
        }
      }
    });

    testWidgets('AppText resolves regular, semiCondensed, and condensed bundled fonts',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Column(
            children: [
              AppText('Regular copy'),
              AppText(
                'SemiCondensed copy',
                fontWidth: AppFontWidth.semiCondensed,
              ),
              AppText('Condensed copy', fontWidth: AppFontWidth.condensed),
              AppText.rich(
                TextSpan(
                  children: [
                    TextSpan(text: 'Rich '),
                    TextSpan(text: 'IBM Plex'),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

      final regular = tester.widget<Text>(find.text('Regular copy'));
      final semi = tester.widget<Text>(find.text('SemiCondensed copy'));
      final condensed = tester.widget<Text>(find.text('Condensed copy'));

      expect(regular.style?.fontFamily, AppTheme.fontFamily);
      expect(semi.style?.fontFamily, AppTheme.fontFamilySemiCondensed);
      expect(condensed.style?.fontFamily, AppTheme.fontFamilyCondensed);
      expect(find.textContaining('Rich IBM Plex'), findsOneWidget);
    });
  });

  group('Core App* UI kit widgets', () {
    testWidgets('AppCard, AppButton variants, AppIconButton, AppChip, AppSwitch, AppDivider',
        (tester) async {
      var cardTapped = false;
      var primaryTapped = false;
      var iconTapped = false;
      var chipSelected = false;
      var switched = false;

      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppCard(
                    onTap: () => cardTapped = true,
                    child: const AppText.title('Patient Summary Card'),
                  ),
                  const AppDivider(height: 16),
                  AppButton.primary(
                    label: 'Save Reading',
                    icon: LucideIcons.check,
                    onPressed: () => primaryTapped = true,
                  ),
                  AppButton.tonal(label: 'Tonal Action', onPressed: () {}),
                  AppButton.outlined(label: 'Outlined Action', onPressed: () {}),
                  AppButton.text(label: 'Text Action', onPressed: () {}),
                  AppButton.danger(label: 'Delete Item', onPressed: () {}),
                  const AppButton.primary(
                    label: 'Loading',
                    isLoading: true,
                    onPressed: null,
                  ),
                  AppIconButton(
                    icon: LucideIcons.bell,
                    tooltip: 'Alerts',
                    variant: AppIconButtonVariant.surface,
                    showBadgeDot: true,
                    onPressed: () => iconTapped = true,
                  ),
                  AppChip(
                    label: 'Urdu',
                    selected: chipSelected,
                    onTap: () => setState(() => chipSelected = !chipSelected),
                  ),
                  AppSwitch(
                    value: switched,
                    onChanged: (v) => setState(() => switched = v),
                  ),
                ],
              ),
            ),
          ),
          mode: ThemeMode.dark,
        ),
      );

      await tester.tap(find.text('Patient Summary Card'));
      await tester.tap(find.widgetWithText(FilledButton, 'Save Reading'));
      await tester.tap(find.byTooltip('Alerts'));
      await tester.tap(find.text('Urdu'));
      await tester.tap(find.byType(Switch));
      await tester.pump();

      expect(cardTapped, isTrue);
      expect(primaryTapped, isTrue);
      expect(iconTapped, isTrue);
      expect(chipSelected, isTrue);
      expect(switched, isTrue);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets('AppAppBar renders title & subtitle with bundled font',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            appBar: AppAppBar(
              title: 'Hecwa Care',
              subtitle: 'Ammi · Synced',
            ),
            body: SizedBox.shrink(),
          ),
        ),
      );

      expect(find.byType(HecwaAppBar), findsOneWidget);
      final titleText = tester.widget<Text>(find.text('Hecwa Care'));
      expect(titleText.style?.fontFamily, AppTheme.fontFamily);
      expect(find.text('Ammi · Synced'), findsOneWidget);
    });

    testWidgets('AppTextField & AppTextField.form validate input with IBMPlexSans',
        (tester) async {
      final formKey = GlobalKey<FormState>();
      final ctrl = TextEditingController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        _wrap(
          Form(
            key: formKey,
            child: Column(
              children: [
                AppTextField(controller: ctrl, hintText: 'Search medicines'),
                AppTextField.form(
                  labelText: 'Email',
                  validator: (v) =>
                      (v == null || !v.contains('@')) ? 'Invalid email' : null,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField).first, 'Metformin');
      expect(ctrl.text, 'Metformin');
      expect(formKey.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Invalid email'), findsOneWidget);
    });

    testWidgets('AppListTile & AppListTile.toggle handle tap and switch state',
        (tester) async {
      var tapped = false;
      var enabled = false;

      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                AppListTile(
                  leadingIcon: LucideIcons.heartPulse,
                  title: 'Vitals History',
                  subtitle: '14 readings synced',
                  showChevron: true,
                  cardStyle: true,
                  onTap: () => tapped = true,
                ),
                AppListTile.toggle(
                  leadingIcon: LucideIcons.moon,
                  title: 'Dark Mode',
                  toggleValue: enabled,
                  onToggleChanged: (v) => setState(() => enabled = v),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.text('Vitals History'));
      await tester.tap(find.text('Dark Mode'));
      await tester.pump();

      expect(tapped, isTrue);
      expect(enabled, isTrue);
    });

    testWidgets('AppSnackBar, AppDialog.confirm, and AppBottomSheet.show work end to end',
        (tester) async {
      bool? confirmed;

      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => Column(
              children: [
                AppButton.primary(
                  label: 'Show Toast',
                  onPressed: () =>
                      AppSnackBar.success(context, 'Blood sugar saved'),
                ),
                AppButton.outlined(
                  label: 'Open Dialog',
                  onPressed: () async {
                    confirmed = await AppDialog.confirm(
                      context: context,
                      title: 'Delete record?',
                      message: 'This action cannot be undone.',
                      confirmLabel: 'Delete',
                      destructive: true,
                    );
                  },
                ),
                AppButton.tonal(
                  label: 'Open Sheet',
                  onPressed: () {
                    AppBottomSheet.show<void>(
                      context: context,
                      builder: (_) => const AppBottomSheet(
                        title: 'Quick Options',
                        subtitle: 'Choose a clinical action',
                        child: AppText('Scan a prescription'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );

      // 1. SnackBar
      await tester.tap(find.text('Show Toast'));
      await tester.pump();
      expect(find.text('Blood sugar saved'), findsOneWidget);
      final toastText = tester.widget<Text>(find.text('Blood sugar saved'));
      expect(toastText.style?.fontFamily, AppTheme.fontFamily);

      // 2. Dialog
      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();
      expect(find.text('Delete record?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);

      // 3. Bottom sheet
      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Quick Options'), findsOneWidget);
      expect(find.text('Scan a prescription'), findsOneWidget);
    });

    testWidgets('HecwaVitalLineChart & HecwaId work cleanly without external packages',
        (tester) async {
      final id1 = HecwaId.prefixed('msg');
      final id2 = HecwaId.prefixed('msg');
      expect(id1, startsWith('msg_'));
      expect(id1.length, 12);
      expect(id1, isNot(id2));
      expect(HecwaId.v4().length, 36);

      await tester.pumpWidget(
        _wrap(
          const Padding(
            padding: EdgeInsets.all(16),
            child: HecwaVitalLineChart(
              points: [
                VitalChartPoint(xLabel: '1 Dec', primaryY: 132, secondaryY: 84),
                VitalChartPoint(xLabel: '2 Dec', primaryY: 148, secondaryY: 92),
              ],
              minY: 60,
              maxY: 170,
              dangerThreshold: 140,
              unit: 'mmHg',
            ),
          ),
        ),
      );

      expect(find.byType(HecwaVitalLineChart), findsOneWidget);
      await tester.tap(find.byType(HecwaVitalLineChart));
      await tester.pump();
      expect(find.textContaining('mmHg'), findsOneWidget);
    });
  });
}
