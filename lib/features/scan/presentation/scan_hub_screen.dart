import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/local_db_repository.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 3 — Scan Capture Hub + Live Offline Pakistani Same-Salt Medicine Finder.
/// Camera/Gallery/PDF Vertex AI extraction wires here in Day 2; grounded PKR
/// same-salt search against the 85-brand local SQLite/JSON catalog works offline today.
class ScanHubScreen extends ConsumerStatefulWidget {
  const ScanHubScreen({super.key});

  @override
  ConsumerState<ScanHubScreen> createState() => _ScanHubScreenState();
}

class _ScanHubScreenState extends ConsumerState<ScanHubScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<MedicineCatalogItem> _results = const [];
  MedicineCatalogItem? _selectedMed;
  List<MedicineCatalogItem> _alternatives = const [];
  int _catalogCount = 0;

  @override
  void initState() {
    super.initState();
    _loadInitialCatalog();
  }

  Future<void> _loadInitialCatalog() async {
    final db = ref.read(localDbProvider);
    final count = await db.getMedicineCount();
    final initial = await db.searchMedicines('');
    if (mounted) {
      setState(() {
        _catalogCount = count;
        _results = initial.take(8).toList();
      });
    }
  }

  Future<void> _onSearch(String query) async {
    final db = ref.read(localDbProvider);
    final list = await db.searchMedicines(query);
    if (mounted) {
      setState(() {
        _results = list;
        _selectedMed = null;
        _alternatives = const [];
      });
    }
  }

  Future<void> _inspectSameSalt(MedicineCatalogItem med) async {
    final db = ref.read(localDbProvider);
    final alts = await db.findSameSaltAlternatives(
      salt: med.salt,
      strength: med.strength,
    );
    if (mounted) {
      setState(() {
        _selectedMed = med;
        _alternatives = alts;
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(title: Text(l10n.t('scan_parchi'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // Scan Capture Hero Card (Camera, Gallery, PDF)
          FadeSlideIn(
            child: ClinicalCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: tokens.primarySoftTint,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.document_scanner_rounded,
                          color: colors.primary,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Multilingual Parchi & Lab Scanner',
                              style: context.textStyles.titleLarge,
                            ),
                            Text(
                              'Handwritten prescriptions, CBC/Sugar reports & medicine boxes',
                              style: context.textStyles.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tokens.cardBorder),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.wb_incandescent_outlined,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Lighting tip: Place the parchi flat in bright light. Images auto-compress for fast 3G/4G analysis.',
                            style: context.textStyles.bodyMedium?.copyWith(
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _showPhase2Note(context),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('Camera Scan'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _showPhase2Note(context),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Gallery'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _showPhase2Note(context),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Upload PDF'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Live Grounded Pakistani Same-Salt Medicine Finder (Works 100% Offline!)
          FadeSlideIn(
            delay: const Duration(milliseconds: 90),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Grounded PK Same-Salt Finder',
                    style: context.textStyles.titleLarge,
                  ),
                ),
                StatusPillBadge(
                  label: '$_catalogCount PK Brands Offline',
                  tone: ClinicalTone.safe,
                  compact: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          FadeSlideIn(
            delay: const Duration(milliseconds: 130),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearch,
              decoration: InputDecoration(
                hintText:
                    'Search brand or salt (e.g. Glucophage, Norvasc, Augmentin, Lipitor)',
                prefixIcon: Icon(Icons.search_rounded, color: colors.primary),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchCtrl.clear();
                          _onSearch('');
                        },
                        icon: const Icon(Icons.clear_rounded),
                      )
                    : null,
              ),
            ),
          ),

          if (_selectedMed != null) ...[
            const SizedBox(height: 14),
            ClinicalCard(
              backgroundColor: tokens.safeBackground.withValues(alpha: 0.45),
              borderColor: tokens.safeForeground.withValues(alpha: 0.35),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.savings_outlined,
                        color: tokens.safeForeground,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Same-Salt Alternatives for ${_selectedMed!.brand} (${_selectedMed!.salt} ${_selectedMed!.strength})',
                          style: context.textStyles.titleMedium?.copyWith(
                            color: tokens.safeForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ..._alternatives.map((alt) {
                    final diff =
                        _selectedMed!.officialPricePkr - alt.officialPricePkr;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: tokens.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${alt.brand} ${alt.strength} (${alt.form})',
                                    style: context.textStyles.titleMedium,
                                  ),
                                  Text(
                                    '${alt.manufacturer} · ${alt.drapRegNo} · ${alt.packSize}',
                                    style: context.textStyles.bodyMedium
                                        ?.copyWith(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'Rs. ${alt.officialPricePkr}',
                                  style: context.textStyles.titleMedium
                                      ?.copyWith(
                                        color: colors.primary,
                                        fontWeight: FontWeight.w800,
                                      ),
                                ),
                                if (diff > 0)
                                  StatusPillBadge(
                                    label: 'Save Rs. $diff',
                                    tone: ClinicalTone.safe,
                                    compact: true,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  Text(
                    l10n.t('confirm_doctor'),
                    style: context.textStyles.labelMedium?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),
          ..._results.map((med) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ClinicalCard(
                onTap: () => _inspectSameSalt(med),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${med.brand} ${med.strength}',
                            style: context.textStyles.titleMedium,
                          ),
                          Text(
                            '${med.salt} · ${med.manufacturer}',
                            style: context.textStyles.bodyMedium?.copyWith(
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Rs. ${med.officialPricePkr}',
                          style: context.textStyles.titleMedium?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                        Text(
                          'Compare salt →',
                          style: context.textStyles.labelSmall?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 12),
          MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
        ],
      ),
    );
  }

  void _showPhase2Note(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Multimodal Vertex AI Scan & Explain + Safety Audit Agent connects next in Phase 2!',
        ),
      ),
    );
  }
}
