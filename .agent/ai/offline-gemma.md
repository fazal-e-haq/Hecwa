# On-Device Offline AI (Gemma 3 LiteRT-LM)

Managed across `lib/core/ai/local_gemma.dart`, `local_gemma_io.dart`, `local_gemma_web.dart`, `local_gemma_models.dart`, and `lib/features/profile/presentation/offline_ai_screen.dart`.

---

## 1. Platform Split
- **Android (`local_gemma_io.dart`)**: Uses `flutter_edge_ai` (`^2.8.0`) + `flutter_edge_ai_litertlm` (`^1.22.1`) to download, verify integrity, import local `.litertlm` files, delete weights, and run 100% offline inference.
- **Web / Non-Android (`local_gemma_web.dart`)**: Graceful platform stub reporting Android-only availability (`gemma_android_only`), never throwing `MissingPluginException` on Flutter Web.

---

## 2. Model Options & Lifecycle
- Primary lightweight option: **`GemmaModelOption.gemma3_270m`** (fast, low RAM for Pakistani budget Android phones).
- Larger optional model: 6 GB+ RAM recommended.
- Lifecycle states (`LocalGemmaStatus`): `checking`, `notDownloaded`, `downloading`, `verifying`, `importing`, `ready`, `cancelling`, `removing`, `error`.
- **No Hugging Face read token prompt required** on `OfflineAiScreen` (direct download button + optional local `.litertlm` file import).

---

## 3. Inference Context Injection
When `AiAgentRouter` falls back to Layer 2 and Gemma is ready:
- Injects active `FamilyProfile` (name, relation, age, allergies, conditions), today's SQLite medication slots, recent vitals, and saved food guide highlights into a strict clinical system instruction.
- Enforces: never diagnose, never prescribe, concise response in `languageCode`, emergency → nearest Emergency Room, confirm changes with doctor/pharmacist.
