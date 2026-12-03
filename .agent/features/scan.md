# Feature: Scan Hub & Scan Result

Files:
- `lib/features/scan/presentation/scan_hub_screen.dart`
- `lib/features/scan/presentation/scan_result_screen.dart`

---

## 1. Scan Hub (`ScanHubScreen`)
- **Cardless Capture Stage** directly on `tokens.canvas` (no giant outer card, no floating AI badge):
  - `HecwaIllustration(artwork: HecwaArtwork.scan)`, clear heading (`Scan for <Name>`), concise 1-line tip explaining active medicine & allergy checking.
  - **Document Mode Selector (`Auto` / `Prescription` / `Lab Report`)**: passes chosen `documentHint` directly to camera, gallery, and PDF/file uploads.
  - Primary CTA (`Scan with Camera` on mobile / `Upload Prescription or Lab` on web) + secondary row (`Gallery`, `PDF / File`).
- **Live Stepped Analysis Card** (`_AnalyzingStatusCard`): `X/5` step badge, current pipeline stage text, compression badge (`Optimized X KB -> Y KB`), and progress bar.
- **Dismissible Error Card**: Clear close button + one-tap **`Run Local Offline Safety Audit`** fallback for preloaded demo samples.
- **Sample Documents**: Grouped inside **ONE** clean `HecwaSurface` with hairline `Divider` (Al-Shifa Handwritten Parchi + Chughtai Diagnostic Lab).
- **Responsive**: Single column on Mobile & Small Tablet; balanced 2-column split (Capture Stage left, Samples right) on Big Tablet & Desktop (`>= 760px`).

---

## 2. Scan Result (`ScanResultScreen`)
- **Responsive**: Vertical scroll on Mobile/Tablet; Desktop split-screen (`>= 900px`) with pinch-zoomable `InteractiveViewer` document preview on left (`flex: 4`) and analysis pane on right (`flex: 6`).
- **Plain-Language Explanation Hero**: Concise localized summary + labeled **`Listen` / `Stop` pill button** + PKR same-salt savings tag + collapsible English doctor summary.
- **Human-in-the-Loop Unclear Handwriting Verification**: Prompts user to confirm or edit low-confidence handwriting items.
- **Safety Audit Surface**: Single flat tinted surface (`safe` / `caution` / `danger`) listing duplicate salts, allergies, interactions, and age cautions.
- **Progressive-Disclosure Medicine Cards**: Tap to expand Schedule, Purpose, Side Effects, Diet Tip, and verified links; cheapest same-salt Pakistani brand highlighted with PKR savings.
- **Lab Results & Updated Recommended Food**: Displays `FoodRecommendationStackDeck` automatically refreshed from the scan + collapsed `Agent Trace` row.
- **Bottom Action**: Sticky **`Review & Confirm Schedule (N)`** button navigating to `/schedule/review`.
