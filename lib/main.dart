import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app.dart';
import 'core/database/local_db.dart';
import 'core/database/local_db_repository.dart';
import 'core/services/notification_service.dart';
import 'core/state/app_providers.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase across Android & Flutter Web using generated FlutterFire options.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Bootstrap SharedPreferences, platform-split local database & Android exact notifications.
  final prefs = await SharedPreferences.getInstance();
  final localDb = createPlatformLocalDb();
  await localDb.init();
  await HecwaNotificationService.instance.init();

  runApp(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(localDb),
      ],
      child: const HecwaApp(),
    ),
  );
}
