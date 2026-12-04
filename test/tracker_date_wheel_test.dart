import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/tracker/presentation/tracker_date_wheel.dart';

void main() {
  test('dates remain calendar based across month and year boundaries', () {
    expect(trackerDateAt(DateTime(2026, 12, 31, 23, 59), 1), DateTime(2027));
    expect(
      trackerDateAt(DateTime.utc(2026, 3, 1, 18), -1),
      DateTime.utc(2026, 2, 28),
    );
    const times = ['08:30'];
    final serum = MedicationRecord(
      id: 'serum',
      profileId: 'member',
      brand: 'Sample Serum',
      salt: '',
      strength: '',
      form: 'serum',
      doseCode: '',
      times: times,
      withFood: 'anytime',
      startDate: DateTime(2026, 12, 31, 22).millisecondsSinceEpoch,
      endDate: DateTime(2027, 1, 2, 22).millisecondsSinceEpoch,
      stock: 0,
      updatedAt: 0,
    );
    expect(trackerItemScheduledOn(serum, DateTime(2026, 12, 30)), isFalse);
    expect(trackerItemScheduledOn(serum, DateTime(2026, 12, 31)), isTrue);
    expect(trackerItemScheduledOn(serum, DateTime(2027, 1, 2)), isTrue);
    expect(trackerItemScheduledOn(serum, DateTime(2027, 1, 3)), isFalse);
  });

  testWidgets('swipe settles one selected day; Today returns to center', (
    tester,
  ) async {
    final changes = <int>[];
    var offset = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 380,
              child: StatefulBuilder(
                builder: (_, setState) => TrackerDateWheel(
                  today: DateTime(2026, 12, 31),
                  selectedOffset: offset,
                  onOffsetChanged: (value) => setState(() {
                    offset = value;
                    changes.add(value);
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final wheel = find.byKey(const ValueKey('tracker-calendar'));
    await tester.drag(wheel, const Offset(-125, 0));
    await tester.pumpAndSettle();
    expect(changes, hasLength(1));
    expect(offset, greaterThan(0));
    expect(find.text('Today'), findsOneWidget);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(changes, [isPositive, 0]);
    expect(tester.takeException(), isNull);
  });
}
