import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/health_memory_engine.dart';
import '../../../core/ai/hecwa_agent_toolkit.dart';
import '../../../core/ai/live_health_session.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_ai_orb.dart';
import 'live_camera_view.dart';
import 'live_caption_direction.dart';
import 'voice_waveform.dart';

/// Full-screen Hecwa Online Live Voice & Camera screen.
/// Adapts cleanly to Light and Dark modes using Hecwa's emerald-teal palette.
class LiveTalkScreen extends ConsumerStatefulWidget {
  const LiveTalkScreen({super.key, this.startWithCamera = false});

  /// When true (e.g. launched from Chat's "+" → "Live Camera"), automatically
  /// opens the camera and starts a live voice + vision session.
  final bool startWithCamera;

  @override
  ConsumerState<LiveTalkScreen> createState() => _LiveTalkScreenState();
}

class _LiveTalkScreenState extends ConsumerState<LiveTalkScreen>
    with WidgetsBindingObserver {
  final _levels = VoiceLevels();
  final _cameraKey = GlobalKey<LiveCameraViewState>();
  final _turns = <({String text, bool user})>[];

  LiveHealthSession? _live;
  bool _connecting = false;
  late bool _camera = widget.startWithCamera;
  bool _micMuted = false;
  bool _speakerMuted = false;
  bool _showCaptions = true;
  int _sessionId = 0;
  String _status = 'Ready to talk';
  String? _error;

  bool get _active => _live != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.startWithCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final canCamera =
            !kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS);
        if (!canCamera) {
          setState(() {
            _camera = false;
            _error = 'Live camera is available on Android and iOS devices. You can still use Live Voice here.';
          });
          return;
        }
        unawaited(_start());
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stop(notify: false));
    _levels.dispose();
    super.dispose();
  }

  String _buildPatientContext() {
    final profile = ref.read(activeProfileProvider);
    if (profile == null) return '';
    final meds =
        ref.read(activeProfileMedicationsProvider).valueOrNull ?? const [];
    final memories =
        ref.read(activeProfileHealthMemoriesProvider).valueOrNull ?? const [];
    final activeMeds = meds
        .where((m) => m.active)
        .take(5)
        .map((m) => '${m.brand} (${m.salt} ${m.strength}, ${m.doseCode})')
        .join('; ');
    final memoryNote = HealthMemoryEngine.formatMemoriesForPrompt(
      memories,
      maxItems: 4,
    );
    return 'Patient: ${profile.name} (${profile.relation}, Age ${profile.age}, ${profile.gender}). '
        'Conditions: ${profile.conditions.isEmpty ? 'None' : profile.conditions.join(', ')}. '
        'Allergies: ${profile.allergies.isEmpty ? 'None' : profile.allergies.join(', ')}. '
        'Active medicines: ${activeMeds.isEmpty ? 'None' : activeMeds}. '
        'Saved memories: $memoryNote.';
  }

  Future<void> _start() async {
    if (_active || _connecting) return;
    final online = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
    final lang = ref.read(assistantLanguageProvider);
    final profile = ref.read(activeProfileProvider);
    final run = ++_sessionId;

    if (!online) {
      setState(() {
        _error = 'Live Voice requires an internet connection. Please connect to Wi-Fi or mobile data and try again.';
      });
      return;
    }

    setState(() {
      _turns.clear();
      _connecting = true;
      _error = null;
      _micMuted = false;
      _speakerMuted = false;
      _status = 'Connecting live voice…';
    });

    try {
      final session = ref.read(liveHealthSessionFactoryProvider)(
        onCaption: (text, user, newTurn) => _append(run, text, user, newTurn),
        onLevel: (level) {
          if (run == _sessionId) _levels.add(level);
        },
        onEnded: (message) {
          if (run == _sessionId) unawaited(_stop(error: message));
        },
      );
      session.onState = (state) {
        if (mounted && run == _sessionId && !_micMuted) {
          setState(() => _status = state);
        }
      };
      session.onToolCall = (toolName, _) async {
        if (!mounted ||
            run != _sessionId ||
            profile == null ||
            ref.read(activeProfileProvider)?.id != profile.id ||
            !canExecuteLiveHealthTool(toolName)) {
          return {'ok': false, 'error': 'Live profile or action unavailable'};
        }
        try {
          final toolkit = ref.read(hecwaAgentToolkitProvider);
          final res = await toolkit.executeTool(
            name: toolName,
            args: const {},
            activeProfile: profile,
            languageCode: lang.code,
          );
          if (!mounted ||
              run != _sessionId ||
              ref.read(activeProfileProvider)?.id != profile.id) {
            return {'ok': false, 'error': 'Live profile changed'};
          }
          final summary = res.responseMap['activeProfileSummary'];
          if (!res.ok || summary is! String || summary.trim().isEmpty) {
            return {
              'ok': false,
              'error': 'No selected-profile overview available',
            };
          }
          // The shared toolkit may also return other members' metadata.
          // Live only needs the selected person's records.
          return {'ok': true, 'activeProfileSummary': summary};
        } catch (_) {
          return {'ok': false, 'error': 'Could not read health records'};
        }
      };
      _live = session;
      await session.start(
        lang.englishName,
        patientContext: _buildPatientContext(),
      );
      if (run != _sessionId) return;
      setState(() {
        _connecting = false;
        _status = 'Listening…';
      });
    } catch (error) {
      if (run != _sessionId) return;
      debugPrint('LiveTalkScreen._start error: $error');
      await _stop(
        error: error is StateError ? error.message : 'Could not connect Live Voice right now. Please check your internet connection and try again.',
      );
    }
  }

  void _append(int run, String text, bool user, bool newTurn) {
    if (!mounted || run != _sessionId || text.isEmpty) return;
    setState(() {
      if (newTurn || _turns.isEmpty || _turns.last.user != user) {
        _turns.add((text: text, user: user));
        if (_turns.length > 6) _turns.removeAt(0);
      } else {
        _turns[_turns.length - 1] = (
          text: '${_turns.last.text}$text',
          user: user,
        );
      }
    });
  }

  Future<void> _stop({String? error, bool notify = true}) async {
    _sessionId++;
    final live = _live;
    _live = null;
    if (notify && mounted) {
      setState(() {
        _connecting = false;
        _camera = false;
        _turns.clear();
        _micMuted = false;
        _speakerMuted = false;
        _status = 'Ready to talk';
        if (error != null) _error = error;
      });
    }
    _levels.reset();
    if (live != null) {
      await live.close();
    }
  }

  void _toggleCamera() {
    if (!_active) {
      setState(() => _camera = !_camera);
      unawaited(_start());
      return;
    }
    setState(() => _camera = !_camera);
  }

  void _toggleMicMute() {
    if (!_active) return;
    final next = !_micMuted;
    setState(() {
      _micMuted = next;
      _status = next ? 'Mic muted' : 'Listening…';
    });
    _live?.setMicMuted(next);
  }

  void _toggleSpeakerMute() {
    final next = !_speakerMuted;
    setState(() => _speakerMuted = next);
    _live?.setSpeakerMuted(next);
  }

  void _openFilterSheet() {
    final isDark = context.isDark;
    final surface = isDark ? const Color(0xFF141918) : Colors.white;
    final tileBg = isDark ? const Color(0xFF1E2523) : const Color(0xFFF1F5F3);
    final primary = context.colors.primary;
    final canCamera =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    AppBottomSheet.show<void>(
      context: context,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => Consumer(
          builder: (context, sheetRef, _) {
            final aiLang = sheetRef.watch(assistantLanguageProvider);

            return AppBottomSheet(
              title: 'Voice Filters & Options',
              subtitle: 'Live Voice & real-time camera vision',
              backgroundColor: surface,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Live camera quick toggle
                    _LiveSheetTile(
                      icon: _camera ? LucideIcons.videoOff : LucideIcons.camera,
                      label: _camera ? 'Stop camera' : 'Live camera',
                      background: tileBg,
                      active: _camera,
                      primary: primary,
                      onTap: canCamera
                          ? () {
                              Navigator.pop(sheetCtx);
                              _toggleCamera();
                            }
                          : () {
                              Navigator.pop(sheetCtx);
                              AppSnackBar.show(
                                context,
                                'Live camera works on Android and iOS devices.',
                              );
                            },
                    ),
                    const SizedBox(height: 18),
                    AppText(
                      'Starting language',
                      variant: AppTextVariant.labelLarge,
                      color: context.colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                    if (_active || _connecting) ...[
                      const SizedBox(height: 4),
                      AppText(
                        'Applies to the next call. You can ask Hecwa to switch languages during this call.',
                        variant: AppTextVariant.bodySmall,
                        color: context.colors.onSurfaceVariant,
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final lang in HecwaLanguage.values)
                          AppChip(
                            selected: aiLang == lang,
                            label: lang.nativeName,
                            onTap: () {
                              sheetRef
                                      .read(
                                        assistantLanguageOverrideProvider
                                            .notifier,
                                      )
                                      .state =
                                  lang;
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const AppDivider(),
                    const SizedBox(height: 6),
                    AppListTile.toggle(
                      leadingIcon: _speakerMuted
                          ? LucideIcons.volumeX
                          : LucideIcons.volume2,
                      title: 'Mute Speaker',
                      subtitle: _speakerMuted
                          ? 'Spoken replies muted (captions still update)'
                          : 'AI speaks replies aloud',
                      toggleValue: _speakerMuted,
                      onToggleChanged: (_) {
                        _toggleSpeakerMute();
                        setSheetState(() {});
                      },
                    ),
                    AppListTile.toggle(
                      leadingIcon: LucideIcons.captions,
                      title: 'Show Live Captions',
                      subtitle: 'Display spoken transcript on screen',
                      toggleValue: _showCaptions,
                      onToggleChanged: (next) {
                        setState(() => _showCaptions = next);
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final aiLang = ref.watch(assistantLanguageProvider);
    final isDark = context.isDark;
    final primary = context.colors.primary;
    final colors = context.hecwaColors;

    final showCameraFullBleed = _active && !_connecting && _camera;
    final canCamera =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    final primaryActionLabel = _connecting
        ? 'Cancel connection'
        : _active
        ? 'End conversation'
        : 'Start conversation';

    final latestTurn = _turns.isNotEmpty ? _turns.last : null;
    final lowerStatus = _status.toLowerCase();
    final orbMode =
        _connecting ||
            lowerStatus.contains('think') ||
            lowerStatus.contains('connect') ||
            lowerStatus.contains('checking')
        ? HecwaOrbMode.thinking
        : (_active && lowerStatus.contains('speak'))
        ? HecwaOrbMode.speaking
        : (_active && !_micMuted)
        ? HecwaOrbMode.listening
        : HecwaOrbMode.idle;

    return Scaffold(
      backgroundColor: showCameraFullBleed
          ? Colors.black
          : (isDark ? const Color(0xFF070A09) : const Color(0xFFF8FAF9)),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Background: Full-Bleed Camera (Screenshot 3) OR Horizon Glow (Screenshot 2)
          if (showCameraFullBleed) ...[
            LiveCameraView(
              key: _cameraKey,
              onFrame: _live?.sendFrame,
              onFailure: () {
                if (mounted) {
                  setState(() {
                    _camera = false;
                    _error =
                        'Camera could not open. You can still talk by voice.';
                  });
                }
              },
            ),
            // Soft top & bottom scrims over live video for razor-sharp legibility
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 130,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.62),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: 220,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.78),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ] else
            HecwaHorizonGlow(
              intensity: _active ? 1.35 : 0.95,
              levelListenable: _levels,
              readLevel: () =>
                  _levels.samples.isEmpty ? 0.0 : _levels.samples.last,
              child: const SizedBox.expand(),
            ),

          // 2. Foreground Chrome & Controls
          SafeArea(
            child: Column(
              children: [
                // Top Control Row (Screenshots 2 & 3)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    children: [
                      if (!showCameraFullBleed)
                        AppIconButton(
                          tooltip: 'Back',
                          onPressed: () async {
                            await _stop();
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          icon: LucideIcons.arrowLeft,
                          iconSize: 22,
                          color: context.colors.onSurface,
                        ),
                      if (showCameraFullBleed)
                        const Expanded(
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(start: 6),
                            child: AppText(
                              'Camera shared. Hold the label steady in good light.',
                              variant: AppTextVariant.bodySmall,
                              color: Colors.white,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      if (showCameraFullBleed) ...[
                        _TopFloatingCircle(
                          icon: LucideIcons.refreshCw,
                          tooltip: 'Flip camera',
                          onTap: () => _cameraKey.currentState?.switchCamera(),
                        ),
                        const SizedBox(width: 8),
                      ],
                      // Single unified Filter icon holding Language, Mute Speaker, Captions & Engine options
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: showCameraFullBleed
                            ? BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.58),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              )
                            : null,
                        child: AppIconButton(
                          tooltip: 'Voice filters',
                          onPressed: _openFilterSheet,
                          icon: LucideIcons.slidersHorizontal,
                          iconSize: 20,
                          showBadgeDot: _speakerMuted,
                          badgeColor: colors.dangerForeground,
                          color: showCameraFullBleed
                              ? Colors.white
                              : context.colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),

                // Center Stage (Animated Gradient Pixel Sphere Orb + Status when camera is off)
                Expanded(
                  child: showCameraFullBleed
                      ? const SizedBox.expand()
                      : Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                HecwaPixelOrb(
                                  size: 168,
                                  mode: orbMode,
                                  levelListenable: _levels,
                                  readLevel: () => _levels.samples.isEmpty
                                      ? 0.0
                                      : _levels.samples.last,
                                  onTap: (_active || _connecting)
                                      ? () => _stop()
                                      : _start,
                                ),
                                const SizedBox(height: 14),
                                AppText(
                                  _active
                                      ? _status
                                      : (_connecting
                                            ? 'Connecting…'
                                            : 'What should we focus\non?'),
                                  variant: AppTextVariant.headlineMedium,
                                  textAlign: TextAlign.center,
                                  fontWeight: FontWeight.w400,
                                  height: 1.22,
                                  letterSpacing: -0.5,
                                ),
                                const SizedBox(height: 10),
                                AppText(
                                  'Live Voice · ${aiLang.nativeName}',
                                  variant: AppTextVariant.bodySmall,
                                  color: context.colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                                if (_active) ...[
                                  const SizedBox(height: 22),
                                  VoiceWaveform(
                                    levels: _levels,
                                    unmetered: kIsWeb,
                                  ),
                                ],
                                if (_error != null) ...[
                                  const SizedBox(height: 18),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.dangerBackground,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: AppText(
                                      _error!,
                                      variant: AppTextVariant.bodySmall,
                                      textAlign: TextAlign.center,
                                      color: colors.dangerForeground,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                ),

                // Floating Translucent Caption Card
                if (_showCaptions && latestTurn != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxWidth: 640),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: showCameraFullBleed
                            ? Colors.black.withValues(alpha: 0.62)
                            : (isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.white.withValues(alpha: 0.90)),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: showCameraFullBleed
                              ? Colors.white.withValues(alpha: 0.14)
                              : (isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.06)),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppText(
                            latestTurn.user ? 'You' : 'Hecwa',
                            variant: AppTextVariant.labelSmall,
                            color: showCameraFullBleed
                                ? const Color(0xFF6EE7B7)
                                : primary,
                            fontWeight: FontWeight.w700,
                          ),
                          const SizedBox(height: 4),
                          Directionality(
                            textDirection: liveCaptionDirection(
                              latestTurn.text,
                              fallback: aiLang.textDirection,
                            ),
                            child: SizedBox(
                              width: double.infinity,
                              child: AppText(
                                latestTurn.text,
                                variant: AppTextVariant.bodyLarge,
                                textAlign: TextAlign.start,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                color: showCameraFullBleed
                                    ? Colors.white
                                    : context.colors.onSurface,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Crisp Action Label right above the Orb
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GestureDetector(
                    onTap: (_active || _connecting) ? () => _stop() : _start,
                    child: AppText(
                      primaryActionLabel,
                      variant: AppTextVariant.labelMedium,
                      color: showCameraFullBleed
                          ? Colors.white.withValues(alpha: 0.85)
                          : context.colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),

                // 3. Signature Gemini Live 5-Control Bottom Dock (Screenshots 2 & 3)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // 1. Voice Filters sheet (Language, Speaker, Captions, Engine)
                        _DockCircleButton(
                          icon: LucideIcons.slidersHorizontal,
                          tooltip: 'Voice filters',
                          darkBackdrop: showCameraFullBleed,
                          onTap: _openFilterSheet,
                        ),

                        // 2. Camera Toggle
                        _DockCircleButton(
                          icon: _camera
                              ? LucideIcons.video
                              : LucideIcons.videoOff,
                          tooltip: 'Share camera',
                          active: _camera,
                          darkBackdrop: showCameraFullBleed,
                          onTap: canCamera ? _toggleCamera : null,
                        ),

                        // 3. Center Glowing Living Emerald Pill Orb
                        HecwaLivePillOrb(
                          active: _active,
                          connecting: _connecting,
                          semanticsLabel: primaryActionLabel,
                          levelListenable: _levels,
                          readLevel: () => _levels.samples.isEmpty
                              ? 0.0
                              : _levels.samples.last,
                          onTap: (_active || _connecting)
                              ? () => _stop()
                              : _start,
                        ),

                        // 4. Mic Mute / Unmute
                        _DockCircleButton(
                          icon: _micMuted
                              ? LucideIcons.micOff
                              : LucideIcons.mic,
                          tooltip: _micMuted
                              ? 'Unmute microphone'
                              : 'Mute microphone',
                          active: _micMuted,
                          darkBackdrop: showCameraFullBleed,
                          onTap: _active ? _toggleMicMute : _start,
                        ),

                        // 5. Close (X)
                        _DockCircleButton(
                          icon: LucideIcons.x,
                          tooltip: 'Close live voice',
                          darkBackdrop: showCameraFullBleed,
                          onTap: () async {
                            await _stop();
                            if (context.mounted) Navigator.of(context).pop();
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DockCircleButton extends StatelessWidget {
  const _DockCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.darkBackdrop = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final bool darkBackdrop;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark || darkBackdrop;
    final primary = context.colors.primary;
    final bg = active
        ? primary
        : (isDark
              ? Colors.white.withValues(alpha: 0.13)
              : Colors.black.withValues(alpha: 0.07));
    final fg = active
        ? Colors.white
        : (isDark ? Colors.white : context.colors.onSurface);

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: onTap == null ? bg.withValues(alpha: 0.4) : bg,
          ),
          child: Icon(
            icon,
            size: 20,
            color: onTap == null ? fg.withValues(alpha: 0.35) : fg,
          ),
        ),
      ),
    );
  }
}

class _TopFloatingCircle extends StatelessWidget {
  const _TopFloatingCircle({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.58),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Icon(icon, size: 20, color: Colors.white),
        ),
      ),
    );
  }
}

class _LiveSheetTile extends StatelessWidget {
  const _LiveSheetTile({
    required this.icon,
    required this.label,
    required this.background,
    required this.active,
    required this.primary,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color background;
  final bool active;
  final Color primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return BouncyTap(
      onTap: onTap,
      child: Container(
        height: 98,
        decoration: BoxDecoration(
          color: active ? primary.withValues(alpha: 0.16) : background,
          borderRadius: BorderRadius.circular(24),
          border: active ? Border.all(color: primary, width: 1.2) : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 24,
              color: active ? primary : context.colors.onSurface,
            ),
            const SizedBox(height: 10),
            AppText(
              label,
              variant: AppTextVariant.labelMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              color: active ? primary : context.colors.onSurface,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ],
        ),
      ),
    );
  }
}
