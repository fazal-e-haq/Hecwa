import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/widgets/web_preview_shell.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'web preview starts with phone dimensions and switches to tablet',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: WebPreviewShell(
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  final size = MediaQuery.sizeOf(context);
                  return Text('${size.width.toInt()}×${size.height.toInt()}');
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('412×'), findsOneWidget);
      expect(find.text('Mobile view'), findsOneWidget);
      expect(find.text('Download APK'), findsOneWidget);
      await tester.tap(find.text('Tablet view'));
      await tester.pumpAndSettle();
      expect(find.textContaining('800×'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.textContaining('800×'),
          matching: find.byType(FittedBox),
        ),
        findsNothing,
      );
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.textContaining('390×'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
