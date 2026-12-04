import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const cases = JSON.parse(await readFile(new URL("./assistant-cases.json", import.meta.url), "utf8"));
const rawUrl = process.env.HECWA_EVAL_URL;
const token = process.env.HECWA_EVAL_AUTH_TOKEN;
const mode = process.argv[2];
if (mode === "--check-fixtures") {
  assert.equal(new Set(cases.map((row) => row.id)).size, cases.length);
  for (const row of cases) {
    assert.match(row.id, /^[a-z0-9-]+$/);
    assert.match(row.language, /^(en|ur|ur-Latn|ps|pa|sd)$/);
    assert.ok(row.message && row.review);
    assert.ok(!row.searchStatuses || row.searchStatuses.every((status) =>
      ["grounded", "unverified", "needs_topic"].includes(status)));
  }
  console.log(`Validated ${cases.length} synthetic evaluation cases; no provider calls made.`);
} else {
  if (!rawUrl || !token) throw new Error("Set HECWA_EVAL_URL and HECWA_EVAL_AUTH_TOKEN for a local emulator and test account.");
  const url = new URL(rawUrl);
  if (!["http:", "https:"].includes(url.protocol) ||
      !["localhost", "127.0.0.1", "[::1]"].includes(url.hostname) ||
      url.username || url.password || url.search || url.hash ||
      !url.pathname.endsWith("/sehatAssistantChat")) {
    throw new Error("Use the local emulator's sehatAssistantChat URL; do not use a production endpoint.");
  }
  let failures = 0;
  for (const row of cases) {
    const start = performance.now();
    try {
      const response = await fetch(url, {
        method: "POST",
        redirect: "error",
        headers: {"Content-Type": "application/json", Authorization: `Bearer ${token}`},
        body: JSON.stringify({data: {
          message: row.message, language: row.language, profileId: "synthetic_eval_profile",
        }}),
        signal: AbortSignal.timeout(30_000),
      });
      if (!response.ok) {
        throw new Error(`Callable returned HTTP ${response.status}`);
      }
      const { result } = await response.json();
      assert.ok(typeof result?.reply === "string" && result.reply.trim(), "Empty reply");
      if (row.noVitalDraft) assert.ok(result.vitalLogged == null, "Unexpected vital draft");
      if (row.searchStatuses) {
        assert.ok(row.searchStatuses.includes(result.searchStatus), "Unexpected search status");
        if (result.searchStatus === "grounded") assert.ok(result.sources?.length, "No sources");
      }
      console.log(JSON.stringify({
        id: row.id, durationMs: Math.round(performance.now() - start),
        searchStatus: result.searchStatus, review: row.review, reply: result.reply,
      }));
    } catch (error) {
      failures++;
      console.error(JSON.stringify({id: row.id, failure: error instanceof Error ? error.message : "Unknown failure"}));
    }
  }
  process.exitCode = failures ? 1 : 0;
}
