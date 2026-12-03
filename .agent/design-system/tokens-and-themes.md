# Design Tokens & Theme System

Hecwa uses a **90 / 10 Clinical Emerald** palette: 90% calm neutral canvas and elevated surfaces, 10% intentional clinical emerald accent.

---

## 1. Theme Architecture
- **Facade**: `lib/core/theme/app_theme.dart` (`AppTheme.light({bool isRtl})`, `AppTheme.dark({bool isRtl})`)
- **Light Theme**: `lib/core/theme/light/light_theme.dart`
- **Dark Theme**: `lib/core/theme/dark/dark_theme.dart`
- **Token Extension**: `lib/core/theme/hecwa_colors.dart` (`HecwaColors extends ThemeExtension<HecwaColors>` with smooth `lerp` transitions)
- **Persistence**: `AppSettings.themeMode` saved under `SharedPreferences` key `'hecwa_theme_mode'` (`'light' | 'dark' | 'system'`).

### Context Accessors (`HecwaThemeContext`)
```dart
final tokens = context.hecwaColors; // HecwaColors
final colors = context.colors;      // ColorScheme
final text   = context.textStyles;  // TextTheme
final dark   = context.isDark;      // bool
```

---

## 2. Exact Color Tokens (`HecwaColors`)

| Token | Light Mode | Dark Mode | Purpose |
| :--- | :--- | :--- | :--- |
| `colorScheme.primary` | `#137F6E` | `#199E89` | Clinical emerald primary CTA, active tabs, accents |
| `canvas` | `#F5F7F6` | `#0B1114` | Root screen scaffold background (soft mist / OLED slate) |
| `surfaceElevated` | `#FFFFFF` | `#131D22` | Floating cards (`HecwaSurface`), modals, nav bars |
| `primarySoftTint` | `#E6F6F4` | `#10332E` | Soft emerald chip/medallion tint |
| `primaryGradientEnd` | `#0D9488` | `#1FA692` | Secondary emerald tone for FAB & active wheel date |
| `subtleBorder` | `#E5ECEA` | `#21313A` | 1px architectural hairline in dark mode & inputs |
| `dividerSubtle` | `#EFF4F2` | `#1A272F` | In-card hairline row separators |
| `shadowAmbient` | `#0E0F172A` | `#5A000000` | Whisper-soft floating ambient elevation shadow |
| `textPrimary` | `#0F172A` | `#F1F5F9` | Headlines, body titles, primary values |
| `textSecondary` | `#526377` | `#9FB0C0` | Supporting descriptions, subtitles |
| `textMuted` | `#8A99AA` | `#6F8396` | Hints, metadata, chevrons, quiet disclaimers |
| `safeForeground` / `safeBackground` | `#15803D` / `#ECFDF5` | `#4ADE80` / `#0E2B1E` | Safe checks, savings, positive adherence |
| `cautionForeground` / `cautionBackground` | `#B45309` / `#FFFBEB` | `#FBBF24` / `#2D220A` | Refill soon, moderate interactions, skipped doses |
| `dangerForeground` / `dangerBackground` | `#DC2626` / `#FEF2F2` | `#F87171` / `#331419` | Allergy alerts, duplicate salt, high-risk, sign-out |
| `offlineBadgeForeground` / `offlineBadgeBackground` | `#4F46E5` / `#EEF2FF` | `#A5B4FC` / `#1B1F3F` | Offline / assistant secondary accents |
| `slotBackground` | `#EDF3F1` | `#17242B` | Subtle input pills, icon backdrops, segmented tracks |

---

## 3. Typography (`IBMPlexSans`)
- **Single bundled font family**: `AppTheme.fontFamily = 'IBMPlexSans'` (defined in `pubspec.yaml`, weights `100` Thin through `700` Bold + italics in `assets/fonts/ibm_plex_sans/`).
- **Zero runtime font fetching**: Never use `GoogleFonts.*`.
- **Scaling**: Global `TextScaler.linear(1.28)` when **Bara Text** is active.
