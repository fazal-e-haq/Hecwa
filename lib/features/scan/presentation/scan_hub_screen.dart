import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/image_compression_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_illustration.dart';

enum _ScanDocumentMode {
  auto('auto', 'Auto', LucideIcons.scanLine),
  prescription('prescription', 'Prescription', LucideIcons.fileText),
  lab('lab', 'Lab Report', LucideIcons.flaskConical);

  const _ScanDocumentMode(this.hint, this.label, this.icon);
  final String hint;
  final String label;
  final IconData icon;
}

enum ReportCaptureSource { camera, gallery, file }

/// Open the existing scanner in report-only mode; cancellation returns null.
Future<DocumentAnalysisResult?> openReportCapture(
  BuildContext context, {
  ReportCaptureSource? source,
}) => Navigator.of(context, rootNavigator: true).push<DocumentAnalysisResult>(
  MaterialPageRoute<DocumentAnalysisResult>(
    builder: (_) => ScanHubScreen(reportOnly: true, initialSource: source),
  ),
);

/// Clean, distraction-free scanner hub for prescriptions and lab reports.
class ScanHubScreen extends ConsumerStatefulWidget {
  const ScanHubScreen({super.key, this.reportOnly = false, this.initialSource});

  final bool reportOnly;
  final ReportCaptureSource? initialSource;

  @override
  ConsumerState<ScanHubScreen> createState() => _ScanHubScreenState();
}

class _ScanHubScreenState extends ConsumerState<ScanHubScreen> {
  static const _maxReportBytes = 12 * 1024 * 1024;
  final ImagePicker _picker = ImagePicker();

  _ScanDocumentMode _selectedMode = _ScanDocumentMode.auto;
  bool _isAnalyzing = false;
  bool _isPicking = false;
  int _stageIndex = 0;
  String? _compressionInfo;
  String? _errorMessage;
  String? _failedSampleAsset;
  Timer? _stageTimer;

  static const _generalAgentStages = [
    'Optimizing image for fast upload...',
    'Reading handwriting & values with AI...',
    'Checking family profile & active medicines...',
    'Auditing duplicate salts, allergies & interactions...',
    'Updating your personalized food guide...',
  ];

  List<String> get _agentStages => widget.reportOnly
      ? const [
          'Preparing your document…',
          'Extracting and summarizing your report…',
        ]
      : _generalAgentStages;

  @override
  void initState() {
    super.initState();
    final initialSource = widget.initialSource;
    if (initialSource != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_launchSource(initialSource));
      });
    }
  }

  Future<void> _launchSource(ReportCaptureSource source) => switch (source) {
    ReportCaptureSource.camera => _pickImage(
      kIsWeb ? ImageSource.gallery : ImageSource.camera,
    ),
    ReportCaptureSource.gallery => _pickImage(ImageSource.gallery),
    ReportCaptureSource.file => _pickFile(),
  };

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
    required String documentHint,
    String? assetPath,
    FamilyProfile? selectedProfile,
  }) async {
    final isOnline = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
    if (!isOnline) {
      setState(() {
        _failedSampleAsset = assetPath;
        _errorMessage = assetPath == null
            ? 'Connect to the internet to scan a report.'
            : 'You are offline — run the local safety audit on this sample instead.';
      });
      return;
    }

    final profile = selectedProfile ?? await _ensureActiveProfile();
    if (!mounted || profile == null) return;
    final languageCode = widget.reportOnly
        ? ref.read(assistantLanguageProvider).code
        : ref.read(appSettingsProvider).language.code;

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
      _failedSampleAsset = null;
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
      final result = await ref
          .read(cloudAgentServiceProvider)
          .analyzeDocument(
            bytes: payloadBytes,
            mimeType: mimeType,
            profile: profile,
            languageCode: languageCode,
            documentHint: documentHint,
            imageAssetPath: assetPath,
            saveRelatedRecords: !widget.reportOnly,
          );

      if (!mounted) return;

      ref.read(latestScanResultProvider.notifier).state = result;
      ref.invalidate(activeProfileScansProvider);
      if (!widget.reportOnly) {
        ref.invalidate(activeProfileVitalsProvider);
        ref.invalidate(familyProfilesProvider);
      }
      ref.invalidate(unsyncedCountProvider);

      if (mounted) {
        if (widget.reportOnly) {
          Navigator.of(context).pop(result);
        } else {
          context.push('/scan/result');
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _failedSampleAsset = assetPath;
          _errorMessage = 'Could not reach Cloud AI right now. Check your connection and try again.';
        });
      }
    } finally {
      _stageTimer?.cancel();
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

  Future<void> _runOfflineDemoAudit(String assetPath) async {
    final profile = await _ensureActiveProfile();
    if (profile == null) return;
    final lang = ref.read(appSettingsProvider).language.code;
    final result = await ref
        .read(cloudAgentServiceProvider)
        .runOfflineDemoSampleAudit(
          assetPath: assetPath,
          profile: profile,
          languageCode: lang,
        );
    ref.read(latestScanResultProvider.notifier).state = result;
    ref.invalidate(activeProfileScansProvider);
    ref.invalidate(activeProfileVitalsProvider);
    ref.invalidate(familyProfilesProvider);
    ref.invalidate(unsyncedCountProvider);
    if (mounted) context.push('/scan/result');
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_isPicking || _isAnalyzing) return;
    final selectedProfile = ref.read(activeProfileProvider);
    setState(() => _isPicking = true);
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        imageQuality: 85,
      );
      if (!mounted || picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      await _runScanPipeline(
        rawBytes: bytes,
        mimeType: 'image/jpeg',
        documentHint: _selectedMode.hint,
        selectedProfile: selectedProfile,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'Unable to access camera or gallery.');
      }
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  Future<void> _pickFile() async {
    if (_isPicking || _isAnalyzing) return;
    final selectedProfile = ref.read(activeProfileProvider);
    setState(() => _isPicking = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (!mounted || file == null) return;
      final length = await file.length();
      if (!mounted) return;
      if (widget.reportOnly &&
          (length == 0 || (length != null && length > _maxReportBytes))) {
        setState(
          () => _errorMessage = 'Choose a non-empty image or PDF up to 12 MB.',
        );
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (widget.reportOnly &&
          (bytes.isEmpty || bytes.length > _maxReportBytes)) {
        setState(
          () => _errorMessage = 'Choose a non-empty image or PDF up to 12 MB.',
        );
        return;
      }
      final isPdf = (file.extension ?? '').toLowerCase() == 'pdf';
      await _runScanPipeline(
        rawBytes: bytes,
        mimeType: isPdf
            ? 'application/pdf'
            : (file.extension?.toLowerCase() == 'png'
                  ? 'image/png'
                  : 'image/jpeg'),
        documentHint: _selectedMode.hint,
        selectedProfile: selectedProfile,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'Unable to read selected file.');
      }
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  Future<void> _runSampleAsset(String assetPath, String hint) async {
    final data = await rootBundle.load(assetPath);
    await _runScanPipeline(
      rawBytes: data.buffer.asUint8List(),
      mimeType: 'image/jpeg',
      documentHint: hint,
      assetPath: assetPath,
    );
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
    final latestResult = ref.watch(latestScanResultProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final firstName = activeProfile?.name.trim().split(RegExp(r'\s+')).first;

    final busy = _isAnalyzing || _isPicking;
    return HecwaResponsiveLayout(
      title: widget.reportOnly ? 'Add Report' : l10n.t('scan_report'),
      showBackButton: true,
      onBack: () {
        if (widget.reportOnly) {
          Navigator.of(context).pop();
        } else if (context.canPop()) {
          context.pop();
        } else {
          context.go('/home');
        }
      },
      selectedNavIndex: null,
      showNavigation: !widget.reportOnly,
      showAiFab: !widget.reportOnly,
      scrollable: true,
      actions: [
        if (!widget.reportOnly && latestResult != null)
          AppButton.text(
            onPressed: () => context.push('/scan/result'),
            icon: LucideIcons.history,
            label: 'Last Result',
            compact: true,
          ),
      ],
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
                    height: 152,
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
                    firstName == null || firstName.isEmpty
                        ? 'Place flat in bright light. Unclear handwriting is flagged before saving.'
                        : 'Checks $firstName\'s medicines and allergies automatically. Unclear handwriting is flagged.',
                    variant: AppTextVariant.bodyMedium,
                    textAlign: twoColumn ? TextAlign.start : TextAlign.center,
                    color: tokens.textSecondary,
                  ),
                  const SizedBox(height: 18),
                  _DocumentModeSelector(
                    selected: _selectedMode,
                    disabled: busy,
                    onSelected: (mode) => setState(() => _selectedMode = mode),
                  ),
                  const SizedBox(height: 16),
                  BouncyTap(
                    enabled: !busy,
                    child: AppButton.primary(
                      expand: true,
                      onPressed: busy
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
                            onPressed: busy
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
                          onPressed: busy ? null : _pickFile,
                          icon: LucideIcons.fileText,
                          label: 'PDF / File',
                        ),
                      ),
                    ],
                  ),
                ],
              );

              final samplesSection = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppText(
                    'Try Sample Documents',
                    variant: AppTextVariant.titleMedium,
                    fontWeight: FontWeight.w700,
                  ),
                  const SizedBox(height: 10),
                  AppCard(
                    radius: 22,
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _CleanSampleListRow(
                          assetPath: 'assets/demo_samples/sample_parchi_1.jpg',
                          title: 'Al-Shifa Handwritten Parchi',
                          subtitle:
                              'Duplicate salt check, allergy warning & savings',
                          disabled: busy,
                          onTap: () => _runSampleAsset(
                            'assets/demo_samples/sample_parchi_1.jpg',
                            'prescription',
                          ),
                        ),
                        const AppDivider(indent: 82, endIndent: 16),
                        _CleanSampleListRow(
                          assetPath:
                              'assets/demo_samples/sample_lab_report_1.jpg',
                          title: 'Chughtai Diagnostic Lab',
                          subtitle: 'Sugar, HbA1c, CBC & cholesterol explained',
                          disabled: busy,
                          onTap: () => _runSampleAsset(
                            'assets/demo_samples/sample_lab_report_1.jpg',
                            'lab',
                          ),
                        ),
                      ],
                    ),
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
                                  _failedSampleAsset = null;
                                }),
                                icon: LucideIcons.x,
                                iconSize: 16,
                                color: tokens.dangerForeground,
                              ),
                            ],
                          ),
                          if (_failedSampleAsset != null) ...[
                            const SizedBox(height: 10),
                            AppButton.outlined(
                              onPressed: () =>
                                  _runOfflineDemoAudit(_failedSampleAsset!),
                              icon: LucideIcons.shieldCheck,
                              foregroundColor: colors.primary,
                              label: 'Run Local Offline Safety Audit',
                              compact: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (widget.reportOnly)
                    captureStage
                  else if (twoColumn)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 6, child: captureStage),
                        const SizedBox(width: 28),
                        Expanded(
                          flex: 5,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: samplesSection,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    captureStage,
                    const SizedBox(height: 28),
                    samplesSection,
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

class _DocumentModeSelector extends StatelessWidget {
  const _DocumentModeSelector({
    required this.selected,
    required this.disabled,
    required this.onSelected,
  });

  final _ScanDocumentMode selected;
  final bool disabled;
  final ValueChanged<_ScanDocumentMode> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.slotBackground,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: _ScanDocumentMode.values.map((mode) {
          final active = mode == selected;
          return Expanded(
            child: BouncyTap(
              scale: 0.96,
              enabled: !disabled,
              onTap: disabled ? null : () => onSelected(mode),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                decoration: BoxDecoration(
                  color: active ? tokens.surfaceElevated : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: tokens.shadowAmbient,
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      mode.icon,
                      size: 14,
                      color: active ? colors.primary : tokens.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: AppText(
                        mode.label,
                        variant: AppTextVariant.labelMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        color: active ? colors.primary : tokens.textSecondary,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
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

class _CleanSampleListRow extends StatelessWidget {
  const _CleanSampleListRow({
    required this.assetPath,
    required this.title,
    required this.subtitle,
    required this.disabled,
    required this.onTap,
  });

  final String assetPath;
  final String title;
  final String subtitle;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    return AppListTile(
      onTap: disabled ? null : onTap,
      showChevron: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          assetPath,
          width: 52,
          height: 62,
          cacheWidth: 160,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            width: 52,
            height: 62,
            color: tokens.slotBackground,
            child: Icon(
              LucideIcons.fileText,
              size: 20,
              color: context.colors.primary,
            ),
          ),
        ),
      ),
      title: title,
      subtitle: subtitle,
    );
  }
}
