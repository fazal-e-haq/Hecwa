import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/database/local_db.dart';
import 'core/database/local_db_repository.dart';
import 'core/services/notification_service.dart';
import 'core/state/app_providers.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase, SharedPreferences, and local SQLite/Web DB concurrently
  // to cut 300–700 ms off cold-start time before the first frame paints.
  final localDb = createPlatformLocalDb();
  late final SharedPreferences prefs;
  await Future.wait<void>([
    Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform),
    SharedPreferences.getInstance().then((p) => prefs = p),
    localDb.init(),
  ]);

  // AI Logic chat fallback and Live Talk need app attestation on Android.
  // The debug provider is compiled out of production builds; no token is
  // embedded in the app. Do not make offline records depend on attestation.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: kDebugMode
            ? const AndroidDebugProvider()
            : const AndroidPlayIntegrityProvider(),
      );
    } catch (error) {
      debugPrint(
        'Android App Check initialization failed: ${error.runtimeType}',
      );
    }
  }

  // Bound Cloud Firestore offline disk cache to 40 MB so long chat/vital histories
  // stay fast without unbounded storage growth.
  try {
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: 40 * 1024 * 1024,
    );
  } catch (_) {
    // Settings may already be locked or unsupported on certain test harnesses.
  }

  runApp(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(localDb),
      ],
      child: const HecwaApp(),
    ),
  );

  // Defer notification channel & timezone bootstrap until after first frame renders.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(HecwaNotificationService.instance.init());
  });
}
