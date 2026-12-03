import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/local_db_repository.dart';
import '../models/hecwa_models.dart';
import '../state/app_providers.dart';
import '../utils/hecwa_id.dart';
import 'assistant_models.dart';

/// Represents one ChatGPT/Gemini-style saved AI conversation thread per family profile.
@immutable
class ChatThread {
  const ChatThread({
    required this.id,
    required this.profileId,
    required this.title,
    this.preview = '',
    this.messageCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String profileId;
  final String title;
  final String preview;
  final int messageCount;
  final int createdAt;
  final int updatedAt;

  static String generateId() => HecwaId.prefixed('thread');

  static String titleFromPrompt(String rawPrompt) {
    final cleaned = rawPrompt
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s\p{P}]+', unicode: true), '')
        .trim();
    if (cleaned.isEmpty) return 'Health chat';
    if (cleaned.length <= 48) return cleaned;
    final cut = cleaned.lastIndexOf(' ', 48);
    return '${cleaned.substring(0, cut > 22 ? cut : 48).trim()}…';
  }

  static String previewFromText(String rawText) {
    final cleaned = rawText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= 160) return cleaned;
    return '${cleaned.substring(0, 159).trim()}…';
  }

  ChatThread copyWith({
    String? title,
    String? preview,
    int? messageCount,
    int? updatedAt,
  }) => ChatThread(
    id: id,
    profileId: profileId,
    title: title ?? this.title,
    preview: preview ?? this.preview,
    messageCount: messageCount ?? this.messageCount,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'profileId': profileId,
    'title': title.trim().isEmpty
        ? 'Health chat'
        : (title.length > 135 ? title.substring(0, 135) : title),
    'preview': preview.length > 280 ? preview.substring(0, 280) : preview,
    'messageCount': messageCount.clamp(0, 1000),
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory ChatThread.fromMap(
    Map<String, dynamic> map, {
    String? docId,
    String? fallbackProfileId,
  }) {
    int parseEpoch(dynamic raw, int fallback) {
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      if (raw is Timestamp) return raw.millisecondsSinceEpoch;
      if (raw is String) {
        return DateTime.tryParse(raw)?.millisecondsSinceEpoch ?? fallback;
      }
      return fallback;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final created = parseEpoch(map['createdAt'], now);
    final updated = parseEpoch(map['updatedAt'], created);
    return ChatThread(
      id: (map['id'] ?? docId ?? '').toString(),
      profileId: (map['profileId'] ?? fallbackProfileId ?? '').toString(),
      title: (map['title'] ?? 'Health chat').toString(),
      preview: (map['preview'] ?? '').toString(),
      messageCount: map['messageCount'] is num
          ? (map['messageCount'] as num).toInt()
          : 0,
      createdAt: created,
      updatedAt: updated,
    );
  }
}

/// Offline-first + Real-Time Cloud Firestore ChatGPT-style history repository.
///
/// Storage architecture:
/// - **Local SQLite (`chat_threads`)**: Stores chat thread titles & metadata
///   durably in the existing local SQLite database for instant offline ChatGPT
///   Drawer display across restarts (mirrored in SharedPreferences for <2ms
///   synchronous initial builds).
/// - **Online Cloud Firestore**:
///   `users/{uid}/profiles/{profileId}/chatThreads/{threadId}`
///   `users/{uid}/profiles/{profileId}/chatThreads/{threadId}/messages/{msgId}`
///   Full conversation history syncs online in real time when connected, with
///   local offline message fallback and automatic duplicate-free catch-up sync
///   when connectivity returns.
class ChatHistoryRepository {
  ChatHistoryRepository({
    required SharedPreferences prefs,
    LocalDbRepository? localDb,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    String? uidOverride,
    bool? enableCloudSync,
  }) : _sharedPrefs = prefs,
       _localDbOverride = localDb,
       _firestoreOverride = firestore,
       _authOverride = auth,
       _explicitUid = uidOverride,
       _cloudSyncOverride = enableCloudSync;

  static const _maxThreadsPerProfile = 30;
  static const _maxMessagesPerThread = 60;
  static const _threadsPrefix = 'hecwa_chat_threads_v1_';
  static const _messagesPrefix = 'hecwa_chat_msgs_v1_';

  final SharedPreferences _sharedPrefs;
  final LocalDbRepository? _localDbOverride;
  LocalDbRepository? get _localDb => _localDbOverride;
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;
  final String? _explicitUid;
  final bool? _cloudSyncOverride;
  final StreamController<String> _localEvents =
      StreamController<String>.broadcast();
  Future<void> _writeQueue = Future<void>.value();

  Future<T> _serializeWrite<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        final result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// True when signed in with Firebase ready so chats live-sync to Cloud Firestore.
  bool get isCloudSyncActive => _canUseCloud;

  void dispose() {
    if (!_localEvents.isClosed) {
      unawaited(_localEvents.close());
    }
  }

  void _notifyLocalChange(String tag) {
    if (!_localEvents.isClosed) {
      _localEvents.add(tag);
    }
  }

  bool get _canUseCloud {
    if (_cloudSyncOverride == false) return false;
    if (_firestoreOverride != null) return _uid != null;
    if (Firebase.apps.isEmpty) return false;
    return _uid != null;
  }

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  String? get _uid {
    if (_explicitUid != null) return _explicitUid;
    try {
      if (_authOverride != null) return _authOverride.currentUser?.uid;
      if (Firebase.apps.isEmpty) return null;
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  String get _scopeUid => _uid ?? 'local_guest';

  String _threadsKey(String profileId) =>
      '$_threadsPrefix${_scopeUid}_$profileId';

  String _messagesKey(String profileId, String threadId) =>
      '$_messagesPrefix${_scopeUid}_${profileId}_$threadId';

  CollectionReference<Map<String, dynamic>> _threadsCol(
    String uid,
    String profileId,
  ) => _firestore
      .collection('users')
      .doc(uid)
      .collection('profiles')
      .doc(profileId)
      .collection('chatThreads');

  CollectionReference<Map<String, dynamic>> _messagesCol(
    String uid,
    String profileId,
    String threadId,
  ) => _threadsCol(uid, profileId).doc(threadId).collection('messages');

  /// Synchronous local read for instant zero-jank rendering on screen open.
  List<ChatThread> getLocalThreads(String profileId) {
    final raw = _sharedPrefs.getString(_threadsKey(profileId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final list = decoded
          .whereType<Map>()
          .map(
            (m) => ChatThread.fromMap(
              m.map((k, v) => MapEntry(k.toString(), v)),
              fallbackProfileId: profileId,
            ),
          )
          .where((t) => t.id.isNotEmpty)
          .toList();
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveLocalThreads(
    String profileId,
    List<ChatThread> threads,
  ) async {
    final sorted = List<ChatThread>.from(threads)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final trimmed = sorted.take(_maxThreadsPerProfile).toList();
    await _sharedPrefs.setString(
      _threadsKey(profileId),
      jsonEncode(trimmed.map((t) => t.toMap()).toList()),
    );
    final db = _localDb;
    if (db != null) {
      for (final t in trimmed) {
        try {
          await db.upsertChatThread(
            LocalChatThreadRecord(
              id: t.id,
              profileId: profileId,
              title: t.title,
              preview: t.preview,
              messageCount: t.messageCount,
              createdAt: t.createdAt,
              updatedAt: t.updatedAt,
            ),
          );
        } catch (e) {
          debugPrint('SQLite chat_threads title mirror skipped: $e');
        }
      }
    }
  }

  /// Hydrates local chat titles from SQLite `chat_threads` into the local cache
  /// and notifies listeners (e.g. when opening the ChatGPT-style Drawer).
  Future<List<ChatThread>> hydrateFromSqlite(String profileId) async {
    final db = _localDb;
    final cached = getLocalThreads(profileId);
    if (db == null) return cached;
    try {
      final rows = await db.getChatThreads(profileId);
      if (rows.isEmpty) return cached;
      final merged = <String, ChatThread>{
        for (final c in cached) c.id: c,
      };
      for (final row in rows) {
        final thread = ChatThread(
          id: row.id,
          profileId: row.profileId,
          title: row.title,
          preview: row.preview,
          messageCount: row.messageCount,
          createdAt: row.createdAt,
          updatedAt: row.updatedAt,
        );
        final existing = merged[thread.id];
        if (existing == null || thread.updatedAt >= existing.updatedAt) {
          merged[thread.id] = thread;
        }
      }
      final list = merged.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      await _sharedPrefs.setString(
        _threadsKey(profileId),
        jsonEncode(list.take(_maxThreadsPerProfile).map((t) => t.toMap()).toList()),
      );
      _notifyLocalChange('threads:$profileId');
      return list;
    } catch (e) {
      debugPrint('SQLite chat_threads read fallback: $e');
      return cached;
    }
  }

  /// Synchronous local message read for instant thread switching offline.
  List<AssistantMessage> getLocalMessages(String profileId, String threadId) {
    final raw = _sharedPrefs.getString(_messagesKey(profileId, threadId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final list = decoded
          .whereType<Map>()
          .map(
            (m) => AssistantMessage.fromStorageMap(
              m.map((k, v) => MapEntry(k.toString(), v)),
            ),
          )
          .where((m) => m.id.isNotEmpty)
          .toList();
      list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveLocalMessages(
    String profileId,
    String threadId,
    List<AssistantMessage> messages,
  ) async {
    final sorted = List<AssistantMessage>.from(messages)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final kept = sorted.length > _maxMessagesPerThread
        ? sorted.sublist(sorted.length - _maxMessagesPerThread)
        : sorted;
    await _sharedPrefs.setString(
      _messagesKey(profileId, threadId),
      jsonEncode(kept.map((m) => m.toStorageMap()).toList()),
    );
  }

  /// Streams local threads immediately, then subscribes to real-time Cloud Firestore
  /// updates (`snapshots()`) when signed in so Android & Web stay live-synced.
  Stream<List<ChatThread>> watchThreads(String profileId) {
    final controller = StreamController<List<ChatThread>>();
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;
    StreamSubscription<String>? localSub;

    void emitLocal() {
      if (!controller.isClosed) {
        controller.add(getLocalThreads(profileId));
      }
    }

    emitLocal();

    localSub = _localEvents.stream.listen((tag) {
      if (tag == 'all' || tag == 'threads:$profileId') {
        emitLocal();
      }
    });

    if (_canUseCloud) {
      final uid = _uid!;
      try {
        sub = _threadsCol(uid, profileId)
            .orderBy('updatedAt', descending: true)
            .limit(_maxThreadsPerProfile)
            .snapshots()
            .listen(
              (snap) async {
                final remoteById = <String, ChatThread>{};
                for (final doc in snap.docs) {
                  final thread = ChatThread.fromMap(
                    doc.data(),
                    docId: doc.id,
                    fallbackProfileId: profileId,
                  );
                  if (thread.id.isNotEmpty) {
                    remoteById[thread.id] = thread;
                  }
                }
                // Merge local & remote, preferring whichever has the newer updatedAt.
                final merged = <String, ChatThread>{
                  for (final local in getLocalThreads(profileId))
                    local.id: local,
                };
                for (final entry in remoteById.entries) {
                  final existing = merged[entry.key];
                  if (existing == null ||
                      entry.value.updatedAt >= existing.updatedAt) {
                    merged[entry.key] = entry.value;
                  }
                }
                final list = merged.values.toList()
                  ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
                await _saveLocalThreads(profileId, list);
                if (!controller.isClosed) controller.add(list);
              },
              onError: (Object e) {
                debugPrint('Chat threads real-time stream fallback: $e');
              },
            );
      } catch (e) {
        debugPrint('Chat threads stream init skipped: $e');
      }
    }

    controller.onCancel = () async {
      await localSub?.cancel();
      await sub?.cancel();
    };
    return controller.stream;
  }

  /// Streams cached messages immediately, then receives live Firestore message
  /// updates for the active thread in real time.
  Stream<List<AssistantMessage>> watchMessages(
    String profileId,
    String threadId,
  ) {
    final controller = StreamController<List<AssistantMessage>>();
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;
    StreamSubscription<String>? localSub;

    void emitLocal() {
      if (!controller.isClosed) {
        controller.add(getLocalMessages(profileId, threadId));
      }
    }

    emitLocal();

    localSub = _localEvents.stream.listen((tag) {
      if (tag == 'all' || tag == 'msgs:$profileId:$threadId') {
        emitLocal();
      }
    });

    if (_canUseCloud) {
      final uid = _uid!;
      try {
        sub = _messagesCol(uid, profileId, threadId)
            .orderBy('timestamp', descending: false)
            .limit(_maxMessagesPerThread)
            .snapshots()
            .listen(
              (snap) async {
                final merged = <String, AssistantMessage>{
                  for (final local in getLocalMessages(profileId, threadId))
                    local.id: local,
                };
                for (final doc in snap.docs) {
                  final msg = AssistantMessage.fromStorageMap(
                    doc.data(),
                    docId: doc.id,
                  );
                  if (msg.id.isNotEmpty) {
                    merged[msg.id] = msg;
                  }
                }
                final list = merged.values.toList()
                  ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
                await _saveLocalMessages(profileId, threadId, list);
                if (!controller.isClosed) controller.add(list);
              },
              onError: (Object e) {
                debugPrint('Chat messages real-time stream fallback: $e');
              },
            );
      } catch (e) {
        debugPrint('Chat messages stream init skipped: $e');
      }
    }

    controller.onCancel = () async {
      await localSub?.cancel();
      await sub?.cancel();
    };
    return controller.stream;
  }

  /// Saves a message locally FIRST (instant & 100% offline-safe), updates the
  /// thread metadata, and mirrors both to Cloud Firestore when signed in.
  Future<ChatThread> appendMessage({
    required String profileId,
    required ChatThread thread,
    required AssistantMessage message,
  }) => _serializeWrite(() async {
    final existingMsgs = List<AssistantMessage>.from(
      getLocalMessages(profileId, thread.id),
    );
    existingMsgs.removeWhere((m) => m.id == message.id);
    existingMsgs.add(message);
    await _saveLocalMessages(profileId, thread.id, existingMsgs);

    // Refresh existing thread metadata if already stored so title/createdAt stay intact.
    final currentThreads = List<ChatThread>.from(getLocalThreads(profileId));
    final existingIdx = currentThreads.indexWhere((t) => t.id == thread.id);
    final baseThread = existingIdx >= 0 ? currentThreads[existingIdx] : thread;

    final updatedThread = baseThread.copyWith(
      preview: ChatThread.previewFromText(message.text),
      messageCount: existingMsgs.length,
      updatedAt: message.timestamp > baseThread.updatedAt
          ? message.timestamp
          : DateTime.now().millisecondsSinceEpoch,
    );

    currentThreads.removeWhere((t) => t.id == updatedThread.id);
    currentThreads.insert(0, updatedThread);
    await _saveLocalThreads(profileId, currentThreads);
    _notifyLocalChange('threads:$profileId');
    _notifyLocalChange('msgs:$profileId:${thread.id}');

    // Push to Cloud Firestore asynchronously (never blocks offline chat).
    if (_canUseCloud) {
      final uid = _uid!;
      unawaited(
        _syncMessageToCloud(uid, profileId, updatedThread, message),
      );
    }

    return updatedThread;
  });

  Future<void> _syncMessageToCloud(
    String uid,
    String profileId,
    ChatThread thread,
    AssistantMessage message,
  ) async {
    try {
      final threadRef = _threadsCol(uid, profileId).doc(thread.id);
      final msgRef = _messagesCol(uid, profileId, thread.id).doc(message.id);
      final batch = _firestore.batch();
      batch.set(threadRef, thread.toMap(), SetOptions(merge: true));
      batch.set(msgRef, message.toStorageMap(), SetOptions(merge: true));
      await batch.commit();
    } catch (e) {
      debugPrint('Chat cloud sync deferred (saved locally): $e');
    }
  }

  /// Syncs any locally saved offline chat threads & messages up to Cloud
  /// Firestore once connectivity returns. Deterministic IDs guarantee zero
  /// duplicates across offline → online transitions.
  Future<void> syncPendingThreadsToCloud(String profileId) async {
    if (!_canUseCloud) return;
    final uid = _uid!;
    final threads = await hydrateFromSqlite(profileId);
    for (final thread in threads.take(15)) {
      final msgs = getLocalMessages(profileId, thread.id);
      if (msgs.isEmpty) continue;
      try {
        final batch = _firestore.batch();
        batch.set(
          _threadsCol(uid, profileId).doc(thread.id),
          thread.toMap(),
          SetOptions(merge: true),
        );
        for (final msg in msgs.take(_maxMessagesPerThread)) {
          batch.set(
            _messagesCol(uid, profileId, thread.id).doc(msg.id),
            msg.toStorageMap(),
            SetOptions(merge: true),
          );
        }
        await batch.commit();
      } catch (e) {
        debugPrint('Offline chat catch-up sync deferred for ${thread.id}: $e');
      }
    }
  }

  /// Deletes a single saved conversation locally (SQLite + cache) and from Cloud Firestore.
  Future<void> deleteThread(String profileId, String threadId) =>
      _serializeWrite(() async {
        final threads = getLocalThreads(profileId)
            .where((t) => t.id != threadId)
            .toList();
        await _saveLocalThreads(profileId, threads);
        await _sharedPrefs.remove(_messagesKey(profileId, threadId));
        final db = _localDb;
        if (db != null) {
          try {
            await db.deleteChatThread(threadId);
          } catch (e) {
            debugPrint('SQLite chat_threads delete skipped: $e');
          }
        }
        _notifyLocalChange('threads:$profileId');
        _notifyLocalChange('msgs:$profileId:$threadId');

        if (_canUseCloud) {
          final uid = _uid!;
          try {
            final msgsSnap = await _messagesCol(uid, profileId, threadId).get();
            final batch = _firestore.batch();
            for (final doc in msgsSnap.docs) {
              batch.delete(doc.reference);
            }
            batch.delete(_threadsCol(uid, profileId).doc(threadId));
            await batch.commit();
          } catch (e) {
            debugPrint('Cloud thread delete skipped: $e');
          }
        }
      });

  /// Clears ALL saved AI chat threads locally (SQLite + cache) and in Cloud Firestore.
  Future<void> clearAllHistory({List<String> profileIds = const []}) =>
      _serializeWrite(() async {
        final keysToRemove = _sharedPrefs
            .getKeys()
            .where(
              (k) =>
                  k.startsWith('$_threadsPrefix${_scopeUid}_') ||
                  k.startsWith('$_messagesPrefix${_scopeUid}_'),
            )
            .toList();
        for (final key in keysToRemove) {
          await _sharedPrefs.remove(key);
        }
        final db = _localDb;
        if (db != null) {
          for (final profileId in profileIds) {
            try {
              final rows = await db.getChatThreads(profileId);
              for (final row in rows) {
                await db.deleteChatThread(row.id);
              }
            } catch (e) {
              debugPrint('SQLite chat_threads clear skipped for $profileId: $e');
            }
          }
        }
        _notifyLocalChange('all');

        if (_canUseCloud && profileIds.isNotEmpty) {
          final uid = _uid!;
          for (final profileId in profileIds) {
            try {
              final snap = await _threadsCol(uid, profileId).get();
              for (final threadDoc in snap.docs) {
                final msgsSnap = await threadDoc.reference
                    .collection('messages')
                    .get();
                final batch = _firestore.batch();
                for (final msgDoc in msgsSnap.docs) {
                  batch.delete(msgDoc.reference);
                }
                batch.delete(threadDoc.reference);
                await batch.commit();
              }
            } catch (e) {
              debugPrint('Cloud chat clear skipped for $profileId: $e');
            }
          }
        }
      });
}

final chatHistoryRepositoryProvider = Provider<ChatHistoryRepository>((ref) {
  final prefs = ref.watch(sharedPrefsProvider);
  LocalDbRepository? localDb;
  try {
    localDb = ref.watch(localDbProvider);
  } catch (_) {
    localDb = null;
  }
  String? uid;
  if (Firebase.apps.isNotEmpty) {
    uid = ref.watch(authStateProvider).valueOrNull?.uid;
  }
  final repo = ChatHistoryRepository(
    prefs: prefs,
    localDb: localDb,
    uidOverride: uid,
  );
  ref.listen<AsyncValue<bool>>(connectivityOnlineProvider, (prev, next) {
    final nowOnline = next.valueOrNull ?? false;
    final wasOnline = prev?.valueOrNull ?? false;
    if (nowOnline && !wasOnline && repo.isCloudSyncActive) {
      final profiles = ref.read(familyProfilesProvider).valueOrNull ?? const [];
      for (final p in profiles) {
        unawaited(repo.syncPendingThreadsToCloud(p.id));
      }
    }
  });
  ref.onDispose(repo.dispose);
  return repo;
});
