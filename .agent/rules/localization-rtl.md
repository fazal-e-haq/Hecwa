# Localization, RTL & Accessibility Rules

Hecwa is built for multilingual Pakistani households, including elderly parents with low vision. Every screen MUST support all 5 languages, RTL directionality, and Bara Text scaling without a single pixel of overflow.

---

## 1. Supported Languages (`HecwaLanguage` in `lib/core/localization/hecwa_l10n.dart`)

| Enum | Code | Native Name | Direction | STT Locale |
| :--- | :--- | :--- | :--- | :--- |
| `HecwaLanguage.urdu` | `ur` | اردو | **RTL** | `ur_PK` |
| `HecwaLanguage.pashto` | `ps` | پښتو | **RTL** | `ps_AF` |
| `HecwaLanguage.english` | `en` | English | LTR | `en_US` |
| `HecwaLanguage.hindi` | `hi` | हिन्दी | LTR | `hi_IN` |
| `HecwaLanguage.romanUrdu` | `ur-Latn` | Roman Urdu | LTR | `ur_PK` |

---

## 2. Localization Rules
- **MUST** read localized chrome strings via `ref.watch(l10nProvider).t('key_name')`.
- **MUST** add any new user-facing key to **all 5 language maps** (`en`, `ur`, `ps`, `hi`, `ur-Latn`) in `HecwaL10n._strings` (fallback to `'en'` is a safety net, not an excuse to omit translations).
- Each `FamilyProfile` stores its own `preferredLanguage` for AI responses and voice playback, independent of the global UI language (`AppSettings.language`).

---

## 3. RTL (Urdu & Pashto) Layout Rules
- **MUST** use directional geometry everywhere:
  - `EdgeInsetsDirectional` instead of `EdgeInsets.only(left: ..., right: ...)`
  - `AlignmentDirectional.centerStart` / `centerEnd` instead of `Alignment.centerLeft` / `centerRight`
  - `PositionedDirectional(start: ..., end: ...)` instead of `Positioned(left: ..., right: ...)`
- **MUST** mirror directional icons and gestures when `Directionality.of(context) == TextDirection.rtl`:
  - Back button uses `LucideIcons.arrowRight` in RTL (`HecwaAppBar` handles this automatically).
  - Horizontal drag sliders (e.g. Onboarding `_SwipeOnlyStartPill`) invert `details.delta.dx` in RTL.
- **MUST** test every primary screen in **Pashto (`ps`) RTL** (the longest script width in the app!).

---

## 4. Bara Text (Elderly Accessibility — `1.28x`)
- Controlled by `AppSettings.baraText` (`SharedPreferences` key `'hecwa_bara_text'`), toggled in **`SettingsScreen`**.
- Applies `TextScaler.linear(1.28)` globally at the root `HecwaApp`.
- **Mandatory Overflow Safeguards**:
  - **NEVER** give fixed tight heights to multi-line text containers without checking `MediaQuery.textScalerOf(context).scale(1.0)`.
  - Where fixed heights are needed (e.g. horizontal strips, `HecwaTiltedCardStack`, `_DateWheel3DPicker`), scale height up cleanly when `textScale > 1.12` (e.g., `214 -> 248`, `108 -> 124`).
  - Switch 2-column compact fact tiles (e.g. Portion + Best Time in Food Guide Sheet) to vertical stacking when `textScale > 1.15` or `maxWidth < 340`.
  - Keep AppBar actions compact (`38x38` icon circles) so titles never overflow in Pashto RTL + Bara Text.
  - Provide `Semantics(button: true, label: ...)` and `Tooltip` on every icon-only action button.
