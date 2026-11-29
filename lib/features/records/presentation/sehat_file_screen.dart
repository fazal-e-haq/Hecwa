import 'dart:convert';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/image_compression_service.dart';
import '../../../core/services/tracker_and_vital_analytics.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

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
      final compressed = await ImageCompressionService.compressForScan(rawBytes);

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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not auto-read meter digits right now — enter the reading below to confirm.',
            ),
          ),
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to access camera or photo library.'),
          ),
        );
      }
    }
  }

  Future<void> _confirmDeleteScan(ScanRecord scan) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text('Delete Saved Scan?', style: ctx.textStyles.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'This permanently deletes this scan record and image from this device, Cloud Firestore, and Firebase Storage.',
              style: ctx.textStyles.bodyMedium,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: ctx.hecwaColors.dangerForeground,
              ),
              child: const Text('Delete Permanently'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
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
    final vitals = ref.watch(activeProfileVitalsProvider).valueOrNull ?? const [];
    final scans = ref.watch(activeProfileScansProvider).valueOrNull ?? const [];
    final filteredScans = _filterScans(scans);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    final vitalsOfSelectedType = vitals
        .where((v) => v.type == _selectedVitalType)
        .toList();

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
              onPressed: () => _openLogVitalSheet(
                context,
                activeProfile,
                initialType: _selectedVitalType,
              ),
              icon: const Icon(LucideIcons.plus, size: 17),
              label: const Text('Log'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 120),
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
                      onTap: () =>
                          setState(() => _selectedVitalType = item.$1),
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
                        child: Text(
                          item.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textStyles.labelSmall?.copyWith(
                            color: selected
                                ? colors.primary
                                : tokens.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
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
              HecwaSurface(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const HecwaAssetSlot(
                      assetPath: 'assets/illustrations/empty_records.png',
                      label: 'No Readings for This Vital Yet',
                      dimensionsHint: '400×300',
                      width: 200,
                      height: 136,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'No ${VitalTrendEvaluator.specFor(_selectedVitalType).label} logs yet',
                      style: context.textStyles.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tap Log or Scan Meter to save a baseline reading offline or online.',
                      textAlign: TextAlign.center,
                      style: context.textStyles.bodyMedium,
                    ),
                  ],
                ),
              )
            else ...[
              Text(
                '${VitalTrendEvaluator.specFor(_selectedVitalType).label} History',
                style: context.textStyles.titleLarge,
              ),
              const SizedBox(height: 12),
              ...vitalsOfSelectedType.map((v) {
                final dateStr = DateFormat('d MMM · h:mm a').format(
                  DateTime.fromMillisecondsSinceEpoch(v.takenAt),
                );
                final elevated = VitalTrendEvaluator.isElevated(v);
                final reading = v.type == 'bp' && v.secondaryValue != null
                    ? '${v.value.toInt()}/${v.secondaryValue!.toInt()}'
                    : v.value.toStringAsFixed(v.value % 1 == 0 ? 0 : 1);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: HecwaSurface(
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
                              Text(
                                '$dateStr · ${v.source}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textStyles.labelSmall,
                              ),
                              const SizedBox(height: 3),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        reading,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.textStyles.headlineSmall,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      v.unit,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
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
            TextField(
              controller: _scanSearchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search scans (sugar, CBC, Norvasc, clinic)...',
                prefixIcon: Icon(
                  LucideIcons.search,
                  size: 19,
                  color: tokens.textMuted,
                ),
                suffixIcon: _scanSearchCtrl.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _scanSearchCtrl.clear();
                          setState(() {});
                        },
                        icon: const Icon(LucideIcons.x, size: 18),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 16),

            if (filteredScans.isEmpty)
              HecwaSurface(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const HecwaAssetSlot(
                      assetPath: 'assets/illustrations/empty_records.png',
                      label: 'No Matching Scans',
                      dimensionsHint: '400×300',
                      width: 210,
                      height: 144,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      scans.isEmpty
                          ? 'Scanned parchis & lab reports appear here'
                          : 'No scans match "${_scanSearchCtrl.text.trim()}"',
                      textAlign: TextAlign.center,
                      style: context.textStyles.titleMedium,
                    ),
                    if (scans.isEmpty) ...[
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: () => context.go('/scan'),
                        child: const Text('Scan Document'),
                      ),
                    ],
                  ],
                ),
              )
            else
              ...filteredScans.map((scan) {
                final dateStr = DateFormat('d MMM yyyy').format(
                  DateTime.fromMillisecondsSinceEpoch(scan.createdAt),
                );
                final clinicName =
                    (scan.extracted['clinicOrLabName'] ?? '').toString();
                final safetyLevel =
                    (scan.safety['overallLevel'] ?? 'safe').toString();
                final safetyColor = safetyLevel == 'danger'
                    ? tokens.dangerForeground
                    : safetyLevel == 'caution'
                    ? tokens.cautionForeground
                    : tokens.safeForeground;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: HecwaSurface(
                    radius: 22,
                    padding: const EdgeInsets.all(18),
                    onTap: () {
                      ref.read(latestScanResultProvider.notifier).state =
                          DocumentAnalysisResult.fromScanRecord(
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
                              child: Text(
                                '${scan.type.toUpperCase()} · $dateStr${clinicName.isNotEmpty ? ' · $clinicName' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textStyles.labelSmall?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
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
                            IconButton(
                              tooltip: 'Delete Scan',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _confirmDeleteScan(scan),
                              icon: Icon(
                                LucideIcons.trash2,
                                size: 17,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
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
      text: initialSecondary != null
          ? initialSecondary.toInt().toString()
          : '',
    );
    final noteCtrl = TextEditingController(text: initialNote);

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
                Text(
                  source == 'photo'
                      ? 'Confirm Meter Reading'
                      : 'Log Vital Reading',
                  style: ctx.textStyles.headlineSmall,
                ),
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

    final primarySpots = <FlSpot>[];
    final secondarySpots = <FlSpot>[];
    for (var i = 0; i < chronological.length; i++) {
      primarySpots.add(FlSpot(i.toDouble(), chronological[i].value));
      if (vitalType == 'bp' && chronological[i].secondaryValue != null) {
        secondarySpots.add(
          FlSpot(i.toDouble(), chronological[i].secondaryValue!),
        );
      }
    }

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

    return HecwaSurface(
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
                  Text(spec.label, style: context.textStyles.labelMedium),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        latestReadingStr,
                        style: context.textStyles.displaySmall,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        spec.unit,
                        style: context.textStyles.bodyMedium,
                      ),
                    ],
                  ),
                  if (insight != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      insight.deltaLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.labelSmall?.copyWith(
                        color: insight.isElevated
                            ? tokens.cautionForeground
                            : tokens.safeForeground,
                        fontWeight: FontWeight.w700,
                      ),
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
                      Text(
                        'Scan Meter',
                        style: context.textStyles.labelMedium?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          if (chronological.isNotEmpty)
            SizedBox(
              height: 176,
              child: LineChart(
                LineChartData(
                  minX: chronological.length == 1 ? -0.5 : 0,
                  maxX: chronological.length == 1
                      ? 0.5
                      : (chronological.length - 1).toDouble(),
                  minY: minY,
                  maxY: maxY,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: tokens.dividerSubtle,
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  extraLinesData: ExtraLinesData(
                    horizontalLines: [
                      HorizontalLine(
                        y: spec.dangerThreshold,
                        color: tokens.dangerForeground.withValues(alpha: 0.55),
                        strokeWidth: 1.4,
                        dashArray: const [6, 4],
                        label: HorizontalLineLabel(
                          show: true,
                          alignment: Alignment.topRight,
                          style: context.textStyles.labelSmall?.copyWith(
                            color: tokens.dangerForeground,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                          labelResolver: (_) =>
                              'Alert ${spec.dangerThreshold % 1 == 0 ? spec.dangerThreshold.toInt() : spec.dangerThreshold}',
                        ),
                      ),
                    ],
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 38,
                        getTitlesWidget: (val, _) => Text(
                          vitalType == 'hba1c'
                              ? val.toStringAsFixed(1)
                              : val.toInt().toString(),
                          style: context.textStyles.labelSmall?.copyWith(
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        interval: 1,
                        reservedSize: 24,
                        getTitlesWidget: (val, _) {
                          final idx = val.round();
                          if (val != idx.toDouble() ||
                              idx < 0 ||
                              idx >= chronological.length) {
                            return const SizedBox.shrink();
                          }
                          final dt = DateTime.fromMillisecondsSinceEpoch(
                            chronological[idx].takenAt,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              DateFormat('d MMM').format(dt),
                              style: context.textStyles.labelSmall?.copyWith(
                                fontSize: 10,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      tooltipBorderRadius: BorderRadius.circular(12),
                      getTooltipColor: (_) => tokens.textPrimary,
                      getTooltipItems: (spots) => spots.map((s) {
                        final formatted = vitalType == 'hba1c'
                            ? s.y.toStringAsFixed(1)
                            : s.y.toInt().toString();
                        return LineTooltipItem(
                          '$formatted ${spec.unit}',
                          const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: primarySpots,
                      isCurved: chronological.length > 2,
                      color: colors.primary,
                      barWidth: 3,
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
                          radius: 4.5,
                          color: Colors.white,
                          strokeWidth: 2.5,
                          strokeColor: spot.y >= spec.dangerThreshold
                              ? tokens.dangerForeground
                              : colors.primary,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            colors.primary.withValues(alpha: 0.16),
                            colors.primary.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                    if (secondarySpots.isNotEmpty)
                      LineChartBarData(
                        spots: secondarySpots,
                        isCurved: secondarySpots.length > 2,
                        color: tokens.primaryGradientEnd.withValues(alpha: 0.7),
                        barWidth: 2.2,
                        dashArray: const [4, 4],
                        dotData: const FlDotData(show: true),
                      ),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      spec.referenceNote,
                      style: context.textStyles.bodyMedium,
                    ),
                  ),
                  if (onLogManual != null)
                    TextButton(
                      onPressed: onLogManual,
                      child: const Text('Add First'),
                    ),
                ],
              ),
            ),

          if (insight != null) ...[
            const SizedBox(height: 12),
            Text(
              insight.guidanceNote,
              style: context.textStyles.bodyMedium?.copyWith(
                color: insight.isElevated
                    ? tokens.cautionForeground
                    : tokens.textSecondary,
              ),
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
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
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
