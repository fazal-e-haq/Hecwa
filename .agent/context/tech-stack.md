# Verified Technology Stack

Grounded directly in `pubspec.yaml` and `functions/package.json` — do not guess or substitute dependencies.

---

## 1. Flutter / Dart Client (`pubspec.yaml`)
- **Dart SDK**: `^3.14.0` · **App Version**: `1.0.0+1`
- **UI & Icons**: `material_ui: ^1.11.0`, `lucide_icons_flutter: ^4.0.5`, `cupertino_icons: ^1.0.8`
- **Typography**: Bundled `IBMPlexSans` (`assets/fonts/ibm_plex_sans/`, weights `100–700` + italics; NO runtime GoogleFonts calls)
- **State & Routing**: `flutter_riverpod: ^2.6.1`, `go_router: ^14.8.1`
- **Firebase**: `firebase_core: ^5.2.0`, `firebase_auth: ^7.1.0`, `cloud_firestore: ^7.2.0`, `cloud_functions: ^7.1.0`, `firebase_storage: ^14.1.0`, `google_sign_in: ^7.1.1`
- **Offline Storage**: `sqflite: ^2.4.2`, `sqflite_common_ffi: ^2.3.5` (dev/tests), `shared_preferences: ^2.5.3`, `path: ^1.9.1`
- **On-Device Edge AI**: `flutter_edge_ai: ^2.8.0`, `flutter_edge_ai_litertlm: ^1.22.1`
- **Voice, Media & Charts**: `speech_to_text: ^7.5.0`, `flutter_tts`, `audioplayers: ^6.8.1`, `image_picker: ^1.1.2`, `file_picker: ^13.4.1`, `image: ^4.5.4`, `fl_chart: ^1.3.2`
- **Alarms, Location & Connectivity**: `flutter_local_notifications: ^23.0.4`, `timezone: ^0.11.2`, `flutter_timezone: ^5.1.1`, `geolocator: ^14.1.2`, `connectivity_plus: ^6.1.3`, `url_launcher: ^6.3.1`, `intl: ^0.20.2`, `uuid: ^4.5.1`

---

## 2. Backend (`functions/`)
- **Platform**: Firebase Cloud Functions v2 (`region: "us-central1"`, scale-to-zero `minInstances: 0`, `maxInstances: 3`)
- **Language**: TypeScript + Node built-in test runner (`node --test`)
- **AI SDK**: `@google/genai` (`vertexai: true`, project `hecwa-ai`, location `"global"`)
- **Models**: `gemini-3.8-flash` (fallback `gemini-3.5-flash`), `gemini-3.8-flash-tts` (fallback `gemini-3.8-flash-lite-tts`)
- **Database & Security**: Cloud Firestore (`firestore.rules`) + Firebase Storage
