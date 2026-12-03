import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../../core/ai/ai_agent_router.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/local_intent_router.dart';
import '../../../core/database/local_db_repository.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/tracker_and_vital_analytics.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/utils/hecwa_id.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_ai_orb.dart';

/// Structured outcome from executing a quick voice or text command.
@immutable
class HecwaCommandResult {
  const HecwaCommandResult({
    required this.title,
    required this.detail,
    this.executedAction = true,
    this.navigateToRoute,
  });

  final String title;
  final String detail;
  final bool executedAction;
  final String? navigateToRoute;
}

/// Real command executor powering the long-press in-screen Hecwa AI overlay.
/// Executes live in-app actions (theme, language, Bara Text, dose logging,
/// vitals, profile switch, diet refresh, navigation) or falls back to Hecwa AI.
class HecwaCommandExecutor {
  HecwaCommandExecutor._();

  static Future<FamilyProfile?> _resolveActiveProfile(WidgetRef ref) async {
    final existing = ref.read(activeProfileProvider);
    if (existing != null) return existing;
    final loaded = await ref.read(familyProfilesProvider.future);
    if (loaded.isEmpty) return null;
    final activeId = ref.read(activeProfileIdProvider);
    return loaded.firstWhere(
      (p) => p.id == activeId,
      orElse: () => loaded.first,
    );
  }

  static Future<HecwaCommandResult> execute({
    required WidgetRef ref,
    required String rawCommand,
    required bool currentlyDark,
  }) async {
    final text = rawCommand.trim();
    final lower = text.toLowerCase();

    if (text.isEmpty) {
      return const HecwaCommandResult(
        title: 'Say or type a command',
        detail:
            'Try "dark mode", "how many people", "Ammi food update", or "mark dose taken".',
        executedAction: false,
      );
    }

    // 0. Unified Tier-1 Local Intent & Vault Router (Theme, Family Count,
    //    Schedules, Food Updates, Profile Switch, AI Language, Doses, Vitals)
    final activeProfileForLocal = await _resolveActiveProfile(ref);
    final aiLangCode = ref.read(assistantLanguageProvider).code;
    final localOutcome = await ref
        .read(localIntentRouterProvider)
        .tryExecute(
          rawMessage: text,
          activeProfile: activeProfileForLocal,
          currentlyDark: currentlyDark,
          languageCode: aiLangCode,
          onSetTheme: (mode) =>
              ref.read(appSettingsProvider.notifier).setThemeMode(mode),
          onToggleTheme: () => ref
              .read(appSettingsProvider.notifier)
              .toggleDarkMode(currentlyDark: currentlyDark),
          onSetAssistantLanguage: (lang) =>
              ref.read(assistantLanguageOverrideProvider.notifier).state = lang,
          onSelectProfile: (id) =>
              ref.read(activeProfileIdProvider.notifier).state = id,
          allowNavigation: false,
        );
    if (localOutcome != null) {
      if (localOutcome.mutatedVitals) {
        ref.invalidate(activeProfileVitalsProvider);
        ref.invalidate(unsyncedCountProvider);
      }
      if (localOutcome.mutatedDoses) {
        ref.invalidate(activeProfileDoseLogsProvider);
        ref.invalidate(activeProfileMedicationsProvider);
        ref.invalidate(unsyncedCountProvider);
      }
      return HecwaCommandResult(
        title: localOutcome.title,
        detail: localOutcome.reply,
        navigateToRoute: localOutcome.navigateToRoute,
      );
    }

    // 1. Theme Mode Commands
    if (lower.contains('dark mode') ||
        lower.contains('night mode') ||
        lower.contains('dark theme')) {
      await ref
          .read(appSettingsProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      return const HecwaCommandResult(
        title: 'Dark Mode Enabled',
        detail: 'Switched to Hecwa\'s deep emerald dark theme.',
      );
    }
    if (lower.contains('light mode') ||
        lower.contains('day mode') ||
        lower.contains('light theme')) {
      await ref
          .read(appSettingsProvider.notifier)
          .setThemeMode(ThemeMode.light);
      return const HecwaCommandResult(
        title: 'Light Mode Enabled',
        detail: 'Switched to Hecwa\'s clinical light theme.',
      );
    }
    if (lower.contains('toggle theme') || lower.contains('switch theme')) {
      await ref
          .read(appSettingsProvider.notifier)
          .toggleDarkMode(currentlyDark: currentlyDark);
      return HecwaCommandResult(
        title: currentlyDark ? 'Light Mode Enabled' : 'Dark Mode Enabled',
        detail: 'Theme updated right on this screen.',
      );
    }

    // 2. Bara Text / Large Font Commands
    if (lower.contains('bara text') ||
        lower.contains('large text') ||
        lower.contains('big font') ||
        lower.contains('large font')) {
      final currentBara = ref.read(appSettingsProvider).baraText;
      final nextVal = lower.contains('off') || lower.contains('disable')
          ? false
          : (lower.contains('on') || lower.contains('enable')
                ? true
                : !currentBara);
      await ref.read(appSettingsProvider.notifier).setBaraText(nextVal);
      return HecwaCommandResult(
        title: nextVal ? 'Bara Text Enabled' : 'Standard Text Restored',
        detail: nextVal
            ? 'Increased typography scale (1.28×) across the app.'
            : 'Returned to standard typography size.',
      );
    }

    // 3. Language Switching Commands
    final langTarget = _matchLanguage(lower);
    if (langTarget != null &&
        (lower.contains('language') ||
            lower.contains('switch') ||
            lower.contains('change') ||
            lower.contains('urdu') ||
            lower.contains('pashto') ||
            lower.contains('hindi') ||
            lower.contains('english')) &&
        text.split(RegExp(r'\s+')).length <= 5) {
      await ref.read(appSettingsProvider.notifier).setLanguage(langTarget);
      return HecwaCommandResult(
        title: 'Language: ${langTarget.englishName}',
        detail: 'Switched interface & AI voice to ${langTarget.nativeName}.',
      );
    }

    // 4. Live Vital Logging (BP or Sugar)
    final bpMatch = RegExp(
      r'(?:bp|blood\s*pressure|فشار|بلڈ\s*پریشر)[^\d]{0,16}(8\d|9\d|1\d{2}|2[0-4]\d)\s*/\s*(4\d|5\d|6\d|7\d|8\d|9\d|1[0-4]\d)',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(text);
    if (bpMatch != null) {
      final profile = await _resolveActiveProfile(ref);
      if (profile == null) {
        return const HecwaCommandResult(
          title: 'No Active Profile',
          detail: 'Add or select a family profile first to log vitals.',
          executedAction: false,
        );
      }
      final sys = double.tryParse(bpMatch.group(1)!);
      final dia = double.tryParse(bpMatch.group(2)!);
      if (sys != null && dia != null) {
        final now = DateTime.now().millisecondsSinceEpoch;
        await ref
            .read(syncServiceProvider)
            .saveVital(
              VitalRecord(
                id: HecwaId.prefixed('vital_cmd'),
                profileId: profile.id,
                type: 'bp',
                value: sys,
                secondaryValue: dia,
                unit: 'mmHg',
                source: 'chat',
                note: 'Logged via Quick AI Command',
                takenAt: now,
                updatedAt: now,
              ),
            );
        ref.invalidate(activeProfileVitalsProvider);
        ref.invalidate(unsyncedCountProvider);
        return HecwaCommandResult(
          title: 'Logged BP ${sys.toInt()}/${dia.toInt()} mmHg',
          detail: 'Saved to ${profile.name.split(' ').first}\'s Sehat File.',
        );
      }
    }

    if ((lower.contains('log') ||
            lower.contains('record') ||
            lower.contains('save') ||
            lower.startsWith('sugar') ||
            lower.startsWith('glucose')) &&
        (lower.contains('sugar') ||
            lower.contains('glucose') ||
            lower.contains('شوگر'))) {
      final numMatch = RegExp(
        r'\b([5-9]\d|[1-4]\d{2}|5[0-4]\d)\b',
      ).firstMatch(text);
      final profile = await _resolveActiveProfile(ref);
      if (numMatch != null && profile != null) {
        final val = double.tryParse(numMatch.group(1)!);
        if (val != null) {
          final now = DateTime.now().millisecondsSinceEpoch;
          await ref
              .read(syncServiceProvider)
              .saveVital(
                VitalRecord(
                  id: HecwaId.prefixed('vital_cmd'),
                  profileId: profile.id,
                  type: 'sugar',
                  value: val,
                  unit: 'mg/dL',
                  source: 'chat',
                  note: 'Logged via Quick AI Command',
                  takenAt: now,
                  updatedAt: now,
                ),
              );
          ref.invalidate(activeProfileVitalsProvider);
          ref.invalidate(unsyncedCountProvider);
          return HecwaCommandResult(
            title: 'Logged Sugar ${val.toInt()} mg/dL',
            detail: 'Saved to ${profile.name.split(' ').first}\'s Sehat File.',
          );
        }
      }
    }

    // 5. Mark Next Dose Taken / Skipped right from the current screen
    final wantsTake =
        lower.contains('taken') ||
        lower.contains('took') ||
        lower.contains('mark dose') ||
        lower.contains('take next') ||
        lower.contains('dawai le li') ||
        lower.contains('دوائی لے لی');
    final wantsSkip =
        lower.contains('skip dose') ||
        lower.contains('skip next') ||
        lower.contains('skipped');
    if (wantsTake || wantsSkip) {
      final profile = await _resolveActiveProfile(ref);
      if (profile == null) {
        return const HecwaCommandResult(
          title: 'No Active Profile',
          detail: 'Select a family profile to log medication doses.',
          executedAction: false,
        );
      }
      final localDb = ref.read(localDbProvider);
      final meds = await localDb.getMedications(profile.id);
      final logs = await localDb.getDoseLogs(profile.id);
      final today = DateTime.now();
      final slots = TrackerAnalytics.buildSlotsForDate(
        medications: meds,
        logs: logs,
        date: today,
      );
      final pending = slots.where((s) => !s.isTaken && !s.isSkipped).toList();
      if (pending.isEmpty) {
        return HecwaCommandResult(
          title: 'All Doses Complete',
          detail: slots.isEmpty
              ? 'No active medicines are scheduled today.'
              : 'All ${slots.length} scheduled doses today are already logged.',
        );
      }

      // Prefer a medicine explicitly named in the command, otherwise pick next pending.
      final targetSlot = pending.firstWhere(
        (s) =>
            lower.contains(s.medication.brand.toLowerCase()) ||
            lower.contains(s.medication.salt.toLowerCase()),
        orElse: () => pending.first,
      );
      final nextStatus = wantsSkip ? 'skipped' : 'taken';
      await ref
          .read(syncServiceProvider)
          .logDoseAction(
            medication: targetSlot.medication,
            date: today,
            slotTime: targetSlot.time,
            nextStatus: nextStatus,
            previousStatus: targetSlot.status,
          );
      ref.invalidate(activeProfileDoseLogsProvider);
      ref.invalidate(activeProfileMedicationsProvider);
      ref.invalidate(unsyncedCountProvider);
      return HecwaCommandResult(
        title: wantsSkip
            ? 'Skipped ${targetSlot.medication.brand}'
            : 'Marked ${targetSlot.medication.brand} Taken',
        detail:
            '${targetSlot.medication.strength} (${targetSlot.periodLabel}) updated live.',
      );
    }

    // 6. Switch Active Family Profile by Name / Relation
    if (lower.contains('switch to') ||
        lower.contains('select profile') ||
        lower.contains('profile ')) {
      final profiles = await ref.read(familyProfilesProvider.future);
      for (final p in profiles) {
        final first = p.name.split(' ').first.toLowerCase();
        final rel = p.relation.toLowerCase();
        if (lower.contains(first) ||
            (rel.isNotEmpty && lower.contains(rel))) {
          ref.read(activeProfileIdProvider.notifier).state = p.id;
          return HecwaCommandResult(
            title: 'Switched to ${p.name}',
            detail: '${p.relation} · Age ${p.age} is now active.',
          );
        }
      }
    }

    // 7. Refresh Personalized Food Guide
    if (lower.contains('update food') ||
        lower.contains('refresh food') ||
        lower.contains('refresh diet') ||
        lower.contains('update diet')) {
      final profile = await _resolveActiveProfile(ref);
      if (profile != null) {
        final isOnline =
            ref.read(connectivityOnlineProvider).valueOrNull ?? true;
        final lang = ref.read(appSettingsProvider).language.code;
        await ref
            .read(cloudAgentServiceProvider)
            .refreshDietGuide(
              profile: profile,
              languageCode: lang,
              isOnline: isOnline,
            );
        ref.invalidate(familyProfilesProvider);
        return HecwaCommandResult(
          title: 'Food Guide Updated',
          detail:
              'Refreshed personalized recommendations for ${profile.name.split(' ').first}.',
        );
      }
    }

    // 8. Direct Screen Navigation Commands
    final routeMatch = _matchNavigationRoute(lower);
    if (routeMatch != null) {
      return HecwaCommandResult(
        title: 'Opening ${routeMatch.$2}',
        detail: 'Navigating to ${routeMatch.$2}…',
        navigateToRoute: routeMatch.$1,
      );
    }

    // 9. General Health Query -> Execute through Hecwa AI Router inline!
    final profile = await _resolveActiveProfile(ref);
    if (profile == null) {
      return const HecwaCommandResult(
        title: 'Hecwa Quick AI',
        detail: 'Select or add a family profile to ask personalized health questions.',
        executedAction: false,
      );
    }

    final isOnline = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
    final lang = ref.read(appSettingsProvider).language.code;
    final reply = await ref
        .read(aiAgentRouterProvider)
        .sendMessage(
          message: text,
          profile: profile,
          languageCode: lang,
          history: const [],
          isOnline: isOnline,
        );
    if (reply.vitalLogged != null) {
      ref.invalidate(activeProfileVitalsProvider);
      ref.invalidate(unsyncedCountProvider);
    }
    return HecwaCommandResult(
      title: 'Hecwa AI',
      detail: reply.text,
      executedAction: true,
    );
  }

  static HecwaLanguage? _matchLanguage(String lower) {
    if (lower.contains('roman urdu')) return HecwaLanguage.romanUrdu;
    if (lower.contains('urdu') || lower.contains('اردو')) {
      return HecwaLanguage.urdu;
    }
    if (lower.contains('pashto') || lower.contains('پښتو')) {
      return HecwaLanguage.pashto;
    }
    if (lower.contains('hindi') || lower.contains('हिन्दी')) {
      return HecwaLanguage.hindi;
    }
    if (lower.contains('english')) return HecwaLanguage.english;
    return null;
  }

  static (String, String)? _matchNavigationRoute(String lower) {
    if (lower.contains('scan') || lower.contains('parchi')) {
      return ('/scan', 'Scan');
    }
    if (lower.contains('tracker') || lower.contains('schedule')) {
      return ('/tracker', 'Tracker');
    }
    if (lower.contains('settings')) {
      return ('/settings', 'Settings');
    }
    if (lower.contains('profile') || lower.contains('family')) {
      return ('/profile', 'Profile');
    }
    if (lower.contains('record') ||
        lower.contains('sehat file') ||
        lower.contains('vitals')) {
      return ('/records', 'Sehat File');
    }
    if (lower.contains('notification') || lower.contains('reminder')) {
      return ('/notifications', 'Notifications');
    }
    if (lower.contains('home') || lower.contains('dashboard')) {
      return ('/home', 'Home');
    }
    if (lower.contains('open assistant') ||
        lower.contains('full chat') ||
        lower.contains('open chat')) {
      return ('/assistant', 'Hecwa Assistant');
    }
    return null;
  }
}

/// Opens the Siri / Hey Google-style floating Hecwa AI command overlay
/// DIRECTLY OVER the current screen without navigating away.
Future<void> showHecwaQuickCommandOverlay(BuildContext context) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss Hecwa Quick AI',
    barrierColor: Colors.black.withValues(alpha: 0.40),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialogContext, _, _) => const _HecwaQuickCommandDialog(),
    transitionBuilder: (dialogContext, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.08),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _HecwaQuickCommandDialog extends ConsumerStatefulWidget {
  const _HecwaQuickCommandDialog();

  @override
  ConsumerState<_HecwaQuickCommandDialog> createState() =>
      _HecwaQuickCommandDialogState();
}

class _HecwaQuickCommandDialogState
    extends ConsumerState<_HecwaQuickCommandDialog> {
  final TextEditingController _ctrl = TextEditingController();
  final SpeechToText _speech = SpeechToText();

  HecwaOrbMode _mode = HecwaOrbMode.idle;
  bool _speechAvailable = false;
  bool _isListening = false;
  bool _running = false;
  double _soundLevel = 0.0;
  HecwaCommandResult? _result;

  static const _quickChips = [
    ('Dark Mode', 'Toggle dark mode'),
    ('Mark Dose Taken', 'Mark next dose taken'),
    ('Log BP 125/80', 'Log BP 125/80'),
    ('Open Scan', 'Open scan'),
    ('Bara Text', 'Toggle bara text'),
  ];

  @override
  void dispose() {
    if (_isListening) {
      _speech.stop();
    }
    _ctrl.dispose();
    super.dispose();
  }

  String _sttLocale(String code) => switch (code) {
    'ur' || 'ur-Latn' => 'ur_PK',
    'ps' => 'ps_AF',
    'hi' => 'hi_IN',
    _ => 'en_US',
  };

  Future<void> _toggleMic() async {
    if (_running) return;
    if (_isListening) {
      await _speech.stop();
      if (mounted) {
        setState(() {
          _isListening = false;
          _soundLevel = 0.0;
          _mode = HecwaOrbMode.idle;
        });
      }
      return;
    }

    try {
      if (!_speechAvailable) {
        _speechAvailable = await _speech.initialize(
          onStatus: (status) {
            if ((status == 'done' || status == 'notListening') && mounted) {
              setState(() {
                _isListening = false;
                _soundLevel = 0.0;
                if (!_running) _mode = HecwaOrbMode.idle;
              });
            }
          },
          onError: (_) {
            if (mounted) {
              setState(() {
                _isListening = false;
                _soundLevel = 0.0;
                _mode = HecwaOrbMode.idle;
              });
            }
          },
        );
      }

      if (!_speechAvailable) {
        if (mounted) {
          setState(() {
            _result = const HecwaCommandResult(
              title: 'Voice Unavailable',
              detail:
                  'Type a command below or tap any quick action chip to execute.',
              executedAction: false,
            );
          });
        }
        return;
      }

      final lang = ref.read(appSettingsProvider).language.code;
      setState(() {
        _isListening = true;
        _mode = HecwaOrbMode.listening;
        _result = null;
      });

      await _speech.listen(
        onSoundLevelChange: (lvl) {
          if (!mounted) return;
          setState(() => _soundLevel = ((lvl + 2) / 12).clamp(0.0, 1.0));
        },
        onResult: (res) {
          if (!mounted) return;
          setState(() {
            _ctrl.text = res.recognizedWords;
            _ctrl.selection = TextSelection.fromPosition(
              TextPosition(offset: _ctrl.text.length),
            );
          });
          if (res.finalResult && res.recognizedWords.trim().isNotEmpty) {
            unawaited(_executeCommand(res.recognizedWords));
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: _sttLocale(lang),
          partialResults: true,
          listenMode: ListenMode.confirmation,
          pauseFor: const Duration(seconds: 2),
          listenFor: const Duration(seconds: 15),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _isListening = false;
          _mode = HecwaOrbMode.idle;
        });
      }
    }
  }

  Future<void> _executeCommand([String? preset]) async {
    final command = (preset ?? _ctrl.text).trim();
    if (command.isEmpty || _running) return;

    final currentlyDark = context.isDark;
    if (_isListening) {
      await _speech.stop();
      _isListening = false;
    }

    if (!mounted) return;
    setState(() {
      _running = true;
      _mode = HecwaOrbMode.thinking;
      _soundLevel = 0.0;
    });
    _ctrl.clear();

    try {
      final outcome = await HecwaCommandExecutor.execute(
        ref: ref,
        rawCommand: command,
        currentlyDark: currentlyDark,
      );
      if (!mounted) return;
      HapticFeedback.lightImpact();

      if (outcome.navigateToRoute != null) {
        final router = GoRouter.maybeOf(context);
        Navigator.of(context).pop();
        if (router != null) {
          final target = outcome.navigateToRoute!;
          if (target == '/assistant' ||
              target == '/settings' ||
              target == '/notifications') {
            router.push(target);
          } else {
            router.go(target);
          }
        }
        return;
      }

      setState(() {
        _result = outcome;
        _mode = HecwaOrbMode.speaking;
      });
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;
    final isDark = context.isDark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    final statusText = _running
        ? 'Executing command…'
        : _isListening
        ? 'Listening… speak now'
        : _result != null
        ? _result!.title
        : 'Hecwa Quick AI';

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // 1. Siri / Hey Google-style animated luminous screen-edge glow
          Positioned.fill(
            child: HecwaAiWakeEdgeGlow(mode: _mode, level: _soundLevel),
          ),

          // 2. Tap-outside translucent backdrop to close without leaving current screen
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => Navigator.of(context).pop(),
              child: const SizedBox.expand(),
            ),
          ),

          // 3. Floating Quick-Command Dock docked over the bottom of current screen
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(30),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        decoration: BoxDecoration(
                          color: tokens.surfaceElevated.withValues(
                            alpha: isDark ? 0.92 : 0.95,
                          ),
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(
                            color: colors.primary.withValues(
                              alpha: isDark ? 0.42 : 0.25,
                            ),
                            width: 1.4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: colors.primary.withValues(alpha: 0.24),
                              blurRadius: 28,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Top Row: Animated Hecwa AI Wake Orb + Live Status + Close
                            Row(
                              children: [
                                HecwaAiOrb(
                                  size: 62,
                                  mode: _mode,
                                  readLevel: () => _soundLevel,
                                  onTap: _toggleMic,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          if (_result != null &&
                                              _result!.executedAction) ...[
                                            Icon(
                                              LucideIcons.circleCheck,
                                              size: 15,
                                              color: tokens.safeForeground,
                                            ),
                                            const SizedBox(width: 5),
                                          ],
                                          Expanded(
                                            child: AppText(
                                              statusText,
                                              variant: AppTextVariant.titleSmall,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              color: tokens.textPrimary,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      AppText(
                                        _result?.detail ??
                                            'Tap orb to speak or give a command right on this screen',
                                        variant: AppTextVariant.bodySmall,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        color: tokens.textSecondary,
                                        height: 1.35,
                                      ),
                                    ],
                                  ),
                                ),
                                AppIconButton(
                                  compact: true,
                                  tooltip: 'Close',
                                  onPressed: () => Navigator.of(context).pop(),
                                  icon: LucideIcons.x,
                                  iconSize: 18,
                                  color: tokens.textMuted,
                                ),
                              ],
                            ),

                            const SizedBox(height: 12),

                            // One-tap Quick Command Chips
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(),
                              child: Row(
                                children: _quickChips.map((chip) {
                                  return Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      end: 8,
                                    ),
                                    child: AppChip(
                                      label: chip.$1,
                                      selected: true,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 6,
                                      ),
                                      onTap: _running
                                          ? null
                                          : () => _executeCommand(chip.$2),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),

                            const SizedBox(height: 12),

                            // Command Input Bar (Voice Mic + Command Field + Execute Button)
                            Container(
                              padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                              decoration: BoxDecoration(
                                color: tokens.slotBackground,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: tokens.subtleBorder),
                              ),
                              child: Row(
                                children: [
                                  AppIconButton(
                                    compact: true,
                                    tooltip: _isListening
                                        ? 'Stop listening'
                                        : 'Speak command',
                                    onPressed: _running ? null : _toggleMic,
                                    icon: _isListening
                                        ? LucideIcons.micOff
                                        : LucideIcons.mic,
                                    iconSize: 18,
                                    color: _isListening
                                        ? tokens.dangerForeground
                                        : colors.primary,
                                  ),
                                  Expanded(
                                    child: AppTextField(
                                      controller: _ctrl,
                                      borderless: true,
                                      textInputAction: TextInputAction.send,
                                      onSubmitted: (_) => _executeCommand(),
                                      hintText: _isListening
                                          ? 'Listening…'
                                          : 'Give a command (e.g. Dark Mode, Log BP 125/80)…',
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 10,
                                          ),
                                    ),
                                  ),
                                  BouncyTap(
                                    scale: 0.9,
                                    enabled: !_running,
                                    onTap: _running ? null : _executeCommand,
                                    child: Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: _running
                                            ? tokens.textMuted
                                            : colors.primary,
                                        shape: BoxShape.circle,
                                      ),
                                      child: _running
                                          ? const Padding(
                                              padding: EdgeInsets.all(10),
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(
                                              LucideIcons.arrowUp,
                                              size: 18,
                                              color: Colors.white,
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
