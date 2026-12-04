# Online assistant: staging and acceptance checks

This branch changes Firebase Functions and the Flutter assistant. It does not
reintroduce on-device generative AI or change Android platform files. Nothing is
deployed. Use synthetic inputs in a non-production project or mocked provider.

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

## Flutter integration and release order

- Regular typed chat and dictated voice messages prefer the Firebase callable.
  Greetings are answered by the model, not a local canned reply. If the
  callable fails with an availability or missing-session error, Firebase AI
  Logic can give a single-turn general answer using only that turn and locale.
  This limited path has no record, write, or Search tools and is never used for
  verified lookups or saved-record questions.
- A public web search sends only the current request and language, not profile
  context or past chat. For unverified results, the app says it could not verify
  the answer rather than guessing. Trusted links appear below verified answers.
- Explicit queries for Pakistani hospitals and clinics route to a directory,
  not to the health model. The authenticated, opt-in Places route returns
  available name, address, ratings, review count, phone, and open status for
  supported Pakistani listings only. If the route or key is unavailable, the
  app shows a Google Maps search shortcut and claims no listing details.
- Before preview distribution, use a staging Firebase app configuration and
  test account. The staging Functions and matching Firestore rules need to be
  available first; older rules reject messages with the new citation fields.
  Do not apply these changes to production as an evaluation shortcut.
- The tracker shortcut opens a review rather than saving a guessed daily
  schedule. Confirm the specific family member, exact product, dose and clock
  times before creating a daily reminder. Ambiguous references leave the field
  blank. This flow is for ongoing daily schedules; it does not add an automatic
  treatment end-date. No conversational member deletion was added.
- Live Talk and live camera still stream directly to Gemini Live. Their
  instructions and read-only tool boundary are tightened, and captions handle
  Pakistani scripts. Live is not a backend Search session and cannot create
  tracker entries or write records. It directs the user to regular chat for
  those actions. Direct live mic, captions, camera, spoken numerals and accents
  require Android device testing. Cameras used for one-off document scans still
  use the existing scan callable.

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

## Android online smoke test before release

- Verify the Firebase Android app is registered for App Check. Play-signed
  release builds use Play Integrity; test with the intended signing certificate
  and distribution channel. Flutter debug builds use the debug provider.
  Register its per-device token in the Firebase console only; never include
  a token in Git, an APK build flag, or a chat message.
- Test a short English and Urdu greeting with an authenticated test user.
  Confirm a generated reply with no patient context. If the callable is
  unavailable, Firebase AI Logic can retry this as a current-turn-only answer.
  An explicit search or record action must not retry via this limited model.
- Check `Cloud Sehat Assistant failed:` and `General health AI unavailable:`
  in local logs. These log error categories only. Inspect App Check metrics
  and linked billing separately; a Firebase Functions error alone is not
  proof of an expired credit or an App Check rejection.
- Confirm Places cards show source and never invent ratings. With no verified
  listing, confirm the Maps link still opens. Test Live Talk separately.
