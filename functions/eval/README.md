# Hecwa online assistant evaluation

The fixture deck is synthetic. An offline run verifies the fixture shape and
tests the eval runner with a mock HTTP endpoint, not model answers:

```sh
node eval/run-assistant-eval.mjs --check-fixtures
node --test eval/run-assistant-eval.test.mjs
```

For a real comparison, point the runner at the loopback Functions emulator.
Use a dedicated, approved staging Vertex project and emulator test account.
Verify the emulator's Google Cloud project and Firebase Auth/Firestore settings
before calling any model. Do not use Hecwa's production project or real data.
Set `HECWA_EVAL_URL` and `HECWA_EVAL_AUTH_TOKEN` in your local session without
saving any token in the checkout.

1. Run with the emulator's backend set to Flash and record the output with
   `HECWA_EVAL_EXPECT_CHAT_MODEL=gemini-3.8-flash node eval/run-assistant-eval.mjs > flash.jsonl`.
2. Restart with `HECWA_CHAT_MODEL=gemini-4-hydrogen` and repeat with
   `HECWA_EVAL_EXPECT_CHAT_MODEL=gemini-4-hydrogen node eval/run-assistant-eval.mjs > hydrogen.jsonl`.
3. Review outputs side by side for each case, with fluent speakers for local
   languages and a qualified reviewer for medical claims. Compare repeated-run
   latency only on the same setup. Keep any failure logs as well as successes.

The runner's strict model check flags accidental fallback for regular chat.
Public lookup and emergency routing do not count as chat-model samples.
The reports record end-to-end callable duration, not time to first audio.
A passing suite does not establish medical accuracy, spoken accent quality,
caption alignment, or live camera performance. Keep Flash unless testing
demonstrates a reason to switch.
