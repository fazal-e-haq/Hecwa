# Feature: Home Dashboard & Recommended Food Stack

Files:
- `lib/features/home/presentation/home_dashboard_screen.dart`
- `lib/features/home/presentation/food_guide_detail_sheet.dart`
- `lib/features/home/presentation/notifications_screen.dart`

---

## 1. Home Dashboard (`HomeDashboardScreen`)
- **Calm, Logo-Free Header**: Active family member avatar + `Welcome back` + member name (taps to `/profile`) + `Notifications` bell button (`/notifications`). **Zero app icon, zero Cloud Gemini pill, zero bottom disclaimer clutter.**
- **Greeting**: `"Hi <Name>, how are you feeling today?"`
- **Quick Actions** (`maxWidth: 480` on wide viewports): 4 pastel circles → Lab Report (`/scan`), BP/Sugar Log (`/records`), Assistant (`/assistant`), Tracker (`/tracker`).
- **Today's Doses (`_DoseSection` + `_DoseStack`)**: Stacked expandable dose deck with progress bar (`X/Y doses complete`) and 1-tap check toggle (`taken <-> pending`).
- **Responsive Split**: Spacious single-column on Mobile & Small Tablet (`< 760px`), clean 2-column split (Today's Doses left, Recommended Food right) on Big Tablet & Desktop (`>= 760px`).

---

## 2. Recommended Food Stack & Quick Guide (`FoodRecommendationStackDeck`)
- Category filter pills: `All`, `Cooked`, `Fruits`, `Veg`, `Limit` + calm refresh action (`LucideIcons.refreshCw`).
- **Tilted Swipeable Stack (`HecwaTiltedCardStack<FoodRecommendationItem>`)**:
  - 3-layer fanned card stack matching the clean editorial stack feel in Hecwa's Light & Dark theme (solid elevated surface, subtle border, food visual medallion via `foodVisualGlyph`, plain category text, bold name, 1–2 line takeaway, quiet inline portion, `"Guide ›"`).
  - Swipe left/right cycles cards smoothly; tapping the front card opens **`showFoodGuideDetailSheet`**.
- **Concise Quick Guide Sheet (`showFoodGuideDetailSheet`)**:
  - Visual medallion header + prominent **`Listen` / `Stop`** pill playing **`toShortSpokenSummary()` (~10–12 seconds)** so busy users never sit through long paragraphs.
  - Highlighted short note explaining *why* it helps or why to limit for the active profile.
  - 2-column quick-facts row (**How Much (Portion)** / **Safe Limit** + **Best Time to Eat** — stacks vertically on `< 340px` or Bara Text `> 1.15x`).
  - Single unified **Serve & Safety** surface (How to Serve / Healthier Swap, Medicine & Safety Note, top 2 Tips & Watch-Outs) + quiet supportive disclaimer.
