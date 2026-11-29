import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/local_gemma.dart';
import '../../../core/database/local_db_repository.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 9 — Clean iOS/Dribbble Grouped Profile, Settings & Tabbed Daily Diet Guide.
/// Zero card-in-card nesting; horizontal circular avatar switcher; compact 4-tab diet card.
class ProfileSettingsScreen extends ConsumerWidget {
  const ProfileSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final settings = ref.watch(appSettingsProvider);
    final gemmaState = ref.watch(localGemmaProvider);
    final profiles = ref.watch(familyProfilesProvider).valueOrNull ?? const [];
    final activeProfile = ref.watch(activeProfileProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        title: Text(l10n.t('nav_profile')),
        actions: [
          TextButton.icon(
            onPressed: () => _openProfileEditor(context, ref),
            icon: const Icon(LucideIcons.userPlus, size: 17),
            label: Text(l10n.t('add_member')),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 120),
        children: [
          // 1. Minimal Horizontal Circular Family Avatar Strip
          if (profiles.isNotEmpty)
            SizedBox(
              height: 102,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: profiles.length,
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: (_, idx) {
                  final p = profiles[idx];
                  final selected = p.id == activeProfile?.id;
                  return BouncyTap(
                    scale: 0.94,
                    onTap: () =>
                        ref.read(activeProfileIdProvider.notifier).state = p.id,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? colors.primary
                                  : Colors.transparent,
                              width: 2.2,
                            ),
                          ),
                          child: CircleAvatar(
                            radius: 25,
                            backgroundColor: selected
                                ? colors.primary
                                : tokens.surfaceElevated,
                            foregroundColor: selected
                                ? Colors.white
                                : tokens.textPrimary,
                            child: Text(
                              p.name.isNotEmpty ? p.name[0].toUpperCase() : 'F',
                              style: context.textStyles.titleMedium?.copyWith(
                                color: selected
                                    ? Colors.white
                                    : tokens.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 76),
                          child: Text(
                            p.name.split(' ').first,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: context.textStyles.labelMedium?.copyWith(
                              color: selected
                                  ? colors.primary
                                  : tokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

          if (activeProfile != null) ...[
            const SizedBox(height: 16),
            // 2. Clean Active Member Summary Surface (No nested inner boxes)
            HecwaSurface(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              activeProfile.name,
                              style: context.textStyles.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${activeProfile.relation} · Age ${activeProfile.age} · ${HecwaLanguage.fromCode(activeProfile.preferredLanguage).nativeName}',
                              style: context.textStyles.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Edit Profile',
                        onPressed: () => _openProfileEditor(
                          context,
                          ref,
                          existing: activeProfile,
                        ),
                        icon: Icon(
                          LucideIcons.pencil,
                          size: 19,
                          color: colors.primary,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete Profile',
                        onPressed: () => _confirmDeleteProfile(
                          context,
                          ref,
                          activeProfile,
                        ),
                        icon: Icon(
                          LucideIcons.trash2,
                          size: 19,
                          color: tokens.dangerForeground,
                        ),
                      ),
                    ],
                  ),
                  if (activeProfile.conditions.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Conditions: ${activeProfile.conditions.join(' · ')}',
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ],
                  if (activeProfile.allergies.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SemanticTag(
                      label: 'Allergies: ${activeProfile.allergies.join(', ')}',
                      tone: ClinicalTone.danger,
                      icon: LucideIcons.shieldAlert,
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 20),

            // 3. Compact 4-Tab Segmented Daily Diet Guide (Feature 7)
            _TabbedDietGuideSurface(profile: activeProfile, l10n: l10n),
          ],

          const SizedBox(height: 22),

          // 4. Clean Grouped iOS-Style Settings List (ONE single white surface)
          Text('Preferences', style: context.textStyles.titleLarge),
          const SizedBox(height: 12),
          HecwaSurface(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 4,
                  ),
                  leading: Icon(LucideIcons.globe, color: colors.primary),
                  title: Text(
                    'App Language',
                    style: context.textStyles.titleMedium,
                  ),
                  subtitle: Text(
                    settings.language.nativeName,
                    style: context.textStyles.bodyMedium,
                  ),
                  trailing: Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: tokens.textMuted,
                  ),
                  onTap: () => _openLanguageSheet(context, ref, settings),
                ),
                const Divider(indent: 56, endIndent: 18),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 4,
                  ),
                  activeThumbColor: colors.primary,
                  secondary: Icon(LucideIcons.type, color: colors.primary),
                  value: settings.baraText,
                  onChanged: (v) =>
                      ref.read(appSettingsProvider.notifier).setBaraText(v),
                  title: Text(
                    l10n.t('bara_text'),
                    style: context.textStyles.titleMedium,
                  ),
                  subtitle: Text(
                    l10n.t('bara_text_sub'),
                    style: context.textStyles.bodyMedium,
                  ),
                ),
                const Divider(indent: 56, endIndent: 18),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 4,
                  ),
                  leading: Icon(
                    LucideIcons.cpu,
                    color: tokens.offlineBadgeForeground,
                  ),
                  title: Text(
                    l10n.t('offline_ai_title'),
                    style: context.textStyles.titleMedium,
                  ),
                  subtitle: Text(
                    kIsWeb
                        ? 'Available on Android APK (on-demand ~304 MB download)'
                        : switch (gemmaState.status) {
                            LocalGemmaStatus.ready =>
                              'Ready on device · ${gemmaState.installedFileName ?? gemmaState.selectedOption.displayName}',
                            LocalGemmaStatus.downloading =>
                              'Downloading ${gemmaState.selectedOption.displayName} (${gemmaState.progressPercent}%)...',
                            LocalGemmaStatus.error =>
                              'Tap to retry download or import .litertlm',
                            _ =>
                              'Not downloaded · Tap to install ${gemmaState.selectedOption.displayName} (${gemmaState.selectedOption.sizeLabel})',
                          },
                    style: context.textStyles.bodyMedium,
                  ),
                  trailing: Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: tokens.textMuted,
                  ),
                  onTap: () => _openOfflineGemmaSheet(context, ref),
                ),
                const Divider(indent: 56, endIndent: 18),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 4,
                  ),
                  leading: Icon(
                    LucideIcons.logOut,
                    color: tokens.dangerForeground,
                  ),
                  title: Text(
                    l10n.t('sign_out'),
                    style: context.textStyles.titleMedium?.copyWith(
                      color: tokens.dangerForeground,
                    ),
                  ),
                  onTap: () async {
                    await ref.read(localDbProvider).clearUserData();
                    await ref.read(authServiceProvider).signOut();
                    ref.read(activeProfileIdProvider.notifier).state = null;
                    ref.invalidate(familyProfilesProvider);
                    if (context.mounted) context.go('/auth');
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          SubtleDisclaimerText(text: l10n.t('disclaimer')),
        ],
      ),
    );
  }

  Future<void> _openOfflineGemmaSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final tokenCtrl = TextEditingController(
      text: ref.read(localGemmaProvider.notifier).savedHfToken,
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final gemma = sheetRef.watch(localGemmaProvider);
          final colors = ctx.colors;
          final tokens = ctx.hecwaColors;

          return Padding(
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
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Offline Edge AI (Gemma 3)',
                          style: ctx.textStyles.headlineSmall,
                        ),
                      ),
                      SemanticTag(
                        label: gemma.isReady
                            ? 'Ready'
                            : kIsWeb
                            ? 'Android Only'
                            : 'On-Demand',
                        tone: gemma.isReady
                            ? ClinicalTone.safe
                            : ClinicalTone.offline,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    kIsWeb
                        ? 'Weights are never bundled in the APK. Install Hecwa on Android to download Gemma 3 on demand for zero-signal Airplane Mode assistance.'
                        : 'Downloaded on demand to device storage (never bundled in APK). Answers dose schedules & health questions offline using local SQLite.',
                    style: ctx.textStyles.bodyMedium,
                  ),
                  const SizedBox(height: 16),

                  // Model Selector
                  ...GemmaModelOption.all.map((opt) {
                    final selected = gemma.selectedModelId == opt.id;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        tileColor: selected
                            ? tokens.offlineBadgeBackground
                            : tokens.canvas,
                        title: Text(
                          '${opt.displayName} · ${opt.sizeLabel}',
                          style: ctx.textStyles.titleMedium?.copyWith(
                            color: selected
                                ? tokens.offlineBadgeForeground
                                : tokens.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          opt.description,
                          style: ctx.textStyles.bodyMedium,
                        ),
                        trailing: selected
                            ? Icon(
                                LucideIcons.check,
                                color: tokens.offlineBadgeForeground,
                              )
                            : null,
                        onTap: gemma.isDownloading
                            ? null
                            : () => sheetRef
                                  .read(localGemmaProvider.notifier)
                                  .selectModel(opt.id),
                      ),
                    );
                  }),

                  if (!kIsWeb) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: tokenCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Hugging Face Read Token (optional hf_...)',
                        hintText: 'Required for gated Gemma 3 downloads',
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (gemma.isDownloading) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Downloading ${gemma.selectedOption.displayName}...',
                              style: ctx.textStyles.labelLarge,
                            ),
                          ),
                          Text(
                            '${gemma.progressPercent}%',
                            style: ctx.textStyles.labelLarge?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: (gemma.progressPercent / 100).clamp(0.0, 1.0),
                        color: tokens.offlineBadgeForeground,
                        backgroundColor: tokens.offlineBadgeBackground,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => sheetRef
                            .read(localGemmaProvider.notifier)
                            .cancelDownload(),
                        child: const Text('Cancel Download'),
                      ),
                    ] else ...[
                      FilledButton.icon(
                        onPressed: () => sheetRef
                            .read(localGemmaProvider.notifier)
                            .downloadSelectedModel(
                              tokenOverride: tokenCtrl.text,
                            ),
                        icon: const Icon(LucideIcons.download, size: 18),
                        label: Text(
                          gemma.isReady
                              ? 'Re-download ${gemma.selectedOption.displayName}'
                              : 'Download ${gemma.selectedOption.displayName}',
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await FilePicker.pickFile(
                            type: FileType.any,
                          );
                          if (picked?.path != null) {
                            await sheetRef
                                .read(localGemmaProvider.notifier)
                                .importLocalLitertlmFile(picked!.path!);
                          }
                        },
                        icon: const Icon(LucideIcons.folderOpen, size: 17),
                        label: const Text('Import Local .litertlm File'),
                      ),
                      if (gemma.isReady) ...[
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: () => sheetRef
                              .read(localGemmaProvider.notifier)
                              .deleteInstalledModel(),
                          icon: Icon(
                            LucideIcons.trash2,
                            size: 16,
                            color: tokens.dangerForeground,
                          ),
                          label: Text(
                            'Delete Model (${gemma.installedFileName ?? 'cached'})',
                            style: TextStyle(color: tokens.dangerForeground),
                          ),
                        ),
                      ],
                    ],

                    if (gemma.errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        gemma.errorMessage!,
                        style: ctx.textStyles.bodyMedium?.copyWith(
                          color: tokens.dangerForeground,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openLanguageSheet(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            Text('Select Language', style: ctx.textStyles.headlineSmall),
            const SizedBox(height: 14),
            ...HecwaLanguage.values.map(
              (lang) => ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                title: Text(lang.nativeName, style: ctx.textStyles.titleMedium),
                subtitle: Text(lang.englishName),
                trailing: settings.language == lang
                    ? Icon(LucideIcons.check, color: ctx.colors.primary)
                    : null,
                onTap: () {
                  ref.read(appSettingsProvider.notifier).setLanguage(lang);
                  Navigator.pop(ctx);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteProfile(
    BuildContext context,
    WidgetRef ref,
    FamilyProfile profile,
  ) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text(
              'Delete ${profile.name}?',
              style: ctx.textStyles.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'This permanently removes this family member\'s scans, schedules, and vitals from local storage and Firestore.',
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
      await ref.read(familyProfilesProvider.notifier).deleteProfile(profile.id);
    }
  }

  Future<void> _openProfileEditor(
    BuildContext context,
    WidgetRef ref, {
    FamilyProfile? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final relationCtrl = TextEditingController(
      text: existing?.relation ?? 'Mother',
    );
    final ageCtrl = TextEditingController(
      text: existing != null ? existing.age.toString() : '55',
    );
    final allergiesCtrl = TextEditingController(
      text: existing?.allergies.join(', ') ?? '',
    );
    final conditionsCtrl = TextEditingController(
      text: existing?.conditions.join(', ') ?? '',
    );
    var gender = existing?.gender ?? 'Female';
    var lang = HecwaLanguage.fromCode(
      existing?.preferredLanguage ??
          ref.read(appSettingsProvider).language.code,
    );

    final saved = await showModalBottomSheet<bool>(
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SheetHandle(),
                Text(
                  existing == null ? 'Add Family Member' : 'Edit Profile',
                  style: ctx.textStyles.headlineSmall,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full Name'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: relationCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Relation',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 96,
                      child: TextField(
                        controller: ageCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Age'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: gender,
                  decoration: const InputDecoration(labelText: 'Gender'),
                  items: const ['Female', 'Male', 'Unspecified']
                      .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => gender = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<HecwaLanguage>(
                  initialValue: lang,
                  decoration: const InputDecoration(
                    labelText: 'Preferred Language',
                  ),
                  items: HecwaLanguage.values
                      .map(
                        (l) => DropdownMenuItem(
                          value: l,
                          child: Text('${l.nativeName} · ${l.englishName}'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => lang = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: allergiesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Allergies (comma separated)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: conditionsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Chronic Conditions (comma separated)',
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) return;
                    final profile = FamilyProfile(
                      id: existing?.id ?? 'prof_${const Uuid().v4().substring(0, 8)}',
                      name: name,
                      relation: relationCtrl.text.trim().isEmpty
                          ? 'Family'
                          : relationCtrl.text.trim(),
                      age: int.tryParse(ageCtrl.text.trim()) ?? 35,
                      gender: gender,
                      preferredLanguage: lang.code,
                      allergies: allergiesCtrl.text
                          .split(',')
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .toList(),
                      conditions: conditionsCtrl.text
                          .split(',')
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .toList(),
                      dietGuide: existing?.dietGuide,
                      updatedAt: DateTime.now().millisecondsSinceEpoch,
                    );
                    await ref
                        .read(familyProfilesProvider.notifier)
                        .saveProfile(profile);
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                  child: const Text('Save Profile'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved == true) {
      ref.invalidate(activeProfileMedicationsProvider);
    }
  }
}

class _TabbedDietGuideSurface extends ConsumerStatefulWidget {
  const _TabbedDietGuideSurface({required this.profile, required this.l10n});

  final FamilyProfile profile;
  final HecwaL10n l10n;

  @override
  ConsumerState<_TabbedDietGuideSurface> createState() =>
      _TabbedDietGuideSurfaceState();
}

class _TabbedDietGuideSurfaceState
    extends ConsumerState<_TabbedDietGuideSurface> {
  int _selectedCategory = 0;
  bool _refreshing = false;

  static const _tabs = [
    ('Cooked', 'cookedFood'),
    ('Fruits', 'fruits'),
    ('Veg', 'vegetables'),
    ('Avoid', 'limitAvoid'),
  ];

  Future<void> _refreshDiet() async {
    setState(() => _refreshing = true);
    try {
      final lang = ref.read(appSettingsProvider).language.code;
      await ref
          .read(cloudAgentServiceProvider)
          .refreshDietGuide(profile: widget.profile, languageCode: lang);
      await ref.read(familyProfilesProvider.notifier).refreshFromCloud();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not refresh diet guide right now. Showing offline cached guide.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final diet = widget.profile.dietGuide;
    final voiceState = ref.watch(voiceServiceProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    List<String> listFor(String key) {
      final raw = diet?[key];
      if (raw is List) return raw.map((e) => e.toString()).toList();
      return const [];
    }

    final voiceId = 'diet_${widget.profile.id}';
    final isSpeaking =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.playing;
    final isLoadingVoice =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.loading;

    final activeKey = _tabs[_selectedCategory].$2;
    final activeItems = listFor(activeKey);
    final isAvoidTab = _selectedCategory == 3;

    return HecwaSurface(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.l10n.t('diet_guide_title'),
                      style: context.textStyles.titleLarge,
                    ),
                    Text(
                      'Alongside doctor treatment · Offline cached',
                      style: context.textStyles.labelSmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh Diet Guide',
                onPressed: _refreshing ? null : _refreshDiet,
                icon: _refreshing
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.primary,
                        ),
                      )
                    : Icon(LucideIcons.refreshCw, size: 18, color: colors.primary),
              ),
              if (diet != null)
                BouncyTap(
                  scale: 0.9,
                  onTap: isLoadingVoice
                      ? null
                      : () => ref
                            .read(voiceServiceProvider.notifier)
                            .toggleSpeak(
                              id: voiceId,
                              text:
                                  'Daily nutrition guide for ${widget.profile.name}. ${activeItems.join('. ')}.',
                              languageCode:
                                  ref.read(appSettingsProvider).language.code,
                            ),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: isLoadingVoice
                        ? const Padding(
                            padding: EdgeInsets.all(10),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            isSpeaking
                                ? LucideIcons.square
                                : LucideIcons.volume2,
                            size: 16,
                            color: Colors.white,
                          ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          // Clean 4-Tab Pill Bar
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: _tabs.asMap().entries.map((entry) {
                final idx = entry.key;
                final selected = idx == _selectedCategory;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedCategory = idx),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? (idx == 3
                                  ? tokens.dangerForeground
                                  : colors.primary)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        entry.value.$1,
                        style: context.textStyles.labelSmall?.copyWith(
                          color: selected ? Colors.white : tokens.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          if (diet == null)
            Text(
              'Tap refresh to generate a personalized Pakistani household diet guide.',
              style: context.textStyles.bodyMedium,
            )
          else
            ...activeItems.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isAvoidTab
                              ? tokens.dangerForeground
                              : colors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item,
                        style: context.textStyles.bodyLarge?.copyWith(
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
