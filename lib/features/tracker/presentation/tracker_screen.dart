import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 6 — Medicine Tracker & Adherence overview wired to SQLite + Firestore.
class TrackerScreen extends ConsumerWidget {
  const TrackerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final medsAsync = ref.watch(activeProfileMedicationsProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: Text(
          '${l10n.t('nav_tracker')}${activeProfile != null ? ' · ${activeProfile.name.split(' ').first}' : ''}',
        ),
      ),
      body: medsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading tracker: $e')),
        data: (meds) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              if (meds.isEmpty)
                ClinicalCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No medications tracked yet',
                        style: context.textStyles.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Scan a prescription to draft a human-in-the-loop schedule and confirm Subah/Dopahar/Raat alarms.',
                        style: context.textStyles.bodyMedium,
                      ),
                    ],
                  ),
                )
              else
                ...meds.asMap().entries.map((entry) {
                  final med = entry.value;
                  final lowStock = med.stock <= 7;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FadeSlideIn(
                      delay: Duration(milliseconds: entry.key * 55),
                      child: ClinicalCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${med.brand} ${med.strength}',
                                        style: context.textStyles.titleMedium,
                                      ),
                                      Text(
                                        '${med.salt} · ${med.form} · ${med.doseCode}',
                                        style: context.textStyles.bodyMedium,
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  activeThumbColor: colors.primary,
                                  value: med.active,
                                  onChanged: (val) async {
                                    await ref
                                        .read(syncServiceProvider)
                                        .saveMedication(
                                          med.copyWith(active: val),
                                        );
                                    ref.invalidate(
                                      activeProfileMedicationsProvider,
                                    );
                                    ref.invalidate(
                                      totalEstimatedPkrSavingsProvider,
                                    );
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                ...med.times.map(
                                  (t) => StatusPillBadge(
                                    label: t,
                                    tone: ClinicalTone.primary,
                                    icon: Icons.alarm_rounded,
                                    compact: true,
                                  ),
                                ),
                                StatusPillBadge(
                                  label: med.withFood.replaceAll('_', ' '),
                                  tone: ClinicalTone.safe,
                                  compact: true,
                                ),
                                StatusPillBadge(
                                  label: lowStock
                                      ? 'Low stock: ${med.stock} left'
                                      : 'Stock: ${med.stock} units',
                                  tone: lowStock
                                      ? ClinicalTone.caution
                                      : ClinicalTone.primary,
                                  icon: lowStock
                                      ? Icons.inventory_2_outlined
                                      : null,
                                  compact: true,
                                ),
                              ],
                            ),
                            if (med.estimatedPkrSavings > 0) ...[
                              const SizedBox(height: 10),
                              Text(
                                'Same-salt alternative saves up to Rs. ${med.estimatedPkrSavings} per pack.',
                                style: context.textStyles.labelMedium?.copyWith(
                                  color: tokens.safeForeground,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 10),
              MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
            ],
          );
        },
      ),
    );
  }
}
