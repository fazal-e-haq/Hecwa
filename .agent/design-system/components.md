# Shared UI Components Catalog

Reuse existing shared primitives before creating new widgets. Never duplicate shadows, borders, or button chrome inline.

---

## 1. Core Primitives (`lib/core/widgets/hecwa_common_widgets.dart`)
- **`HecwaSurface`**: Primary elevated surface (`radius: 24` default, `tokens.surfaceElevated`, `1px` `tokens.subtleBorder` in Dark Mode, soft `tokens.shadowAmbient`). Supports optional `onTap` with `InkWell`. **Never nest inside another `HecwaSurface`.**
- **`BouncyTap`**: Spring-scale press wrapper (`scale: 0.97`, `120ms`). Omit `onTap` when wrapping a widget that handles its own tap (`FilledButton`, `HecwaSurface`) so gestures never double-fire.
- **`SemanticTag`**: Soft borderless pill badge for high-signal medical states (`ClinicalTone.primary | safe | caution | danger | offline`). Use sparingly (max 1 per item).
- **`InlineStatusDot`**: Minimal 7px colored dot + single-line label (used for streaks, refill warnings).
- **`SheetHandle`**: 40x4 centered pill drag handle for modal bottom sheets.
- **`SubtleDisclaimerText`**: Quiet `shieldCheck` + muted guidance line without boxy alert framing.
- **`FadeSlideIn`**: Staggered fade + subtle upward slide entrance (`380ms easeOutCubic`).
- **`HecwaBrandLogo`**: Responsive PNG/WebP logo with presets (`splash`, `header`, `sidebar`).

## 2. Interactive Card Stack (`lib/core/widgets/card/tilted_card_stack.dart`)
- **`HecwaTiltedCardStack<T>`**: Reusable 3-layer tilted swipeable card deck:
  - Front card rests with subtle tilt (`-0.024 rad`) and follows horizontal finger drag (`dx`, dynamic tilt, smooth fly-out or spring-back).
  - Middle (`+0.056 rad`, `scale 0.945`) and back (`-0.064 rad`, `scale 0.895`) cards fan behind and scale forward smoothly as you drag.
  - Bounded width (`clamp(220, 396)`) so cards look crisp on mobile, small tablet, and big tablet.
  - Includes compact prev/next arrows, morphing dots, and `1/N` counter.
  - Used by **`FoodRecommendationStackDeck`** (Home & Scan Result) and **Profile Family Members**.

## 3. Bespoke Hecwa AI Visuals (`lib/core/widgets/hecwa_ai_orb.dart`)
- **`HecwaAiMark`**: Hecwa's original geometric AI emblem — sculpted medical cross + **H** pillar silhouette + pulsing 4-point neural core + asymmetrical vital orbital arcs. Used on `HecwaAiFab`, `HecwaAiAvatarIcon`, desktop Assistant rail, and inside `HecwaAiOrb`.
- **`HecwaAiOrb`**: Living 3D-feel fluid emerald-teal orb with sculpted silk ribbons, voice-reactive sonar rings, and `HecwaAiMark` at its center (`HecwaOrbMode.idle | listening | thinking | speaking`).
- **`HecwaAiWakeEdgeGlow`**: Siri / Hey Google-style animated emerald-mint-cyan luminous screen-edge glow + rising bottom wave aura rendered during long-press Quick AI overlay.
- **`shouldRunAmbientMotion(BuildContext)`**: Gates infinite ambient tickers so Reduce Motion and widget tests (`pumpAndSettle`) work cleanly.

## 4. Bundled Illustrations (`lib/core/widgets/hecwa_illustration.dart`)
- **`HecwaIllustration`**: Renders locally bundled WebP artwork (`HecwaArtwork.scan`, `safety`, `offline`, `welcome`, `family`) decoded to visible pixel width (`cacheWidth`) to keep GPU/RAM low on budget Android phones.

## 5. Typography & Pickers
- **`AccentHeading`** (`lib/core/widgets/text/accent_heading.dart`): High-contrast editorial display heading for Onboarding/Auth.
- **`pickReminderTime`** (`lib/core/widgets/reminder_time_picker.dart`): Accessible reminder time selector for medication schedules.
