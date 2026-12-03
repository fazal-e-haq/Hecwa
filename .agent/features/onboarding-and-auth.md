# Feature: Onboarding & Authentication

## 1. Onboarding (`lib/features/onboarding/presentation/onboarding_screen.dart`)
- **3-Step Care Story**: `Read your report` (`HecwaArtwork.scan`) → `Spot a medicine overlap` (`HecwaArtwork.safety`) → `Take your AI offline` (`HecwaArtwork.offline`).
- **Strict UX Contracts**:
  - **No finger scrolling** on slides: `PageView.builder(..., physics: const NeverScrollableScrollPhysics())` — advances strictly via the **Next** button.
  - **No app logo or app name** in the top bar — only the **`Skip`** pill aligned to top-end.
  - **No background card around illustrations**: `HecwaIllustration` floats directly on the deeply rounded curved emerald circle backdrop (`_OnboardingCircleBackdropPainter` with rotating orbital rings) and rotates smoothly along the circular arc between slides.
  - **Swipe-only finish on Slide 3**: `_SwipeOnlyStartPill` requires dragging the circular emerald handle across the track to proceed to `/auth` (Welcome screen); a plain tap only nudges the handle as a hint. Users who prefer not to swipe can tap **`Skip`**.
  - Fully RTL-aware (inverts drag direction & chevrons) and reduced-motion safe.

## 2. Auth & Welcome (`lib/features/auth/presentation/auth_screen.dart`)
- Welcome view offers **Sign in**, **Create account**, **Continue with Google**, and **Try demo** (pre-seeded Ammi profile with diabetes/hypertension demo data) — **NO** "Continue as Guest" and **NO** guidance footer on Welcome.
- Inline email/password validation clears immediately on editing; Firebase errors map to localized friendly messages.
