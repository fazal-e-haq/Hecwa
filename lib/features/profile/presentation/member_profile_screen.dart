import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/member_profile_extras_store.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/utils/hecwa_id.dart';
import '../../../core/widgets/app_widgets.dart';

/// Dedicated Family Member Profile screen opened when tapping any member avatar
/// or "Add Profile". Supports avatar photo upload, Name (required), Age,
/// Relation, Phone Number, Gender, AI Language, Allergies, and Conditions —
/// all secondary details remain optional so onboarding a family member is effortless.
class MemberProfileScreen extends ConsumerStatefulWidget {
  const MemberProfileScreen({super.key, this.profileId});

  /// Null or `'new'` creates a new family member; otherwise loads & edits that member.
  final String? profileId;

  @override
  ConsumerState<MemberProfileScreen> createState() =>
      _MemberProfileScreenState();
}

class _MemberProfileScreenState extends ConsumerState<MemberProfileScreen> {
  static const _relationPresets = [
    'Self',
    'Mother',
    'Father',
    'Spouse',
    'Child',
    'Sibling',
    'Family',
  ];

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _relationCtrl = TextEditingController();
  final _allergiesCtrl = TextEditingController();
  final _conditionsCtrl = TextEditingController();

  String _gender = 'Unspecified';
  HecwaLanguage _language = HecwaLanguage.english;
  Uint8List? _avatarBytes;
  bool _avatarCleared = false;
  bool _initialized = false;
  bool _saving = false;

  bool get _isNew => widget.profileId == null || widget.profileId == 'new';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ageCtrl.dispose();
    _phoneCtrl.dispose();
    _relationCtrl.dispose();
    _allergiesCtrl.dispose();
    _conditionsCtrl.dispose();
    super.dispose();
  }

  void _hydrateIfNeeded(FamilyProfile? existing, MemberProfileExtras? extras) {
    if (_initialized) return;
    _initialized = true;
    if (existing != null) {
      _nameCtrl.text = existing.name;
      _ageCtrl.text = existing.age > 0 ? existing.age.toString() : '';
      _relationCtrl.text = existing.relation;
      _allergiesCtrl.text = existing.allergies.join(', ');
      _conditionsCtrl.text = existing.conditions.join(', ');
      _gender = const ['Female', 'Male', 'Unspecified'].contains(existing.gender)
          ? existing.gender
          : 'Unspecified';
      _language = HecwaLanguage.fromCode(existing.preferredLanguage);
    } else {
      _relationCtrl.text = 'Self';
    }
    if (extras != null) {
      _phoneCtrl.text = extras.phone;
      _avatarBytes = extras.decodeAvatarBytes();
    }
  }

  Future<void> _pickAvatar(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 320,
        maxHeight: 320,
        imageQuality: 78,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _avatarBytes = bytes;
        _avatarCleared = false;
      });
    } catch (_) {
      if (mounted) {
        AppSnackBar.warning(
          context,
          'Could not access photo right now. Check camera or gallery permissions.',
        );
      }
    }
  }

  void _openAvatarPickerSheet() {
    AppBottomSheet.show<void>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: 'Member Profile Photo',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppListTile(
              leadingIcon: LucideIcons.image,
              title: 'Choose from Gallery',
              onTap: () {
                Navigator.pop(ctx);
                _pickAvatar(ImageSource.gallery);
              },
            ),
            AppListTile(
              leadingIcon: LucideIcons.camera,
              title: 'Take a Photo',
              onTap: () {
                Navigator.pop(ctx);
                _pickAvatar(ImageSource.camera);
              },
            ),
            if (_avatarBytes != null)
              AppListTile(
                leadingIcon: LucideIcons.trash2,
                iconColor: context.hecwaColors.dangerForeground,
                titleColor: context.hecwaColors.dangerForeground,
                title: 'Remove Photo',
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() {
                    _avatarBytes = null;
                    _avatarCleared = true;
                  });
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(FamilyProfile? existing) async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _saving = true);
    try {
      final id = existing?.id ?? HecwaId.prefixed('prof');
      final parsedAge = int.tryParse(_ageCtrl.text.trim());
      final safeAge = (parsedAge != null && parsedAge >= 0 && parsedAge <= 150)
          ? parsedAge
          : (existing?.age ?? 0);
      final relation = _relationCtrl.text.trim().isEmpty
          ? 'Family'
          : _relationCtrl.text.trim();

      final profile = FamilyProfile(
        id: id,
        name: _nameCtrl.text.trim(),
        relation: relation,
        age: safeAge,
        gender: _gender,
        preferredLanguage: _language.code,
        allergies: _allergiesCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        conditions: _conditionsCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        dietGuide: existing?.dietGuide,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );

      await ref.read(familyProfilesProvider.notifier).saveProfile(profile);
      await ref.read(memberProfileExtrasProvider.notifier).saveExtras(
            id,
            phone: _phoneCtrl.text.trim(),
            avatarBytes: _avatarBytes,
            clearAvatar: _avatarCleared,
          );
      ref.read(activeProfileIdProvider.notifier).state = id;
      ref.invalidate(activeProfileMedicationsProvider);
      ref.invalidate(activeProfileDoseLogsProvider);
      ref.invalidate(activeProfileVitalsProvider);

      if (!mounted) return;
      AppSnackBar.success(
        context,
        existing == null
            ? '${profile.name} added to your family.'
            : '${profile.name}\'s profile updated.',
      );
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/profile');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete(FamilyProfile profile) async {
    final confirmed = await AppDialog.confirm(
      context: context,
      title: 'Delete ${profile.name}?',
      message:
          'This removes ${profile.name}\'s scans, schedules, vitals, and memories from local storage and cloud sync.',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      destructive: true,
      icon: LucideIcons.trash2,
    );
    if (!confirmed || !mounted) return;
    await ref.read(familyProfilesProvider.notifier).deleteProfile(profile.id);
    await ref.read(memberProfileExtrasProvider.notifier).removeExtras(profile.id);
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/profile');
    }
  }

  @override
  Widget build(BuildContext context) {
    final profiles = ref.watch(familyProfilesProvider).valueOrNull ?? const [];
    final extrasMap = ref.watch(memberProfileExtrasProvider);
    final activeId = ref.watch(activeProfileProvider)?.id;
    final colors = context.colors;
    final tokens = context.hecwaColors;

    FamilyProfile? existing;
    if (!_isNew) {
      for (final p in profiles) {
        if (p.id == widget.profileId) {
          existing = p;
          break;
        }
      }
    }
    final extras = existing != null ? extrasMap[existing.id] : null;
    _hydrateIfNeeded(existing, extras);

    final isActive = existing != null && existing.id == activeId;
    final previewInitial = _nameCtrl.text.trim().isNotEmpty
        ? _nameCtrl.text.trim()[0].toUpperCase()
        : (existing?.name.isNotEmpty ?? false)
        ? existing!.name[0].toUpperCase()
        : 'F';

    return HecwaResponsiveLayout(
      title: _isNew ? 'Add Family Member' : (existing?.name ?? 'Member Profile'),
      showBackButton: true,
      onBack: () => context.canPop() ? context.pop() : context.go('/profile'),
      showNavigation: false,
      showAiFab: false,
      scrollable: true,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Member Avatar Photo Picker + Active Profile Status
                AppCard(
                  radius: 24,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 22,
                  ),
                  child: Column(
                    children: [
                      BouncyTap(
                        scale: 0.95,
                        onTap: _openAvatarPickerSheet,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            CircleAvatar(
                              radius: 44,
                              backgroundColor: colors.primary,
                              foregroundColor: Colors.white,
                              backgroundImage: _avatarBytes != null
                                  ? MemoryImage(_avatarBytes!)
                                  : null,
                              child: _avatarBytes == null
                                  ? AppText(
                                      previewInitial,
                                      variant: AppTextVariant.headlineMedium,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    )
                                  : null,
                            ),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: tokens.surfaceElevated,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.primary,
                                    width: 1.8,
                                  ),
                                ),
                                child: Icon(
                                  LucideIcons.camera,
                                  size: 16,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      AppText(
                        'Tap photo to upload member picture',
                        variant: AppTextVariant.bodySmall,
                        color: tokens.textSecondary,
                      ),
                      if (existing != null) ...[
                        const SizedBox(height: 12),
                        if (isActive)
                          const SemanticTag(
                            label: 'Active profile on Home',
                            tone: ClinicalTone.safe,
                            icon: LucideIcons.circleCheck,
                          )
                        else
                          AppButton.tonal(
                            compact: true,
                            icon: LucideIcons.check,
                            label: 'Switch active profile to ${existing.name.split(' ').first}',
                            onPressed: () {
                              ref.read(activeProfileIdProvider.notifier).state =
                                  existing!.id;
                              AppSnackBar.success(
                                context,
                                'Switched active profile to ${existing.name}.',
                              );
                            },
                          ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                // 2. Essential Details (Only Name is required; Age & Relation helpful)
                AppCard(
                  radius: 24,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        'Essential Info',
                        variant: AppTextVariant.titleSmall,
                        fontWeight: FontWeight.w700,
                      ),
                      const SizedBox(height: 4),
                      AppText(
                        'Only name is required. Add age or other details anytime.',
                        variant: AppTextVariant.bodySmall,
                        color: tokens.textSecondary,
                      ),
                      const SizedBox(height: 14),
                      AppTextField.form(
                        controller: _nameCtrl,
                        labelText: 'Member Name *',
                        hintText: 'e.g. Ammi, Abu, Bilal',
                        prefixIcon: LucideIcons.user,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (_) => setState(() {}),
                        validator: (val) =>
                            (val == null || val.trim().isEmpty)
                            ? 'Please enter member name'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: AppTextField.form(
                              controller: _ageCtrl,
                              labelText: 'Age (optional)',
                              hintText: 'e.g. 56',
                              prefixIcon: LucideIcons.cake,
                              keyboardType: TextInputType.number,
                              validator: (val) {
                                final clean = val?.trim() ?? '';
                                if (clean.isEmpty) return null;
                                final n = int.tryParse(clean);
                                if (n == null || n < 0 || n > 150) {
                                  return 'Enter 0–150';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: AppTextField.form(
                              controller: _phoneCtrl,
                              labelText: 'Phone (optional)',
                              hintText: '+92 300…',
                              prefixIcon: LucideIcons.phone,
                              keyboardType: TextInputType.phone,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      AppText(
                        'Relation (optional)',
                        variant: AppTextVariant.labelMedium,
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final rel in _relationPresets)
                            AppChip(
                              label: rel,
                              selected:
                                  _relationCtrl.text.trim().toLowerCase() ==
                                  rel.toLowerCase(),
                              onTap: () =>
                                  setState(() => _relationCtrl.text = rel),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 3. Optional Health Details
                AppCard(
                  radius: 24,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        'Optional Health Details',
                        variant: AppTextVariant.titleSmall,
                        fontWeight: FontWeight.w700,
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: _gender,
                        decoration: const InputDecoration(
                          labelText: 'Gender (optional)',
                        ),
                        items: const ['Unspecified', 'Female', 'Male']
                            .map(
                              (g) => DropdownMenuItem(
                                value: g,
                                child: AppText(g),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _gender = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<HecwaLanguage>(
                        initialValue: _language,
                        decoration: const InputDecoration(
                          labelText: 'Preferred AI Language (optional)',
                        ),
                        items: HecwaLanguage.values
                            .map(
                              (l) => DropdownMenuItem(
                                value: l,
                                child: AppText(
                                  '${l.nativeName} · ${l.englishName}',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _language = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      AppTextField(
                        controller: _allergiesCtrl,
                        labelText: 'Allergies (optional, comma separated)',
                        hintText: 'e.g. Penicillin, Peanuts',
                        prefixIcon: LucideIcons.shieldAlert,
                      ),
                      const SizedBox(height: 12),
                      AppTextField(
                        controller: _conditionsCtrl,
                        labelText: 'Conditions (optional, comma separated)',
                        hintText: 'e.g. Diabetes, Hypertension',
                        prefixIcon: LucideIcons.heartPulse,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                AppButton.primary(
                  expand: true,
                  isLoading: _saving,
                  icon: LucideIcons.check,
                  label: existing == null ? 'Save Member' : 'Save Changes',
                  onPressed: () => _save(existing),
                ),

                if (existing != null) ...[
                  const SizedBox(height: 10),
                  AppButton.danger(
                    expand: true,
                    icon: LucideIcons.trash2,
                    label: 'Delete Member Profile',
                    onPressed: () => _confirmDelete(existing!),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
