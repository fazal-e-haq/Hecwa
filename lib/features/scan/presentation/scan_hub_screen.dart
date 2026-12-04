import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/image_compression_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_illustration.dart';

import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/services/voice_service.dart';
import 'report_feedback.dart';

/// Clean, distraction-free scanner hub for prescriptions and lab reports.
class ScanHubScreen extends ConsumerStatefulWidget {
  const ScanHubScreen({super.key});

  @override
  ConsumerState<ScanHubScreen> createState() => _ScanHubScreenState();
}

class _ScanHubScreenState extends ConsumerState<ScanHubScreen> {
  final ImagePicker _picker = ImagePicker();

  DocumentAnalysisResult? _freshReport;
  int _visibleReports = 10;
  bool _isAnalyzing = false;
  int _stageIndex = 0;
  String? _compressionInfo;
  String? _errorMessage;
  Timer? _stageTimer;

  static const _agentStages = [
    'Optimizing image for fast upload...',
    'Reading handwriting & values with AI...',
    'Checking family profile & active medicines...',
    'Auditing duplicate salts, allergies & interactions...',
    'Updating your personalized food guide...',
  ];

  void _startStageTicker() {
    _stageTimer?.cancel();
    _stageIndex = 0;
    _stageTimer = Timer.periodic(const Duration(milliseconds: 1700), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_stageIndex < _agentStages.length - 1) {
        setState(() => _stageIndex++);
      }
    });
  }

  Future<FamilyProfile?> _ensureActiveProfile() async {
    var profile = ref.read(activeProfileProvider);
    if (profile != null) return profile;
    await ref.read(familyProfilesProvider.future);
    if (!mounted) return null;
    profile = ref.read(activeProfileProvider);
    if (profile == null) {
      setState(
        () => _errorMessage = 'Add a family profile before scanning a report.',
      );
    }
    return profile;
  }

  Future<void> _runScanPipeline({
    required Uint8List rawBytes,
    required String mimeType,
  }) async {
    if (!mounted || _isAnalyzing) return;
    final isOnline = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
    if (!isOnline) {
      setState(() {
        _errorMessage = 'Connect to the internet to scan a report.';
      });
      return;
    }

    final profile = await _ensureActiveProfile();
    if (!mounted || profile == null || _isAnalyzing) return;

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
      _compressionInfo = null;
    });
    _startStageTicker();

    try {
      Uint8List payloadBytes = rawBytes;
      if (mimeType.startsWith('image/')) {
        final compressed = await ImageCompressionService.compressForScan(
          rawBytes,
        );
        payloadBytes = compressed.bytes;
        if (mounted) {
          setState(() {
            _compressionInfo =
                'Optimized ${compressed.originalKb} KB → ${compressed.compressedKb} KB';
          });
        }
      }

      if (!mounted) return;
      final languageCode = ref.read(assistantLanguageProvider).code;
      final result = await ref
          .read(cloudAgentServiceProvider)
          .analyzeDocument(
            bytes: payloadBytes,
            mimeType: mimeType,
            profile: profile,
            languageCode: languageCode,
            documentHint: 'auto',
          );

      if (!mounted || ref.read(activeProfileProvider)?.id != profile.id) return;
      _freshReport = result;
      ref.read(latestScanResultProvider.notifier).state = result;
      ref.invalidate(activeProfileScansProvider);
      ref.invalidate(activeProfileVitalsProvider);
      ref.invalidate(familyProfilesProvider);
      ref.invalidate(unsyncedCountProvider);

      if (mounted) {
        context.push('/scan/result');
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not reach Cloud AI right now. Check your connection and try again.';
        });
      }
    } finally {
      _stageTimer?.cancel();
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      await _runScanPipeline(rawBytes: bytes, mimeType: 'image/jpeg');
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'Unable to access camera or gallery.');
      }
    }
  }

  Future<void> _pickFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final isPdf = (file.extension ?? '').toLowerCase() == 'pdf';
      await _runScanPipeline(
        rawBytes: bytes,
        mimeType: isPdf
            ? 'application/pdf'
            : (file.extension?.toLowerCase() == 'png'
                  ? 'image/png'
                  : 'image/jpeg'),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'Unable to read selected file.');
      }
    }
  }

  @override
  void dispose() {
    _stageTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final history = ref.watch(activeProfileScansProvider);
    ref.listen(activeProfileProvider.select((p) => p?.id), (previous, next) {
      if (previous != next) {
        _visibleReports = 10;
        _freshReport = null;
        if (ref
                .read(voiceServiceProvider)
                .activeId
                ?.startsWith('scan_summary_') ==
            true) {
          unawaited(ref.read(voiceServiceProvider.notifier).stop());
        }
      }
    });
    final tokens = context.hecwaColors;
    final firstName = activeProfile?.name.trim().split(RegExp(r'\s+')).first;

    return HecwaResponsiveLayout(
      title: l10n.t('scan_report'),
      showBackButton: true,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/home');
        }
      },
      selectedNavIndex: null,
      scrollable: true,
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: HecwaBreakpoints.contentMaxWidth(context),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final twoColumn = constraints.maxWidth >= 760;

              final captureStage = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const HecwaIllustration(
                    artwork: HecwaArtwork.scan,
                    height: 108,
                  ),
                  const SizedBox(height: 16),
                  AppText(
                    firstName == null || firstName.isEmpty
                        ? 'Scan a prescription or lab report'
                        : 'Scan for $firstName',
                    variant: AppTextVariant.headlineSmall,
                    textAlign: twoColumn ? TextAlign.start : TextAlign.center,
                    fontWeight: FontWeight.w700,
                  ),
                  const SizedBox(height: 6),
                  AppText(
                    'Keep the full page in view and use good lighting.',
                    variant: AppTextVariant.bodyMedium,
                    textAlign: twoColumn ? TextAlign.start : TextAlign.center,
                    color: tokens.textSecondary,
                  ),
                  const SizedBox(height: 18),
                  BouncyTap(
                    enabled: !_isAnalyzing,
                    child: AppButton.primary(
                      expand: true,
                      onPressed: _isAnalyzing
                          ? null
                          : () => _pickImage(
                              kIsWeb ? ImageSource.gallery : ImageSource.camera,
                            ),
                      icon: kIsWeb ? LucideIcons.upload : LucideIcons.camera,
                      label: kIsWeb
                          ? 'Upload Prescription or Lab'
                          : 'Scan with Camera',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (!kIsWeb) ...[
                        Expanded(
                          child: AppButton.outlined(
                            onPressed: _isAnalyzing
                                ? null
                                : () => _pickImage(ImageSource.gallery),
                            icon: LucideIcons.image,
                            label: 'Gallery',
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: AppButton.outlined(
                          onPressed: _isAnalyzing ? null : _pickFile,
                          icon: LucideIcons.fileText,
                          label: 'PDF / File',
                        ),
                      ),
                    ],
                  ),
                ],
              );

              final reports = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppText('Reports', variant: AppTextVariant.titleLarge),
                  const SizedBox(height: 12),
                  history.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (_, _) => TextButton(
                      onPressed: () =>
                          ref.invalidate(activeProfileScansProvider),
                      child: const Text('Retry loading reports'),
                    ),
                    data: (items) {
                      final records =
                          items
                              .where(
                                (s) =>
                                    s.profileId == activeProfile?.id &&
                                    !s.imageUrl.startsWith(
                                      'assets/demo_samples/',
                                    ),
                              )
                              .toList()
                            ..sort(
                              (a, b) => b.createdAt.compareTo(a.createdAt),
                            );
                      if (records.isEmpty) {
                        return const AppText('No scanned reports yet.');
                      }
                      return Column(
                        children: [
                          for (final record in records.take(_visibleReports))
                            _ReportTile(
                              report: record.id == _freshReport?.scanId
                                  ? _freshReport!
                                  : DocumentAnalysisResult.fromScanRecord(
                                      record,
                                    ),
                              createdAt: record.createdAt,
                              latest: record == records.first,
                              canOpen: !_isAnalyzing,
                            ),
                          if (records.length > _visibleReports)
                            TextButton(
                              onPressed: () =>
                                  setState(() => _visibleReports += 10),
                              child: const Text('Show more'),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isAnalyzing) ...[
                    _AnalyzingStatusCard(
                      stageIndex: _stageIndex,
                      totalStages: _agentStages.length,
                      stageLabel: _agentStages[_stageIndex],
                      compressionInfo: _compressionInfo,
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_errorMessage != null) ...[
                    AppCard(
                      color: tokens.dangerBackground,
                      radius: 20,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(
                                  LucideIcons.circleAlert,
                                  size: 18,
                                  color: tokens.dangerForeground,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: AppText(
                                  _errorMessage!,
                                  variant: AppTextVariant.bodyMedium,
                                  color: tokens.dangerForeground,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              AppIconButton(
                                compact: true,
                                tooltip: 'Dismiss',
                                onPressed: () => setState(() {
                                  _errorMessage = null;
                                }),
                                icon: LucideIcons.x,
                                iconSize: 16,
                                color: tokens.dangerForeground,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (twoColumn)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 6, child: captureStage),
                        const SizedBox(width: 28),
                        Expanded(
                          flex: 5,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: reports,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    captureStage,
                    const SizedBox(height: 28),
                    reports,
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AnalyzingStatusCard extends StatelessWidget {
  const _AnalyzingStatusCard({
    required this.stageIndex,
    required this.totalStages,
    required this.stageLabel,
    this.compressionInfo,
  });

  final int stageIndex;
  final int totalStages;
  final String stageLabel;
  final String? compressionInfo;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;

    return AppCard(
      color: tokens.primarySoftTint,
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppText(
                  'Analyzing Document',
                  variant: AppTextVariant.titleMedium,
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.surfaceElevated.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: AppText(
                  '${stageIndex + 1}/$totalStages',
                  variant: AppTextVariant.labelSmall,
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AppText(
            stageLabel,
            variant: AppTextVariant.bodyMedium,
            color: tokens.textPrimary,
            fontWeight: FontWeight.w500,
          ),
          if (compressionInfo != null) ...[
            const SizedBox(height: 4),
            AppText(
              compressionInfo!,
              variant: AppTextVariant.labelSmall,
              color: colors.primary,
            ),
          ],
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: (stageIndex + 1) / totalStages,
            minHeight: 5,
            color: colors.primary,
            backgroundColor: tokens.surfaceElevated.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(999),
          ),
        ],
      ),
    );
  }
}

class _ReportTile extends ConsumerWidget {
  const _ReportTile({
    required this.report,
    required this.createdAt,
    required this.latest,
    required this.canOpen,
  });

  final DocumentAnalysisResult report;
  final int createdAt;
  final bool latest;
  final bool canOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ReportStatus.of(report);
    final color = status.foreground(context.hecwaColors);
    final title = switch (report.documentType) {
      'lab' || 'lab_report' => 'Lab report',
      'prescription' => 'Prescription',
      _ => 'Report',
    };
    final date = DateFormat(
      'd MMM yyyy · h:mm a',
      'en_US',
    ).format(DateTime.fromMillisecondsSinceEpoch(createdAt));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: status.background(context.hecwaColors),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: canOpen
              ? () {
                  ref.read(latestScanResultProvider.notifier).state = report;
                  context.push('/scan/result');
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: AppText(
                        [
                          title,
                          if (report.clinicOrLabName.trim().isNotEmpty)
                            report.clinicOrLabName,
                        ].join(' · '),
                        variant: AppTextVariant.titleMedium,
                      ),
                    ),
                    Icon(LucideIcons.chevronRight, color: color, size: 20),
                  ],
                ),
                const SizedBox(height: 4),
                AppText(
                  latest ? 'Latest · $date' : date,
                  variant: AppTextVariant.bodySmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(status.icon, size: 16, color: color),
                        const SizedBox(width: 6),
                        Flexible(
                          child: AppText(
                            status.label,
                            variant: AppTextVariant.labelLarge,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                    ReportListenChip(report: report),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
