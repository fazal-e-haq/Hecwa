import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 8 — Airy Sehat File (Vitals | Scans segmented view + clean Log Vital bottom sheet).
class SehatFileScreen extends ConsumerStatefulWidget {
  const SehatFileScreen({super.key});

  @override
  ConsumerState<SehatFileScreen> createState() => _SehatFileScreenState();
}

class _SehatFileScreenState extends ConsumerState<SehatFileScreen> {
  int _tab = 0; // 0 = Vitals, 1 = Scans

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final vitals = ref.watch(activeProfileVitalsProvider).valueOrNull ?? const [];
    final scans = ref.watch(activeProfileScansProvider).valueOrNull ?? const [];
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.go('/home'),
          icon: const Icon(LucideIcons.arrowLeft, size: 21),
        ),
        title: Text(
          activeProfile != null
              ? '${activeProfile.name.split(' ').first}\'s Sehat File'
              : l10n.t('nav_records'),
        ),
        actions: [
          if (activeProfile != null)
            TextButton.icon(
              onPressed: () => _openLogVitalSheet(context, activeProfile),
              icon: const Icon(LucideIcons.plus, size: 17),
              label: const Text('Log'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 120),
        children: [
          // Clean Pill Segmented Switcher
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: tokens.surfaceElevated,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                _SegmentBtn(
                  label: 'Vitals (${vitals.length})',
                  selected: _tab == 0,
                  onTap: () => setState(() => _tab = 0),
                ),
                _SegmentBtn(
                  label: 'Scans (${scans.length})',
                  selected: _tab == 1,
                  onTap: () => setState(() => _tab = 1),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          if (_tab == 0) ...[
            if (vitals.isEmpty)
              HecwaSurface(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const HecwaAssetSlot(
                      assetPath: 'assets/illustrations/empty_records.png',
                      label: 'No Vital Readings Yet',
                      dimensionsHint: '400×300',
                      width: 210,
                      height: 144,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Track Blood Sugar & BP Trends',
                      style: context.textStyles.titleMedium,
                    ),
                  ],
                ),
              )
            else
              ...vitals.map((v) {
                final dateStr = DateFormat('d MMM · h:mm a').format(
                  DateTime.fromMillisecondsSinceEpoch(v.takenAt),
                );
                final isHigh =
                    (v.type == 'sugar' && v.value >= 160) ||
                    (v.type == 'bp' && v.value >= 140);
                final reading = v.type == 'bp' && v.secondaryValue != null
                    ? '${v.value.toInt()}/${v.secondaryValue!.toInt()}'
                    : v.value.toStringAsFixed(v.value % 1 == 0 ? 0 : 1);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: HecwaSurface(
                    radius: 22,
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: isHigh
                                ? tokens.cautionBackground
                                : tokens.primarySoftTint,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            v.type == 'bp'
                                ? LucideIcons.heartPulse
                                : LucideIcons.droplets,
                            size: 20,
                            color: isHigh
                                ? tokens.cautionForeground
                                : colors.primary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${v.type.toUpperCase()} · $dateStr',
                                style: context.textStyles.labelSmall,
                              ),
                              const SizedBox(height: 3),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    reading,
                                    style: context.textStyles.headlineSmall,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    v.unit,
                                    style: context.textStyles.bodyMedium,
                                  ),
                                ],
                              ),
                              if (v.note.isNotEmpty)
                                Text(
                                  v.note,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textStyles.bodyMedium,
                                ),
                            ],
                          ),
                        ),
                        InlineStatusDot(
                          label: isHigh ? 'Monitor' : 'Normal',
                          color: isHigh
                              ? tokens.cautionForeground
                              : tokens.safeForeground,
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ] else ...[
            if (scans.isEmpty)
              HecwaSurface(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const HecwaAssetSlot(
                      assetPath: 'assets/illustrations/empty_records.png',
                      label: 'No Saved Scans Yet',
                      dimensionsHint: '400×300',
                      width: 210,
                      height: 144,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Scanned parchis & lab reports appear here',
                      style: context.textStyles.titleMedium,
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () => context.go('/scan'),
                      child: const Text('Scan Document'),
                    ),
                  ],
                ),
              )
            else
              ...scans.map((scan) {
                final dateStr = DateFormat('d MMM yyyy').format(
                  DateTime.fromMillisecondsSinceEpoch(scan.createdAt),
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: HecwaSurface(
                    radius: 22,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${scan.type.toUpperCase()} · $dateStr',
                          style: context.textStyles.labelSmall?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          scan.summaryLocalized.isNotEmpty
                              ? scan.summaryLocalized
                              : scan.summaryEn,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: context.textStyles.bodyLarge,
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],

          const SizedBox(height: 16),
          SubtleDisclaimerText(text: l10n.t('disclaimer')),
        ],
      ),
    );
  }

  Future<void> _openLogVitalSheet(
    BuildContext context,
    FamilyProfile profile,
  ) async {
    var type = 'sugar';
    final valueCtrl = TextEditingController();
    final secondaryCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            14,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 28,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHandle(),
                Text('Log Vital Reading', style: ctx.textStyles.headlineSmall),
                const SizedBox(height: 16),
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
                    if (v != null) setModalState(() => type = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: valueCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: type == 'bp' ? 'Systolic (Top)' : 'Value',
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
                const SizedBox(height: 20),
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
                  child: const Text('Save Reading'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentBtn extends StatelessWidget {
  const _SegmentBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: BouncyTap(
        scale: 0.96,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: selected ? context.colors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: context.textStyles.labelLarge?.copyWith(
              color: selected
                  ? Colors.white
                  : context.hecwaColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
