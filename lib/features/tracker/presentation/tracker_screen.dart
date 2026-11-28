import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 6 — Clean Medicine Tracker with 7-day Dribbble calendar strip & airy rows.
class TrackerScreen extends ConsumerStatefulWidget {
  const TrackerScreen({super.key});

  @override
  ConsumerState<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends ConsumerState<TrackerScreen> {
  int _selectedDayOffset = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final medsAsync = ref.watch(activeProfileMedicationsProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final today = DateTime.now();

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        title: Text(
          activeProfile != null
              ? '${activeProfile.name.split(' ').first}\'s Schedule'
              : l10n.t('nav_tracker'),
        ),
      ),
      body: medsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Unable to load schedule: $e')),
        data: (meds) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 120),
            children: [
              // Classic Dribbble 7-Day Horizontal Calendar Strip
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: 7,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (_, i) {
                    final offset = i - 2;
                    final date = today.add(Duration(days: offset));
                    final selected = offset == _selectedDayOffset;
                    return BouncyTap(
                      scale: 0.94,
                      onTap: () => setState(() => _selectedDayOffset = offset),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: 54,
                        decoration: BoxDecoration(
                          color: selected
                              ? colors.primary
                              : tokens.surfaceElevated,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: selected
                                  ? colors.primary.withValues(alpha: 0.25)
                                  : tokens.shadowAmbient,
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              DateFormat('E').format(date).substring(0, 3),
                              style: context.textStyles.labelSmall?.copyWith(
                                color: selected
                                    ? Colors.white.withValues(alpha: 0.85)
                                    : tokens.textMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${date.day}',
                              style: context.textStyles.titleMedium?.copyWith(
                                color: selected
                                    ? Colors.white
                                    : tokens.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 24),

              if (meds.isEmpty)
                HecwaSurface(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const HecwaAssetSlot(
                        assetPath: 'assets/illustrations/empty_records.png',
                        label: 'No Active Reminders Yet',
                        dimensionsHint: '400×300',
                        width: 220,
                        height: 150,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'No medications scheduled yet',
                        style: context.textStyles.titleLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Scan a prescription to review and confirm Subah, Dopahar & Raat reminders.',
                        textAlign: TextAlign.center,
                        style: context.textStyles.bodyMedium,
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: () => context.go('/scan'),
                        icon: const Icon(LucideIcons.scanLine, size: 18),
                        label: const Text('Scan Parchi'),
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
                      delay: Duration(milliseconds: entry.key * 45),
                      child: HecwaSurface(
                        radius: 22,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: med.active
                                    ? tokens.primarySoftTint
                                    : tokens.canvas,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                LucideIcons.pill,
                                size: 20,
                                color: med.active
                                    ? colors.primary
                                    : tokens.textMuted,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${med.brand} ${med.strength}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.titleMedium,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${med.salt} · ${med.times.join(', ')} · ${med.withFood.replaceAll('_', ' ')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.bodyMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    lowStock
                                        ? 'Low stock · ${med.stock} left'
                                        : '${med.stock} units left${med.estimatedPkrSavings > 0 ? ' · Save Rs. ${med.estimatedPkrSavings}' : ''}',
                                    style: context.textStyles.labelSmall
                                        ?.copyWith(
                                          color: lowStock
                                              ? tokens.cautionForeground
                                              : tokens.safeForeground,
                                          fontWeight: FontWeight.w600,
                                        ),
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
                                    .saveMedication(med.copyWith(active: val));
                                ref.invalidate(
                                  activeProfileMedicationsProvider,
                                );
                                ref.invalidate(totalEstimatedPkrSavingsProvider);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),

              const SizedBox(height: 16),
              SubtleDisclaimerText(text: l10n.t('disclaimer')),
            ],
          );
        },
      ),
    );
  }
}
