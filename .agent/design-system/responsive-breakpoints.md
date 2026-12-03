# Responsive Breakpoints & Multi-Device Layout Rules

Centralized in `HecwaBreakpoints` (`lib/core/responsive/responsive_layout.dart`). Every primary screen MUST look balanced and pass with zero overflows across all 5 viewport tiers.

---

## 1. Exact Viewport Tiers (`HecwaBreakpoints`)

| Tier | Width Rule | Shell Chrome | Horizontal Padding | Content Max Width | Column Strategy |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Compact Mobile** | `<= 360px` (or height `< 480px`) | `MobileLayout` + `HecwaBottomBar` + `HecwaAiFab` | `16px` | `infinity` | Single column |
| **Standard Mobile** | `361px – 599px` | `MobileLayout` + `HecwaBottomBar` + `HecwaAiFab` | `20px` | `infinity` | Single column |
| **Small Tablet** | `600px – 839px` (e.g. 7–8" tablet, iPad Mini `768px`) | `TabletLayout` + `HecwaSideBar` + `HecwaAiFab` | `22px` | `660px` | Spacious single column (avoid cramped 2-col splits!) |
| **Big Tablet** | `840px – 1099px` native (`840px – 1023px` web, e.g. iPad Pro `1024px`) | `TabletLayout` + `HecwaSideBar` + `HecwaAiFab` | `28px` | `960px` | Balanced 2-column split (`>= 760px` inner width) |
| **Desktop / Web** | `>= 1100px` native (`>= 1024px` web) | Desktop sidebar rail (`84px` / `252px`) + `1160px` shell canvas | `32px` | `1080px` | Balanced 2-column split (split-screen on Scan Result at `>= 900px`) |

---

## 2. Screen-Specific Responsive Contracts
- **Use `HecwaResponsiveLayout`** on every feature screen rather than manually constructing `Scaffold` + `HecwaAppBar` + `SafeArea`.
- **Single source of navigation**: `HecwaShellScope` communicates `shellOwnsNavigation` and `hasBottomBarClearance` down to `HecwaResponsiveLayout` so inner screens never duplicate `HecwaBottomBar` or `HecwaSideBar`.
- **No dead bottom gaps on Tablets/Desktop**: Bottom clearance (`116–120px`) applies **only** on Mobile when `HecwaBottomBar` is visible; Tablets and Desktop use `28px` bottom padding.
- **2-Column Split Threshold (`constraints.maxWidth >= 760`)**:
  - **Home**: Today's Doses (left) + Recommended Food stack (right); Quick Actions constrained to `maxWidth: 480`.
  - **Scan Hub**: Capture stage (left) + Sample Documents list (right).
  - **Tracker**: 3D Date Wheel centered (`maxWidth: 520`), Today's Timeline (left) + Active Medicines (right).
  - **Profile**: User Account Card (left) + Tilted Family Member Stack (right).
  - **Scan Result**: Document preview with `InteractiveViewer` (left `flex: 4`) + Analysis pane (right `flex: 6`) at `>= 900px`.
- **Bounded Interactive Components**:
  - `HecwaTiltedCardStack`: `cardWidth = (maxWidth - 26).clamp(220.0, 396.0)`.
  - `_DateWheel3DPicker`: wrapped in `ConstrainedBox(maxWidth: 520)` so the 3D cylinder stays compact and tactile on Big Tablets.
  - Modal bottom sheets (`showFoodGuideDetailSheet`): constrained to `maxWidth: 640`.
