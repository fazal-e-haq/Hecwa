import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/models/diet_guide_models.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_illustration.dart';
import '../../home/presentation/food_guide_detail_sheet.dart';
import '../../records/presentation/report_narration.dart';
import '../../records/presentation/report_visual.dart';

/// Screen 4 — Serene, Progressive-Disclosure Scan Result & Safety Audit.
/// Desktop Web split-screen (>= 900px); zero nested boxes; expandable medicine details
/// and quiet collapsed AI Agent Trace.
class ScanResultScreen extends ConsumerStatefulWidget {
  const ScanResultScreen({super.key, this.overrideResult, this.reportReview});

  final DocumentAnalysisResult? overrideResult;
  final ReportReview? reportReview;

  @override
  ConsumerState<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends ConsumerState<ScanResultScreen> {
  final Map<int, String> _confirmedUnclear = {};
  final Set<int> _expandedMeds = {};
  bool _traceExpanded = false;
  bool _showEnglishSummary = false;
  bool _refreshingDiet = false;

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
    final updated = await AppBottomSheet.show<String>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: 'Verify Unclear Handwriting',
        subtitle:
            'Read as "${item.rawText}" (${(item.confidence * 100).round()}% confidence). Confirm exact medicine name:',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: ctrl,
              labelText: 'Medicine name & strength',
            ),
            const SizedBox(height: 18),
            AppButton.primary(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              label: 'Confirm Medicine',
              expand: true,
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
    final activeProfile = ref.watch(activeProfileProvider);
    final dietGuide = DietGuide.fromMap(
      activeProfile?.id == result?.profileId ? activeProfile?.dietGuide : null,
    );
    final selectedLanguage = ref.watch(assistantLanguageProvider);
    final review = widget.reportReview;
    final voiceState = ref.watch(voiceServiceProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    if (result == null) {
      return HecwaResponsiveLayout(
        title: 'Scan Result',
        showNavigation: false,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const HecwaIllustration(artwork: HecwaArtwork.scan, height: 150),
              const SizedBox(height: 20),
              AppButton.primary(
                onPressed: () => context.go('/scan'),
                label: 'Scan a Document',
              ),
            ],
          ),
        ),
      );
    }

    final narration = ReportNarration.resolve(result, selectedLanguage);
    final voiceId = 'scan_summary_${result.scanId}_${narration?.language.code}';
    final summary = result.summaryLocalized.trim().isNotEmpty
        ? result.summaryLocalized.trim()
        : result.summaryEn.trim();
    final isSpeaking =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.playing;
    final isLoadingSpeech =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.loading;

    Widget buildDocumentPane() {
      return AppCard(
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
                      ? Image.memory(
                          result.imageBytes!,
                          fit: BoxFit.contain,
                          cacheWidth: 1080,
                        )
                      : result.imageAssetPath != null
                      ? Image.asset(
                          result.imageAssetPath!,
                          fit: BoxFit.contain,
                          cacheWidth: 1080,
                        )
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
              child: AppText(
                [
                  if (result.clinicOrLabName.trim().isNotEmpty)
                    result.clinicOrLabName,
                  if (result.patientNameOnDoc.trim().isNotEmpty)
                    result.patientNameOnDoc,
                  if (result.clinicOrLabName.trim().isEmpty &&
                      result.patientNameOnDoc.trim().isEmpty)
                    'Scanned document',
                ].join(' · '),
                variant: AppTextVariant.bodyMedium,
              ),
            ),
            if (review != null &&
                result.imageBytes == null &&
                result.imageAssetPath == null)
              const Padding(
                padding: EdgeInsets.only(top: 6, left: 4, right: 4),
                child: AppText(
                  'The original file was not retained. Keep your own copy.',
                  variant: AppTextVariant.bodySmall,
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
          if (review != null) ...[
            AppText(
              review.label,
              variant: AppTextVariant.titleMedium,
              color: review.foreground(tokens),
            ),
            const SizedBox(height: 5),
            const AppText(
              'AI-generated document review, not a diagnosis. Check the original report and speak with your clinician about any flagged or unclear result.',
              variant: AppTextVariant.bodyMedium,
            ),
            const SizedBox(height: 16),
          ],
          // 1. Clean Audio Explanation Hero Surface
          FadeSlideIn(
            child: AppCard(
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
                            const AppText(
                              'Plain-Language Explanation',
                              variant: AppTextVariant.titleLarge,
                            ),
                            if (narration != null)
                              AppText(
                                'Audio: ${narration.language.englishName}',
                                variant: AppTextVariant.labelSmall,
                              ),
                          ],
                        ),
                      ),
                      if (narration != null)
                        Tooltip(
                          message: isSpeaking ? 'Stop' : 'Listen',
                          child: Semantics(
                            button: true,
                            label: isSpeaking ? 'Stop audio' : 'Listen',
                            child: BouncyTap(
                              scale: 0.94,
                              onTap: isLoadingSpeech
                                  ? null
                                  : () => ref
                                        .read(voiceServiceProvider.notifier)
                                        .toggleSpeak(
                                          id: voiceId,
                                          text: narration.text,
                                          languageCode: narration.language.code,
                                          strictLocale: true,
                                        ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primary,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isLoadingSpeech)
                                      const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    else
                                      Icon(
                                        isSpeaking
                                            ? LucideIcons.square
                                            : LucideIcons.volume2,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                    const SizedBox(width: 7),
                                    AppText(
                                      isSpeaking ? 'Stop' : 'Listen',
                                      variant: AppTextVariant.labelMedium,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (narration == null ||
                      narration.language != selectedLanguage) ...[
                    const SizedBox(height: 10),
                    AppText(
                      narration == null
                          ? 'No saved summary is available for audio playback.'
                          : 'No saved ${selectedLanguage.englishName} summary. '
                                'Audio uses the saved ${narration.language.englishName} version.',
                      variant: AppTextVariant.bodySmall,
                      color: tokens.textSecondary,
                    ),
                  ],
                  if (voiceState.activeId == voiceId &&
                      voiceState.status == VoiceStatus.error)
                    const AppText(
                      'This voice is unavailable right now.',
                      variant: AppTextVariant.bodySmall,
                    ),
                  const SizedBox(height: 14),
                  AppText(
                    summary.isEmpty
                        ? 'No readable summary was extracted. Review the document with your clinician.'
                        : summary,
                    variant: AppTextVariant.bodyLarge,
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
                      child: AppText(
                        _showEnglishSummary
                            ? 'Hide English clinical summary'
                            : 'Show English summary for doctor',
                        variant: AppTextVariant.labelMedium,
                        color: colors.primary,
                      ),
                    ),
                    if (_showEnglishSummary) ...[
                      const SizedBox(height: 8),
                      AppText(
                        result.summaryEn,
                        variant: AppTextVariant.bodyMedium,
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
              child: AppCard(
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
                          child: AppText(
                            'Human Verification Needed (${result.unclearItems.length})',
                            variant: AppTextVariant.titleMedium,
                            color: tokens.cautionForeground,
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
                              child: AppText(
                                confirmed != null
                                    ? 'Confirmed: $confirmed'
                                    : '"${item.rawText}" → ${item.possibleMatch}',
                                variant: AppTextVariant.bodyMedium,
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            AppButton.text(
                              compact: true,
                              onPressed: () => _confirmUnclearSheet(idx, item),
                              label: confirmed != null ? 'Edit' : 'Verify',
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
          if (review == null || result.safety.issues.isNotEmpty) ...[
            FadeSlideIn(
              delay: const Duration(milliseconds: 90),
              child: _CleanSafetySurface(safety: result.safety),
            ),
            const SizedBox(height: 22),
          ],

          // 4. Extracted Medicines (Progressive Disclosure)
          if (result.medicines.isNotEmpty) ...[
            AppText(
              'Medicines (${result.medicines.length})',
              variant: AppTextVariant.titleLarge,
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
                child: AppCard(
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
                            child: AppText(
                              '${med.brand} ${med.strength}',
                              variant: AppTextVariant.titleMedium,
                            ),
                          ),
                          if (med.prescribedPricePkr != null)
                            AppText(
                              'Rs. ${med.prescribedPricePkr}',
                              variant: AppTextVariant.titleMedium,
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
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
                      AppText(
                        '${med.salt} · ${med.doseCode} · ${med.foodTiming.replaceAll('_', ' ')} · ${med.durationDays}d',
                        variant: AppTextVariant.bodyMedium,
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
                        const AppDivider(),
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
                                      child: AppText(
                                        '${link.label} ↗',
                                        variant: AppTextVariant.labelMedium,
                                        color: colors.primary,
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
            AppText(
              'Lab Results (${result.labTests.length})',
              variant: AppTextVariant.titleLarge,
            ),
            const SizedBox(height: 12),
            ...result.labTests.map((lab) {
              final tone = switch (lab.status.trim().toLowerCase()) {
                'high-risk' => ClinicalTone.danger,
                'normal'
                    when lab.patientValue.trim().isNotEmpty &&
                        lab.referenceRange.trim().isNotEmpty =>
                  ClinicalTone.safe,
                _ => ClinicalTone.caution,
              };
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AppCard(
                  radius: 22,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: AppText(
                              lab.testName,
                              variant: AppTextVariant.titleMedium,
                            ),
                          ),
                          SemanticTag(label: lab.status, tone: tone),
                        ],
                      ),
                      const SizedBox(height: 6),
                      AppText(
                        '${lab.patientValue}   ·   Ref: ${lab.referenceRange}',
                        variant: AppTextVariant.bodyMedium,
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      if (lab.explanationLocalized.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        AppText(
                          lab.explanationLocalized,
                          variant: AppTextVariant.bodyMedium,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],

          // 5b. Personalized Food & Fruit Recommendations updated from this report
          if (review == null && !dietGuide.isEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        l10n.t('food_recommendations'),
                        variant: AppTextVariant.titleLarge,
                      ),
                      if (dietGuide.basedOnSummary.isNotEmpty)
                        AppText(
                          dietGuide.basedOnSummary,
                          variant: AppTextVariant.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          color: tokens.textSecondary,
                        ),
                    ],
                  ),
                ),
                if (activeProfile != null)
                  AppButton.text(
                    compact: true,
                    isLoading: _refreshingDiet,
                    onPressed: _refreshingDiet
                        ? null
                        : () async {
                            setState(() => _refreshingDiet = true);
                            try {
                              final isOnline =
                                  ref
                                      .read(connectivityOnlineProvider)
                                      .valueOrNull ??
                                  true;
                              await ref
                                  .read(cloudAgentServiceProvider)
                                  .refreshDietGuide(
                                    profile: activeProfile,
                                    languageCode: l10n.language.code,
                                    latestScan: result,
                                    isOnline: isOnline,
                                  );
                              ref.invalidate(familyProfilesProvider);
                            } finally {
                              if (mounted) {
                                setState(() => _refreshingDiet = false);
                              }
                            }
                          },
                    icon: LucideIcons.sparkles,
                    label: l10n.t('food_refresh_ai'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            FoodRecommendationStackDeck(
              items: dietGuide.allItems,
              l10n: l10n,
              profile: activeProfile,
              basedOnSummary: dietGuide.basedOnSummary,
              disclaimer: dietGuide.disclaimer,
            ),
            const SizedBox(height: 12),
          ],

          // 6. Quiet Collapsed AI Agent Trace Row
          const SizedBox(height: 8),
          AppCard(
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
                      child: AppText(
                        'Agent Trace · ${result.trace.length} verified tool steps',
                        variant: AppTextVariant.labelLarge,
                        color: tokens.textSecondary,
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
                  const AppDivider(),
                  const SizedBox(height: 10),
                  ...result.trace.map(
                    (step) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppText(
                            '${step.title} (${step.durationMs}ms)',
                            variant: AppTextVariant.labelLarge,
                          ),
                          AppText(
                            step.outputSummary,
                            variant: AppTextVariant.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return HecwaResponsiveLayout(
      title: review == null ? 'Scan Analysis' : 'Report Details',
      backgroundColor: review?.background(tokens),
      showBackButton: review == null ? null : true,
      onBack: review == null ? null : () => Navigator.of(context).pop(),
      showNavigation: false,
      showAiFab: false,
      padding: EdgeInsets.zero,
      bottomBar: result.draftSchedule.isEmpty
          ? null
          : AppButton.primary(
              onPressed: () => context.push('/schedule/review'),
              label:
                  'Review & Confirm Schedule (${result.draftSchedule.length})',
              expand: true,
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

    return AppCard(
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
                child: AppText(
                  isDanger
                      ? 'Critical Safety Audit Alert'
                      : isCaution
                      ? 'Safety Caution'
                      : 'Safety Audit: No Issues Found',
                  variant: AppTextVariant.titleMedium,
                  color: fg,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (safety.issues.isEmpty) ...[
            const SizedBox(height: 6),
            AppText(
              safety.summary,
              variant: AppTextVariant.bodyMedium,
              color: tokens.textPrimary,
            ),
          ] else ...[
            const SizedBox(height: 12),
            ...safety.issues.asMap().entries.map((entry) {
              final issue = entry.value;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    issue.title,
                    variant: AppTextVariant.titleMedium,
                    color: fg,
                  ),
                  const SizedBox(height: 3),
                  AppText(
                    issue.detail,
                    variant: AppTextVariant.bodyMedium,
                    color: tokens.textPrimary,
                  ),
                  if (entry.key < safety.issues.length - 1)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: AppDivider(color: fg.withValues(alpha: 0.14)),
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
          AppText(label, variant: AppTextVariant.labelSmall),
          const SizedBox(height: 2),
          AppText(
            value,
            variant: AppTextVariant.bodyMedium,
            color: context.hecwaColors.textPrimary,
          ),
        ],
      ),
    );
  }
}
