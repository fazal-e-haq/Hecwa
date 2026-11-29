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
import '../../../core/database/local_db_repository.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/image_compression_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 3 — Focused, Serene Document Scanner + Bottom-Sheet PK Same-Salt Search.
/// Zero nested cards, zero chip walls, clean Illustration Required slot.
class ScanHubScreen extends ConsumerStatefulWidget {
  const ScanHubScreen({super.key});

  @override
  ConsumerState<ScanHubScreen> createState() => _ScanHubScreenState();
}

class _ScanHubScreenState extends ConsumerState<ScanHubScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  List<MedicineCatalogItem> _searchResults = const [];
  int _catalogCount = 0;
  bool _isAnalyzing = false;
  int _stageIndex = 0;
  String? _compressionInfo;
  String? _errorMessage;
  String? _failedSampleAsset;
  Timer? _stageTimer;

  static const _agentStages = [
    'Compressing document for 3G/4G networks...',
    'Extracting handwriting via Vertex AI Gemini 3.8 Flash...',
    'Loading family profile & active medication history...',
    'Auditing duplicate salts, allergies & drug interactions...',
    'Matching verified Pakistani same-salt PKR prices...',
  ];

  @override
  void initState() {
    super.initState();
    _loadCount();
  }

  Future<void> _loadCount() async {
    final count = await ref.read(localDbProvider).getMedicineCount();
    if (mounted) setState(() => _catalogCount = count);
  }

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
    await ref.read(familyProfilesProvider.notifier).seedDemoHousehold();
    return ref.read(activeProfileProvider);
  }

  Future<void> _runScanPipeline({
    required Uint8List rawBytes,
    required String mimeType,
    required String documentHint,
    String? assetPath,
  }) async {
    final isOnline = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
    if (!isOnline) {
      setState(() {
        _failedSampleAsset = assetPath;
        _errorMessage =
            'You are currently offline. You can search all $_catalogCount Pakistani medicines below${assetPath != null ? ', or run our local Offline Safety Audit on this sample' : ''}.';
      });
      return;
    }

    final profile = await _ensureActiveProfile();
    if (profile == null) return;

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

      final languageCode = ref.read(appSettingsProvider).language.code;
      final result = await ref
          .read(cloudAgentServiceProvider)
          .analyzeDocument(
            bytes: payloadBytes,
            mimeType: mimeType,
            profile: profile,
            languageCode: languageCode,
            documentHint: documentHint,
            imageAssetPath: assetPath,
          );

      ref.read(latestScanResultProvider.notifier).state = result;
      ref.invalidate(activeProfileScansProvider);

      if (mounted) {
        context.push('/scan/result');
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _failedSampleAsset = assetPath;
          _errorMessage =
              'Could not reach Cloud Vertex AI right now (check GCP Billing / Vertex AI API on hecwa-ai).';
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
    if (mounted) context.push('/scan/result');
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 92,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      await _runScanPipeline(
        rawBytes: bytes,
        mimeType: 'image/jpeg',
        documentHint: 'auto',
      );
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
        mimeType: isPdf ? 'application/pdf' : 'image/jpeg',
        documentHint: isPdf ? 'lab' : 'auto',
      );
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'Unable to read selected file.');
      }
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

  Future<void> _onSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _searchResults = const []);
      return;
    }
    final list = await ref.read(localDbProvider).searchMedicines(query);
    if (mounted) setState(() => _searchResults = list.take(6).toList());
  }

  Future<void> _showSameSaltSheet(MedicineCatalogItem med) async {
    final alts = await ref
        .read(localDbProvider)
        .findSameSaltAlternatives(salt: med.salt, strength: med.strength);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final tokens = ctx.hecwaColors;
        final colors = ctx.colors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetHandle(),
              Text(
                '${med.brand} ${med.strength}',
                style: ctx.textStyles.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Active salt: ${med.salt} · ${med.form}',
                style: ctx.textStyles.bodyMedium,
              ),
              const SizedBox(height: 18),
              ...alts.map((alt) {
                final diff = med.officialPricePkr - alt.officialPricePkr;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${alt.brand} ${alt.strength}',
                              style: ctx.textStyles.titleMedium,
                            ),
                            Text(
                              '${alt.manufacturer} · ${alt.packSize}',
                              style: ctx.textStyles.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Rs. ${alt.officialPricePkr}',
                            style: ctx.textStyles.titleMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (diff > 0)
                            Text(
                              'Save Rs. $diff',
                              style: ctx.textStyles.labelSmall?.copyWith(
                                color: tokens.safeForeground,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 8),
              SubtleDisclaimerText(
                text: ref.read(l10nProvider).t('confirm_doctor'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _stageTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final latestResult = ref.watch(latestScanResultProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        title: Text(l10n.t('scan_parchi')),
        actions: [
          if (latestResult != null)
            TextButton(
              onPressed: () => context.push('/scan/result'),
              child: const Text('Last Result'),
            ),
          const SizedBox(width: 10),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 120),
        children: [
          // Live AI Progress State
          if (_isAnalyzing) ...[
            HecwaSurface(
              color: tokens.primarySoftTint,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Analyzing with Vertex AI...',
                          style: context.textStyles.titleMedium?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _agentStages[_stageIndex],
                    style: context.textStyles.bodyLarge,
                  ),
                  if (_compressionInfo != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      _compressionInfo!,
                      style: context.textStyles.labelSmall?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  LinearProgressIndicator(
                    value: (_stageIndex + 1) / _agentStages.length,
                    color: colors.primary,
                    backgroundColor: Colors.white.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],

          if (_errorMessage != null) ...[
            HecwaSurface(
              color: tokens.dangerBackground,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _errorMessage!,
                    style: context.textStyles.bodyMedium?.copyWith(
                      color: tokens.dangerForeground,
                    ),
                  ),
                  if (_failedSampleAsset != null) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () =>
                          _runOfflineDemoAudit(_failedSampleAsset!),
                      icon: Icon(
                        LucideIcons.shieldCheck,
                        size: 16,
                        color: colors.primary,
                      ),
                      label: const Text('Run Local Offline Safety Audit'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],

          // Clean Scanner Capture Stage
          FadeSlideIn(
            child: HecwaSurface(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const HecwaAssetSlot(
                    assetPath: 'assets/illustrations/scanner_guide.png',
                    label: 'Parchi & Lab Report Scanner Art',
                    dimensionsHint: '520×320',
                    width: double.infinity,
                    height: 164,
                    radius: 20,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Auditing for ${activeProfile?.name.split(' ').first ?? 'Ammi'}',
                    textAlign: TextAlign.center,
                    style: context.textStyles.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Place flat in bright light. Unclear handwriting is flagged for your confirmation.',
                    textAlign: TextAlign.center,
                    style: context.textStyles.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _isAnalyzing
                        ? null
                        : () => _pickImage(
                            kIsWeb ? ImageSource.gallery : ImageSource.camera,
                          ),
                    icon: Icon(
                      kIsWeb ? LucideIcons.upload : LucideIcons.camera,
                      size: 19,
                    ),
                    label: Text(kIsWeb ? 'Upload Prescription or Lab' : 'Scan with Camera'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (!kIsWeb) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isAnalyzing
                                ? null
                                : () => _pickImage(ImageSource.gallery),
                            icon: const Icon(LucideIcons.image, size: 17),
                            label: const Text('Gallery'),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isAnalyzing ? null : _pickFile,
                          icon: const Icon(LucideIcons.fileText, size: 17),
                          label: const Text('PDF / File'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 26),

          // Preloaded Pakistani Demo Samples (Clean 2-row cards, zero chip clutter)
          FadeSlideIn(
            delay: const Duration(milliseconds: 70),
            child: Text(
              'Try Sample Documents',
              style: context.textStyles.titleLarge,
            ),
          ),
          const SizedBox(height: 12),
          FadeSlideIn(
            delay: const Duration(milliseconds: 100),
            child: Column(
              children: [
                _CleanSampleRow(
                  assetPath: 'assets/demo_samples/sample_parchi_1.jpg',
                  title: 'Al-Shifa Handwritten Parchi',
                  subtitle: 'Tests duplicate Metformin, Penicillin allergy & PKR savings',
                  disabled: _isAnalyzing,
                  onTap: () => _runSampleAsset(
                    'assets/demo_samples/sample_parchi_1.jpg',
                    'prescription',
                  ),
                ),
                const SizedBox(height: 10),
                _CleanSampleRow(
                  assetPath: 'assets/demo_samples/sample_lab_report_1.jpg',
                  title: 'Chughtai Diagnostic Lab Report',
                  subtitle: 'Fasting sugar, HbA1c, CBC & cholesterol explained',
                  disabled: _isAnalyzing,
                  onTap: () => _runSampleAsset(
                    'assets/demo_samples/sample_lab_report_1.jpg',
                    'lab',
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 26),

          // Quiet Offline Same-Salt Medicine Finder
          FadeSlideIn(
            delay: const Duration(milliseconds: 140),
            child: Text(
              'Check Same-Salt Prices Offline',
              style: context.textStyles.titleLarge,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: _onSearch,
            decoration: InputDecoration(
              hintText: 'Search $_catalogCount Pakistani brands (e.g. Norvasc, Lipitor)',
              prefixIcon: Icon(
                LucideIcons.search,
                size: 19,
                color: tokens.textMuted,
              ),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _searchCtrl.clear();
                        _onSearch('');
                      },
                      icon: const Icon(LucideIcons.x, size: 18),
                    )
                  : null,
            ),
          ),
          if (_searchResults.isNotEmpty) ...[
            const SizedBox(height: 12),
            HecwaSurface(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: _searchResults.asMap().entries.map((entry) {
                  final med = entry.value;
                  return Column(
                    children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 4,
                        ),
                        title: Text(
                          '${med.brand} ${med.strength}',
                          style: context.textStyles.titleMedium,
                        ),
                        subtitle: Text(
                          '${med.salt} · ${med.manufacturer}',
                          style: context.textStyles.bodyMedium,
                        ),
                        trailing: Text(
                          'Rs. ${med.officialPricePkr}',
                          style: context.textStyles.titleMedium?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onTap: () => _showSameSaltSheet(med),
                      ),
                      if (entry.key < _searchResults.length - 1)
                        const Divider(indent: 18, endIndent: 18),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],

          const SizedBox(height: 18),
          SubtleDisclaimerText(text: l10n.t('disclaimer')),
        ],
      ),
    );
  }
}

class _CleanSampleRow extends StatelessWidget {
  const _CleanSampleRow({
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
    return HecwaSurface(
      radius: 22,
      padding: const EdgeInsets.all(14),
      onTap: disabled ? null : onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.asset(
              assetPath,
              width: 56,
              height: 68,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                width: 56,
                height: 68,
                color: tokens.slotBackground,
                child: Icon(LucideIcons.fileText, color: context.colors.primary),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.titleMedium,
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            LucideIcons.chevronRight,
            size: 20,
            color: tokens.textMuted,
          ),
        ],
      ),
    );
  }
}
