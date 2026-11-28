import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/database/local_db_repository.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 9 — Family Profiles, Allergies/Conditions, Accessibility (Bara Text),
/// Cached Personalized Daily Diet Guide (Feature 7), & Offline Gemma Settings.
class ProfileSettingsScreen extends ConsumerWidget {
  const ProfileSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final settings = ref.watch(appSettingsProvider);
    final profiles = ref.watch(familyProfilesProvider).valueOrNull ?? const [];
    final activeProfile = ref.watch(activeProfileProvider);
    final user = ref.watch(authStateProvider).valueOrNull;
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: Text(l10n.t('nav_profile')),
        actions: [
          TextButton.icon(
            onPressed: () => _openProfileEditor(context, ref),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(l10n.t('add_member')),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // Family Profiles Section
          FadeSlideIn(
            child: ClinicalCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.family_restroom_rounded, color: colors.primary),
                      const SizedBox(width: 8),
                      Text(
                        l10n.t('family_members'),
                        style: context.textStyles.titleLarge,
                      ),
                      const Spacer(),
                      if (user != null)
                        StatusPillBadge(
                          label: user.isAnonymous ? 'Demo / Guest' : 'Google Sync',
                          tone: ClinicalTone.primary,
                          compact: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (profiles.isEmpty)
                    Text(
                      'No profiles yet. Tap "${l10n.t('add_member')}" to create Self, Ammi, or Abbu.',
                      style: context.textStyles.bodyMedium,
                    )
                  else
                    ...profiles.map((profile) {
                      final isSelected = profile.id == activeProfile?.id;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? tokens.primarySoftTint.withValues(alpha: 0.35)
                              : colors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected
                                ? colors.primary
                                : tokens.cardBorder,
                            width: isSelected ? 1.6 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () {
                                      ref
                                          .read(activeProfileIdProvider.notifier)
                                          .state = profile.id;
                                    },
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${profile.name} · ${profile.relation}',
                                          style: context.textStyles.titleMedium,
                                        ),
                                        Text(
                                          'Age ${profile.age} · ${profile.gender} · Lang: ${HecwaLanguage.fromCode(profile.preferredLanguage).nativeName}',
                                          style: context.textStyles.bodyMedium,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit Profile',
                                  onPressed: () => _openProfileEditor(
                                    context,
                                    ref,
                                    existing: profile,
                                  ),
                                  icon: Icon(
                                    Icons.edit_outlined,
                                    color: colors.primary,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete Profile',
                                  onPressed: () => _confirmDeleteProfile(
                                    context,
                                    ref,
                                    profile,
                                  ),
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    color: tokens.dangerForeground,
                                  ),
                                ),
                              ],
                            ),
                            if (profile.allergies.isNotEmpty ||
                                profile.conditions.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  ...profile.allergies.map(
                                    (a) => StatusPillBadge(
                                      label: 'Allergy: $a',
                                      tone: ClinicalTone.danger,
                                      compact: true,
                                    ),
                                  ),
                                  ...profile.conditions.map(
                                    (c) => StatusPillBadge(
                                      label: c,
                                      tone: ClinicalTone.primary,
                                      compact: true,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Feature 7 — Cached Personalized Daily Diet Guide
          if (activeProfile != null)
            FadeSlideIn(
              delay: const Duration(milliseconds: 70),
              child: _HealthDietGuideCard(profile: activeProfile, l10n: l10n),
            ),

          const SizedBox(height: 16),

          // Accessibility & Language Preferences
          FadeSlideIn(
            delay: const Duration(milliseconds: 120),
            child: ClinicalCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Language & Accessibility',
                    style: context.textStyles.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: HecwaLanguage.values.map((lang) {
                      final selected = settings.language == lang;
                      return ChoiceChip(
                        selected: selected,
                        label: Text(lang.nativeName),
                        onSelected: (_) => ref
                            .read(appSettingsProvider.notifier)
                            .setLanguage(lang),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: colors.primary,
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
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Feature 6 — Offline Edge AI (Gemma 3) On-Demand Control
          FadeSlideIn(
            delay: const Duration(milliseconds: 160),
            child: ClinicalCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.memory_rounded,
                        color: tokens.offlineBadgeForeground,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.t('offline_ai_title'),
                          style: context.textStyles.titleLarge,
                        ),
                      ),
                      StatusPillBadge(
                        label: kIsWeb ? 'Android Only' : 'On-Demand',
                        tone: ClinicalTone.offline,
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.t('offline_ai_sub'),
                    style: context.textStyles.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          kIsWeb
                              ? 'Web runs Cloud Gemini + Firestore cache. Android supports on-demand Gemma 3 270M Q8 (~290 MB) download.'
                              : 'Gemma 3 270M Q8 (~290 MB) · Not bundled in APK. Full LiteRT-LM download activates in Phase 4.',
                          style: context.textStyles.labelMedium,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Account Sign Out
          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(localDbProvider).clearUserData();
              await ref.read(authServiceProvider).signOut();
              ref.read(activeProfileIdProvider.notifier).state = null;
              ref.invalidate(familyProfilesProvider);
              if (context.mounted) context.go('/auth');
            },
            icon: Icon(Icons.logout_rounded, color: tokens.dangerForeground),
            label: Text(
              l10n.t('sign_out'),
              style: TextStyle(color: tokens.dangerForeground),
            ),
          ),

          const SizedBox(height: 16),
          MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteProfile(
    BuildContext context,
    WidgetRef ref,
    FamilyProfile profile,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Profile?'),
        content: Text(
          'This immediately deletes ${profile.name} and their local scans, schedules, and vitals.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: context.hecwaColors.dangerForeground,
            ),
            child: const Text('Delete'),
          ),
        ],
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
      backgroundColor: context.colors.surfaceContainerLowest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  existing == null ? 'Add Family Member' : 'Edit Family Member',
                  style: ctx.textStyles.headlineSmall,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Full Name (e.g., Ammi, Abbu, Sara)',
                  ),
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
                      width: 100,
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
                          child: Text('${l.nativeName} (${l.englishName})'),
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
                    labelText: 'Allergies (comma separated, e.g. Penicillin, Aspirin)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: conditionsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Conditions (e.g. Type 2 Diabetes, Hypertension)',
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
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
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save Family Profile'),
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

class _HealthDietGuideCard extends ConsumerStatefulWidget {
  const _HealthDietGuideCard({required this.profile, required this.l10n});

  final FamilyProfile profile;
  final HecwaL10n l10n;

  @override
  ConsumerState<_HealthDietGuideCard> createState() =>
      _HealthDietGuideCardState();
}

class _HealthDietGuideCardState extends ConsumerState<_HealthDietGuideCard> {
  bool _refreshing = false;

  Future<void> _refreshDiet() async {
    setState(() => _refreshing = true);
    try {
      final lang = ref.read(appSettingsProvider).language.code;
      await ref
          .read(cloudAgentServiceProvider)
          .refreshDietGuide(profile: widget.profile, languageCode: lang);
      await ref.read(familyProfilesProvider.notifier).refreshFromCloud();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Personalized Health Diet Guide updated & cached offline!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not refresh diet guide: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final l10n = widget.l10n;
    final diet = profile.dietGuide;
    final voiceState = ref.watch(voiceServiceProvider);
    final tokens = context.hecwaColors;
    final colors = context.colors;

    List<String> items(String key) {
      final raw = diet?[key];
      if (raw is List) return raw.map((e) => e.toString()).toList();
      return const [];
    }

    final voiceId = 'diet_${profile.id}';
    final isSpeaking =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.playing;
    final isLoadingVoice =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.loading;

    String buildSpeakableText() {
      return 'Daily nutrition guide for ${profile.name}. '
          'Cooked food: ${items('cookedFood').join(', ')}. '
          'Fruits: ${items('fruits').join(', ')}. '
          'Vegetables: ${items('vegetables').join(', ')}. '
          'Limit or avoid: ${items('limitAvoid').join(', ')}. '
          '${l10n.t('diet_guide_sub')}';
    }

    return ClinicalCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.restaurant_menu_rounded, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${l10n.t('diet_guide_title')} · ${profile.name.split(' ').first}',
                  style: context.textStyles.titleLarge,
                ),
              ),
              const StatusPillBadge(
                label: 'Offline Cached',
                tone: ClinicalTone.safe,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(l10n.t('diet_guide_sub'), style: context.textStyles.bodyMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _refreshing ? null : _refreshDiet,
                icon: _refreshing
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.primary,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(_refreshing ? 'Updating...' : 'Refresh Guide'),
              ),
              if (diet != null)
                FilledButton.icon(
                  onPressed: isLoadingVoice
                      ? null
                      : () => ref
                            .read(voiceServiceProvider.notifier)
                            .toggleSpeak(
                              id: voiceId,
                              text: buildSpeakableText(),
                              languageCode:
                                  ref.read(appSettingsProvider).language.code,
                            ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: isLoadingVoice
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          isSpeaking
                              ? Icons.stop_rounded
                              : Icons.volume_up_rounded,
                          size: 18,
                        ),
                  label: Text(isSpeaking ? 'Stop' : 'Listen'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (diet == null)
            Text(
              'Tap "Refresh Guide" to generate a personalized Pakistani household diet plan tailored to this profile.',
              style: context.textStyles.bodyMedium,
            )
          else ...[
            _DietCategoryBlock(
              title: 'Cooked Food',
              icon: Icons.soup_kitchen_outlined,
              items: items('cookedFood'),
              fg: colors.primary,
              bg: tokens.primarySoftTint.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 10),
            _DietCategoryBlock(
              title: 'Fruits',
              icon: Icons.eco_outlined,
              items: items('fruits'),
              fg: tokens.safeForeground,
              bg: tokens.safeBackground,
            ),
            const SizedBox(height: 10),
            _DietCategoryBlock(
              title: 'Vegetables',
              icon: Icons.spa_outlined,
              items: items('vegetables'),
              fg: tokens.safeForeground,
              bg: tokens.safeBackground,
            ),
            const SizedBox(height: 10),
            _DietCategoryBlock(
              title: 'Limit / Avoid',
              icon: Icons.block_rounded,
              items: items('limitAvoid'),
              fg: tokens.dangerForeground,
              bg: tokens.dangerBackground,
            ),
          ],
        ],
      ),
    );
  }
}

class _DietCategoryBlock extends StatelessWidget {
  const _DietCategoryBlock({
    required this.title,
    required this.icon,
    required this.items,
    required this.fg,
    required this.bg,
  });

  final String title;
  final IconData icon;
  final List<String> items;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 6),
              Text(
                title,
                style: context.textStyles.labelLarge?.copyWith(color: fg),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...items.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '• $item',
                style: context.textStyles.bodyMedium?.copyWith(
                  color: context.hecwaColors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
