# UX Principles (Human-First, Zero "AI Slop")

Hecwa must feel like a calm, trustworthy, human-crafted medical companion — never like a generic AI dashboard packed with glowing cards and sparkle badges.

---

## 1. Anti-Card-Clutter Law
- **Group related rows into ONE `HecwaSurface`** separated by clean hairline `Divider`s (e.g., Tracker's Today's Timeline = 1 grouped surface; Active Medicines = 1 grouped surface; Scan's Sample Documents = 1 grouped surface; Settings sections = 1 surface per group).
- **NEVER nest a card inside a card.** If a section uses a tilted card stack (`HecwaTiltedCardStack`), the stack sits directly on `tokens.canvas`, never trapped inside another white card.
- **Let hero capture stages breathe directly on the canvas**: On `ScanHubScreen`, the illustration, heading, document selector, and Camera/Gallery/PDF buttons sit directly on `tokens.canvas` with zero outer card box.
- **Keep summaries inline when lightweight**: Tracker's adherence ring + dose count sits cleanly on the canvas instead of adding an extra heavy card above the timeline.

## 2. Anti-"AI Slop" Visual Law
- **Avoid loud multi-color gradients and glowing drop shadows** on everyday cards (`FoodRecommendationCard`, `_FamilyMemberStackCard`, list rows). Use clean solid `tokens.surfaceElevated` with crisp `1px` borders (`tokens.subtleBorder`).
- **Reserve emerald gradients strictly for purposeful focal points**: `HecwaAiFab`, the active center card of the 3D Tracker date wheel, and Onboarding's curved circle backdrop.
- **Do not stamp `LucideIcons.sparkles` or `"AI"` badges onto ordinary rows or food cards.** Use plain human words (`Cooked`, `Fruits`, `Veg`, `Limit`, `Guide ›`).
- **Keep AI chat responses card-free**: On `AssistantScreen`, AI answers render directly on the canvas with clean typography, Listen pill, and optional collapsible Agent Trace.

## 3. Concise Information for Busy Caregivers
- Users (and elderly parents) do **not** have time to read walls of text or listen to 60-second audio monologues.
- **Card face limit**: Title (`maxLines: 2`) + 1 crisp takeaway line + 1 short fact (e.g. portion).
- **Quick-Guide modal**: Lead with a 1–2 sentence takeaway + prominent **`Listen`** pill playing a **~10–12 second summary** (`toShortSpokenSummary()`), followed by a compact 2-column quick-facts row (Portion + Best Time) and a single unified Serve / Medicine Safety / Top 2 Tips surface.
- **Progressive disclosure**: Complex clinical data (medicine side effects, agent traces, English doctor summaries) starts collapsed and expands cleanly on tap.

## 4. Tactile, Responsive Feel (30 fps & 120 fps)
- Use `BouncyTap` (scale `0.90–0.98`, `120ms easeOutCubic`) for tactile press feedback on interactive surfaces and pills.
- Use subtle `HapticFeedback.selectionClick()` on 3D date wheel snaps and `HapticFeedback.mediumImpact()` on long-press AI wake.
- Always pair visual transitions with reduced-motion fallbacks (`MediaQuery.disableAnimationsOf(context)`).
