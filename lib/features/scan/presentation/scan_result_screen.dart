import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 4 — AI Scan Result, Safety Audit, Same-Salt PKR Savings,
/// Multilingual Gemini TTS Playback & Expandable Agent Trace.
/// Renders split-screen on desktop Flutter Web (>= 900px) and stacked on mobile.
class ScanResultScreen extends ConsumerStatefulWidget {
  const ScanResultScreen({super.key, this.overrideResult});

  final DocumentAnalysisResult? overrideResult;

  @override
  ConsumerState<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends ConsumerState<ScanResultScreen> {
  final Map<int, String> _confirmedUnclear = {};
  bool _traceExpanded = false;

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _confirmUnclearItem(int idx, UnclearHandwritingItem item) async {
    final ctrl = TextEditingController(
      text: _confirmedUnclear[idx] ?? item.possibleMatch,
    );
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Verify Unclear Handwriting'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Raw handwriting read: "${item.rawText}" (${(item.confidence * 100).round()}% confidence)',
              style: ctx.textStyles.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Confirm exact medicine name & strength',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Confirm Text'),
          ),
        ],
      ),
    );
    if (updated != null && updated.isNotEmpty) {
      setState(() => _confirmedUnclear[idx] = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.overrideResult ?? ref.watch(latestScanResultProvider);
    final l10n = ref.watch(l10nProvider);
    final voiceState = ref.watch(voiceServiceProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    if (result == null) {
      return Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(title: const Text('Scan Result')),
        body: Center(
          child: ClinicalCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No scan result loaded yet.'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => context.go('/scan'),
                  child: const Text('Go to Scanner'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final isSpeakingSummary =
        voiceState.activeId == 'scan_summary_${result.scanId}' &&
        voiceState.status == VoiceStatus.playing;
    final isLoadingSpeech =
        voiceState.activeId == 'scan_summary_${result.scanId}' &&
        voiceState.status == VoiceStatus.loading;

    Widget buildDocumentPreview() {
      return ClinicalCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.description_outlined, color: colors.primary, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    result.clinicOrLabName.isNotEmpty
                        ? result.clinicOrLabName
                        : 'Scanned ${result.documentType.toUpperCase()}',
                    style: context.textStyles.titleMedium,
                  ),
                ),
                StatusPillBadge(
                  label: result.modelUsed,
                  tone: ClinicalTone.primary,
                  compact: true,
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                constraints: const BoxConstraints(maxHeight: 420),
                width: double.infinity,
                color: colors.surface,
                child: InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 3.5,
                  child: result.imageBytes != null
                      ? Image.memory(result.imageBytes!, fit: BoxFit.contain)
                      : result.imageAssetPath != null
                      ? Image.asset(result.imageAssetPath!, fit: BoxFit.contain)
                      : const Padding(
                          padding: EdgeInsets.all(32),
                          child: Icon(Icons.picture_as_pdf_rounded, size: 56),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Pinch or scroll to zoom original document · Patient: ${result.patientNameOnDoc}',
              style: context.textStyles.labelSmall,
            ),
          ],
        ),
      );
    }

    Widget buildAnalysisColumn() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Live Agent Step Badges + Expandable Agent Trace Drawer
          FadeSlideIn(
            child: ClinicalCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: () => setState(() => _traceExpanded = !_traceExpanded),
                    borderRadius: BorderRadius.circular(10),
                    child: Row(
                      children: [
                        Icon(
                          Icons.hub_outlined,
                          color: colors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Agent Trace · ${result.trace.length} Verified Tool Steps',
                            style: context.textStyles.titleMedium,
                          ),
                        ),
                        Icon(
                          _traceExpanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: tokens.textSecondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: result.trace
                        .map(
                          (step) => StatusPillBadge(
                            label: '${step.toolName} (${step.durationMs}ms)',
                            tone: step.status == 'warning'
                                ? ClinicalTone.caution
                                : ClinicalTone.safe,
                            icon: step.status == 'warning'
                                ? Icons.warning_amber_rounded
                                : Icons.check_circle_outline_rounded,
                            compact: true,
                          ),
                        )
                        .toList(),
                  ),
                  if (_traceExpanded) ...[
                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 10),
                    ...result.trace.map(
                      (step) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.subdirectory_arrow_right_rounded,
                              size: 18,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${step.title} (${step.durationMs} ms)',
                                    style: context.textStyles.labelLarge,
                                  ),
                                  Text(
                                    'Input: ${step.inputSummary}',
                                    style: context.textStyles.labelSmall,
                                  ),
                                  Text(
                                    'Output: ${step.outputSummary}',
                                    style: context.textStyles.bodyMedium
                                        ?.copyWith(fontSize: 12.5),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // 2. Unclear Handwriting Human Confirmation Banner (if any low-confidence lines)
          if (result.unclearItems.isNotEmpty) ...[
            FadeSlideIn(
              delay: const Duration(milliseconds: 50),
              child: ClinicalCard(
                backgroundColor: tokens.cautionBackground,
                borderColor: tokens.cautionForeground.withValues(alpha: 0.45),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.edit_note_rounded,
                          color: tokens.cautionForeground,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Human Verification Needed (${result.unclearItems.length})',
                            style: context.textStyles.titleMedium?.copyWith(
                              color: tokens.cautionForeground,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Hecwa flagged low-confidence handwriting rather than guessing. Tap to confirm:',
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...result.unclearItems.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final item = entry.value;
                      final verified = _confirmedUnclear[idx];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLowest,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      verified != null
                                          ? 'Confirmed: $verified'
                                          : 'Unclear: "${item.rawText}" → ${item.possibleMatch}',
                                      style: context.textStyles.labelLarge,
                                    ),
                                    Text(
                                      item.reason,
                                      style: context.textStyles.bodyMedium
                                          ?.copyWith(fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton(
                                onPressed: () => _confirmUnclearItem(idx, item),
                                child: Text(
                                  verified != null ? 'Edit' : 'Verify',
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          // 3. Automatic Prescription Safety Audit Card
          FadeSlideIn(
            delay: const Duration(milliseconds: 90),
            child: _SafetyAuditSection(safety: result.safety),
          ),

          const SizedBox(height: 14),

          // 4. Localized Explanation + Listen Voice Playback Button (Gemini 3.8 Flash TTS)
          FadeSlideIn(
            delay: const Duration(milliseconds: 130),
            child: ClinicalCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.translate_rounded, color: colors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Localized Family Explanation (${result.language.toUpperCase()})',
                          style: context.textStyles.titleMedium,
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: isLoadingSpeech
                            ? null
                            : () => ref
                                  .read(voiceServiceProvider.notifier)
                                  .toggleSpeak(
                                    id: 'scan_summary_${result.scanId}',
                                    text: result.summaryLocalized.isNotEmpty
                                        ? result.summaryLocalized
                                        : result.summaryEn,
                                    languageCode: result.language,
                                  ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(44, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        icon: isLoadingSpeech
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                isSpeakingSummary
                                    ? Icons.stop_rounded
                                    : Icons.volume_up_rounded,
                                size: 20,
                              ),
                        label: Text(
                          isSpeakingSummary
                              ? 'Stop'
                              : isLoadingSpeech
                              ? 'Generating...'
                              : 'Listen',
                        ),
                      ),
                    ],
                  ),
                  if (voiceState.status == VoiceStatus.error &&
                      voiceState.errorMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      voiceState.errorMessage!,
                      style: context.textStyles.labelSmall?.copyWith(
                        color: tokens.dangerForeground,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    result.summaryLocalized,
                    style: context.textStyles.bodyLarge,
                  ),
                  if (result.summaryEn.isNotEmpty &&
                      result.summaryEn != result.summaryLocalized) ...[
                    const SizedBox(height: 10),
                    const Divider(),
                    const SizedBox(height: 8),
                    Text(
                      'English Clinical Summary (For Doctor)',
                      style: context.textStyles.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(result.summaryEn, style: context.textStyles.bodyMedium),
                  ],
                  if (result.totalPotentialSavingsPkr > 0) ...[
                    const SizedBox(height: 12),
                    StatusPillBadge(
                      label:
                          'Total Verified Same-Salt Savings: Up to Rs. ${result.totalPotentialSavingsPkr}',
                      tone: ClinicalTone.safe,
                      icon: Icons.savings_outlined,
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 5. Extracted Medicines with Verified Same-Salt PKR Savings Chips & References
          if (result.medicines.isNotEmpty) ...[
            Text(
              'Extracted Medicines (${result.medicines.length})',
              style: context.textStyles.titleLarge,
            ),
            const SizedBox(height: 10),
            ...result.medicines.asMap().entries.map((entry) {
              final med = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: FadeSlideIn(
                  delay: Duration(milliseconds: 140 + (entry.key * 45)),
                  child: _MedicineDetailCard(
                    med: med,
                    onOpenLink: _openUrl,
                  ),
                ),
              );
            }),
          ],

          // 6. Extracted Lab Tests (Normal / Borderline / High-Risk)
          if (result.labTests.isNotEmpty) ...[
            Text(
              'Extracted Lab Results (${result.labTests.length})',
              style: context.textStyles.titleLarge,
            ),
            const SizedBox(height: 10),
            ...result.labTests.map((lab) {
              final tone = lab.status.toLowerCase().contains('high')
                  ? ClinicalTone.danger
                  : lab.status.toLowerCase().contains('border')
                  ? ClinicalTone.caution
                  : ClinicalTone.safe;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ClinicalCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              lab.testName,
                              style: context.textStyles.titleMedium,
                            ),
                          ),
                          StatusPillBadge(
                            label: lab.status,
                            tone: tone,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            lab.patientValue,
                            style: context.textStyles.headlineSmall?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Ref: ${lab.referenceRange}',
                              style: context.textStyles.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                      if (lab.explanationLocalized.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          lab.explanationLocalized,
                          style: context.textStyles.bodyMedium?.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],

          // 7. Human-in-the-Loop Draft Schedule CTA
          if (result.draftSchedule.isNotEmpty) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () => context.push('/schedule/review'),
              icon: const Icon(Icons.alarm_add_rounded),
              label: Text(
                'Review & Confirm Schedule (${result.draftSchedule.length} Medicines)',
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Human-in-the-loop safety: Nothing is saved to your tracker or alarms until you review and confirm on the next screen.',
              textAlign: TextAlign.center,
              style: context.textStyles.labelSmall,
            ),
          ],

          const SizedBox(height: 16),
          MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
        ],
      );
    }

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Scan Result & Safety Audit'),
        actions: [
          if (result.draftSchedule.isNotEmpty)
            TextButton.icon(
              onPressed: () => context.push('/schedule/review'),
              icon: const Icon(Icons.alarm_add_rounded, size: 18),
              label: const Text('Draft Schedule'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktopSplit = constraints.maxWidth >= 900;
          if (isDesktopSplit) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: SingleChildScrollView(child: buildDocumentPreview()),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 32),
                      child: buildAnalysisColumn(),
                    ),
                  ),
                ],
              ),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                buildDocumentPreview(),
                const SizedBox(height: 14),
                buildAnalysisColumn(),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SafetyAuditSection extends StatelessWidget {
  const _SafetyAuditSection({required this.safety});

  final SafetyAuditSummary safety;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;

    final isDanger = safety.overallLevel == 'danger';
    final isCaution = safety.overallLevel == 'caution';
    final fg = isDanger
        ? tokens.dangerForeground
        : isCaution
        ? tokens.cautionForeground
        : tokens.safeForeground;
    final bg = isDanger
        ? tokens.dangerBackground
        : isCaution
        ? tokens.cautionBackground
        : tokens.safeBackground;
    final icon = isDanger
        ? Icons.gpp_bad_rounded
        : isCaution
        ? Icons.warning_amber_rounded
        : Icons.verified_user_rounded;

    return ClinicalCard(
      backgroundColor: bg,
      borderColor: fg.withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: fg, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isDanger
                      ? 'Critical Safety Audit Alert'
                      : isCaution
                      ? 'Safety Caution Detected'
                      : 'Safety Audit: No Issues Found',
                  style: context.textStyles.titleMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            safety.summary,
            style: context.textStyles.bodyMedium?.copyWith(
              color: tokens.textPrimary,
            ),
          ),
          if (safety.issues.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...safety.issues.map(
              (issue) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (issue.severity == 'danger'
                              ? tokens.dangerForeground
                              : tokens.cautionForeground)
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        issue.title,
                        style: context.textStyles.titleMedium?.copyWith(
                          color: issue.severity == 'danger'
                              ? tokens.dangerForeground
                              : tokens.cautionForeground,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        issue.detail,
                        style: context.textStyles.bodyMedium?.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MedicineDetailCard extends StatelessWidget {
  const _MedicineDetailCard({
    required this.med,
    required this.onOpenLink,
  });

  final ExtractedMedicineItem med;
  final Future<void> Function(String url) onOpenLink;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;

    final cheaperAlts = med.sameSaltAlternatives
        .where((a) => a.savingsPkr > 0)
        .take(3)
        .toList();

    return ClinicalCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${med.brand} ${med.strength}',
                      style: context.textStyles.titleLarge,
                    ),
                    Text(
                      'Active Salt: ${med.salt} · ${med.form}',
                      style: context.textStyles.bodyMedium,
                    ),
                  ],
                ),
              ),
              if (med.prescribedPricePkr != null)
                Text(
                  'Rs. ${med.prescribedPricePkr}',
                  style: context.textStyles.titleMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusPillBadge(
                label: '${med.doseCode} · ${med.doseExplanationLocalized}',
                tone: ClinicalTone.primary,
                icon: Icons.schedule_rounded,
                compact: true,
              ),
              StatusPillBadge(
                label: med.foodTiming.replaceAll('_', ' '),
                tone: ClinicalTone.safe,
                icon: Icons.restaurant_outlined,
                compact: true,
              ),
              StatusPillBadge(
                label: '${med.durationDays} days',
                tone: ClinicalTone.primary,
                compact: true,
              ),
            ],
          ),
          if (med.purposeLocalized.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Purpose', style: context.textStyles.labelLarge),
            const SizedBox(height: 2),
            Text(
              med.purposeLocalized,
              style: context.textStyles.bodyMedium?.copyWith(
                color: tokens.textPrimary,
              ),
            ),
          ],
          if (med.sideEffectsLocalized.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Common Side Effects', style: context.textStyles.labelLarge),
            const SizedBox(height: 2),
            Text(med.sideEffectsLocalized, style: context.textStyles.bodyMedium),
          ],
          if (med.dietTipLocalized.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Diet & Lifestyle Tip', style: context.textStyles.labelLarge),
            const SizedBox(height: 2),
            Text(med.dietTipLocalized, style: context.textStyles.bodyMedium),
          ],
          if (cheaperAlts.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 10),
            Text(
              'Verified Cheaper Same-Salt Pakistani Brands',
              style: context.textStyles.labelLarge?.copyWith(
                color: tokens.safeForeground,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: cheaperAlts
                  .map(
                    (alt) => StatusPillBadge(
                      label:
                          '${alt.brand} Rs. ${alt.officialPricePkr} (Save Rs. ${alt.savingsPkr})',
                      tone: ClinicalTone.safe,
                      icon: Icons.savings_outlined,
                    ),
                  )
                  .toList(),
            ),
          ],
          if (med.learnMoreLinks.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: med.learnMoreLinks
                  .map(
                    (link) => ActionChip(
                      avatar: Icon(
                        Icons.open_in_new_rounded,
                        size: 15,
                        color: colors.primary,
                      ),
                      label: Text(link.label),
                      onPressed: () => onOpenLink(link.url),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}
