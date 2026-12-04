import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../../core/ai/ai_agent_router.dart';
import '../../../core/ai/assistant_models.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/local_intent_router.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/voice_service.dart' show speechLocale;
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_ai_orb.dart';
import '../../tracker/presentation/assistant_tracker_flow.dart';
import 'assistant_screen.dart';

/// Structured outcome from executing a quick voice or text command.
@immutable
class HecwaCommandResult {
  const HecwaCommandResult({
    required this.title,
    required this.detail,
    this.executedAction = true,
    this.navigateToRoute,
    this.chatPrompt,
  });

  final String title;
  final String detail;
  final bool executedAction;
  final String? navigateToRoute;
  final String? chatPrompt;
}

/// Real command executor powering the long-press in-screen Hecwa AI overlay.
/// Executes live in-app actions (theme, language, dose logging,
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
    final lower = text
        .toLowerCase()
        .replaceFirst(RegExp(r'^please\s+'), '')
        .replaceFirst(RegExp(r'[.!]+$'), '')
        .trim();

    if (text.isEmpty) {
      return const HecwaCommandResult(
        title: 'Say or type a command',
        detail: 'Try "dark mode", "how many people", "Ammi food update", or "mark dose taken".',
        executedAction: false,
      );
    }

    // Use the full conversation for emergency cards, sources and tracker
    // review. A navigation keyword inside these requests is never a command.
    if (EmergencyRedFlagGate.isEmergency(text) ||
        isExplicitAssistantLookup(text) ||
        AssistantTrackerFlow.requestFor(text) != null) {
      return HecwaCommandResult(
        title: 'Opening Hecwa AI',
        detail: '',
        chatPrompt: text,
      );
    }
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
        );
    if (localOutcome != null) {
      if (localOutcome.mutatedProfiles) {
        ref.invalidate(familyProfilesProvider);
        ref.invalidate(activeProfileHealthMemoriesProvider);
        ref.invalidate(unsyncedCountProvider);
      }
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
        executedAction: !localOutcome.toolName.endsWith('_clarification'),
        detail: localOutcome.reply,
        navigateToRoute: localOutcome.navigateToRoute,
      );
    }

    // Record actions use the same router as chat.
    final canAct = allowsAssistantAction(text);
    if (canAct &&
        RegExp(
          r'^(?:(?:toggle|enable|disable|turn on|turn off) )?(?:bara text|large text|big font|large font)(?: on| off)?$',
        ).hasMatch(lower)) {
      return const HecwaCommandResult(
        title: 'Text size',
        detail: 'App-wide text scaling is unavailable.',
        executedAction: false,
      );
    }

    if (canAct &&
        RegExp(r'^(?:refresh|update) (?:my )?(?:food|diet)(?: guide)?$')
            .hasMatch(lower)) {
      final profile = activeProfileForLocal;
      if (profile != null) {
        if (needsSelfProfile(text, profile)) {
          return const HecwaCommandResult(
            title: 'Which family member?',
            detail: 'Select your own profile before refreshing your guide.',
            executedAction: false,
          );
        }
        final isOnline =
            ref.read(connectivityOnlineProvider).valueOrNull ?? true;
        await ref
            .read(cloudAgentServiceProvider)
            .refreshDietGuide(
              profile: profile,
              languageCode: aiLangCode,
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

    final profile = activeProfileForLocal ?? AiAgentRouter.generalChat;
    final isOnline = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
    final reply = await ref
        .read(aiAgentRouterProvider)
        .sendMessage(
          message: text,
          profile: profile,
          languageCode: aiLangCode,
          history: const [],
          isOnline: isOnline,
        );
    if (reply.memorySavedNotice != null) {
      ref.invalidate(familyProfilesProvider);
      ref.invalidate(activeProfileHealthMemoriesProvider);
      ref.invalidate(unsyncedCountProvider);
    }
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
  late final _speech = ref.read(assistantDictationProvider);

  HecwaOrbMode _mode = HecwaOrbMode.idle;
  int _speechRun = 0;
  bool _isListening = false;
  bool _running = false;
  double _soundLevel = 0.0;
  HecwaCommandResult? _result;

  static const _quickChips = [
    ('Dark Mode', 'Toggle dark mode'),
    ('Mark Dose Taken', 'Mark next dose taken'),
    ('Open Scan', 'Open scan'),
    ('Open Records', 'Open records'),
  ];

  @override
  void dispose() {
    _speechRun++;
    if (_isListening) unawaited(_speech.cancel());
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    if (_running) return;
    final run = ++_speechRun;
    bool current() => mounted && run == _speechRun;
    void done({bool error = false}) {
      if (!current()) return;
      if (error) _speechRun++;
      setState(() {
        _isListening = false;
        _soundLevel = 0;
        _mode = HecwaOrbMode.idle;
        if (error) {
          _result = const HecwaCommandResult(
            title: 'Voice unavailable',
            detail: 'Try again or type your command.',
            executedAction: false,
          );
        }
      });
    }

    if (_isListening) {
      done();
      await _speech.cancel();
      return;
    }
    final lang = ref.read(assistantLanguageProvider).code;
    setState(() {
      _isListening = true;
      _mode = HecwaOrbMode.listening;
      _result = null;
    });
    try {
      final available = await _speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
      );
      if (!current()) return;
      if (!available) {
        done(error: true);
        return;
      }
      // The shared recognizer only initializes once. Attach fresh callbacks
      // when returning from chat or a previous dictation session.
      _speech.statusListener = (status) {
        if (status == 'done' || status == 'notListening') done();
      };
      _speech.errorListener = (_) => done(error: true);

      await _speech.listen(
        onSoundLevelChange: (lvl) {
          if (!current()) return;
          setState(() => _soundLevel = ((lvl + 2) / 12).clamp(0.0, 1.0));
        },
        onResult: (res) {
          if (!current()) return;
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
          localeId: speechLocale(lang),
          partialResults: true,
          listenMode: ListenMode.confirmation,
          pauseFor: const Duration(seconds: 2),
          listenFor: const Duration(seconds: 15),
        ),
      );
    } catch (_) {
      done(error: true);
    }
  }

  Future<void> _executeCommand([String? preset]) async {
    final command = (preset ?? _ctrl.text).trim();
    if (command.isEmpty || _running) return;

    final currentlyDark = context.isDark;
    // Invalidate late speech callbacks before awaiting anything. Final
    // results and manual Send must never execute the same command twice.
    _speechRun++;
    final listening = _isListening;
    _isListening = false;
    setState(() {
      _running = true;
      _mode = HecwaOrbMode.thinking;
      _soundLevel = 0.0;
    });
    _ctrl.clear();

    try {
      if (listening) await _speech.cancel();
      if (!mounted) return;
      final outcome = await HecwaCommandExecutor.execute(
        ref: ref,
        rawCommand: command,
        currentlyDark: currentlyDark,
      );
      if (!mounted) return;
      HapticFeedback.lightImpact();

      if (outcome.chatPrompt != null) {
        // Keep the user's health question out of browser history and URLs.
        final navigator = Navigator.of(context);
        navigator.pop();
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => AssistantScreen(initialPrompt: outcome.chatPrompt),
          ),
        );
        return;
      }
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
    } catch (_) {
      if (mounted) {
        setState(() {
          _mode = HecwaOrbMode.idle;
          _result = const HecwaCommandResult(
            title: 'Couldn’t finish this request',
            detail: 'Check your records before trying again.',
            executedAction: false,
          );
        });
      }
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
                                              variant:
                                                  AppTextVariant.titleSmall,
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
                                        _result?.detail ?? 'Tap orb to speak or give a command right on this screen',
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
                                      hintText: _isListening ? 'Listening…' : 'Ask a health question or give a command',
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
