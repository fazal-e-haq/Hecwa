import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/ai/ai_agent_router.dart';
import '../../../core/ai/assistant_app_action.dart';
import '../../../core/ai/assistant_models.dart';
import '../../../core/ai/chat_history_repository.dart';
import '../../../core/ai/local_intent_router.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/hecwa_id.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_ai_orb.dart';
import '../../scan/presentation/scan_hub_screen.dart';
import '../../tracker/presentation/assistant_tracker_flow.dart';
import 'live_talk_screen.dart';
import 'voice_waveform.dart';

final assistantDictationProvider = Provider<SpeechToText>(
  (ref) => SpeechToText(),
);

final _assistantHistoryRevisionProvider = StateProvider<int>((ref) => 0);

/// Clears all saved assistant chat threads locally and in Cloud Firestore
/// (used from Privacy settings).
final clearAssistantHistoryProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    try {
      final repo = ref.read(chatHistoryRepositoryProvider);
      final profileIds =
          ref
              .read(familyProfilesProvider)
              .valueOrNull
              ?.map((p) => p.id)
              .toList() ??
          const <String>[];
      await repo.clearAllHistory(profileIds: profileIds);
    } catch (_) {
      // Safe fallback in isolated tests where SharedPreferences isn't mounted.
    }
    ref.read(_assistantHistoryRevisionProvider.notifier).state++;
  };
});

/// Clean, Gemini-inspired Hecwa AI Health Assistant screen.
/// Adapts seamlessly to both Light and Dark modes using Hecwa's emerald-teal palette.
/// Language & engine choices apply strictly to the AI Assistant (app UI remains English).
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, this.initialMessagesOverride});

  final List<AssistantMessage>? initialMessagesOverride;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final VoiceLevels _dictationLevels = VoiceLevels();
  final _appActions =
      <String, ({AssistantAppAction action, String profileId})>{};
  bool _openingAction = false;

  late final List<AssistantMessage> _messages =
      widget.initialMessagesOverride != null
      ? List<AssistantMessage>.from(widget.initialMessagesOverride!)
      : [];

  ChatThread? _activeThread;
  List<ChatThread> _savedThreads = const [];
  StreamSubscription<List<ChatThread>>? _threadsSub;
  StreamSubscription<List<AssistantMessage>>? _messagesSub;
  String? _boundProfileId;
  ChatHistoryRepository? _boundRepo;
  bool _sending = false;
  bool _isDictating = false;
  bool _speakDictatedReply = false;
  int _dictationRun = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncHistoryBinding();
    });
  }

  ChatHistoryRepository? _readHistoryRepoOrNull() {
    try {
      return ref.read(chatHistoryRepositoryProvider);
    } catch (_) {
      return null;
    }
  }

  void _syncHistoryBinding() {
    if (widget.initialMessagesOverride != null) return;
    final profile = ref.read(activeProfileProvider);
    final repo = _readHistoryRepoOrNull();
    if (profile == null || repo == null) return;
    if (_boundProfileId == profile.id && identical(_boundRepo, repo)) return;

    final switchedProfile =
        _boundProfileId != null && _boundProfileId != profile.id;
    _boundProfileId = profile.id;
    _boundRepo = repo;

    _threadsSub?.cancel();
    if (switchedProfile) {
      _messagesSub?.cancel();
      _messagesSub = null;
      _activeThread = null;
      _messages.clear();
      _appActions.clear();
    }

    _savedThreads = repo.getLocalThreads(profile.id);
    _threadsSub = repo.watchThreads(profile.id).listen((threads) {
      if (!mounted) return;
      ChatThread? refreshedActive = _activeThread;
      if (refreshedActive != null) {
        for (final t in threads) {
          if (t.id == refreshedActive!.id) {
            refreshedActive = t;
            break;
          }
        }
      }
      setState(() {
        _savedThreads = threads;
        _activeThread = refreshedActive;
      });
    });
  }

  static bool _sameMessageIds(
    List<AssistantMessage> a,
    List<AssistantMessage> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].text != b[i].text) return false;
    }
    return true;
  }

  void _subscribeActiveThreadMessages(
    ChatHistoryRepository repo,
    String profileId,
    String threadId,
  ) {
    _messagesSub?.cancel();
    _messagesSub = repo.watchMessages(profileId, threadId).listen((msgs) {
      if (!mounted || _activeThread?.id != threadId || msgs.isEmpty) return;
      final byId = <String, AssistantMessage>{
        for (final m in _messages) m.id: m,
        for (final m in msgs) m.id: m,
      };
      final merged = byId.values.toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      if (!_sameMessageIds(_messages, merged)) {
        setState(() {
          _messages
            ..clear()
            ..addAll(merged);
        });
      }
    });
  }

  void _selectThread(ChatThread thread) {
    final repo = _readHistoryRepoOrNull();
    if (repo == null) return;
    ref.read(voiceServiceProvider.notifier).stop();
    final cached = repo.getLocalMessages(thread.profileId, thread.id);
    setState(() {
      _activeThread = thread;
      _messages
        ..clear()
        ..addAll(cached);
    });
    _subscribeActiveThreadMessages(repo, thread.profileId, thread.id);
    _scrollToBottom();
  }

  Future<void> _persistMessage({
    required String profileId,
    required AssistantMessage message,
  }) async {
    if (widget.initialMessagesOverride != null) return;
    final repo = _readHistoryRepoOrNull();
    if (repo == null) return;

    var thread = _activeThread;
    if (thread == null || thread.profileId != profileId) {
      thread = ChatThread(
        id: ChatThread.generateId(),
        profileId: profileId,
        title: ChatThread.titleFromPrompt(message.text),
        preview: ChatThread.previewFromText(message.text),
        messageCount: 0,
        createdAt: message.timestamp,
        updatedAt: message.timestamp,
      );
      _activeThread = thread;
      _subscribeActiveThreadMessages(repo, profileId, thread.id);
    }

    final updated = await repo.appendMessage(
      profileId: profileId,
      thread: thread,
      message: message,
    );
    if (mounted && _activeThread?.id == updated.id) {
      _activeThread = updated;
    }
  }

  @override
  void dispose() {
    _dictationRun++;
    _threadsSub?.cancel();
    _messagesSub?.cancel();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    _dictationLevels.dispose();
    super.dispose();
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

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _sending) return;

    final shouldSpeak = _speakDictatedReply;
    _speakDictatedReply = false;

    final profile = ref.read(activeProfileProvider);
    if (profile == null) return;

    final isOnline = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
    final aiLang = ref.read(assistantLanguageProvider);
    final langCode = aiLang.code;
    final currentlyDark = context.isDark;
    final historySnapshot =
        _activeThread != null && _activeThread!.profileId != profile.id
        ? <AssistantMessage>[]
        : List<AssistantMessage>.from(_messages);

    if (_isDictating) {
      _dictationRun++;
      _isDictating = false;
      _dictationLevels.reset();
      unawaited(ref.read(assistantDictationProvider).cancel());
    }

    final userMsg = AssistantMessage(
      id: HecwaId.prefixed('u'),
      role: 'user',
      text: text,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );

    _inputCtrl.clear();
    setState(() {
      _messages.add(userMsg);
      _sending = true;
    });
    _scrollToBottom();
    unawaited(_persistMessage(profileId: profile.id, message: userMsg));
    final sentThreadId = _activeThread?.id;

    // A response must never be appended to a different profile or thread if
    // the user navigates while a callable or review dialog is in flight.
    bool stillInOriginThread() =>
        mounted &&
        ref.read(activeProfileProvider)?.id == profile.id &&
        _activeThread?.id == sentThreadId;

    Future<bool> confirmChange(String title, String details) async {
      if (!stillInOriginThread()) return false;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(details),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(_appActionText(langCode, confirm: false)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(_appActionText(langCode, confirm: true)),
            ),
          ],
        ),
      );
      return accepted == true && stillInOriginThread();
    }

    final appCommand =
        !isExplicitAssistantLookup(text) &&
        !EmergencyRedFlagGate.isEmergency(text) &&
        !HealthTopicGuard.isGreeting(text);
    void completeLocal(AssistantMessage result, {String? voiceLanguage}) {
      setState(() {
        _messages.add(result);
        _sending = false;
      });
      _scrollToBottom();
      unawaited(_persistMessage(profileId: profile.id, message: result));
      if (shouldSpeak) {
        unawaited(
          ref
              .read(voiceServiceProvider.notifier)
              .toggleSpeak(
                id: result.id,
                text: result.text,
                languageCode: voiceLanguage ?? langCode,
                preferOffline: !isOnline,
                strictLocale: true,
              ),
        );
      }
    }

    try {
      final trackerRequest = appCommand
          ? AssistantTrackerFlow.requestFor(
              text,
              previousUserMessages: historySnapshot
                  .where((m) => m.isUser)
                  .map((m) => m.text),
            )
          : null;
      if (trackerRequest != null) {
        final saved = await AssistantTrackerFlow.open(
          context,
          profile: profile,
          request: trackerRequest,
        );
        if (!stillInOriginThread()) {
          if (mounted) setState(() => _sending = false);
          return;
        }
        final result = AssistantMessage(
          id: HecwaId.prefixed('tracker'),
          role: 'model',
          text: _trackerReviewResult(langCode, saved),
          timestamp: DateTime.now().millisecondsSinceEpoch,
          engineMode: 'local_instant',
        );
        completeLocal(result);
        return;
      }

      final navigation = appCommand
          ? AssistantAppAction.quickNavigation(text)
          : null;
      if (navigation != null && stillInOriginThread()) {
        final result = AssistantMessage(
          id: HecwaId.prefixed('nav'),
          role: 'model',
          text: _appActionText(langCode),
          timestamp: DateTime.now().millisecondsSinceEpoch,
          engineMode: 'local_instant',
        );
        completeLocal(result);
        await _openAppAction(navigation, profile.id);
        return;
      }

      // Tier 1: Instant On-Device Local Router (<15ms, 0 cloud calls)
      // Handles theme controls, family member count/list, schedules, food updates,
      // profile switches, AI language switches, dose logging, and direct vital logs.
      LocalIntentOutcome? localOutcome;
      String? memberToSelect;
      try {
        final localRouter = ref.read(localIntentRouterProvider);
        if (appCommand) {
          localOutcome = await localRouter.tryExecute(
            rawMessage: text,
            activeProfile: profile,
            currentlyDark: currentlyDark,
            languageCode: langCode,
            confirmChange: confirmChange,
            onSetTheme: (mode) =>
                ref.read(appSettingsProvider.notifier).setThemeMode(mode),
            onToggleTheme: () => ref
                .read(appSettingsProvider.notifier)
                .toggleDarkMode(currentlyDark: currentlyDark),
            onSetAssistantLanguage: (lang) =>
                ref.read(assistantLanguageOverrideProvider.notifier).state =
                    lang,
            onSelectProfile: (id) => memberToSelect = id,
          );
        }
      } catch (_) {
        // Safely fall through if localDbProvider isn't mounted (e.g., isolated mock tests).
      }

      if (localOutcome != null) {
        if (!stillInOriginThread()) {
          if (mounted) setState(() => _sending = false);
          return;
        }
        final localMsg = localOutcome.toAssistantMessage();
        completeLocal(
          localMsg,
          voiceLanguage: ref.read(assistantLanguageProvider).code,
        );
        if (localOutcome.mutatedVitals) {
          ref.invalidate(activeProfileVitalsProvider);
          ref.invalidate(unsyncedCountProvider);
        }
        if (localOutcome.mutatedDoses) {
          ref.invalidate(activeProfileDoseLogsProvider);
          ref.invalidate(activeProfileMedicationsProvider);
          ref.invalidate(unsyncedCountProvider);
        }
        if (localOutcome.mutatedProfiles) {
          ref.invalidate(familyProfilesProvider);
          ref.invalidate(activeProfileHealthMemoriesProvider);
          ref.invalidate(unsyncedCountProvider);
        }
        if (memberToSelect case final id?) {
          ref.read(activeProfileIdProvider.notifier).state = id;
        }
        return;
      }

      // Online health answers and verified lookups use the Firebase callable.
      final router = ref.read(aiAgentRouterProvider);
      final reply = await router.sendMessage(
        message: text,
        profile: profile,
        languageCode: langCode,
        history: historySnapshot,
        isOnline: isOnline,
        confirmChange: confirmChange,
      );

      if (!stillInOriginThread()) {
        if (mounted) setState(() => _sending = false);
        return;
      }
      setState(() {
        _messages.add(reply);
        if (reply.appAction case final action?) {
          if (_appActions.length >= 30) {
            _appActions.remove(_appActions.keys.first);
          }
          _appActions[reply.id] = (action: action, profileId: profile.id);
        }
        _sending = false;
      });
      _scrollToBottom();
      unawaited(_persistMessage(profileId: profile.id, message: reply));

      if (shouldSpeak) {
        unawaited(
          ref
              .read(voiceServiceProvider.notifier)
              .toggleSpeak(
                id: reply.id,
                text: reply.text,
                languageCode: langCode,
                preferOffline: !isOnline,
                strictLocale: true,
              ),
        );
      }

      if (reply.vitalLogged != null) {
        ref.invalidate(activeProfileVitalsProvider);
        ref.invalidate(unsyncedCountProvider);
      }
      if (reply.mutatedProfiles || reply.memorySavedNotice != null) {
        ref.invalidate(familyProfilesProvider);
        ref.invalidate(activeProfileHealthMemoriesProvider);
        ref.invalidate(unsyncedCountProvider);
      }
      if (reply.mutatedMedications || reply.mutatedDoses) {
        ref.invalidate(activeProfileMedicationsProvider);
        ref.invalidate(activeProfileDoseLogsProvider);
        ref.invalidate(unsyncedCountProvider);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          AssistantMessage(
            id: HecwaId.prefixed('err'),
            role: 'model',
            text: assistantUnavailable(langCode),
            timestamp: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        _sending = false;
      });
      _scrollToBottom();
    }
  }

  String _appActionText(String lang, {bool? confirm}) {
    if (confirm == null) {
      return switch (lang) {
        'ur' => 'ایپ میں یہ صفحہ کھول رہی ہوں۔',
        'ur-Latn' => 'App mein ye screen khol raha hoon.',
        'ps' => 'دا پرده په اپ کې پرانیزم.',
        'pa' => 'ایپ وچ ایہ سکرین کھول رہیا واں۔',
        'sd' => 'ايپ ۾ هي اسڪرين کولي رهيو آهيان.',
        'hi' => 'ऐप में यह स्क्रीन खोल रहा हूँ।',
        _ => 'Opening this in Hecwa.',
      };
    }
    return switch (lang) {
      'ur' => confirm ? 'تصدیق کریں' : 'منسوخ کریں',
      'ur-Latn' => confirm ? 'Confirm karein' : 'Cancel karein',
      'ps' => confirm ? 'تایید' : 'لغوه',
      'pa' => confirm ? 'پکا کرو' : 'منسوخ کرو',
      'sd' => confirm ? 'پڪ ڪريو' : 'رد ڪريو',
      'hi' => confirm ? 'पुष्टि करें' : 'रद्द करें',
      _ => confirm ? 'Confirm' : 'Cancel',
    };
  }

  String _appActionLabel(AssistantAppAction action) => switch (action.kind) {
    AssistantAppActionKind.home => 'Open Home',
    AssistantAppActionKind.tracker => 'Open Tracker',
    AssistantAppActionKind.addTrackerItem => 'Review tracker item',
    AssistantAppActionKind.reports => 'Open Reports',
    AssistantAppActionKind.importReport => 'Scan or upload report',
    AssistantAppActionKind.family => 'Review family profiles',
    AssistantAppActionKind.memberDetails => 'Open member details',
    AssistantAppActionKind.settings => 'Open Settings',
    AssistantAppActionKind.notifications => 'Open Notifications',
    AssistantAppActionKind.privacy => 'Open Privacy',
  };

  Future<void> _openAppAction(
    AssistantAppAction action,
    String profileId,
  ) async {
    if (!mounted || _openingAction) return;
    final profile = ref.read(activeProfileProvider);
    if (profile == null || profile.id != profileId) return;
    _openingAction = true;
    try {
      switch (action.kind) {
        case AssistantAppActionKind.addTrackerItem:
          final saved = await AssistantTrackerFlow.open(
            context,
            profile: profile,
            request: AssistantTrackerRequest(suggestedLabel: action.itemName),
          );
          if (mounted && saved) {
            AppSnackBar.success(context, 'Added to Tracker.');
          }
        case AssistantAppActionKind.importReport:
          await openReportCapture(context);
        default:
          // Only application-owned paths can be opened, ever.
          final route = switch (action.kind) {
            AssistantAppActionKind.home => '/home',
            AssistantAppActionKind.tracker => '/tracker',
            AssistantAppActionKind.reports => '/records',
            AssistantAppActionKind.family => '/profile',
            AssistantAppActionKind.memberDetails =>
              '/profile/member/${Uri.encodeComponent(profile.id)}',
            AssistantAppActionKind.settings => '/settings',
            AssistantAppActionKind.notifications => '/notifications',
            AssistantAppActionKind.privacy => '/privacy',
            _ => null,
          };
          if (route != null) await context.push(route);
      }
    } finally {
      _openingAction = false;
    }
  }

  Future<void> _toggleDictation() async {
    final speech = ref.read(assistantDictationProvider);
    if (_isDictating) {
      _dictationRun++;
      setState(() => _isDictating = false);
      _dictationLevels.reset();
      await speech.stop();
      return;
    }

    final run = ++_dictationRun;
    final available = await speech.initialize(
      options: [SpeechToText.androidNoBluetooth],
      onStatus: (status) {
        if (mounted &&
            _isDictating &&
            (status == 'done' || status == 'notListening')) {
          setState(() => _isDictating = false);
          _dictationLevels.reset();
        }
      },
      onError: (_) {
        if (mounted && _isDictating) {
          _speakDictatedReply = false;
          setState(() => _isDictating = false);
          _dictationLevels.reset();
        }
      },
    );
    if (!available) {
      if (mounted) {
        AppSnackBar.warning(
          context,
          'Microphone dictation is unavailable on this device right now.',
        );
      }
      return;
    }
    if (!mounted || run != _dictationRun) return;
    setState(() => _isDictating = true);
    final aiLang = ref.read(assistantLanguageProvider);
    await speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: speechLocale(aiLang.code),
        partialResults: true,
        listenMode: ListenMode.dictation,
      ),
      onSoundLevelChange: (level) {
        if (run == _dictationRun) {
          _dictationLevels.add(((level + 2) / 12).clamp(0, 1));
        }
      },
      onResult: (res) {
        if (!mounted || run != _dictationRun) return;
        setState(() {
          _inputCtrl.text = res.recognizedWords;
          _speakDictatedReply = res.recognizedWords.trim().isNotEmpty;
          _inputCtrl.selection = TextSelection.collapsed(
            offset: _inputCtrl.text.length,
          );
        });
      },
    );
  }

  Future<void> _openLiveTalk({bool startWithCamera = false}) async {
    await ref.read(voiceServiceProvider.notifier).stop();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, _, _) =>
            LiveTalkScreen(startWithCamera: startWithCamera),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  Future<void> _confirmSensitiveMemory(
    AssistantMessage msg,
    HealthMemoryRecord memory,
  ) async {
    final profile = ref.read(activeProfileProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    final confirmed = memory.copyWith(
      userConfirmed: true,
      updatedAt: now,
      isSynced: false,
    );
    try {
      final sync = ref.read(syncServiceProvider);
      await sync.saveHealthMemory(confirmed);

      // Keep the structured FamilyProfile allergies / conditions in sync too!
      if (profile != null && profile.id == memory.profileId) {
        final label = memory.topic
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
            .join(' ');
        if (memory.category == 'allergy' &&
            !profile.allergies.any(
              (a) => a.toLowerCase() == label.toLowerCase(),
            )) {
          await sync.saveProfile(
            profile.copyWith(
              allergies: [...profile.allergies, label],
              updatedAt: now,
              isSynced: false,
            ),
          );
        } else if (memory.category == 'condition' &&
            !profile.conditions.any(
              (c) => c.toLowerCase() == label.toLowerCase(),
            )) {
          await sync.saveProfile(
            profile.copyWith(
              conditions: [...profile.conditions, label],
              updatedAt: now,
              isSynced: false,
            ),
          );
        }
      }
      ref.invalidate(familyProfilesProvider);
      ref.invalidate(activeProfileHealthMemoriesProvider);
      ref.invalidate(unsyncedCountProvider);
    } catch (_) {
      // Safe fallback in isolated widget tests without localDb mounted.
    }

    if (!mounted) return;
    setState(() {
      final idx = _messages.indexWhere((m) => m.id == msg.id);
      if (idx >= 0) {
        _messages[idx] = _messages[idx].copyWith(
          clearPendingMemoryConsent: true,
          memorySavedNotice: 'Saved to health memory: ${memory.topic}',
        );
      }
    });
    AppSnackBar.success(context, 'Saved to health memory');
  }

  void _dismissSensitiveMemory(AssistantMessage msg) {
    setState(() {
      final idx = _messages.indexWhere((m) => m.id == msg.id);
      if (idx >= 0) {
        _messages[idx] = _messages[idx].copyWith(
          clearPendingMemoryConsent: true,
        );
      }
    });
  }

  void _openAttachSheet() {
    final isDark = context.isDark;
    final surface = isDark ? const Color(0xFF141918) : Colors.white;
    final tileBg = isDark ? const Color(0xFF1D2422) : const Color(0xFFF1F5F3);

    AppBottomSheet.show<void>(
      context: context,
      isScrollControlled: false,
      builder: (sheetCtx) => AppBottomSheet(
        title: 'Hecwa AI Tools',
        backgroundColor: surface,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(
                child: _GeminiSheetTile(
                  icon: LucideIcons.video,
                  label: 'Live Camera',
                  background: tileBg,
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _openLiveTalk(startWithCamera: true);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _GeminiSheetTile(
                  icon: LucideIcons.audioLines,
                  label: 'Live Voice',
                  background: tileBg,
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _openLiveTalk();
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _GeminiSheetTile(
                  icon: LucideIcons.scanLine,
                  label: 'Scan Report',
                  background: tileBg,
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    unawaited(openReportCapture(context));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _startNewChat() {
    ref.read(voiceServiceProvider.notifier).stop();
    _messagesSub?.cancel();
    _messagesSub = null;
    setState(() {
      _activeThread = null;
      _messages.clear();
      _appActions.clear();
    });
  }

  Widget _buildChatDrawer(
    BuildContext context, {
    required FamilyProfile? profile,
    required bool isDark,
    required Color primary,
  }) {
    final repo = _readHistoryRepoOrNull();
    final drawerWidth = (MediaQuery.sizeOf(context).width * 0.78).clamp(
      260.0,
      320.0,
    );
    final drawerBg = isDark ? const Color(0xFF0E1412) : const Color(0xFFFDFEFE);

    return Drawer(
      width: drawerWidth,
      backgroundColor: drawerBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(left: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Minimal New chat + Close bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: AppButton.primary(
                      label: 'New chat',
                      icon: LucideIcons.squarePen,
                      compact: true,
                      onPressed: () {
                        Navigator.of(context).pop();
                        _startNewChat();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppIconButton(
                    icon: LucideIcons.x,
                    tooltip: 'Close menu',
                    compact: true,
                    iconSize: 18,
                    color: context.colors.onSurfaceVariant,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Saved Chat Titles Only
            Expanded(
              child: (profile == null || repo == null || _savedThreads.isEmpty)
                  ? _buildEmptyDrawerState(context)
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      itemCount: _savedThreads.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 2),
                      itemBuilder: (context, idx) {
                        final thread = _savedThreads[idx];
                        final isSelected = _activeThread?.id == thread.id;
                        return _ChatThreadHistoryTile(
                          thread: thread,
                          selected: isSelected,
                          primary: primary,
                          isDark: isDark,
                          onTap: () {
                            Navigator.of(context).pop();
                            _selectThread(thread);
                          },
                          onDelete: () async {
                            await repo.deleteThread(profile.id, thread.id);
                            if (mounted && _activeThread?.id == thread.id) {
                              _startNewChat();
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyDrawerState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: AppText(
          'No saved chats yet',
          variant: AppTextVariant.bodyMedium,
          color: context.colors.onSurfaceVariant,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(_assistantHistoryRevisionProvider, (prev, next) {
      if (prev != null && prev != next && mounted) {
        _messagesSub?.cancel();
        _messagesSub = null;
        setState(() {
          _activeThread = null;
          _savedThreads = const [];
          _messages.clear();
          _appActions.clear();
        });
      }
    });

    final profile = ref.watch(activeProfileProvider);
    if (profile != null &&
        widget.initialMessagesOverride == null &&
        _boundProfileId != profile.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncHistoryBinding();
      });
    }
    final isOnline = ref.watch(connectivityOnlineProvider).valueOrNull ?? true;
    final aiLang = ref.watch(assistantLanguageProvider);
    final voice = ref.watch(voiceServiceProvider);
    final isDark = context.isDark;
    final primary = context.colors.primary;

    final bgColor = isDark ? const Color(0xFF070A09) : const Color(0xFFF8FAF9);

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: bgColor,
      onEndDrawerChanged: (isOpened) {
        if (isOpened &&
            profile != null &&
            widget.initialMessagesOverride == null) {
          final repo = _readHistoryRepoOrNull();
          if (repo != null) {
            unawaited(repo.hydrateFromSqlite(profile.id));
          }
        }
      },
      endDrawer: _buildChatDrawer(
        context,
        profile: profile,
        isDark: isDark,
        primary: primary,
      ),
      appBar: HecwaAppBar(
        title: 'Hecwa AI',
        showBackButton: false,
        leading: AppIconButton(
          icon: LucideIcons.arrowLeft,
          tooltip: 'Back',
          compact: true,
          iconSize: 20,
          color: context.colors.onSurface,
          onPressed: () {
            ref.read(voiceServiceProvider.notifier).stop();
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: AppIconButton(
              icon: LucideIcons.menu,
              tooltip: 'Chat menu',
              compact: true,
              iconSize: 21,
              color: context.colors.onSurface,
              showBadgeDot: _savedThreads.isNotEmpty,
              badgeColor: primary,
              onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
            ),
          ),
        ],
      ),
      body: HecwaHorizonGlow(
        intensity: _messages.isEmpty ? 1.0 : 0.45,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              // 1. Main Canvas: Centered Prompt Text OR Card-Free Chat Thread
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: _messages.isEmpty
                        ? _buildEmptyChatHome(context)
                        : _buildChatList(
                            context,
                            voice: voice,
                            aiLangCode: aiLang.code,
                            preferOfflineVoice: !isOnline,
                          ),
                  ),
                ),
              ),

              // 2. Floating 3-Icon Pill Composer ([+] Ask Hecwa [Mic] [Voice/Send])
              Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: _buildFloatingComposer(context, isDark, primary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyChatHome(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 28),
        child: AppText(
          'What should we focus\non?',
          variant: AppTextVariant.headlineMedium,
          fontWeight: FontWeight.w400,
          height: 1.24,
          letterSpacing: -0.5,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _buildChatList(
    BuildContext context, {
    required VoicePlaybackState voice,
    required String aiLangCode,
    required bool preferOfflineVoice,
  }) {
    final isDark = context.isDark;
    final primary = context.colors.primary;
    final colors = context.hecwaColors;

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
      itemCount: _messages.length + (_sending ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _messages.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                const HecwaSparkleMark(size: 22, spinning: true),
                const SizedBox(width: 12),
                AppText(
                  'Thinking…',
                  variant: AppTextVariant.bodyMedium,
                  color: context.colors.onSurfaceVariant,
                ),
              ],
            ),
          );
        }

        final msg = _messages[index];

        // User message bubble — clean minimal pill aligned right
        if (msg.isUser) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 18, left: 44),
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1A2220)
                      : primary.withValues(alpha: 0.11),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(22),
                    topRight: Radius.circular(22),
                    bottomLeft: Radius.circular(22),
                    bottomRight: Radius.circular(6),
                  ),
                ),
                child: AppText(
                  msg.text,
                  variant: AppTextVariant.bodyLarge,
                  height: 1.45,
                ),
              ),
            ),
          );
        }

        // Model response — card-free reading flow with inline sparkle
        final isSpeakingThis =
            voice.activeId == msg.id && voice.status == VoiceStatus.playing;
        final isLoadingVoice =
            voice.activeId == msg.id && voice.status == VoiceStatus.loading;

        return Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: HecwaSparkleMark(
                      size: 22,
                      animate: isSpeakingThis || isLoadingVoice,
                      spinning: isLoadingVoice,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _HecwaFormattedText(
                          text: msg.text,
                          baseStyle: AppText.resolveStyle(
                            context,
                            variant: AppTextVariant.bodyLarge,
                            height: 1.55,
                          ),
                        ),
                        if (msg.searchSources.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            children: [
                              for (final source in msg.searchSources)
                                TextButton.icon(
                                  icon: const Icon(
                                    LucideIcons.externalLink,
                                    size: 14,
                                  ),
                                  label: Text(
                                    source.title,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onPressed: () async {
                                    var opened = false;
                                    try {
                                      opened = await launchUrl(
                                        source.url,
                                        mode: LaunchMode.externalApplication,
                                      );
                                    } catch (_) {
                                      // No supported browser or the OS rejected the link.
                                    }
                                    if (!opened && context.mounted) {
                                      AppSnackBar.warning(
                                        context,
                                        'Couldn’t open this source.',
                                      );
                                    }
                                  },
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),

              if (_appActions[msg.id] case final proposal?) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 34),
                  child: OutlinedButton.icon(
                    icon: const Icon(LucideIcons.arrowUpRight, size: 16),
                    label: Text(_appActionLabel(proposal.action)),
                    onPressed: _sending
                        ? null
                        : () => _openAppAction(
                            proposal.action,
                            proposal.profileId,
                          ),
                  ),
                ),
              ],

              // Subtle saved health memory badge
              if (msg.memorySavedNotice != null) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(left: 34),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.bookmarkCheck,
                          size: 13,
                          color: primary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: AppText(
                            msg.memorySavedNotice!,
                            variant: AppTextVariant.labelSmall,
                            color: primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              // Explicit consent card for sensitive health memories (allergy/diagnosis)
              if (msg.pendingMemoryConsent != null) ...[
                const SizedBox(height: 10),
                _MemoryConsentCard(
                  memory: msg.pendingMemoryConsent!,
                  primary: primary,
                  onSave: () =>
                      _confirmSensitiveMemory(msg, msg.pendingMemoryConsent!),
                  onIgnore: () => _dismissSensitiveMemory(msg),
                ),
              ],

              // Vital logged pill
              if (msg.vitalLogged != null) ...[
                const SizedBox(height: 12),
                _VitalLoggedCard(vital: msg.vitalLogged!, colors: colors),
              ],

              // Emergency ER Card (no 1122 text)
              if (msg.isEmergency) ...[
                const SizedBox(height: 12),
                _EmergencyRoomCard(
                  places: msg.emergencyPlaces,
                  onOpenMap: _openUrl,
                  colors: colors,
                ),
              ],

              // Care Navigation Card
              if (msg.careNavigation != null) ...[
                const SizedBox(height: 12),
                _CareNavigationCard(
                  care: msg.careNavigation!,
                  onOpenMap: _openUrl,
                  onCopyNote: () async {
                    await Clipboard.setData(
                      ClipboardData(text: msg.careNavigation!.doctorHandoverEn),
                    );
                    if (!context.mounted) return;
                    AppSnackBar.success(context, 'Doctor note copied');
                  },
                ),
              ],

              // Clean inline action row (Listen & Copy only — no step trace button)
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 34),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    _InlineActionButton(
                      icon: isLoadingVoice
                          ? LucideIcons.loader
                          : (isSpeakingThis
                                ? LucideIcons.square
                                : LucideIcons.volume2),
                      label: isSpeakingThis ? 'Stop' : 'Listen',
                      active: isSpeakingThis,
                      onTap: () => ref
                          .read(voiceServiceProvider.notifier)
                          .toggleSpeak(
                            id: msg.id,
                            text: msg.text,
                            languageCode: aiLangCode,
                            preferOffline: preferOfflineVoice,
                            strictLocale: true,
                          ),
                    ),
                    _InlineActionButton(
                      icon: LucideIcons.copy,
                      label: 'Copy',
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: msg.text));
                        if (!context.mounted) return;
                        AppSnackBar.success(context, 'Copied reply');
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFloatingComposer(
    BuildContext context,
    bool isDark,
    Color primary,
  ) {
    final pillColor = isDark ? const Color(0xFF171D1C) : Colors.white;
    final pillBorder = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.08);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 5, 6, 5),
        decoration: BoxDecoration(
          color: pillColor,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: pillBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            // Icon 1 (Left): + Tools sheet (Live Camera, Live Voice, Offline AI, Scan Report)
            AppIconButton(
              icon: LucideIcons.plus,
              tooltip: 'More tools',
              compact: true,
              size: 38,
              iconSize: 21,
              color: context.colors.onSurfaceVariant,
              onPressed: _openAttachSheet,
            ),

            // Clean borderless input with exact hint "Ask Hecwa"
            Expanded(
              child: _isDictating
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          VoiceWaveform(
                            levels: _dictationLevels,
                            unmetered: kIsWeb,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: AppTextField(
                              controller: _inputCtrl,
                              maxLines: 3,
                              minLines: 1,
                              borderless: true,
                              hintText: 'Listening…',
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 8,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : AppTextField(
                      controller: _inputCtrl,
                      focusNode: _focusNode,
                      maxLines: 4,
                      minLines: 1,
                      borderless: true,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      hintText: 'Ask Hecwa',
                      hintStyle: AppText.resolveStyle(
                        context,
                        variant: AppTextVariant.bodyLarge,
                        color: context.colors.onSurfaceVariant.withValues(
                          alpha: 0.72,
                        ),
                      ),
                    ),
            ),

            // Icon 2 (Right): Mic dictation toggle
            AppIconButton(
              icon: _isDictating ? LucideIcons.micOff : LucideIcons.mic,
              tooltip: _isDictating ? 'Stop Listening' : 'Voice Input',
              compact: true,
              size: 38,
              iconSize: 20,
              color: _isDictating ? primary : context.colors.onSurfaceVariant,
              onPressed: _toggleDictation,
            ),

            const SizedBox(width: 2),

            // Icon 3 (Right): Live Voice when empty → smoothly turns into Send when user types
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _inputCtrl,
              builder: (context, value, _) {
                final hasText = value.text.trim().isNotEmpty;
                return Tooltip(
                  message: hasText ? 'Send' : 'Go live',
                  child: InkWell(
                    onTap: hasText ? () => _send() : _openLiveTalk,
                    borderRadius: BorderRadius.circular(24),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hasText
                            ? primary
                            : primary.withValues(alpha: isDark ? 0.22 : 0.12),
                        gradient: hasText
                            ? LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  primary,
                                  Color.lerp(
                                    primary,
                                    const Color(0xFF0D9488),
                                    0.5,
                                  )!,
                                ],
                              )
                            : null,
                        boxShadow: hasText
                            ? [
                                BoxShadow(
                                  color: primary.withValues(alpha: 0.30),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : const [],
                      ),
                      child: Icon(
                        hasText ? LucideIcons.send : LucideIcons.audioLines,
                        size: hasText ? 17 : 19,
                        color: hasText ? Colors.white : primary,
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MemoryConsentCard extends StatelessWidget {
  const _MemoryConsentCard({
    required this.memory,
    required this.primary,
    required this.onSave,
    required this.onIgnore,
  });

  final HealthMemoryRecord memory;
  final Color primary;
  final VoidCallback onSave;
  final VoidCallback onIgnore;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    return Padding(
      padding: const EdgeInsets.only(left: 34),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        radius: 16,
        color: isDark ? const Color(0xFF141E1B) : const Color(0xFFF2FAF7),
        borderColor: primary.withValues(alpha: 0.32),
        elevated: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.shieldCheck, size: 16, color: primary),
                const SizedBox(width: 8),
                Expanded(
                  child: AppText(
                    'Save sensitive health memory?',
                    variant: AppTextVariant.labelLarge,
                    fontWeight: FontWeight.w700,
                    color: primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            AppText(
              memory.summary,
              variant: AppTextVariant.bodySmall,
              color: context.colors.onSurface,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                AppButton.primary(
                  label: 'Save to memory',
                  icon: LucideIcons.check,
                  compact: true,
                  onPressed: onSave,
                ),
                const SizedBox(width: 8),
                AppButton.text(
                  label: 'Ignore',
                  compact: true,
                  onPressed: onIgnore,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GeminiSheetTile extends StatelessWidget {
  const _GeminiSheetTile({
    required this.icon,
    required this.label,
    required this.background,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return BouncyTap(
      onTap: onTap,
      child: AppCard(
        color: background,
        radius: 24,
        elevated: false,
        showBorder: false,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        child: SizedBox(
          height: 70,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24, color: context.colors.onSurface),
              const SizedBox(height: 10),
              AppText(
                label,
                variant: AppTextVariant.labelMedium,
                fontWeight: FontWeight.w500,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineActionButton extends StatelessWidget {
  const _InlineActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? context.colors.primary
        : context.colors.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            AppText(
              label,
              variant: AppTextVariant.labelSmall,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ],
        ),
      ),
    );
  }
}

class _VitalLoggedCard extends StatelessWidget {
  const _VitalLoggedCard({required this.vital, required this.colors});

  final VitalLoggedSummary vital;
  final HecwaColors colors;

  @override
  Widget build(BuildContext context) {
    final fg = vital.isConcerning
        ? colors.dangerForeground
        : colors.safeForeground;
    final bg = vital.isConcerning
        ? colors.dangerBackground
        : colors.safeBackground;

    return Padding(
      padding: const EdgeInsets.only(left: 34),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        radius: 16,
        color: bg,
        elevated: false,
        showBorder: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(LucideIcons.activity, size: 18, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    'Saved ${vital.type.toUpperCase()}: ${vital.formattedReading}',
                    variant: AppTextVariant.labelLarge,
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                  if (vital.deltaNote.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    AppText(
                      vital.deltaNote,
                      variant: AppTextVariant.bodySmall,
                      color: fg,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmergencyRoomCard extends StatelessWidget {
  const _EmergencyRoomCard({
    required this.places,
    required this.onOpenMap,
    required this.colors,
  });

  final List<NearbyPlaceItem> places;
  final ValueChanged<String> onOpenMap;
  final HecwaColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 34),
      child: AppCard(
        padding: const EdgeInsets.all(16),
        radius: 18,
        color: colors.dangerBackground,
        borderColor: colors.dangerForeground.withValues(alpha: 0.35),
        elevated: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.siren,
                  size: 18,
                  color: colors.dangerForeground,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppText(
                    'Nearest Emergency Room',
                    variant: AppTextVariant.titleSmall,
                    color: colors.dangerForeground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (places.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final place in places.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    onTap: () => onOpenMap(place.mapsUrl),
                    borderRadius: BorderRadius.circular(10),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.mapPin,
                          size: 15,
                          color: colors.dangerForeground,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AppText(
                            '${place.name} · ${place.address}',
                            variant: AppTextVariant.bodySmall,
                            color: colors.dangerForeground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Icon(
                          LucideIcons.externalLink,
                          size: 14,
                          color: colors.dangerForeground,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CareNavigationCard extends StatelessWidget {
  const _CareNavigationCard({
    required this.care,
    required this.onOpenMap,
    required this.onCopyNote,
  });

  final CareNavigationData care;
  final ValueChanged<String> onOpenMap;
  final VoidCallback onCopyNote;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final primary = context.colors.primary;
    final directory = care.directoryLookup;
    final verified = care.placesSource == 'google_places_v1';

    return Padding(
      padding: const EdgeInsets.only(left: 34),
      child: AppCard(
        padding: const EdgeInsets.all(16),
        radius: 18,
        color: isDark ? const Color(0xFF141B19) : Colors.white,
        elevated: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              directory
                  ? care.specialistType
                  : 'Suggested Specialist: ${care.specialistType}',
              variant: AppTextVariant.titleSmall,
              fontWeight: FontWeight.w700,
              color: primary,
            ),
            if (care.discussionLabs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final lab in care.discussionLabs)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: AppText(
                        lab,
                        variant: AppTextVariant.labelSmall,
                        color: primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ],
            if (care.nearbyPlaces.isNotEmpty) ...[
              const SizedBox(height: 12),
              if (directory && verified)
                AppText(
                  'Google Maps listings · User reviews aren’t a measure of care quality.',
                  variant: AppTextVariant.bodySmall,
                  color: context.colors.onSurfaceVariant,
                ),
              for (final place in care.nearbyPlaces.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () => onOpenMap(place.mapsUrl),
                    borderRadius: BorderRadius.circular(10),
                    child: Row(
                      children: [
                        Icon(LucideIcons.mapPin, size: 15, color: primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppText(
                                place.name,
                                variant: AppTextVariant.labelMedium,
                                fontWeight: FontWeight.w600,
                              ),
                              if (place.address.isNotEmpty)
                                AppText(
                                  place.address,
                                  variant: AppTextVariant.bodySmall,
                                  color: context.colors.onSurfaceVariant,
                                ),
                              if (verified &&
                                  place.rating != null &&
                                  place.rating! > 0 &&
                                  place.rating! <= 5)
                                AppText(
                                  '${place.rating!.toStringAsFixed(1)}/5 on Google Maps'
                                  '${place.userRatingCount > 0 ? ' · ${place.userRatingCount} reviews' : ''}',
                                  variant: AppTextVariant.bodySmall,
                                ),
                              if (verified && place.openNow != null)
                                AppText(
                                  place.openNow!
                                      ? 'Listed as open now'
                                      : 'Listed as closed now',
                                  variant: AppTextVariant.bodySmall,
                                ),
                              if (verified && place.phone.isNotEmpty)
                                AppText(
                                  place.phone,
                                  variant: AppTextVariant.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        Icon(
                          LucideIcons.externalLink,
                          size: 14,
                          color: context.colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            if (care.doctorHandoverEn.isNotEmpty) ...[
              const SizedBox(height: 8),
              AppButton.outlined(
                label: 'Copy Note',
                icon: LucideIcons.copy,
                compact: true,
                onPressed: onCopyNote,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Renders AI replies cleanly without ever showing raw Markdown asterisks (`**`)
/// or `#` headers. Converts `**bold**`, `*italic*`, `` `code` ``, `# headings`,
/// and `- ` / `* ` bullets into clean styled `TextSpan`s using bundled IBM Plex Sans.
class _HecwaFormattedText extends StatelessWidget {
  const _HecwaFormattedText({required this.text, this.baseStyle});

  final String text;
  final TextStyle? baseStyle;

  static final _inlinePattern = RegExp(
    r'\*\*(.+?)\*\*|__(.+?)__|`([^`]+)`|\*([^\s*][^*]*?)\*',
  );

  @override
  Widget build(BuildContext context) {
    final style = (baseStyle ?? context.textStyles.bodyLarge)?.copyWith(
      fontFamily: AppTheme.fontFamily,
    );
    final hasMarkdown =
        text.contains('**') ||
        text.contains('__') ||
        text.contains('`') ||
        RegExp(r'(^|\n)\s*(#{1,4}\s+|[-*]\s+)').hasMatch(text);
    if (!hasMarkdown) {
      return SelectableText(text, style: style);
    }

    final lines = text.split('\n');
    final spans = <InlineSpan>[];
    final boldStyle = style?.copyWith(fontWeight: FontWeight.w700);
    final italicStyle = style?.copyWith(fontStyle: FontStyle.italic);
    final codeStyle = style?.copyWith(
      fontFamily: AppTheme.fontFamilyCondensed,
      fontWeight: FontWeight.w600,
    );

    for (var i = 0; i < lines.length; i++) {
      var line = lines[i];
      var isHeading = false;
      final headingMatch = RegExp(r'^\s*#{1,4}\s+(.*)$').firstMatch(line);
      if (headingMatch != null) {
        line = headingMatch.group(1)!;
        isHeading = true;
      } else {
        final bulletMatch = RegExp(r'^(\s*)[-*]\s+(.*)$').firstMatch(line);
        if (bulletMatch != null) {
          line = '${bulletMatch.group(1)}• ${bulletMatch.group(2)}';
        }
      }

      if (isHeading) {
        spans.add(
          TextSpan(
            text: line.replaceAll('**', '').replaceAll('__', ''),
            style: boldStyle,
          ),
        );
      } else {
        var cursor = 0;
        for (final match in _inlinePattern.allMatches(line)) {
          if (match.start > cursor) {
            spans.add(TextSpan(text: line.substring(cursor, match.start)));
          }
          if (match.group(1) != null || match.group(2) != null) {
            spans.add(
              TextSpan(
                text: match.group(1) ?? match.group(2),
                style: boldStyle,
              ),
            );
          } else if (match.group(3) != null) {
            spans.add(TextSpan(text: match.group(3), style: codeStyle));
          } else if (match.group(4) != null) {
            spans.add(TextSpan(text: match.group(4), style: italicStyle));
          }
          cursor = match.end;
        }
        if (cursor < line.length) {
          // Strip any stray unmatched '**' tokens cleanly
          spans.add(
            TextSpan(text: line.substring(cursor).replaceAll('**', '')),
          );
        }
      }

      if (i < lines.length - 1) {
        spans.add(const TextSpan(text: '\n'));
      }
    }

    return SelectableText.rich(TextSpan(style: style, children: spans));
  }
}

class _ChatThreadHistoryTile extends StatelessWidget {
  const _ChatThreadHistoryTile({
    required this.thread,
    required this.selected,
    required this.primary,
    required this.isDark,
    required this.onTap,
    required this.onDelete,
  });

  final ChatThread thread;
  final bool selected;
  final Color primary;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final selectedBg = selected
        ? primary.withValues(alpha: isDark ? 0.16 : 0.10)
        : Colors.transparent;

    return Material(
      color: selectedBg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: AppText(
                  thread.title,
                  variant: AppTextVariant.bodyMedium,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              AppIconButton(
                icon: LucideIcons.trash2,
                tooltip: 'Delete chat',
                compact: true,
                iconSize: 15,
                color: context.colors.onSurfaceVariant,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _trackerReviewResult(String language, bool saved) => switch (language) {
  'ur' =>
    saved
        ? 'دوا ٹریکر میں شامل کر دی گئی ہے۔'
        : 'ٹریکر میں کوئی تبدیلی نہیں کی گئی۔',
  'ur-Latn' =>
    saved
        ? 'Dawa tracker mein add ho gayi hai.'
        : 'Tracker mein koi tabdeeli nahi hui.',
  'ps' => saved ? 'درمل ټرېکر ته ورزیات شول.' : 'په ټرېکر کې بدلون نه دی شوی.',
  'pa' =>
    saved ? 'دوا ٹریکر وچ شامل ہو گئی اے۔' : 'ٹریکر وچ کوئی تبدیلی نہیں ہوئی۔',
  'sd' => saved ? 'دوا ٽريڪر ۾ شامل ٿي وئي.' : 'ٽريڪر ۾ ڪا تبديلي نه ٿي.',
  'hi' =>
    saved ? 'दवा ट्रैकर में जोड़ दी गई है।' : 'ट्रैकर में कोई बदलाव नहीं हुआ।',
  _ => saved ? 'Added to your tracker.' : 'Nothing was added to your tracker.',
};
