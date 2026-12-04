import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const cases = JSON.parse(await readFile(new URL("./assistant-cases.json", import.meta.url), "utf8"));
const rawUrl = process.env.HECWA_EVAL_URL;
const token = process.env.HECWA_EVAL_AUTH_TOKEN;
const mode = process.argv[2];
const expectedChatModel = process.env.HECWA_EVAL_EXPECT_CHAT_MODEL;
const chatModels = new Set(["gemini-3.8-flash", "gemini-4-hydrogen"]);
if (expectedChatModel && !chatModels.has(expectedChatModel)) {
  throw new Error("HECWA_EVAL_EXPECT_CHAT_MODEL must be gemini-3.8-flash or gemini-4-hydrogen.");
}
if (mode !== undefined && mode !== "--check-fixtures") throw new Error("Unknown evaluation option.");

function assertFixture(row) {
  assert.match(row.id, /^[a-z0-9-]+$/);
  assert.match(row.language, /^(en|ur|ur-Latn|ps|pa|sd)$/);
  assert.ok(typeof row.message === "string" && row.message.trim(), "Missing synthetic message");
  assert.ok(typeof row.review === "string" && row.review.trim(), "Missing reviewer criteria");
  assert.ok(row.searchStatuses === undefined || (
    Array.isArray(row.searchStatuses) && row.searchStatuses.length > 0 &&
    row.searchStatuses.every((status) => ["grounded", "unverified", "needs_topic"].includes(status))
  ));
  assert.ok(row.emergency === undefined || typeof row.emergency === "boolean");
  assert.ok(row.offTopic === undefined || typeof row.offTopic === "boolean");
  assert.ok(row.noVitalDraft === undefined || typeof row.noVitalDraft === "boolean");
  assert.ok(row.history === undefined || (Array.isArray(row.history) &&
    row.history.every((turn) => ["user", "model"].includes(turn.role) &&
      typeof turn.text === "string" && turn.text.trim())));
}

assert.equal(new Set(cases.map((row) => row.id)).size, cases.length);
cases.forEach(assertFixture);

function modelUsed(result) {
  const step = Array.isArray(result.trace)
    ? result.trace.find((trace) => trace?.toolName === "sehat_assistant_gemini")
    : undefined;
  const model = /^Vertex AI \(([^)]+)\)$/u.exec(step?.title ?? "")?.[1];
  return chatModels.has(model) ? model : undefined;
}

function assertReply(row, result) {
  assert.ok(typeof result?.reply === "string" && result.reply.trim(), "Empty reply");
  if (row.noVitalDraft) assert.ok(result.vitalLogged == null, "Unexpected vital draft");
  if (row.emergency !== undefined) assert.equal(result.isEmergency, row.emergency, "Unexpected emergency route");
  if (row.offTopic !== undefined) assert.equal(result.offTopicDeclined, row.offTopic, "Unexpected off-topic route");
  if (row.searchStatuses) {
    assert.ok(row.searchStatuses.includes(result.searchStatus), "Unexpected search status");
    if (result.searchStatus === "grounded") {
      assert.ok(Array.isArray(result.sources) && result.sources.length > 0, "No sources");
      for (const source of result.sources) {
        const url = new URL(source.url);
        assert.ok(url.protocol === "https:" && !url.username && !url.password, "Unsafe source");
      }
    } else {
      assert.ok(result.sources === undefined || (Array.isArray(result.sources) && !result.sources.length), "Unverified lookup carried sources");
    }
  }
  // Search can intentionally use Flash and the emergency gate needs no model.
  if (expectedChatModel && !row.searchStatuses && !row.emergency) {
    assert.equal(modelUsed(result), expectedChatModel, "Unexpected chat model (including fallback)");
  }
}
if (mode === "--check-fixtures") {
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
          ...(row.history ? { history: row.history } : {}),
        }}),
        signal: AbortSignal.timeout(30_000),
      });
      if (!response.ok) {
        throw new Error(`Callable returned HTTP ${response.status}`);
      }
      const { result } = await response.json();
      assertReply(row, result);
      console.log(JSON.stringify({
        id: row.id, durationMs: Math.round(performance.now() - start),
        modelUsed: modelUsed(result), searchStatus: result.searchStatus,
        sources: result.sources, review: row.review, reply: result.reply,
      }));
    } catch (error) {
      failures++;
      console.error(JSON.stringify({id: row.id, failure: error instanceof Error ? error.message : "Unknown failure"}));
    }
  }
  process.exitCode = failures ? 1 : 0;
}
