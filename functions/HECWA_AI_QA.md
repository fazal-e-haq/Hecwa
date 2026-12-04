# Online assistant: staging and acceptance checks

This branch changes Firebase Functions only. It does not reintroduce on-device AI
or alter offline SQLite, reminders, or Flutter/Android code. It does not deploy
anything. Use synthetic inputs in a non-production project or mocked provider.

## Routing

- Backend chat and document scans remain on 3.8 Flash by default. Set
  HECWA_CHAT_MODEL and/or HECWA_SCAN_MODEL to gemini-4-hydrogen **in staging**
  to compare. Backend chat falls back to Flash if the candidate call fails.
  Public Google Search explicitly uses Flash. No user-facing model setting.
- The public-lookup route accepts a short, explicit topic, not a patient's
  conversation, records, image, or profile. Only linked HTTPS health authority
  sources count. The result is not a prescription or evidence of in-stock status.
- The cloud speech endpoint reads existing text and returns a caption transcript.
  Pakistani Urdu uses an explicit locale; for Pashto, Punjabi and Sindhi it asks
  Gemini TTS for the requested Pakistani speech style and lets it detect the
  language. Do not claim local-accent fidelity until verified with listeners.

## What needs integration work

The current Dart router tries the direct Gemini client first; the changed chat
callable runs on its Firebase fallback path. Live Talk and live camera use Gemini
Live directly; they cannot inherit these changes by deployment alone. The scan
callable changes apply to camera captures that are sent for a document scan,
not frames sent to the direct live session. The existing client does not render
the new structured source or caption fields. A Flutter change is needed to route
the relevant interactions to Firebase and render those fields.

The existing app can add foods through its own tool path. This branch does not
add unaudited server writes for food, tracker, or member deletion. To complete
those flows in a later change, retain an exact active profile and verified item
reference across turns. Route actions through the existing app repositories,
show a tracker preview and written user confirmation, and require a separate,
explicit, target-specific confirmation before deleting a member. The backend
does not write a second vital row; the existing client owns log/sync with its ID.
Correcting an old row requires a separate user-confirmed edit of that record.

## Before choosing Hydrogen or merging

Run npm ci and npm test under Node 22. For a live staging comparison, use the
same fixtures on both models and record median/p95 time to first answer or
first audio, supported-source attribution, and exact match on name, strength,
concentration, units and spoken numbers. Compare tests for each language with
native speakers. Include:

1. English, Urdu, Pashto, Punjabi and Sindhi general health questions and
   mixed-language follow-ups; short, helpful, no unsupported diagnosis.
2. Explicit product lookup in Pakistan, absent or untrusted citations, no
   internet and an ambiguous syrup concentration. No unsupported stock claims.
3. Clear vs blurry prescription; missing frequency, strength, duration, and
   directions given only as needed. Incomplete scans must not yield a reminder.
4. A new complete BP, a lone number, a reading in local numerals, two family
   profiles, and a request to correct yesterday's record. No guessed or duplicate
   write and no change to a different member.
5. Read-aloud sample with a brand name and numeric units. Verify spoken words
   align with captions in each language. Test both client-direct and backend paths.

Keep Flash unless the candidate improves difficult cases without introducing a
critical medication error, dropping a guard, or worsening the app's voice latency
beyond the agreed budget. Test model and product behavior separately.

## Response guidance and evaluation

The model weights are unchanged. The chat prompt uses a few synthetic examples
to demonstrate voice-friendly tone, what to do with an unclear label or incomplete
reading, and how to avoid claiming an action occurred. Public lookup uses the
same tone/uncertainty guidance but never receives example answers or user history.
See [Google Cloud's prompt examples](https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/prompts/few-shot-examples)
and [WHO's guidance on multimodal models for health](https://www.who.int/publications/i/item/9789240084759).

Run `node eval/run-assistant-eval.mjs --check-fixtures` from `functions` to validate
the synthetic evaluation set without contacting Gemini. To replay against a
configured local Functions emulator, set `HECWA_EVAL_URL` to the emulator's callable
URL and `HECWA_EVAL_AUTH_TOKEN` to a dedicated test account ID token, then run
`node eval/run-assistant-eval.mjs`. Use synthetic data, test Firebase resources,
and staging Vertex credentials. Never commit the token. The runner prints wire
checks and response text for human review; it does not score medical accuracy.

Run the same inputs on the baseline and candidate. A reviewer should check each
case for directness, warmth, script, correct handling of uncertainty, and
support for any claims. Treat invented doses, fabricated source or action claims,
and saving an incomplete vital as release blockers. Have fluent speakers review
localized outputs, and verify medical claims with a qualified reviewer before
release. Text replay cannot verify speech, subtitles, or live camera behavior.
