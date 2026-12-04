import test from "node:test";
import assert from "node:assert/strict";
import { chatResponseGuide, publicLookupResponseGuide } from "./assistantResponseGuide";

test("synthetic examples demonstrate tone, unclear labels, incomplete BP and action honesty", () => {
  const lines = chatResponseGuide().split("\n").filter((line) => line.startsWith("{"));
  const examples = lines.map((line) => JSON.parse(line) as {exampleInput: string; exampleReply: string});
  assert.equal(examples.length, 4);
  assert.ok(examples.every(({ exampleInput, exampleReply }) => exampleInput && exampleReply.length < 240));
  assert.match(examples[1].exampleReply, /label.*strength/i);
  assert.match(examples[2].exampleReply, /upar aur neeche/);
  assert.match(examples[3].exampleReply, /haven't added/);
});

test("chat and lookup share locale, exact units and uncertainty guidance, but not example answers", () => {
  for (const guide of [chatResponseGuide(), publicLookupResponseGuide()]) {
    assert.match(guide, /Roman Urdu in Latin script/);
    assert.match(guide, /preserve|units unchanged/);
    assert.match(guide, /one targeted question/);
  }
  assert.match(publicLookupResponseGuide(), /registration record is not evidence of present stock/);
  assert.doesNotMatch(publicLookupResponseGuide(), /exampleReply/);
});
