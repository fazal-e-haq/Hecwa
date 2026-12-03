import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/image_compression_service.dart';
import '../../../core/services/tracker_and_vital_analytics.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/utils/hecwa_id.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_illustration.dart';

/// Screen 8 — Complete Airy Sehat File:
/// - Vitals Tab: Interactive `fl_chart` trend graphs (Sugar, BP, HbA1c, Cholesterol)
///   with clinical danger threshold lines, delta alerts, manual entry, and Glucometer/BP photo OCR.
/// - Scans Tab: Chronological scan timeline with live keyword search, tap-to-open
///   full analysis, and one-tap delete (SQLite + Firestore + Storage).
class SehatFileScreen extends ConsumerStatefulWidget {
  const SehatFileScreen({super.key});

  @override
  ConsumerState<SehatFileScreen> createState() => _SehatFileScreenState();
}

class _SehatFileScreenState extends ConsumerState<SehatFileScreen> {
  int _tab = 0; // 0 = Vitals, 1 = Scans
  String _selectedVitalType = 'sugar';
  final TextEditingController _scanSearchCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  bool _scanningMeter = false;

  static const _vitalTabs = [
    ('sugar', 'Sugar'),
    ('bp', 'BP'),
    ('hba1c', 'HbA1c'),
    ('cholesterol', 'Chol'),
  ];

  @override
  void dispose() {
    _scanSearchCtrl.dispose();
    super.dispose();
  }

  List<ScanRecord> _filterScans(List<ScanRecord> scans) {
    final q = _scanSearchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return scans;
    return scans.where((s) {
      final hay = [
        s.type,
        s.summaryLocalized,
        s.summaryEn,
        jsonEncode(s.extracted),
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _scanMeterPhoto(FamilyProfile profile) async {
    try {
      final picked = await _picker.pickImage(
        source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
        maxWidth: 1280,
        imageQuality: 85,
      );
      if (picked == null) return;

      setState(() => _scanningMeter = true);
      final rawBytes = await picked.readAsBytes();
      final compressed = await ImageCompressionService.compressForScan(
        rawBytes,
      );

      MeterReadingExtraction? extracted;
      try {
        extracted = await ref
            .read(cloudAgentServiceProvider)
            .extractVitalFromMeterPhoto(
              bytes: compressed.bytes,
              profile: profile,
              languageCode: ref.read(appSettingsProvider).language.code,
            );
      } catch (_) {
        // Fallback gracefully to pre-filled manual confirmation sheet if offline/cloud unavailable.
      }

      if (!mounted) return;
      setState(() => _scanningMeter = false);

      if (extracted == null) {
        AppSnackBar.warning(
          context,
          'Could not auto-read meter digits right now — enter the reading below to confirm.',
        );
      }
      await _openLogVitalSheet(
        context,
        profile,
        initialType: extracted?.type ?? _selectedVitalType,
        initialValue: extracted?.value,
        initialSecondary: extracted?.secondaryValue,
        initialNote: extracted?.note ?? 'Photo reading verified',
        source: 'photo',
      );
    } catch (_) {
      if (mounted) {
        setState(() => _scanningMeter = false);
        AppSnackBar.error(
          context,
          'Unable to access camera or photo library.',
        );
      }
    }
  }

  Future<void> _confirmDeleteScan(ScanRecord scan) async {
    final confirmed = await AppBottomSheet.show<bool>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: 'Delete Saved Scan?',
        subtitle:
            'This permanently deletes this scan record and image from this device, Cloud Firestore, and Firebase Storage.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton.danger(
              onPressed: () => Navigator.pop(ctx, true),
              label: 'Delete Permanently',
              expand: true,
            ),
            const SizedBox(height: 8),
            AppButton.text(
              onPressed: () => Navigator.pop(ctx, false),
              label: 'Cancel',
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await ref
          .read(syncServiceProvider)
          .deleteScan(
            profileId: scan.profileId,
            scanId: scan.id,
            imageUrl: scan.imageUrl,
          );
      ref.invalidate(activeProfileScansProvider);
      ref.invalidate(unsyncedCountProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final settings = ref.watch(appSettingsProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final vitals =
        ref.watch(activeProfileVitalsProvider).valueOrNull ?? const [];
    final scans = ref.watch(activeProfileScansProvider).valueOrNull ?? const [];
    final filteredScans = _filterScans(scans);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    final vitalsOfSelectedType = vitals
        .where((v) => v.type == _selectedVitalType)
        .toList();

    return HecwaResponsiveLayout(
      showBackButton: true,
      onBack: () => context.go('/home'),
      title: activeProfile != null
          ? '${activeProfile.name.split(' ').first}\'s Sehat File'
          : l10n.t('nav_records'),
      selectedNavIndex: null,
      scrollable: true,
      actions: [
        if (activeProfile != null)
          AppButton.text(
            compact: true,
            onPressed: () => _openLogVitalSheet(
              context,
              activeProfile,
              initialType: _selectedVitalType,
            ),
            icon: LucideIcons.plus,
            label: 'Log',
          ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Clean Top Segmented Switcher (Vitals | Scans)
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

          const SizedBox(height: 18),

          if (_tab == 0) ...[
            // 2. Vital Type Selector Pill Row
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: tokens.surfaceElevated,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: _vitalTabs.map((item) {
                  final selected = item.$1 == _selectedVitalType;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedVitalType = item.$1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          color: selected
                              ? tokens.primarySoftTint
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        alignment: Alignment.center,
                        child: AppText(
                          item.$2,
                          variant: AppTextVariant.labelSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          color: selected
                              ? colors.primary
                              : tokens.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            const SizedBox(height: 16),

            // 3. Interactive fl_chart Vital Trend Surface
            _VitalTrendChartCard(
              vitalType: _selectedVitalType,
              vitals: vitalsOfSelectedType,
              scanningMeter: _scanningMeter,
              onScanMeter: activeProfile == null
                  ? null
                  : () => _scanMeterPhoto(activeProfile),
              onLogManual: activeProfile == null
                  ? null
                  : () => _openLogVitalSheet(
                      context,
                      activeProfile,
                      initialType: _selectedVitalType,
                    ),
            ),

            const SizedBox(height: 20),

            // 4. Chronological Vital Readings List
            if (vitalsOfSelectedType.isEmpty)
              AppCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const HecwaIllustration(
                      artwork: HecwaArtwork.scan,
                      height: 144,
                    ),
                    const SizedBox(height: 14),
                    AppText(
                      'No ${VitalTrendEvaluator.specFor(_selectedVitalType).label} logs yet',
                      variant: AppTextVariant.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    const AppText(
                      'Tap Log or Scan Meter to save a baseline reading offline or online.',
                      variant: AppTextVariant.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else ...[
              AppText(
                '${VitalTrendEvaluator.specFor(_selectedVitalType).label} History',
                variant: AppTextVariant.titleLarge,
              ),
              const SizedBox(height: 12),
              ...vitalsOfSelectedType.map((v) {
                final dateStr = DateFormat('d MMM · h:mm a')
                    .format(DateTime.fromMillisecondsSinceEpoch(v.takenAt));
                final elevated = VitalTrendEvaluator.isElevated(v);
                final reading = v.type == 'bp' && v.secondaryValue != null
                    ? '${v.value.toInt()}/${v.secondaryValue!.toInt()}'
                    : v.value.toStringAsFixed(v.value % 1 == 0 ? 0 : 1);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    radius: 22,
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: elevated
                                ? tokens.cautionBackground
                                : tokens.primarySoftTint,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            v.type == 'bp'
                                ? LucideIcons.heartPulse
                                : LucideIcons.droplets,
                            size: 20,
                            color: elevated
                                ? tokens.cautionForeground
                                : colors.primary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppText(
                                '$dateStr · ${v.source}',
                                variant: AppTextVariant.labelSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 3),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Flexible(
                                    child: AppText(
                                      reading,
                                      variant: AppTextVariant.headlineSmall,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  AppText(
                                    v.unit,
                                    variant: AppTextVariant.bodyMedium,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                              if (v.note.isNotEmpty)
                                AppText(
                                  v.note,
                                  variant: AppTextVariant.bodyMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 88),
                          child: InlineStatusDot(
                            label: elevated ? 'Monitor' : 'Normal',
                            color: elevated
                                ? tokens.cautionForeground
                                : tokens.safeForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ] else ...[
            // Scans Tab: Keyword Search Bar + Chronological List + One-Tap Delete
            AppTextField(
              controller: _scanSearchCtrl,
              onChanged: (_) => setState(() {}),
              hintText: 'Search scans (sugar, CBC, Norvasc, clinic)...',
              prefixIcon: LucideIcons.search,
              suffixIcon: _scanSearchCtrl.text.isNotEmpty
                  ? AppIconButton(
                      compact: true,
                      tooltip: 'Clear search',
                      onPressed: () {
                        _scanSearchCtrl.clear();
                        setState(() {});
                      },
                      icon: LucideIcons.x,
                      iconSize: 18,
                    )
                  : null,
            ),
            const SizedBox(height: 16),

            if (filteredScans.isEmpty)
              AppCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const HecwaIllustration(
                      artwork: HecwaArtwork.scan,
                      height: 144,
                    ),
                    const SizedBox(height: 16),
                    AppText(
                      scans.isEmpty
                          ? 'Scanned prescriptions and lab reports appear here'
                          : 'No scans match "${_scanSearchCtrl.text.trim()}"',
                      variant: AppTextVariant.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    if (scans.isEmpty) ...[
                      const SizedBox(height: 14),
                      AppButton.primary(
                        onPressed: () => context.go('/scan'),
                        label: 'Scan Document',
                      ),
                    ],
                  ],
                ),
              )
            else
              ...filteredScans.map((scan) {
                final dateStr = DateFormat(
                  'd MMM yyyy',
                ).format(DateTime.fromMillisecondsSinceEpoch(scan.createdAt));
                final clinicName = (scan.extracted['clinicOrLabName'] ?? '')
                    .toString();
                final safetyLevel = (scan.safety['overallLevel'] ?? 'safe')
                    .toString();
                final safetyColor = safetyLevel == 'danger'
                    ? tokens.dangerForeground
                    : safetyLevel == 'caution'
                    ? tokens.cautionForeground
                    : tokens.safeForeground;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppCard(
                    radius: 22,
                    padding: const EdgeInsets.all(18),
                    onTap: () {
                      ref
                          .read(latestScanResultProvider.notifier)
                          .state = DocumentAnalysisResult.fromScanRecord(
                        scan,
                        language: settings.language.code,
                      );
                      context.push('/scan/result');
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: AppText(
                                '${scan.type.toUpperCase()} · $dateStr${clinicName.isNotEmpty ? ' · $clinicName' : ''}',
                                variant: AppTextVariant.labelSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                color: colors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            InlineStatusDot(
                              label: safetyLevel == 'danger'
                                  ? 'Alert'
                                  : safetyLevel == 'caution'
                                  ? 'Caution'
                                  : 'Safe',
                              color: safetyColor,
                            ),
                            const SizedBox(width: 6),
                            AppIconButton(
                              tooltip: 'Delete Scan',
                              compact: true,
                              onPressed: () => _confirmDeleteScan(scan),
                              icon: LucideIcons.trash2,
                              iconSize: 17,
                              color: tokens.textMuted,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        AppText(
                          scan.summaryLocalized.isNotEmpty
                              ? scan.summaryLocalized
                              : scan.summaryEn,
                          variant: AppTextVariant.bodyLarge,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],

        ],
      ),
    );
  }

  Future<void> _openLogVitalSheet(
    BuildContext context,
    FamilyProfile profile, {
    String initialType = 'sugar',
    double? initialValue,
    double? initialSecondary,
    String initialNote = '',
    String source = 'manual',
  }) async {
    var type = initialType;
    final valueCtrl = TextEditingController(
      text: initialValue != null
          ? initialValue.toStringAsFixed(initialValue % 1 == 0 ? 0 : 1)
          : '',
    );
    final secondaryCtrl = TextEditingController(
      text: initialSecondary != null ? initialSecondary.toInt().toString() : '',
    );
    final noteCtrl = TextEditingController(text: initialNote);

    await AppBottomSheet.show<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppBottomSheet(
          title: source == 'photo'
              ? 'Confirm Meter Reading'
              : 'Log Vital Reading',
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Vital Type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'sugar',
                      child: AppText('Blood Sugar (mg/dL)'),
                    ),
                    DropdownMenuItem(
                      value: 'bp',
                      child: AppText('Blood Pressure (mmHg)'),
                    ),
                    DropdownMenuItem(
                      value: 'hba1c',
                      child: AppText('HbA1c (%)'),
                    ),
                    DropdownMenuItem(
                      value: 'cholesterol',
                      child: AppText('Cholesterol (mg/dL)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => type = v);
                  },
                ),
                const SizedBox(height: 12),
                AppTextField(
                  controller: valueCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  labelText: type == 'bp' ? 'Systolic (Top)' : 'Value',
                ),
                if (type == 'bp') ...[
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: secondaryCtrl,
                    keyboardType: TextInputType.number,
                    labelText: 'Diastolic (Bottom)',
                  ),
                ],
                const SizedBox(height: 12),
                AppTextField(
                  controller: noteCtrl,
                  labelText: 'Note (e.g. Fasting morning)',
                ),
                const SizedBox(height: 20),
                AppButton.primary(
                  expand: true,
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
                      id: HecwaId.prefixed('vital'),
                      profileId: profile.id,
                      type: type,
                      value: val,
                      secondaryValue: type == 'bp'
                          ? double.tryParse(secondaryCtrl.text.trim())
                          : null,
                      unit: unit,
                      source: source,
                      note: noteCtrl.text.trim(),
                      takenAt: now,
                      updatedAt: now,
                    );
                    await ref.read(syncServiceProvider).saveVital(record);
                    ref.invalidate(activeProfileVitalsProvider);
                    ref.invalidate(unsyncedCountProvider);
                    if (mounted) setState(() => _selectedVitalType = type);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  label: 'Save Reading',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive borderless `fl_chart` vital trend surface with clinical danger band.
class _VitalTrendChartCard extends StatelessWidget {
  const _VitalTrendChartCard({
    required this.vitalType,
    required this.vitals,
    required this.scanningMeter,
    required this.onScanMeter,
    required this.onLogManual,
  });

  final String vitalType;
  final List<VitalRecord> vitals;
  final bool scanningMeter;
  final VoidCallback? onScanMeter;
  final VoidCallback? onLogManual;

  @override
  Widget build(BuildContext context) {
    final spec = VitalTrendEvaluator.specFor(vitalType);
    final insight = VitalTrendEvaluator.evaluate(vitals);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    final chronological = List<VitalRecord>.from(vitals)
      ..sort((a, b) => a.takenAt.compareTo(b.takenAt));

    final chartPoints = <VitalChartPoint>[
      for (final v in chronological)
        VitalChartPoint(
          xLabel: DateFormat(
            'd MMM',
          ).format(DateTime.fromMillisecondsSinceEpoch(v.takenAt)),
          primaryY: v.value,
          secondaryY: vitalType == 'bp' ? v.secondaryValue : null,
        ),
    ];

    // Compute calm Y-axis bounds that always show the clinical danger threshold cleanly.
    double minY = spec.dangerThreshold * 0.5;
    double maxY = spec.dangerThreshold * 1.2;
    if (chronological.isNotEmpty) {
      final allValues = <double>[
        ...chronological.map((v) => v.value),
        ...chronological
            .where((v) => v.secondaryValue != null)
            .map((v) => v.secondaryValue!),
        spec.dangerThreshold,
      ];
      final lowest = allValues.reduce((a, b) => a < b ? a : b);
      final highest = allValues.reduce((a, b) => a > b ? a : b);
      final pad = ((highest - lowest) * 0.25).clamp(
        vitalType == 'hba1c' ? 1.0 : 15.0,
        60.0,
      );
      minY = (lowest - pad).clamp(0.0, double.infinity);
      maxY = highest + pad;
    }

    final latestReadingStr = insight == null
        ? '--'
        : insight.latest.type == 'bp' && insight.latest.secondaryValue != null
        ? '${insight.latest.value.toInt()}/${insight.latest.secondaryValue!.toInt()}'
        : insight.latest.value.toStringAsFixed(
            insight.latest.value % 1 == 0 ? 0 : 1,
          );

    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppText(spec.label, variant: AppTextVariant.labelMedium),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      AppText(
                        latestReadingStr,
                        variant: AppTextVariant.displaySmall,
                      ),
                      const SizedBox(width: 6),
                      AppText(spec.unit, variant: AppTextVariant.bodyMedium),
                    ],
                  ),
                  if (insight != null) ...[
                    const SizedBox(height: 4),
                    AppText(
                      insight.deltaLabel,
                      variant: AppTextVariant.labelSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      color: insight.isElevated
                          ? tokens.cautionForeground
                          : tokens.safeForeground,
                      fontWeight: FontWeight.w700,
                    ),
                  ],
                ],
              ),
              BouncyTap(
                scale: 0.94,
                onTap: scanningMeter ? null : onScanMeter,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primarySoftTint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (scanningMeter)
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.primary,
                          ),
                        )
                      else
                        Icon(
                          LucideIcons.camera,
                          size: 15,
                          color: colors.primary,
                        ),
                      const SizedBox(width: 6),
                      AppText(
                        'Scan Meter',
                        variant: AppTextVariant.labelMedium,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          if (chronological.isNotEmpty)
            HecwaVitalLineChart(
              points: chartPoints,
              minY: minY,
              maxY: maxY,
              dangerThreshold: spec.dangerThreshold,
              unit: spec.unit,
              decimalY: vitalType == 'hba1c',
              height: 176,
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: AppText(
                      spec.referenceNote,
                      variant: AppTextVariant.bodyMedium,
                    ),
                  ),
                  if (onLogManual != null)
                    AppButton.text(
                      compact: true,
                      onPressed: onLogManual,
                      label: 'Add First',
                    ),
                ],
              ),
            ),

          if (insight != null) ...[
            const SizedBox(height: 12),
            AppText(
              insight.guidanceNote,
              variant: AppTextVariant.bodyMedium,
              color: insight.isElevated
                  ? tokens.cautionForeground
                  : tokens.textSecondary,
            ),
          ],
        ],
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
          child: AppText(
            label,
            variant: AppTextVariant.labelLarge,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            color: selected ? Colors.white : context.hecwaColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
