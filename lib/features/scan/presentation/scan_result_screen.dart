import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 4 — Serene, Progressive-Disclosure Scan Result & Safety Audit.
/// Desktop Web split-screen (>= 900px); zero nested boxes; expandable medicine details
/// and quiet collapsed AI Agent Trace.
class ScanResultScreen extends ConsumerStatefulWidget {
  const ScanResultScreen({super.key, this.overrideResult});

  final DocumentAnalysisResult? overrideResult;

  @override
  ConsumerState<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends ConsumerState<ScanResultScreen> {
  final Map<int, String> _confirmedUnclear = {};
  final Set<int> _expandedMeds = {};
  bool _traceExpanded = false;
  bool _showEnglishSummary = false;

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _confirmUnclearSheet(
    int idx,
    UnclearHandwritingItem item,
  ) async {
    final ctrl = TextEditingController(
      text: _confirmedUnclear[idx] ?? item.possibleMatch,
    );
    final updated = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          14,
          24,
          MediaQuery.of(ctx).viewInsets.bottom + 28,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text(
              'Verify Unclear Handwriting',
              style: ctx.textStyles.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'Read as "${item.rawText}" (${(item.confidence * 100).round()}% confidence). Confirm exact medicine name:',
              style: ctx.textStyles.bodyMedium,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Medicine name & strength',
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Confirm Medicine'),
            ),
          ],
        ),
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
        backgroundColor: tokens.canvas,
        appBar: AppBar(title: const Text('Scan Result')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HecwaAssetSlot(
                  assetPath: 'assets/illustrations/empty_records.png',
                  label: 'No Scan Loaded',
                  dimensionsHint: '400×300',
                  width: 240,
                  height: 170,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => context.go('/scan'),
                  child: const Text('Scan a Document'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final voiceId = 'scan_summary_${result.scanId}';
    final isSpeaking =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.playing;
    final isLoadingSpeech =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.loading;

    Widget buildDocumentPane() {
      return HecwaSurface(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                constraints: const BoxConstraints(maxHeight: 400),
                width: double.infinity,
                color: tokens.canvas,
                child: InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 3.5,
                  child: result.imageBytes != null
                      ? Image.memory(result.imageBytes!, fit: BoxFit.contain)
                      : result.imageAssetPath != null
                      ? Image.asset(result.imageAssetPath!, fit: BoxFit.contain)
                      : const Padding(
                          padding: EdgeInsets.all(36),
                          child: Icon(LucideIcons.fileText, size: 48),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '${result.clinicOrLabName.isNotEmpty ? result.clinicOrLabName : 'Scanned Document'} · ${result.patientNameOnDoc}',
                style: context.textStyles.bodyMedium,
              ),
            ),
          ],
        ),
      );
    }

    Widget buildAnalysisPane() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Clean Audio Explanation Hero Surface
          FadeSlideIn(
            child: HecwaSurface(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Plain-Language Explanation',
                              style: context.textStyles.titleLarge,
                            ),
                            Text(
                              'Language: ${result.language.toUpperCase()}',
                              style: context.textStyles.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: isSpeaking ? 'Stop' : 'Listen',
                        child: Semantics(
                          button: true,
                          label: isSpeaking ? 'Stop audio' : 'Listen',
                          child: BouncyTap(
                            scale: 0.92,
                            onTap: isLoadingSpeech
                                ? null
                                : () => ref
                                      .read(voiceServiceProvider.notifier)
                                      .toggleSpeak(
                                        id: voiceId,
                                        text: result.summaryLocalized.isNotEmpty
                                            ? result.summaryLocalized
                                            : result.summaryEn,
                                        languageCode: result.language,
                                      ),
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                shape: BoxShape.circle,
                              ),
                              child: isLoadingSpeech
                                  ? const Padding(
                                      padding: EdgeInsets.all(14),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      isSpeaking
                                          ? LucideIcons.square
                                          : LucideIcons.volume2,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    result.summaryLocalized,
                    style: context.textStyles.bodyLarge,
                  ),
                  if (result.totalPotentialSavingsPkr > 0) ...[
                    const SizedBox(height: 14),
                    SemanticTag(
                      label:
                          'Verified PK Same-Salt Savings: Up to Rs. ${result.totalPotentialSavingsPkr}',
                      tone: ClinicalTone.safe,
                      icon: LucideIcons.badgePercent,
                    ),
                  ],
                  if (result.summaryEn.isNotEmpty &&
                      result.summaryEn != result.summaryLocalized) ...[
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => setState(
                        () => _showEnglishSummary = !_showEnglishSummary,
                      ),
                      child: Text(
                        _showEnglishSummary
                            ? 'Hide English clinical summary'
                            : 'Show English summary for doctor',
                        style: context.textStyles.labelMedium?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ),
                    if (_showEnglishSummary) ...[
                      const SizedBox(height: 8),
                      Text(
                        result.summaryEn,
                        style: context.textStyles.bodyMedium,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 2. Clean Unclear Handwriting Verification Prompt (zero nested cards)
          if (result.unclearItems.isNotEmpty) ...[
            FadeSlideIn(
              delay: const Duration(milliseconds: 50),
              child: HecwaSurface(
                color: tokens.cautionBackground,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          LucideIcons.penLine,
                          size: 18,
                          color: tokens.cautionForeground,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Human Verification Needed (${result.unclearItems.length})',
                            style: context.textStyles.titleMedium?.copyWith(
                              color: tokens.cautionForeground,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...result.unclearItems.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final item = entry.value;
                      final confirmed = _confirmedUnclear[idx];
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                confirmed != null
                                    ? 'Confirmed: $confirmed'
                                    : '"${item.rawText}" → ${item.possibleMatch}',
                                style: context.textStyles.bodyMedium?.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _confirmUnclearSheet(idx, item),
                              child: Text(confirmed != null ? 'Edit' : 'Verify'),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 3. Clean Safety Audit Surface (single flat tinted layer, zero nested boxes)
          FadeSlideIn(
            delay: const Duration(milliseconds: 90),
            child: _CleanSafetySurface(safety: result.safety),
          ),

          const SizedBox(height: 22),

          // 4. Extracted Medicines (Progressive Disclosure)
          if (result.medicines.isNotEmpty) ...[
            Text(
              'Medicines (${result.medicines.length})',
              style: context.textStyles.titleLarge,
            ),
            const SizedBox(height: 12),
            ...result.medicines.asMap().entries.map((entry) {
              final idx = entry.key;
              final med = entry.value;
              final expanded = _expandedMeds.contains(idx);
              final cheapest = med.sameSaltAlternatives
                  .where((a) => a.savingsPkr > 0)
                  .firstOrNull;

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: HecwaSurface(
                  radius: 22,
                  padding: const EdgeInsets.all(18),
                  onTap: () {
                    setState(() {
                      if (expanded) {
                        _expandedMeds.remove(idx);
                      } else {
                        _expandedMeds.add(idx);
                      }
                    });
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${med.brand} ${med.strength}',
                              style: context.textStyles.titleMedium,
                            ),
                          ),
                          if (med.prescribedPricePkr != null)
                            Text(
                              'Rs. ${med.prescribedPricePkr}',
                              style: context.textStyles.titleMedium?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          const SizedBox(width: 6),
                          Icon(
                            expanded
                                ? LucideIcons.chevronUp
                                : LucideIcons.chevronDown,
                            size: 18,
                            color: tokens.textMuted,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${med.salt} · ${med.doseCode} · ${med.foodTiming.replaceAll('_', ' ')} · ${med.durationDays}d',
                        style: context.textStyles.bodyMedium,
                      ),
                      if (cheapest != null) ...[
                        const SizedBox(height: 10),
                        SemanticTag(
                          label:
                              'Same salt: ${cheapest.brand} Rs. ${cheapest.officialPricePkr} · Save Rs. ${cheapest.savingsPkr}',
                          tone: ClinicalTone.safe,
                          icon: LucideIcons.badgePercent,
                        ),
                      ],
                      if (expanded) ...[
                        const SizedBox(height: 14),
                        const Divider(),
                        const SizedBox(height: 12),
                        if (med.doseExplanationLocalized.isNotEmpty)
                          _DetailLine(
                            label: 'Schedule',
                            value: med.doseExplanationLocalized,
                          ),
                        if (med.purposeLocalized.isNotEmpty)
                          _DetailLine(
                            label: 'Purpose',
                            value: med.purposeLocalized,
                          ),
                        if (med.sideEffectsLocalized.isNotEmpty)
                          _DetailLine(
                            label: 'Side Effects',
                            value: med.sideEffectsLocalized,
                          ),
                        if (med.dietTipLocalized.isNotEmpty)
                          _DetailLine(
                            label: 'Diet Tip',
                            value: med.dietTipLocalized,
                          ),
                        if (med.learnMoreLinks.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Wrap(
                              spacing: 16,
                              children: med.learnMoreLinks
                                  .map(
                                    (link) => InkWell(
                                      onTap: () => _openUrl(link.url),
                                      child: Text(
                                        '${link.label} ↗',
                                        style: context.textStyles.labelMedium
                                            ?.copyWith(color: colors.primary),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],

          // 5. Extracted Lab Tests
          if (result.labTests.isNotEmpty) ...[
            Text(
              'Lab Results (${result.labTests.length})',
              style: context.textStyles.titleLarge,
            ),
            const SizedBox(height: 12),
            ...result.labTests.map((lab) {
              final tone = lab.status.toLowerCase().contains('high')
                  ? ClinicalTone.danger
                  : lab.status.toLowerCase().contains('border')
                  ? ClinicalTone.caution
                  : ClinicalTone.safe;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: HecwaSurface(
                  radius: 22,
                  padding: const EdgeInsets.all(18),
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
                          SemanticTag(label: lab.status, tone: tone),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${lab.patientValue}   ·   Ref: ${lab.referenceRange}',
                        style: context.textStyles.bodyMedium?.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (lab.explanationLocalized.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          lab.explanationLocalized,
                          style: context.textStyles.bodyMedium,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],

          // 6. Quiet Collapsed AI Agent Trace Row
          const SizedBox(height: 8),
          HecwaSurface(
            radius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            onTap: () => setState(() => _traceExpanded = !_traceExpanded),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.gitBranch,
                      size: 17,
                      color: tokens.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Agent Trace · ${result.trace.length} verified tool steps',
                        style: context.textStyles.labelLarge?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                    Icon(
                      _traceExpanded
                          ? LucideIcons.chevronUp
                          : LucideIcons.chevronDown,
                      size: 18,
                      color: tokens.textMuted,
                    ),
                  ],
                ),
                if (_traceExpanded) ...[
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 10),
                  ...result.trace.map(
                    (step) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${step.title} (${step.durationMs}ms)',
                            style: context.textStyles.labelLarge,
                          ),
                          Text(
                            step.outputSummary,
                            style: context.textStyles.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 18),
          SubtleDisclaimerText(text: l10n.t('disclaimer')),
        ],
      );
    }

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(title: const Text('Scan Analysis')),
      bottomNavigationBar: result.draftSchedule.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
                child: FilledButton(
                  onPressed: () => context.push('/schedule/review'),
                  child: Text(
                    'Review & Confirm Schedule (${result.draftSchedule.length})',
                  ),
                ),
              ),
            ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 900) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: SingleChildScrollView(child: buildDocumentPane()),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 36),
                      child: buildAnalysisPane(),
                    ),
                  ),
                ],
              ),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                buildDocumentPane(),
                const SizedBox(height: 16),
                buildAnalysisPane(),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CleanSafetySurface extends StatelessWidget {
  const _CleanSafetySurface({required this.safety});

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

    return HecwaSurface(
      color: bg,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isDanger || isCaution
                    ? LucideIcons.shieldAlert
                    : LucideIcons.shieldCheck,
                color: fg,
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isDanger
                      ? 'Critical Safety Audit Alert'
                      : isCaution
                      ? 'Safety Caution'
                      : 'Safety Audit: No Issues Found',
                  style: context.textStyles.titleMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (safety.issues.isEmpty) ...[
            const SizedBox(height: 6),
            Text(
              safety.summary,
              style: context.textStyles.bodyMedium?.copyWith(
                color: tokens.textPrimary,
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            ...safety.issues.asMap().entries.map((entry) {
              final issue = entry.value;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    issue.title,
                    style: context.textStyles.titleMedium?.copyWith(color: fg),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    issue.detail,
                    style: context.textStyles.bodyMedium?.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                  if (entry.key < safety.issues.length - 1)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Divider(color: fg.withValues(alpha: 0.14)),
                    ),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.textStyles.labelSmall),
          const SizedBox(height: 2),
          Text(
            value,
            style: context.textStyles.bodyMedium?.copyWith(
              color: context.hecwaColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
