# Feature: Medication Tracker & Schedule Review

Files:
- `lib/features/tracker/presentation/tracker_screen.dart`
- `lib/features/tracker/presentation/schedule_review_screen.dart`

---

## 1. Tracker Screen (`TrackerScreen`)
- **3D Horizontal Scroll-Wheel Date Picker (`_DateWheel3DPicker`)**:
  - 29-day cylindrical wheel (`-14` to `+14` days centered on **Today**), bounded cleanly at `maxWidth: 520` on Big Tablets.
  - Centered/selected card is enlarged in Hecwa's emerald gradient with Today indicator; adjacent days scale down, drop subtly along the rim, and rotate in 3D perspective (`Matrix4` `rotateY` + `scale`).
  - Fires `HapticFeedback.selectionClick()` on every snap; tapping any side card smoothly rolls the wheel there; compact **`Today`** pill appears in the month header whenever scrolled away.
- **Calm Inline Adherence Bar**: Progress ring (`X%`), `taken of total doses today`, streak dot, and low-stock refill dot directly on the canvas (no redundant extra card).
- **Grouped Timeline & Active Medicines (Anti-Card-Clutter)**:
  - **Today's Timeline**: **ONE** grouped `HecwaSurface` with hairline `Divider`s between Subah / Dopahar / Raat dose rows, with 1-tap `Skip` (`x`) and `Taken` (`check`) actions + automatic stock decrement/restore.
  - **Active Medicines**: **ONE** grouped `HecwaSurface` with hairline `Divider`s, stock status (`Refill soon` if `<= 7`), active pause/resume `Switch`, and tap-to-open Edit/Refill bottom sheet (`pickReminderTime`, before/after food toggle, `Refill +30`, Delete).
- **Responsive**: Single column on Mobile & Small Tablet; clean 2-column split (Timeline left, Active Medicines right) on Big Tablet & Desktop (`>= 760px`).
- **Test Reminder Action**: Bell button in AppBar triggers `HecwaNotificationService.showInstantTestReminder` on supported platforms.

---

## 2. Human-in-the-Loop Schedule Review (`ScheduleReviewScreen`)
- Mandatory gate after prescription scanning before committing new medications or scheduling exact Android alarms.
- Lets users customize dose times, before/after meal timing, duration days, and initial stock count per medicine before tapping **Confirm & Set Reminders**.
- Refreshes personalized `DietGuide` in the background after confirmation.
