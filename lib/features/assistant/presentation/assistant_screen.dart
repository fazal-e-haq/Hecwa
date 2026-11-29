import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../../../core/ai/ai_agent_router.dart';
import '../../../core/ai/assistant_models.dart';
import '../../../core/ai/local_gemma.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Persists active Sehat Assistant conversation across tab switches.
final assistantMessagesProvider = StateProvider<List<AssistantMessage>>(
  (ref) => const [],
);

/// Screen 7 — Complete Stateful Sehat Assistant:
/// - Multilingual Voice Input (`speech_to_text`) & Vertex AI Gemini TTS playback
/// - Instant Red 1122 Emergency Banner + nearest ER Maps launch
/// - Conversational Vital Logging with Delta Alerts -> live Sehat File update
/// - Symptom Care Navigation Card (Specialist, Discussion Labs, 3 Open Nearby Places, Copyable Doctor Handover Note)
/// - Automatic Hybrid Failover to Offline Gemma 3 (LiteRT-LM) / Local SQLite
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, this.initialMessagesOverride});

  final List<AssistantMessage>? initialMessagesOverride;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final SpeechToText _speech = SpeechToText();
  final Set<String> _expandedTraces = {};

  bool _sending = false;
  bool _isListening = false;
  bool _speechReady = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialMessagesOverride != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(assistantMessagesProvider.notifier).state =
              widget.initialMessagesOverride!;
        }
      });
    }
  }

  @override
  void dispose() {
    if (_isListening) {
      _speech.stop();
    }
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _sttLocaleFor(String langCode) {
    switch (langCode) {
      case 'ur':
      case 'ur-Latn':
        return 'ur_PK';
      case 'ps':
        return 'ps_AF';
      case 'hi':
        return 'hi_IN';
      default:
        return 'en_US';
    }
  }

  Future<void> _toggleVoiceInput() async {
    if (_isListening) {
      await _speech.stop();
      if (mounted) setState(() => _isListening = false);
      return;
    }

    try {
      if (!_speechReady) {
        _speechReady = await _speech.initialize(
          onStatus: (status) {
            if ((status == 'done' || status == 'notListening') && mounted) {
              setState(() => _isListening = false);
            }
          },
          onError: (_) {
            if (mounted) setState(() => _isListening = false);
          },
        );
      }

      if (!_speechReady) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Microphone speech recognition is not available on this device or permission was denied.',
              ),
            ),
          );
        }
        return;
      }

      final langCode = ref.read(appSettingsProvider).language.code;
      setState(() => _isListening = true);

      await _speech.listen(
        onResult: (result) {
          if (!mounted) return;
          setState(() {
            _msgCtrl.text = result.recognizedWords;
            _msgCtrl.selection = TextSelection.fromPosition(
              TextPosition(offset: _msgCtrl.text.length),
            );
          });
          if (result.finalResult) {
            setState(() => _isListening = false);
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: _sttLocaleFor(langCode),
          partialResults: true,
          listenMode: ListenMode.dictation,
          pauseFor: const Duration(seconds: 3),
          listenFor: const Duration(seconds: 30),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _isListening = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not start microphone input right now.'),
          ),
        );
      }
    }
  }

  Future<void> _call1122() async {
    final uri = Uri(scheme: 'tel', path: '1122');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Emergency Rescue Pakistan: Dial 1122 immediately.'),
        ),
      );
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _copyHandoverNote(String note) async {
    await Clipboard.setData(ClipboardData(text: note));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Doctor handover note copied — ready to share at clinic.'),
        ),
      );
    }
  }

  Future<FamilyProfile?> _ensureProfile() async {
    final existing = ref.read(activeProfileProvider);
    if (existing != null) return existing;
    await ref.read(familyProfilesProvider.notifier).seedDemoHousehold();
    return ref.read(activeProfileProvider);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _sendPrompt([String? presetText]) async {
    final text = (presetText ?? _msgCtrl.text).trim();
    if (text.isEmpty || _sending) return;

    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
    }

    final profile = await _ensureProfile();
    if (profile == null) return;

    final userMessage = AssistantMessage(
      id: 'user_${const Uuid().v4().substring(0, 8)}',
      role: 'user',
      text: text,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );

    final historyBefore = ref.read(assistantMessagesProvider);
    ref.read(assistantMessagesProvider.notifier).state = [
      ...historyBefore,
      userMessage,
    ];
    _msgCtrl.clear();
    setState(() => _sending = true);
    _scrollToBottom();

    try {
      final isOnline = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
      final langCode = ref.read(appSettingsProvider).language.code;

      final reply = await ref
          .read(aiAgentRouterProvider)
          .sendMessage(
            message: text,
            profile: profile,
            languageCode: langCode,
            history: historyBefore,
            isOnline: isOnline,
          );

      if (!mounted) return;
      ref.read(assistantMessagesProvider.notifier).state = [
        ...ref.read(assistantMessagesProvider),
        reply,
      ];

      if (reply.vitalLogged != null) {
        ref.invalidate(activeProfileVitalsProvider);
        ref.invalidate(unsyncedCountProvider);
      }
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final isOnline = ref.watch(connectivityOnlineProvider).valueOrNull ?? true;
    final gemmaState = ref.watch(localGemmaProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final messages = ref.watch(assistantMessagesProvider);
    final voiceState = ref.watch(voiceServiceProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    final firstName = activeProfile?.name.split(' ').first ?? 'Ammi';
    final statusLabel = isOnline
        ? '${l10n.t('cloud_gemini')} · Health-Only'
        : (gemmaState.isReady
              ? '${l10n.t('offline_gemma')} · Local'
              : 'Offline SQLite Vault');

    final prompts = [
      'When is $firstName\'s next dose?',
      'My fasting sugar jumped from 142 to 195 today',
      'Back pain for 3 days — which specialist & nearby open clinic?',
      'Who won yesterday\'s cricket match?',
    ];

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.t('sehat_assistant'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.headlineSmall,
            ),
            InlineStatusDot(
              label: statusLabel,
              color: isOnline ? colors.primary : tokens.offlineBadgeForeground,
            ),
          ],
        ),
        actions: [
          if (messages.isNotEmpty)
            IconButton(
              tooltip: 'New Conversation',
              onPressed: () =>
                  ref.read(assistantMessagesProvider.notifier).state = const [],
              icon: Icon(
                LucideIcons.rotateCcw,
                size: 18,
                color: tokens.textSecondary,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: BouncyTap(
              onTap: _call1122,
              child: const SemanticTag(
                label: 'Call 1122',
                tone: ClinicalTone.danger,
                icon: LucideIcons.phoneCall,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? ListView(
                    padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
                    children: [
                      const FadeSlideIn(
                        child: Center(
                          child: HecwaAssetSlot(
                            assetPath:
                                'assets/illustrations/assistant_welcome.png',
                            label: 'Friendly Multilingual Health Assistant',
                            dimensionsHint: '440×340',
                            width: 230,
                            height: 166,
                            radius: 26,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 50),
                        child: Text(
                          'How can I help $firstName today?',
                          textAlign: TextAlign.center,
                          style: context.textStyles.headlineSmall,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 90),
                        child: Text(
                          'Speak or type in Pashto, Urdu, Roman Urdu, Hindi, or English about doses, vitals, symptoms, or open clinics.',
                          textAlign: TextAlign.center,
                          style: context.textStyles.bodyMedium,
                        ),
                      ),
                      const SizedBox(height: 22),
                      ...prompts.asMap().entries.map((entry) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: FadeSlideIn(
                            delay: Duration(milliseconds: 120 + (entry.key * 35)),
                            child: HecwaSurface(
                              radius: 20,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                              onTap: () => _sendPrompt(entry.value),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      entry.value,
                                      style: context.textStyles.bodyLarge
                                          ?.copyWith(fontSize: 14.5),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    LucideIcons.arrowUpRight,
                                    size: 18,
                                    color: colors.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                      const SizedBox(height: 12),
                      SubtleDisclaimerText(text: l10n.t('disclaimer')),
                    ],
                  )
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
                    itemCount: messages.length + (_sending ? 2 : 1),
                    itemBuilder: (context, idx) {
                      if (idx == messages.length && _sending) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: HecwaSurface(
                            radius: 22,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    isOnline
                                        ? 'Checking family history with Gemini...'
                                        : 'Consulting local health vault...',
                                    style: context.textStyles.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      if (idx == messages.length + (_sending ? 1 : 0)) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: SubtleDisclaimerText(
                            text: l10n.t('disclaimer'),
                          ),
                        );
                      }

                      final msg = messages[idx];
                      if (msg.isUser) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12, left: 42),
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 13,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: const BorderRadius.only(
                                  topLeft: Radius.circular(22),
                                  topRight: Radius.circular(22),
                                  bottomLeft: Radius.circular(22),
                                  bottomRight: Radius.circular(6),
                                ),
                              ),
                              child: Text(
                                msg.text,
                                style: context.textStyles.bodyLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        );
                      }

                      return _AssistantResponseCard(
                        message: msg,
                        voiceState: voiceState,
                        traceExpanded: _expandedTraces.contains(msg.id),
                        onToggleTrace: () => setState(() {
                          if (_expandedTraces.contains(msg.id)) {
                            _expandedTraces.remove(msg.id);
                          } else {
                            _expandedTraces.add(msg.id);
                          }
                        }),
                        onSpeak: () => ref
                            .read(voiceServiceProvider.notifier)
                            .toggleSpeak(
                              id: 'chat_${msg.id}',
                              text: msg.text,
                              languageCode:
                                  ref.read(appSettingsProvider).language.code,
                            ),
                        onCall1122: _call1122,
                        onOpenMaps: _openUrl,
                        onCopyHandover: _copyHandoverNote,
                        onOpenSehatFile: () => context.go('/records'),
                      );
                    },
                  ),
          ),

          // Floating Pill Composer above Bottom Nav (responsive on desktop)
          Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              6,
              22,
              MediaQuery.sizeOf(context).width >= 860 ? 22 : 108,
            ),
            child: HecwaSurface(
              radius: 999,
              padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
              child: Row(
                children: [
                  Tooltip(
                    message: _isListening ? 'Stop Listening' : 'Voice Input',
                    child: IconButton(
                      onPressed: _sending ? null : _toggleVoiceInput,
                      icon: Icon(
                        _isListening ? LucideIcons.micOff : LucideIcons.mic,
                        size: 20,
                        color: _isListening
                            ? tokens.dangerForeground
                            : colors.primary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _msgCtrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendPrompt(),
                      decoration: InputDecoration(
                        hintText: _isListening
                            ? 'Listening... speak now'
                            : 'Ask about health, doses, or clinics...',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                      ),
                    ),
                  ),
                  BouncyTap(
                    scale: 0.9,
                    enabled: !_sending,
                    onTap: _sending ? null : _sendPrompt,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: _sending ? tokens.textMuted : colors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.send,
                        size: 18,
                        color: Colors.white,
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

class _AssistantResponseCard extends StatelessWidget {
  const _AssistantResponseCard({
    required this.message,
    required this.voiceState,
    required this.traceExpanded,
    required this.onToggleTrace,
    required this.onSpeak,
    required this.onCall1122,
    required this.onOpenMaps,
    required this.onCopyHandover,
    required this.onOpenSehatFile,
  });

  final AssistantMessage message;
  final VoicePlaybackState voiceState;
  final bool traceExpanded;
  final VoidCallback onToggleTrace;
  final VoidCallback onSpeak;
  final VoidCallback onCall1122;
  final ValueChanged<String> onOpenMaps;
  final ValueChanged<String> onCopyHandover;
  final VoidCallback onOpenSehatFile;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final voiceId = 'chat_${message.id}';
    final isSpeaking =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.playing;
    final isLoadingVoice =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.loading;

    final isOfflineEngine = message.engineMode != 'cloud_gemini';
    final engineLabel = switch (message.engineMode) {
      'offline_gemma' => 'Offline Gemma 3',
      'offline_sqlite' => 'Offline SQLite',
      _ => 'Cloud Gemini',
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: HecwaSurface(
        radius: 24,
        color: message.isEmergency
            ? tokens.dangerBackground
            : tokens.surfaceElevated,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: Engine Status + Listen Button
            Row(
              children: [
                Expanded(
                  child: InlineStatusDot(
                    label: message.isEmergency
                        ? 'EMERGENCY RED-FLAG GATE'
                        : engineLabel,
                    color: message.isEmergency
                        ? tokens.dangerForeground
                        : isOfflineEngine
                        ? tokens.offlineBadgeForeground
                        : colors.primary,
                  ),
                ),
                Tooltip(
                  message: isSpeaking ? 'Stop' : 'Listen',
                  child: BouncyTap(
                    scale: 0.9,
                    onTap: isLoadingVoice ? null : onSpeak,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: message.isEmergency
                            ? tokens.dangerForeground
                            : tokens.primarySoftTint,
                        shape: BoxShape.circle,
                      ),
                      child: isLoadingVoice
                          ? Padding(
                              padding: const EdgeInsets.all(10),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: message.isEmergency
                                    ? Colors.white
                                    : colors.primary,
                              ),
                            )
                          : Icon(
                              isSpeaking
                                  ? LucideIcons.square
                                  : LucideIcons.volume2,
                              size: 16,
                              color: message.isEmergency
                                  ? Colors.white
                                  : colors.primary,
                            ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Main Localized Reply
            Text(
              message.text,
              style: context.textStyles.bodyLarge?.copyWith(
                color: message.isEmergency
                    ? tokens.dangerForeground
                    : tokens.textPrimary,
                fontWeight: message.isEmergency
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),

            // 1. Instant Red 1122 Emergency Action Buttons
            if (message.isEmergency) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onCall1122,
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.dangerForeground,
                ),
                icon: const Icon(LucideIcons.phoneCall, size: 18),
                label: Text('Call Rescue ${message.callNumber} Now'),
              ),
              if (message.emergencyPlaces.isNotEmpty) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () =>
                      onOpenMaps(message.emergencyPlaces.first.mapsUrl),
                  icon: Icon(
                    LucideIcons.mapPin,
                    size: 17,
                    color: tokens.dangerForeground,
                  ),
                  label: Text(
                    'Nearest Emergency Room',
                    style: TextStyle(color: tokens.dangerForeground),
                  ),
                ),
              ],
            ],

            // 2. Conversational Vital Logged & Delta Section (Zero nested card!)
            if (message.vitalLogged != null) ...[
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Vital Logged · ${message.vitalLogged!.type.toUpperCase()}',
                          style: context.textStyles.labelSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          message.vitalLogged!.formattedReading,
                          style: context.textStyles.headlineSmall?.copyWith(
                            color: message.vitalLogged!.isConcerning
                                ? tokens.cautionForeground
                                : colors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: onOpenSehatFile,
                    child: const Text('Sehat File ›'),
                  ),
                ],
              ),
              if (message.vitalLogged!.deltaNote.isNotEmpty)
                Text(
                  message.vitalLogged!.deltaNote,
                  style: context.textStyles.bodyMedium?.copyWith(
                    color: message.vitalLogged!.isConcerning
                        ? tokens.cautionForeground
                        : tokens.textSecondary,
                  ),
                ),
            ],

            // 3. Symptom Care Navigation & English Doctor Handover Note (Zero nested cards!)
            if (message.careNavigation != null) ...[
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 12),
              Text(
                'Care Navigation (Not a Diagnosis)',
                style: context.textStyles.labelSmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Suggested Specialist: ${message.careNavigation!.specialistType}',
                style: context.textStyles.titleMedium,
              ),
              if (message.careNavigation!.discussionLabs.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Possible tests to discuss: ${message.careNavigation!.discussionLabs.join(' · ')}',
                  style: context.textStyles.bodyMedium,
                ),
              ],
              if (message.careNavigation!.nearbyPlaces.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Nearby Open Care', style: context.textStyles.labelLarge),
                const SizedBox(height: 8),
                ...message.careNavigation!.nearbyPlaces.map(
                  (place) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                place.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textStyles.titleMedium,
                              ),
                              Text(
                                '${place.address}${place.rating != null ? ' · ★ ${place.rating!.toStringAsFixed(1)}' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.textStyles.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: () => onOpenMaps(place.mapsUrl),
                          icon: const Icon(LucideIcons.mapPin, size: 15),
                          label: const Text('Maps'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (message.careNavigation!.doctorHandoverEn.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Divider(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Doctor Handover Note (English)',
                        style: context.textStyles.labelLarge,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => onCopyHandover(
                        message.careNavigation!.doctorHandoverEn,
                      ),
                      icon: const Icon(LucideIcons.copy, size: 15),
                      label: const Text('Copy Note'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  message.careNavigation!.doctorHandoverEn,
                  style: context.textStyles.bodyMedium?.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ],
            ],

            // 4. Quiet Collapsible Agent Trace Row
            if (message.trace.isNotEmpty) ...[
              const SizedBox(height: 14),
              InkWell(
                onTap: onToggleTrace,
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.gitBranch,
                      size: 14,
                      color: tokens.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Agent Trace · ${message.trace.length} tool step${message.trace.length == 1 ? '' : 's'}',
                        style: context.textStyles.labelSmall?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                    Icon(
                      traceExpanded
                          ? LucideIcons.chevronUp
                          : LucideIcons.chevronDown,
                      size: 16,
                      color: tokens.textMuted,
                    ),
                  ],
                ),
              ),
              if (traceExpanded) ...[
                const SizedBox(height: 8),
                ...message.trace.map(
                  (step) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '• ${step.title} (${step.durationMs}ms): ${step.outputSummary}',
                      style: context.textStyles.labelSmall?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
