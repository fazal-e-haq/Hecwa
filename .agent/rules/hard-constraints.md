# Hard Non-Negotiable Constraints

Every AI agent and human contributor working in the Hecwa codebase **MUST** obey every rule in this file without exception. Violating any rule below is a blocking defect.

---

## 1. Branding & Naming
- **MUST** refer to the app exclusively as **Hecwa** (`Health care with AI`) and the conversational assistant as **Hecwa Assistant**.
- **MUST NEVER** call the assistant "Sehat Assistant" or display raw backend engine names (`Cloud Gemini`, `Vertex AI`, `Offline Gemma`) as headers or subtitles above AI chat answers or on the Home screen.
- **MUST NEVER** place the Hecwa logo or app name on the Home Dashboard top bar or on the Onboarding top bar.

## 2. Zero Emergency Call Numbers (Strict `1122` Ban)
- **MUST NEVER** include `1122`, `tel:1122`, Rescue 1122 call buttons, or hardcoded emergency dialer links anywhere in `lib/`, `functions/`, `assets/`, or localization strings.
- For life-threatening symptoms, the Emergency Red-Flag Gate **MUST** direct the user to the **nearest Emergency Room / Emergency Hospital** (with Google Maps shortcut when available) — never an automated phone dialer.

## 3. Typography & Fonts
- **MUST** use bundled **`IBMPlexSans`** (`assets/fonts/ibm_plex_sans/`) exclusively across the entire app (Light & Dark themes).
- **MUST NEVER** call `GoogleFonts.*` at runtime in `lib/` (even if `google_fonts` exists in `pubspec.yaml`). All font weights (`100–700`, regular & italic) are statically bundled.

## 4. Anti-"AI Slop" & Anti-Card-Clutter UX
- **MUST NEVER** nest a card (`HecwaSurface` or shadowed `Container`) inside another card.
- **MUST NEVER** wrap AI Assistant answers in outer card containers — AI replies breathe directly on the canvas (user messages remain in emerald bubbles).
- **MUST NEVER** stamp generic sparkle icons (`LucideIcons.sparkles`), flashy neon gradients, or unnecessary `"AI"` pills across everyday lists, food cards, or scan screens.
- **MUST** use Hecwa's bespoke geometric **`HecwaAiMark`** (`lib/core/widgets/hecwa_ai_orb.dart`) on `HecwaAiFab` and the desktop Assistant rail — never replace it with generic sparkle icons.
- **MUST** keep information concise and scannable for busy caregivers and elderly users (short 1-line card takeaways, ~10–12s spoken audio summaries, grouped surfaces with hairline `Divider`s instead of 10 separate stacked cards).

## 5. Color & Theme Discipline
- **MUST NEVER** hardcode raw Flutter colors (`Colors.red`, `Colors.grey`, `Color(0xFF...)`) in feature screens for text, surfaces, borders, or semantic alerts.
- **MUST** read all theme tokens via `context.hecwaColors`, `context.colors`, `context.textStyles`, and `context.isDark`.
- **MUST** verify every UI change works cleanly in **both Light Mode and Dark Mode**.
- **MUST NEVER** put Light/Dark theme toggle icons inside primary tab screen AppBars (`Home`, `Scan`, `Tracker`, `Profile`, `Records`) — Theme Toggle lives in **`SettingsScreen`** (and the Desktop sidebar rail footer).

## 6. Navigation & Interaction Invariants
- **MUST** keep `HecwaBottomBar` strictly to **4 primary tabs** (`Home`, `Scan`, `Tracker`, `Profile`). The AI Assistant lives exclusively in **`HecwaAiFab`**.
- **MUST** hide `HecwaBottomBar` and `HecwaAiFab` on mobile when on `/assistant`, `/scan/result`, `/schedule/review`, `/settings`, `/privacy`, and `/notifications`.
- **MUST** keep `HecwaAiFab` dual-action: **Tap** opens `/assistant`; **Long-Press** opens `showHecwaQuickCommandOverlay(context)` directly **over the current screen** without navigating away.
- **MUST** keep Onboarding finger-scroll disabled (`NeverScrollableScrollPhysics`), illustration cardless on the curved circle backdrop, and final slide strictly **swipe-only** to reach `/auth` (otherwise use `Skip`).
- **MUST** show a confirmation `AlertDialog` (`Sign out of Hecwa?`) before executing Sign Out in `SettingsScreen`.

## 7. Security & Privacy
- **MUST NEVER** commit API keys, service account JSONs, `.env` secrets, or patient PII into the repository.
- **MUST NEVER** bypass Firestore Security Rules (`firestore.rules`) or upload invalid enum values (e.g., `doseLogs` status `'pending'` deletes the remote doc instead of writing `'pending'`).
- **MUST** keep `FamilyProfile.dietGuide` under `<= 12` top-level keys (Firestore rules cap at 30 keys).
