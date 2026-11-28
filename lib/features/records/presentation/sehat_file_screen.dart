import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 8 — Sehat File (Family Health Timeline & Vital Readings Log).
/// Wired to SQLite + Firestore now; interactive fl_chart trend graphs layer in Day 3.
class SehatFileScreen extends ConsumerWidget {
  const SehatFileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final vitalsAsync = ref.watch(activeProfileVitalsProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: Text(
          '${l10n.t('nav_records')}${activeProfile != null ? ' · ${activeProfile.name.split(' ').first}' : ''}',
        ),
        actions: [
          if (activeProfile != null)
            TextButton.icon(
              onPressed: () => _openLogVitalDialog(context, ref, activeProfile),
              icon: const Icon(Icons.add_chart_rounded),
              label: const Text('Log Vital'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: vitalsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading records: $e')),
        data: (vitals) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              FadeSlideIn(
                child: ClinicalCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.monitor_heart_outlined,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Recorded Vitals (SQLite + Firestore Sync)',
                            style: context.textStyles.titleMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Log blood sugar, BP, HbA1c, or cholesterol readings offline or online. Interactive trend charts activate in Day 3.',
                        style: context.textStyles.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (vitals.isEmpty)
                ClinicalCard(
                  child: Text(
                    'No vital readings recorded for this profile yet.',
                    style: context.textStyles.bodyMedium,
                  ),
                )
              else
                ...vitals.map((v) {
                  final dateStr = DateFormat('d MMM, h:mm a').format(
                    DateTime.fromMillisecondsSinceEpoch(v.takenAt),
                  );
                  final isHigh = (v.type == 'sugar' && v.value >= 160) ||
                      (v.type == 'bp' && v.value >= 140);
                  final displayValue = v.type == 'bp' && v.secondaryValue != null
                      ? '${v.value.toInt()}/${v.secondaryValue!.toInt()} ${v.unit}'
                      : '${v.value.toStringAsFixed(v.value % 1 == 0 ? 0 : 1)} ${v.unit}';

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ClinicalCard(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: isHigh
                                  ? tokens.cautionBackground
                                  : tokens.safeBackground,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              v.type == 'bp'
                                  ? Icons.favorite_outline_rounded
                                  : Icons.water_drop_outlined,
                              color: isHigh
                                  ? tokens.cautionForeground
                                  : tokens.safeForeground,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${v.type.toUpperCase()} · $displayValue',
                                  style: context.textStyles.titleMedium,
                                ),
                                Text(
                                  '$dateStr · Source: ${v.source}${v.note.isNotEmpty ? ' · ${v.note}' : ''}',
                                  style: context.textStyles.bodyMedium
                                      ?.copyWith(fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          StatusPillBadge(
                            label: isHigh ? 'Monitor' : 'Normal',
                            tone: isHigh
                                ? ClinicalTone.caution
                                : ClinicalTone.safe,
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 12),
              MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openLogVitalDialog(
    BuildContext context,
    WidgetRef ref,
    FamilyProfile profile,
  ) async {
    var type = 'sugar';
    final valueCtrl = TextEditingController();
    final secondaryCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Log Vital Reading'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Vital Type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'sugar',
                      child: Text('Blood Sugar (mg/dL)'),
                    ),
                    DropdownMenuItem(
                      value: 'bp',
                      child: Text('Blood Pressure (mmHg)'),
                    ),
                    DropdownMenuItem(value: 'hba1c', child: Text('HbA1c (%)')),
                    DropdownMenuItem(
                      value: 'cholesterol',
                      child: Text('Cholesterol (mg/dL)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => type = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: valueCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: type == 'bp' ? 'Systolic (Top)' : 'Reading Value',
                  ),
                ),
                if (type == 'bp') ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: secondaryCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Diastolic (Bottom)',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Note (e.g. Fasting morning)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final val = double.tryParse(valueCtrl.text.trim());
                if (val == null || val <= 0) return;
                final now = DateTime.now().millisecondsSinceEpoch;
                final unit = switch (type) {
                  'bp' => 'mmHg',
                  'hba1c' => '%',
                  _ => 'mg/dL',
                };
                final record = VitalRecord(
                  id: 'vital_${const Uuid().v4().substring(0, 8)}',
                  profileId: profile.id,
                  type: type,
                  value: val,
                  secondaryValue: type == 'bp'
                      ? double.tryParse(secondaryCtrl.text.trim())
                      : null,
                  unit: unit,
                  source: 'manual',
                  note: noteCtrl.text.trim(),
                  takenAt: now,
                  updatedAt: now,
                );
                await ref.read(syncServiceProvider).saveVital(record);
                ref.invalidate(activeProfileVitalsProvider);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
