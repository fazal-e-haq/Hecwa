# Navigation System

All navigation widgets live in `lib/core/widgets/navigation/` and are orchestrated by `HecwaShellScreen` (`lib/features/shell/presentation/hecwa_shell_screen.dart`).

---

## 1. Folder Layout
- `lib/core/widgets/navigation/appBar/app_bar.dart` → **`HecwaAppBar`**
- `lib/core/widgets/navigation/bottomBar/bottom_bar.dart` → **`HecwaBottomBar`** & **`HecwaAiFab`**
- `lib/core/widgets/navigation/sideBar/side_bar.dart` → **`HecwaSideBar`**
- `lib/core/widgets/navigation/liquid_nav_bar.dart` → Shared liquid-dome horizontal/vertical animation engine

---

## 2. Primary Tabs (Strictly 4 on Mobile & Tablet)
1. **Home** (`/home`) — `LucideIcons.house`
2. **Scan** (`/scan`) — `LucideIcons.scanLine`
3. **Tracker** (`/tracker`) — `LucideIcons.calendarCheck`
4. **Profile** (`/profile`) — `LucideIcons.userRound`

> The **AI Assistant** (`/assistant`) is **NOT** a bottom-bar tab — it lives exclusively in **`HecwaAiFab`** on Mobile & Tablet, and as a rail entry on Desktop.

---

## 3. Liquid-Dome Choreography (`HecwaBottomBar` & `HecwaSideBar`)
- When switching tabs, the emerald liquid dome smoothly **sinks down** out of the previous tab and **rises up** into the newly tapped tab.
- Driven strictly by elapsed `Ticker` time (`AnimationController`) inside `RepaintBoundary` + `CustomPainter(repaint: _controller)` — zero per-frame layout passes, identical wall-clock speed on 30 fps and 120 fps screens.
- Fully RTL-aware (Urdu/Pashto) and Bara Text (`1.28x`) overflow-safe.

---

## 4. `HecwaAiFab` Dual Interaction
- Visual: `60x60` circular clinical emerald FAB rendering Hecwa's live-orbiting **`HecwaAiMark`** (never generic sparkles).
- **Short Tap**: Calls `context.push('/assistant')` opening the full Hecwa Assistant chat screen with a smooth slide-up + fade transition (`_slideUpFadePage`).
- **Long Press**: Triggers `HapticFeedback.mediumImpact()` and opens **`showHecwaQuickCommandOverlay(context)`** — a Siri / Hey Google-style translucent overlay with `HecwaAiWakeEdgeGlow` & `HecwaAiOrb` directly **over the current screen** without navigating away.

---

## 5. When Primary Navigation Chrome Hides
On **Mobile**, `HecwaBottomBar` and `HecwaAiFab` MUST be hidden on:
- `/assistant` (so the chat pill composer sits cleanly above the keyboard & system safe area)
- `/scan/result` (replaced by bottom schedule CTA when draft exists)
- `/schedule/review`
- `/settings`, `/settings/offline-ai`, `/privacy`, `/notifications`

On **Tablet**, `HecwaSideBar` stays cleanly on the side during primary tabs and hides on pushed detail/settings screens (`showNavigation: false`).

On **Desktop / Web**, `HecwaShellScreen` renders the left sidebar rail (`252px` extended at `>= 1120px`, `84px` compact below) with all 6 destinations (`Home`, `Scan`, `Tracker`, `Assistant`, `Sehat File`, `Profile`) plus the Light/Dark theme switch at the bottom of the rail.
