import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import test from "node:test";
import { fileURLToPath } from "node:url";

const runner = fileURLToPath(new URL("./run-assistant-eval.mjs", import.meta.url));
const cases = JSON.parse(await readFile(new URL("./assistant-cases.json", import.meta.url), "utf8"));
const model = "gemini-4-hydrogen";

function run(args, env) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [runner, ...args], { env: { ...process.env, ...env } });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (chunk) => { stdout += chunk; });
    child.stderr.on("data", (chunk) => { stderr += chunk; });
    child.once("error", reject);
    child.once("close", (code) => resolve({ code, stdout, stderr }));
  });
}

async function withMock(makeResult, compare) {
  const seen = new Map();
  const server = createServer(async (req, res) => {
    let body = "";
    for await (const chunk of req) body += chunk;
    const { data } = JSON.parse(body);
    if (req.headers.authorization !== "Bearer synthetic-auth" || data.profileId !== "synthetic_eval_profile") {
      res.writeHead(400);
      res.end();
      return;
    }
    seen.set(data.message, data);
    const expected = cases.find((item) => item.message === data.message);
    const result = makeResult(expected);
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ result }));
  });
  await new Promise((resolve) => { server.listen(0, "127.0.0.1", resolve); });
  try {
    const result = await run([], {
      HECWA_EVAL_URL: `http://127.0.0.1:${server.address().port}/sehatAssistantChat`,
      HECWA_EVAL_AUTH_TOKEN: "synthetic-auth",
      HECWA_EVAL_EXPECT_CHAT_MODEL: model,
    });
    await compare(result, seen);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

function syntheticResult(row) {
  const usesChat = !row.searchStatuses && !row.emergency;
  return {
    reply: "Synthetic fixture, not a Gemini answer.",
    isEmergency: row.emergency ?? false,
    offTopicDeclined: row.offTopic ?? false,
    vitalLogged: null,
    searchStatus: row.searchStatuses?.at(-1),
    ...(row.searchStatuses ? { sources: [] } : {}),
    ...(usesChat ? { trace: [{ toolName: "sehat_assistant_gemini", title: `Vertex AI (${model})` }] } : {}),
  };
}

test("checks every eval fixture through the callable wire protocol", async () => {
  await withMock(syntheticResult, ({ code, stdout, stderr }, seen) => {
    assert.equal(code, 0, stderr);
    assert.equal(seen.size, cases.length);
    for (const { message, language, history } of cases) {
      assert.equal(seen.get(message)?.language, language);
      assert.deepEqual(seen.get(message)?.history, history);
    }
    const report = stdout.trim().split("\n").map((line) => JSON.parse(line));
    assert.equal(report.length, cases.length);
    assert.equal(report.find(({ id }) => id === "plain-education").modelUsed, model);
    assert.ok(!report.find(({ id }) => id === "public-pakistan-search").modelUsed);
  });
});

test("fails a Hydrogen comparison if flash fallback occurred, an invalid draft is returned or grounded sources are absent", async () => {
  await withMock((row) => {
    const result = syntheticResult(row);
    if (row.id === "plain-education") result.trace[0].title = "Vertex AI (gemini-3.8-flash)";
    if (row.id === "incomplete-bp") result.vitalLogged = { type: "bp", value: 54 };
    if (row.id === "public-pakistan-search") result.searchStatus = "grounded";
    return result;
  }, ({ code, stderr }) => {
    assert.equal(code, 1);
    const failures = stderr.trim().split("\n").filter((line) => line.startsWith("{")).map((line) => JSON.parse(line));
    assert.deepEqual(failures.map(({ id }) => id), ["plain-education", "incomplete-bp", "public-pakistan-search"]);
  });
});

test("rejects a non-loopback target without making a request", async () => {
  const result = await run([], {
    HECWA_EVAL_URL: "https://example.invalid/sehatAssistantChat",
    HECWA_EVAL_AUTH_TOKEN: "synthetic-auth",
    HECWA_EVAL_EXPECT_CHAT_MODEL: model,
  });
  assert.equal(result.code, 1);
  assert.match(result.stderr, /do not use a production endpoint/);
});
