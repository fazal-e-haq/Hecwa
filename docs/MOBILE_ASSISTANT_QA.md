# Mobile app actions and reports

Try the following on an Android test build with a test family profile.
Use synthetic health data, and never enroll real medical documents in test logs.

- Tap the AI button to open Hecwa Assistant. Holding it does not open an
  overlay or the app's assistant. Android no longer exposes a system-assistant
  trigger, launcher voice shortcut, or Quick Settings tile.
- On Profile, tap an inactive member once to switch and tap the selected row
  again for details. Settings no longer exposes Cloud Sync as a control;
  existing authenticated record sync still runs in the background.
- In Tracker, add a serum or other care item. Verify the name, form, member,
  times and end condition; cancel once to verify nothing is saved. Swipe the
  date wheel and return to Today. Future days never register a dose.
- In Assistant, try “Open reports”, “Add [item name] to Tracker” and “Log BP
  128/82”. All record edits need a review or confirmation. For a medicine
  reminder the app never guesses a dose or time. Read-only navigation can
  happen immediately. The assistant can open record management screens;
  destructive actions use the screen's existing confirmation, not an AI write.
- Ask for food suggestions without saving; verify Recommended Food is unchanged.
  Repeat with an explicit “save” request and confirm the member before saving.
- Try a voice command from the in-app microphone; review the transcript and
  send it. Replies use the selected AI language and a matching voice if
  available. An unavailable voice does not mean the text answer failed.
  Live Talk stays separate and does not silently write records.
- On Reports, try the camera and choose an image or file. A report-only import
  adds a scan, not automatically derived vital readings or food suggestions.
  Check a clear normal report, an unreadable scan, and a flagged scan. Colors
  are review cues rather than medical conclusions. Open a card to check the
  matching colored detail and narration. A scan made in a different language
  offers its saved summary language or saved English summary; playback does
  not pretend to translate.
- Test one profile switch during import and one during an AI request. No result
  should be shown as that of a different family member.

Flutter widget and backend unit tests use stubbed services. Test camera, live
voice, Firebase App Check, Gemini, and Places on the intended device and Firebase
project before release. The updated model action proposals and lab instructions
require the updated Firebase functions to be deployed separately.
