import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/app_providers.dart';

/// Local optional metadata for a family member (phone number & avatar photo)
/// stored privately on-device without expanding Firestore document schemas.
class MemberProfileExtras {
  const MemberProfileExtras({
    this.phone = '',
    this.avatarBase64 = '',
  });

  final String phone;
  final String avatarBase64;

  bool get hasAvatar => avatarBase64.isNotEmpty;

  Uint8List? decodeAvatarBytes() {
    if (avatarBase64.isEmpty) return null;
    try {
      return base64Decode(avatarBase64);
    } catch (_) {
      return null;
    }
  }

  MemberProfileExtras copyWith({
    String? phone,
    String? avatarBase64,
  }) => MemberProfileExtras(
    phone: phone ?? this.phone,
    avatarBase64: avatarBase64 ?? this.avatarBase64,
  );

  Map<String, dynamic> toMap() => {
    'phone': phone,
    'avatarBase64': avatarBase64,
  };

  factory MemberProfileExtras.fromMap(Map<String, dynamic> map) {
    return MemberProfileExtras(
      phone: (map['phone'] ?? '').toString(),
      avatarBase64: (map['avatarBase64'] ?? '').toString(),
    );
  }
}

/// Manages Family Name and per-member optional fields (phone & avatar image)
/// backed by [SharedPreferences].
class MemberProfileExtrasController
    extends Notifier<Map<String, MemberProfileExtras>> {
  static const _extrasKey = 'hecwa_member_extras_v1';
  static const _familyNameKey = 'hecwa_family_name_v1';

  @override
  Map<String, MemberProfileExtras> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final raw = prefs.getString(_extrasKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <String, MemberProfileExtras>{};
      for (final entry in decoded.entries) {
        if (entry.value is Map) {
          result[entry.key.toString()] = MemberProfileExtras.fromMap(
            (entry.value as Map).map((k, v) => MapEntry(k.toString(), v)),
          );
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  String getFamilyName() {
    return ref.read(sharedPrefsProvider).getString(_familyNameKey)?.trim() ?? '';
  }

  Future<void> setFamilyName(String name) async {
    final clean = name.trim();
    final prefs = ref.read(sharedPrefsProvider);
    if (clean.isEmpty) {
      await prefs.remove(_familyNameKey);
    } else {
      await prefs.setString(_familyNameKey, clean);
    }
    ref.invalidate(familyAccountNameProvider);
  }

  Future<void> saveExtras(
    String profileId, {
    String? phone,
    Uint8List? avatarBytes,
    bool clearAvatar = false,
  }) async {
    final current = state[profileId] ?? const MemberProfileExtras();
    final next = current.copyWith(
      phone: phone ?? current.phone,
      avatarBase64: clearAvatar
          ? ''
          : (avatarBytes != null
                ? base64Encode(avatarBytes)
                : current.avatarBase64),
    );
    final updated = Map<String, MemberProfileExtras>.from(state)
      ..[profileId] = next;
    state = updated;
    await _persist(updated);
  }

  Future<void> removeExtras(String profileId) async {
    if (!state.containsKey(profileId)) return;
    final updated = Map<String, MemberProfileExtras>.from(state)
      ..remove(profileId);
    state = updated;
    await _persist(updated);
  }

  Future<void> clearAll() async {
    state = const {};
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.remove(_extrasKey);
    await prefs.remove(_familyNameKey);
    ref.invalidate(familyAccountNameProvider);
  }

  Future<void> _persist(Map<String, MemberProfileExtras> map) async {
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.setString(
      _extrasKey,
      jsonEncode(map.map((k, v) => MapEntry(k, v.toMap()))),
    );
  }
}

final memberProfileExtrasProvider =
    NotifierProvider<
      MemberProfileExtrasController,
      Map<String, MemberProfileExtras>
    >(MemberProfileExtrasController.new);

final familyAccountNameProvider = Provider<String>((ref) {
  final prefs = ref.watch(sharedPrefsProvider);
  return prefs.getString('hecwa_family_name_v1')?.trim() ?? '';
});
